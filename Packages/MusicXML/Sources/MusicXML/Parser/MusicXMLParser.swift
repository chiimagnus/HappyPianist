import Foundation


public enum MusicXMLParserError: Error, Equatable, Sendable {
    case parseFailed(line: Int?, column: Int?, reason: String)
    case invalidPartMetadata(reason: String)
    case invalidWrittenRhythm(MusicXMLWrittenRhythmFailure)
}

public protocol MusicXMLParserProtocol: Sendable {
    func parse(data: Data) throws -> MusicXMLScore
    func parse(fileURL: URL) throws -> MusicXMLScore
}

public struct MusicXMLParser: MusicXMLParserProtocol {
    private let isCancelled: @Sendable () -> Bool
    private let safetyValidator: MusicXMLImportSafetyValidator

    public init(
        isCancelled: @escaping @Sendable () -> Bool = { withUnsafeCurrentTask { $0?.isCancelled == true } },
        safetyPolicy: MusicXMLImportSafetyPolicy = .init()
    ) {
        self.isCancelled = isCancelled
        safetyValidator = MusicXMLImportSafetyValidator(policy: safetyPolicy)
    }

    public func parse(fileURL: URL) throws -> MusicXMLScore {
        let data: Data = if fileURL.pathExtension.lowercased() == "mxl" {
            try MXLReader(safetyPolicy: safetyValidator.policy).readScoreXMLData(from: fileURL)
        } else {
            try safetyValidator.readRegularFile(at: fileURL)
        }
        return try parse(data: data)
    }

    public func parse(data: Data) throws -> MusicXMLScore {
        try Task.checkCancellation()
        let normalizedData = try MusicXMLTimewiseConverter().convertToPartwiseIfNeeded(data: data)
        try Task.checkCancellation()
        let delegate = MusicXMLParserDelegate(isCancelled: isCancelled)
        let parser = XMLParser(data: normalizedData)
        parser.delegate = delegate
        guard parser.parse() else {
            if delegate.wasCancelled {
                throw CancellationError()
            }
            throw MusicXMLParserError.parseFailed(
                line: parser.lineNumber > 0 ? parser.lineNumber : nil,
                column: parser.columnNumber > 0 ? parser.columnNumber : nil,
                reason: parser.parserError.map(MusicXMLImportErrorDetails.safeParserErrorSummary) ?? "XMLParser returned no error details."
            )
        }
        try Task.checkCancellation()
        if let writtenRhythmError = delegate.writtenRhythmError {
            throw writtenRhythmError
        }
        if let metadataError = delegate.metadataError {
            throw metadataError
        }
        let staffTimeline = MusicXMLStaffLayoutTimeline(measures: delegate.measures,
            attributes: delegate.writtenAttributes, notes: delegate.notes)
        return MusicXMLScore(
            scoreVersion: delegate.scoreVersion,
            workTitle: delegate.workTitle,
            movementTitle: delegate.movementTitle,
            composers: delegate.composers,
            partMetadata: delegate.partMetadata,
            notes: staffTimeline.classify(delegate.notes, measures: delegate.measures),
            tempoEvents: delegate.tempoEvents,
            soundDirectives: delegate.soundDirectives,
            pedalEvents: delegate.pedalEvents,
            dynamicEvents: delegate.dynamicEvents,
            wedgeEvents: delegate.wedgeEvents.filter { $0.editorial?.isReference != true },
            fermataEvents: delegate.fermataEvents.filter { $0.editorial?.isReference != true },
            timeSignatureEvents: delegate.timeSignatureEvents,
            keySignatureEvents: delegate.keySignatureEvents,
            clefEvents: delegate.clefEvents,
            transposeEvents: delegate.transposeEvents,
            octaveShiftEvents: delegate.octaveShiftEvents,
            wordsEvents: delegate.wordsEvents,
            writtenDirections: delegate.writtenDirections,
            writtenBarlines: delegate.writtenBarlines,
            writtenAttributes: delegate.writtenAttributes,
            writtenDefaults: delegate.writtenDefaults,
            writtenMeasureAttributes: delegate.writtenMeasureAttributes,
            measures: delegate.measures,
            repeatDirectives: delegate.repeatDirectives,
            endingDirectives: delegate.endingDirectives,
            editorialRecords: delegate.state.editorial.records,
            referenceAttributes: delegate.state.referenceAttributes,
            referenceWedgeEvents: delegate.wedgeEvents.filter { $0.editorial?.isReference == true },
            referenceFermataEvents: delegate.fermataEvents.filter { $0.editorial?.isReference == true }
        )
    }
}
