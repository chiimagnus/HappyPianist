import CryptoKit
import MusicCore
import Foundation
import MusicXML

public enum PracticePreparationError: Error, Equatable, Sendable {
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

public enum PracticePreparationErrorDetails {
    public static func safeErrorSummary(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(String(reflecting: type(of: error))) [\(nsError.domain):\(nsError.code)]"
    }

    public static func safeArchiveEntry(_ path: String) -> String {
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

public protocol PracticePreparationServiceProtocol: Sendable {
    func prepare(
        songID: UUID,
        from scoreURL: URL,
        file: ImportedMusicXMLFile,
        options: PracticePreparationOptions
    ) async throws -> PreparedPractice
}

public extension PracticePreparationServiceProtocol {
    func prepare(
        songID: UUID,
        from scoreURL: URL,
        file: ImportedMusicXMLFile
    ) async throws -> PreparedPractice {
        try await prepare(songID: songID, from: scoreURL, file: file, options: .practice)
    }
}

public actor PracticePreparationService: PracticePreparationServiceProtocol {
    private let parser: MusicXMLParserProtocol
    private let stepBuilder: PracticeStepBuilderProtocol
    private let structureExpander: MusicXMLStructureExpander

    public init(
        parser: MusicXMLParserProtocol? = nil,
        stepBuilder: PracticeStepBuilderProtocol? = nil,
        structureExpander: MusicXMLStructureExpander = MusicXMLStructureExpander()
    ) {
        self.parser = parser ?? MusicXMLParser()
        self.stepBuilder = stepBuilder ?? PracticeStepBuilder()
        self.structureExpander = structureExpander
    }

    public func prepare(
        songID: UUID,
        from scoreURL: URL,
        file: ImportedMusicXMLFile,
        options: PracticePreparationOptions
    ) async throws -> PreparedPractice {
        try Task.checkCancellation()
        let scoreBytes: Data
        do {
            scoreBytes = try Data(contentsOf: scoreURL)
        } catch {
            throw Self.fileAccessError(from: error)
        }
        let revision = SHA256.hash(data: scoreBytes).map(Self.hexByte).joined()

        try Task.checkCancellation()
        let rawScore: MusicXMLScore
        do {
            rawScore = if scoreURL.pathExtension.lowercased() == "mxl" {
                try parser.parse(fileURL: scoreURL)
            } else {
                try parser.parse(data: scoreBytes)
            }
        } catch let error as MXLReaderError {
            throw Self.mapMXLReaderError(error)
        } catch let error as MusicXMLParserError {
            switch error {
            case let .parseFailed(line, column, reason):
                throw PracticePreparationError.xmlParseFailed(
                    line: line,
                    column: column,
                    reason: reason
                )
            case let .invalidPartMetadata(reason):
                throw PracticePreparationError.xmlParseFailed(
                    line: nil,
                    column: nil,
                    reason: reason
                )
            case let .invalidWrittenRhythm(failure):
                throw PracticePreparationError.invalidWrittenRhythm(failure)
            }
        } catch MusicXMLTimewiseConverterError.invalidXML {
            throw PracticePreparationError.xmlParseFailed(
                line: nil,
                column: nil,
                reason: "The MusicXML document is not valid XML."
            )
        } catch MusicXMLTimewiseConverterError.unsupportedRootElement {
            throw PracticePreparationError.unsupportedRootElement(
                reason: "Expected score-partwise or score-timewise as the root element."
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PracticePreparationError.unexpected(
                stage: "musicXMLParsing",
                reason: PracticePreparationErrorDetails.safeErrorSummary(error)
            )
        }
        try Self.validateWrittenRhythm(in: rawScore)
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: rawScore)
        let selectedInstrument: MusicXMLLogicalInstrument
        switch MusicXMLPracticePartSelector().select(from: rawScore, instruments: instruments) {
        case let .selected(instrument):
            selectedInstrument = instrument
        case let .ambiguous(ambiguity):
            throw PracticePreparationError.unexpected(
                stage: "musicXMLPartSelection",
                reason: "Ambiguous logical instruments: \(ambiguity.candidateInstrumentIDs.joined(separator: ",")); \(ambiguity.reason)"
            )
        case .unavailable:
            throw PracticePreparationError.noPlayableNotes
        }

        guard let structuralPartID = MusicXMLPracticePartSelector().structuralPartID(
            for: selectedInstrument,
            in: rawScore
        ) else {
            throw PracticePreparationError.noPlayableNotes
        }
        let sourceScore = rawScore.filtering(toPartIDs: Set(selectedInstrument.memberPartIDs))

        try Task.checkCancellation()
        let practiceScore: MusicXMLScore
        let orderSelection: MusicXMLOrderSelection
        switch options.scoreOrder {
        case .written:
            practiceScore = sourceScore
            orderSelection = MusicXMLOrderSelection(requested: .written, applied: .written)
        case .performed:
            let expansion = structureExpander.expandStructureIfPossible(
                score: sourceScore,
                primaryPartID: structuralPartID,
                includedPartIDs: Set(selectedInstrument.memberPartIDs)
            )
            practiceScore = expansion.score
            orderSelection = MusicXMLOrderSelection(
                requested: .performed,
                applied: expansion.approximationReason == nil ? .performed : .written,
                approximationReason: expansion.approximationReason
            )
        }

        let handRouting = MusicXMLHandRouter().assignments(for: practiceScore, instruments: [selectedInstrument])

        try Task.checkCancellation()
        let expressivityOptions = MusicXMLRealisticPlaybackDefaults.expressivityOptions
        let wordsSemantics = expressivityOptions.wordsSemanticsEnabled
            ? MusicXMLWordsSemanticsInterpreter().interpret(
                wordsEvents: practiceScore.wordsEvents,
                tempoEvents: practiceScore.tempoEvents
            )
            : nil
        let tempoMap = MusicXMLTempoMap(
            tempoEvents: practiceScore.tempoEvents + (wordsSemantics?.derivedTempoEvents ?? []),
            tempoRamps: wordsSemantics?.derivedTempoRamps ?? [],
            partID: structuralPartID
        )
        let pedalTimeline = MusicXMLPedalTimeline(events: practiceScore
            .pedalEvents + (wordsSemantics?.derivedPedalEvents ?? []))
        let fermataTimeline = expressivityOptions.fermataEnabled
            ? MusicXMLFermataTimeline(
                fermataEvents: practiceScore.fermataEvents,
                notes: practiceScore.notes,
                interpretationProfile: options.interpretationProfile
            )
            : nil
        let attributeTimeline = selectedInstrument.attributeTimeline(for: practiceScore)
        let timingSchedule = ScoreTimingScheduleBuilder().build(
            notes: practiceScore.notes,
            performanceTimingEnabled: MusicXMLRealisticPlaybackDefaults.performanceTimingEnabled,
            graceEnabled: expressivityOptions.graceEnabled,
            logicalInstruments: [selectedInstrument],
            arpeggiateEnabled: expressivityOptions.arpeggiateEnabled,
            interpretationProfile: options.interpretationProfile
        )
        let velocityResolver = MusicXMLVelocityResolver(
            dynamicEvents: practiceScore.dynamicEvents,
            wedgeEvents: practiceScore.wedgeEvents,
            wedgeEnabled: expressivityOptions.wedgeEnabled
        )
        let identity = PracticeSongIdentity(songID: songID, scoreRevision: revision)
        var performancePlan = ScorePerformancePlanBuilder().build(
            sourceIdentity: ScorePerformanceSourceIdentity(
                songID: songID,
                scoreRevision: revision,
                logicalInstrumentID: selectedInstrument.id
            ),
            order: orderSelection,
            logicalInstrument: selectedInstrument,
            notes: practiceScore.notes,
            timingSchedule: timingSchedule,
            velocityResolver: velocityResolver,
            expressivity: expressivityOptions,
            handAssignments: handRouting.assignmentsBySourceNoteID,
            tempoMap: tempoMap,
            pedalTimeline: pedalTimeline,
            tempoAnnotations: wordsSemantics?.tempoAnnotations ?? [],
            fermataTimeline: fermataTimeline,
            interpretationProfile: options.interpretationProfile
        )
        let physicalIssues = performancePlan.physicalKeyValidationIssues
        guard physicalIssues.isEmpty else {
            throw PracticePreparationError.unexpected(stage: "physicalKeyPlan",
                reason: physicalIssues.map { "\($0.reason):\($0.eventIdentity ?? "plan")" }.joined(separator: "; "))
        }
        let buildResult = stepBuilder.buildSteps(from: performancePlan)
        let highlightGuides = PianoHighlightGuideBuilderService().buildGuides(plan: performancePlan)
        if let planning = options.pianoPerformancePlanning {
            guard options.interpretationProfile.id == MusicXMLInterpretationProfile.r1PhysicalOwnershipID else {
                throw PianoPerformancePlanningFailure.invalidInput
            }
            performancePlan = try PianoPerformancePlanPreparation.prepare(performancePlan,
                guides: highlightGuides, steps: buildResult.steps, request: planning)
        }
        let notationProjection = ScoreNotationProjection(
            plan: performancePlan,
            sourceScore: sourceScore,
            performedScore: practiceScore,
            instruments: [selectedInstrument]
        )

        let measureSpans = practiceScore.measures.filter { $0.partID == structuralPartID }

        try Task.checkCancellation()
        guard buildResult.steps.isEmpty == false else {
            throw PracticePreparationError.noPlayableNotes
        }
        guard measureSpans.isEmpty == false else {
            throw PracticePreparationError.missingMeasureStructure
        }
        return PreparedPractice(
            identity: identity,
            performancePlan: performancePlan,
            notationProjection: notationProjection,
            steps: buildResult.steps,
            file: file,
            attributeTimeline: attributeTimeline,
            highlightGuides: highlightGuides,
            measureSpans: measureSpans,
            unsupportedNoteCount: buildResult.unsupportedNoteCount,
            scoreContext: PreparedPracticeScoreContext(
                sourceScore: sourceScore,
                preparedScore: practiceScore,
                logicalInstrument: selectedInstrument,
                structuralPartID: structuralPartID,
                orderSelection: orderSelection,
                handAssignments: handRouting.assignmentsBySourceNoteID
            )
        )
    }

    private static func fileAccessError(from error: Error) -> PracticePreparationError {
        let cocoaError = error as? CocoaError
        if cocoaError?.code == .fileNoSuchFile || cocoaError?.code == .fileReadNoSuchFile {
            return .scoreFileNotFound
        }
        return .scoreFileUnreadable(reason: PracticePreparationErrorDetails.safeErrorSummary(error))
    }

    private static func validateWrittenRhythm(in score: MusicXMLScore) throws {
        for note in score.notes {
            if note.isMeasureRest == false, note.writtenRhythm?.resolvedNoteType == nil {
                throw PracticePreparationError.invalidWrittenRhythm(.missingType)
            }
            if note.isGrace == false {
                guard note.hasExplicitDuration else {
                    throw PracticePreparationError.invalidWrittenRhythm(.missingDuration)
                }
                guard note.durationTicks > 0 else {
                    throw PracticePreparationError.invalidWrittenRhythm(.invalidDuration)
                }
            }
        }
    }

    private static func mapMXLReaderError(_ error: MXLReaderError) -> PracticePreparationError {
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
            .missingMXLScore(path: PracticePreparationErrorDetails.safeArchiveEntry(path))
        case .invalidContainerXML:
            .invalidMXLContainer
        }
    }

    private static func hexByte(_ byte: UInt8) -> String {
        let value = String(byte, radix: 16)
        return value.count == 1 ? "0" + value : value
    }
}
