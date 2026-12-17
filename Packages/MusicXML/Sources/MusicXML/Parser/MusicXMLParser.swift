import Foundation


public enum MusicXMLParserError: Error, Equatable, Sendable {
    case parseFailed(line: Int?, column: Int?, reason: String)
    case invalidPartMetadata(reason: String)
    case invalidWrittenRhythm(MusicXMLWrittenRhythmFailure)
    case invalidTicksPerQuarter(Int)
}

public struct MusicXMLParser: Sendable {
    public let ticksPerQuarter: Int
    private let isCancelled: @Sendable () -> Bool
    private let safetyValidator: MusicXMLImportSafetyValidator

    public init(
        ticksPerQuarter: Int,
        isCancelled: @escaping @Sendable () -> Bool = { withUnsafeCurrentTask { $0?.isCancelled == true } },
        safetyPolicy: MusicXMLImportSafetyPolicy = .init()
    ) {
        self.ticksPerQuarter = ticksPerQuarter
        self.isCancelled = isCancelled
        safetyValidator = MusicXMLImportSafetyValidator(policy: safetyPolicy)
    }

    /// Resource keys match the image source URI after XML whitespace collapse.
    /// Supplying bytes authorizes only those bytes; no referenced URI is opened.
    public func parse(fileURL: URL, imageResources: [String: Data] = [:]) throws -> MusicXMLScore {
        if fileURL.pathExtension.lowercased() == "mxl" {
            let content = try MXLReader(safetyPolicy: safetyValidator.policy).read(from: fileURL)
            return try parseXML(content.scoreXMLData, container: .mxl,
                originalData: content.containerData, rootfilePath: content.rootfilePath, imageResources: imageResources)
        }
        let data = try safetyValidator.readRegularFile(at: fileURL)
        return try parseXML(data, container: .xml, originalData: data, rootfilePath: nil, imageResources: imageResources)
    }

    public func parse(data: Data, imageResources: [String: Data] = [:]) throws -> MusicXMLScore {
        try Task.checkCancellation()
        try safetyValidator.validateData(data)
        return try parseXML(data, container: .xml, originalData: data, rootfilePath: nil, imageResources: imageResources)
    }

    private func parseXML(_ data: Data, container: MusicXMLSource.Container,
                          originalData: Data, rootfilePath: String?, imageResources: [String: Data]) throws -> MusicXMLScore {
        try Task.checkCancellation()
        if isCancelled() { throw CancellationError() }
        guard ticksPerQuarter > 0 else { throw MusicXMLParserError.invalidTicksPerQuarter(ticksPerQuarter) }
        let delegate = MusicXMLParserDelegate(ticksPerQuarter: ticksPerQuarter, isCancelled: isCancelled)
        let root = try MusicXMLDocumentReader.parse(data, into: delegate)
        try Task.checkCancellation()
        if let writtenRhythmError = delegate.writtenRhythmError {
            throw writtenRhythmError
        }
        if let metadataError = delegate.metadataError {
            throw metadataError
        }
        let staffTimeline = try MusicXMLStaffLayoutTimeline(measures: delegate.measures,
            attributes: delegate.writtenAttributes, notes: delegate.notes)
        let references = Set(delegate.writtenDirections.flatMap { declaration -> [String] in
            guard case let .point(point) = declaration.content.payload else { return [] }
            return point.runs.compactMap { run in
                if case let .image(image) = run { return image.sourceURI }
                return nil
            }
        })
        let resources = try MXLReader(safetyPolicy: safetyValidator.policy).imageResources(
            for: references, containerData: container == .mxl ? originalData : nil,
            rootfilePath: rootfilePath, supplied: imageResources)
        if isCancelled() { throw CancellationError() }
        return MusicXMLScore(
            ticksPerQuarter: ticksPerQuarter,
            timeDeclarations: delegate.state.timeDeclarations,
            source: .init(container: container, originalData: originalData, scoreXMLData: data, root: root,
                rootfilePath: rootfilePath, imageResources: resources, wasParsedBySDK: true),
            scoreVersion: delegate.scoreVersion,
            workTitle: delegate.workTitle,
            movementTitle: delegate.movementTitle,
            composers: delegate.composers,
            partMetadata: delegate.partMetadata,
            partGroupDeclarations: delegate.state.partGroupDeclarations,
            partGroups: MusicXMLPartGroup.resolve(delegate.state.partGroupDeclarations,
                partIDs: delegate.partMetadata.map(\.partID)),
            notes: try staffTimeline.classify(delegate.notes, measures: delegate.measures),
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
            harmonicNotations: delegate.state.harmonicNotations,
            writtenBarlines: delegate.writtenBarlines,
            writtenAttributes: delegate.writtenAttributes,
            layoutDefaults: .init(element: delegate.writtenDefaults),
            measureLayouts: delegate.writtenMeasureAttributes.mapValues(MusicXMLMeasureLayout.init(attributes:)),
            partNames: delegate.partMetadata.map { .init(partID: $0.partID, elements: $0.writtenNames) },
            sourceDefaults: delegate.writtenDefaults,
            sourceMeasureAttributes: delegate.writtenMeasureAttributes.mapValues(MusicXMLOpaqueAttributes.init),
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
