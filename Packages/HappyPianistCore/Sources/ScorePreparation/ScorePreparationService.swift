import CryptoKit
import Foundation
import MusicCore
import MusicXML
import ScorePerformance

public enum ScorePreparationError: Error, Equatable, Sendable {
    case scoreFileNotFound
    case scoreFileUnreadable(reason: String)
    case invalidMXLArchive
    case missingMXLContainer
    case missingMXLRootfile
    case missingMXLScore(path: String)
    case invalidMXLContainer
    case xmlParseFailed(line: Int?, column: Int?, reason: String)
    case invalidWrittenRhythm(MusicXMLWrittenRhythmFailure)
    case unsupportedRootElement(reason: String)
    case noPlayableNotes
    case missingMeasureStructure
    case unexpected(stage: String, reason: String)
}

enum ScorePreparationErrorDetails {
    static func safeErrorSummary(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(String(reflecting: type(of: error))) [\(nsError.domain):\(nsError.code)]"
    }

    static func safeArchiveEntry(_ path: String) -> String {
        let normalized = path.replacing("\\", with: "/")
        let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
        let isSafeRelativePath = normalized.hasPrefix("/") == false &&
            normalized.contains("://") == false &&
            components.allSatisfy { $0 != "." && $0 != ".." }
        if isSafeRelativePath, components.isEmpty == false {
            return components.joined(separator: "/")
        }
        let fileName = URL(fileURLWithPath: normalized).lastPathComponent
        return fileName.isEmpty ? "unknown-score.xml" : fileName
    }
}

public protocol ScorePreparationServiceProtocol: Sendable {
    func preparePerformanceSource(
        songID: UUID,
        from scoreURL: URL,
        options: ScorePreparationOptions
    ) async throws -> ScorePreparationInput
}

public actor ScorePreparationService: ScorePreparationServiceProtocol {
    private let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    private let structureExpander = MusicXMLStructureExpander()

    public init() {}

    public func preparePerformanceSource(
        songID: UUID,
        from scoreURL: URL,
        options: ScorePreparationOptions
    ) async throws -> ScorePreparationInput {
        let score = try readScore(from: scoreURL)
        return try preparePerformanceSource(songID: songID, parsedScore: score, options: options)
    }

    /// Reads and completely parses one input through the SDK's input safety boundary.
    /// Export can inspect typed source eligibility and reuse this exact value.
    public func readScore(from scoreURL: URL) throws -> MusicXMLScore {
        try Task.checkCancellation()
        do {
            return try parser.parse(fileURL: scoreURL)
        } catch let error as MXLReaderError {
            throw Self.mapMXLReaderError(error)
        } catch let error as MusicXMLParserError {
            switch error {
            case let .parseFailed(line, column, reason):
                throw ScorePreparationError.xmlParseFailed(
                    line: line,
                    column: column,
                    reason: reason
                )
            case let .invalidPartMetadata(reason):
                throw ScorePreparationError.xmlParseFailed(
                    line: nil,
                    column: nil,
                    reason: reason
                )
            case let .invalidWrittenRhythm(failure):
                throw ScorePreparationError.invalidWrittenRhythm(failure)
            case .invalidTicksPerQuarter:
                throw ScorePreparationError.unexpected(
                    stage: "musicXMLParsing", reason: ScorePreparationErrorDetails.safeErrorSummary(error))
            }
        } catch MusicXMLTimewiseConverterError.invalidXML {
            throw ScorePreparationError.xmlParseFailed(
                line: nil,
                column: nil,
                reason: "The MusicXML document is not valid XML."
            )
        } catch MusicXMLTimewiseConverterError.unsupportedRootElement {
            throw ScorePreparationError.unsupportedRootElement(
                reason: "Expected score-partwise or score-timewise as the root element."
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as CocoaError {
            throw Self.fileAccessError(from: error)
        } catch let error as MusicXMLImportSafetyRejection where error == .sourceIsNotRegularFile {
            throw Self.fileAccessError(from: error)
        } catch {
            throw ScorePreparationError.unexpected(
                stage: "musicXMLParsing",
                reason: ScorePreparationErrorDetails.safeErrorSummary(error)
            )
        }
    }

    /// Uses the original container bytes retained by this same parsed SDK value.
    public func preparePerformanceSource(
        songID: UUID,
        parsedScore rawScore: MusicXMLScore,
        options: ScorePreparationOptions
    ) throws -> ScorePreparationInput {
        try Task.checkCancellation()
        let identity = try Self.preparationIdentity(songID: songID, score: rawScore)
        try Self.validateWrittenRhythm(in: rawScore)
        let (selectedInstrument, structuralPartID) = try Self.selectInstrument(in: rawScore, written: false)
        let sourceScore = rawScore.filtering(toPartIDs: Set(selectedInstrument.memberPartIDs))

        try Task.checkCancellation()
        let preparedScore: MusicXMLScore
        let orderSelection: MusicXMLOrderSelection
        switch options.scoreOrder {
        case .written:
            preparedScore = sourceScore
            orderSelection = MusicXMLOrderSelection(requested: .written, applied: .written)
        case .performed:
            let expansion = structureExpander.expandStructureIfPossible(
                score: sourceScore,
                primaryPartID: structuralPartID,
                includedPartIDs: Set(selectedInstrument.memberPartIDs)
            )
            var expandedScore = expansion.score
            if expansion.didExpand {
                expandedScore.notes.sort { lhs, rhs in
                    if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
                    return (lhs.pianoMIDINote ?? -1) < (rhs.pianoMIDINote ?? -1)
                }
            }
            preparedScore = expandedScore
            orderSelection = MusicXMLOrderSelection(
                requested: .performed,
                applied: expansion.approximationReason == nil ? .performed : .written,
                approximationReason: expansion.approximationReason
            )
        }

        return ScorePreparationInput(
            identity: identity, sourceScore: sourceScore, preparedScore: preparedScore,
            logicalInstrument: selectedInstrument, structuralPartID: structuralPartID,
            orderSelection: orderSelection, options: options,
            displayStaves: try MusicXMLDisplayStaves(score: sourceScore, instruments: [selectedInstrument]))
    }

    public func prepareWritten(songID: UUID, from scoreURL: URL) async throws -> PreparedWrittenScore {
        try prepareWritten(songID: songID, parsedScore: readScore(from: scoreURL))
    }

    /// Written selection accepts legitimate rests, cues and pitches without performance eligibility.
    public func prepareWritten(songID: UUID, parsedScore rawScore: MusicXMLScore) throws -> PreparedWrittenScore {
        try Task.checkCancellation()
        let identity = try Self.preparationIdentity(songID: songID, score: rawScore)
        let (instrument, structuralPartID) = try Self.selectInstrument(in: rawScore, written: true)
        let sourceScore = rawScore.filtering(toPartIDs: Set(instrument.memberPartIDs))
        let projection: ScoreNotationProjection
        let staves = try MusicXMLDisplayStaves(score: sourceScore, instruments: [instrument])
        do {
            projection = try ScoreNotationProjection(sourceScore: sourceScore, staves: staves)
        } catch let error as MusicXMLPositionError {
            throw ScorePreparationError.unexpected(stage: "notationProjection",
                reason: ScorePreparationErrorDetails.safeErrorSummary(error))
        }
        let measures = sourceScore.measures.filter { $0.partID == structuralPartID }
            .map(MusicXMLCoreMapping.measure)
        try Task.checkCancellation()
        guard !measures.isEmpty else { throw ScorePreparationError.missingMeasureStructure }
        return PreparedWrittenScore(identity: identity, sourceScore: sourceScore,
            logicalInstrument: instrument, structuralPartID: structuralPartID,
            notationProjection: projection, attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(sourceScore, displayStaffScopes: staves.scopes),
            measureSpans: measures)
    }

    private static func preparationIdentity(songID: UUID, score: MusicXMLScore) throws -> ScorePreparationIdentity {
        guard let source = score.source else {
            throw ScorePreparationError.unexpected(stage: "musicXMLSourceIdentity",
                reason: "A parsed MusicXML source is required for preparation.")
        }
        guard score.ticksPerQuarter == ScoreTimebase.ticksPerQuarter else {
            throw ScorePreparationError.unexpected(stage: "musicXMLTimebase",
                reason: "Expected \(ScoreTimebase.ticksPerQuarter) ticks per quarter, got \(score.ticksPerQuarter).")
        }
        let revision = SHA256.hash(data: source.originalData).map(Self.hexByte).joined()
        return .init(songID: songID, scoreRevision: revision)
    }

    private static func selectInstrument(in score: MusicXMLScore, written: Bool) throws -> (MusicXMLLogicalInstrument, String) {
        let classifier = MusicXMLPianoInstrumentClassifier()
        let instruments = written ? classifier.classifyWritten(in: score) : classifier.classify(in: score)
        let selector = MusicXMLScorePartSelector()
        let selection = written
            ? selector.selectWritten(from: score, instruments: instruments)
            : selector.select(from: score, instruments: instruments)
        let instrument: MusicXMLLogicalInstrument
        switch selection {
        case let .selected(value):
            instrument = value
        case let .ambiguous(ambiguity):
            throw ScorePreparationError.unexpected(stage: "musicXMLPartSelection",
                reason: "Ambiguous logical instruments: \(ambiguity.candidateInstrumentIDs.joined(separator: ",")); \(ambiguity.reason)")
        case .unavailable:
            if written { throw ScorePreparationError.missingMeasureStructure }
            throw ScorePreparationError.noPlayableNotes
        }
        guard let structuralPartID = selector.structuralPartID(for: instrument, in: score) else {
            if written { throw ScorePreparationError.missingMeasureStructure }
            throw ScorePreparationError.noPlayableNotes
        }
        return (instrument, structuralPartID)
    }

    private static func fileAccessError(from error: Error) -> ScorePreparationError {
        let cocoaError = error as? CocoaError
        if cocoaError?.code == .fileNoSuchFile || cocoaError?.code == .fileReadNoSuchFile {
            return .scoreFileNotFound
        }
        return .scoreFileUnreadable(reason: ScorePreparationErrorDetails.safeErrorSummary(error))
    }

    private static func validateWrittenRhythm(in score: MusicXMLScore) throws {
        for note in score.notes where !note.isMeasureRest {
            // An unadorned rest can advance the parsed musical cursor without
            // declaring a graphical note type. Leave its notation unresolved.
            if note.isRest, !note.isGrace, !note.isCue, !note.isChord,
               note.hasExplicitDuration, note.durationTicks > 0,
               let rhythm = note.writtenRhythm, rhythm.noteType == nil, rhythm.noteTypeToken == nil,
               rhythm.dotCount == 0, rhythm.timeModification == nil,
               let units = rhythm.duration.units, units > 0, rhythm.duration.divisions.unitsPerQuarter > 0 {
                continue
            }
            if MusicXMLCoreMapping.rhythm(note)?.resolvedNoteType == nil {
                throw ScorePreparationError.invalidWrittenRhythm(.missingType)
            }
        }
    }

    private static func mapMXLReaderError(_ error: MXLReaderError) -> ScorePreparationError {
        switch error {
        case .invalidArchive:
            .invalidMXLArchive
        case .rejectedBySafetyPolicy:
            .invalidMXLArchive
        case .missingContainerXML:
            .missingMXLContainer
        case .missingRootfileFullPath:
            .missingMXLRootfile
        case let .missingScoreXML(path):
            .missingMXLScore(path: ScorePreparationErrorDetails.safeArchiveEntry(path))
        case .invalidContainerXML:
            .invalidMXLContainer
        }
    }

    private static func hexByte(_ byte: UInt8) -> String {
        let value = String(byte, radix: 16)
        return value.count == 1 ? "0" + value : value
    }
}
