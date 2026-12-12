/// A resolved ending endpoint and its written appearance.
public struct ScoreWrittenEndingEndpoint: Equatable, Sendable {
    public enum Role: String, Sendable { case start, stop, discontinue }
    public struct SourceKey: Hashable, Sendable {
        public let measure: ScoreSourceMeasureID
        public let barlineOrdinal: Int
        public let elementOrdinal: Int
    }

    public let measureOccurrenceID: ScoreMeasureOccurrenceID
    public let barlineOrdinal: Int
    public let elementOrdinal: Int
    public let tick: Int
    public let displayStaff: Int
    public let role: Role?
    public let label: String
    public let style: ScoreWrittenStyle
    public let isPrinted: Bool
    public let systemDisplay: ScoreSystemDisplay?
    public let endLength: Double?
    public let textX: Double?
    public let textY: Double?
    public let editorial: ScoreEditorial?

    public init(measureOccurrenceID: ScoreMeasureOccurrenceID, barlineOrdinal: Int,
                elementOrdinal: Int, tick: Int, displayStaff: Int, role: Role?,
                label: String, style: ScoreWrittenStyle = .init(), isPrinted: Bool = true,
                systemDisplay: ScoreSystemDisplay? = nil, endLength: Double? = nil,
                textX: Double? = nil, textY: Double? = nil, editorial: ScoreEditorial? = nil) {
        self.measureOccurrenceID = measureOccurrenceID
        self.barlineOrdinal = barlineOrdinal
        self.elementOrdinal = elementOrdinal
        self.tick = tick
        self.displayStaff = displayStaff
        self.role = role
        self.label = label
        self.style = style
        self.isPrinted = isPrinted
        self.systemDisplay = systemDisplay
        self.endLength = endLength
        self.textX = textX
        self.textY = textY
        self.editorial = editorial
    }

    public var sourceKey: SourceKey {
        .init(measure: measureOccurrenceID.sourceMeasureID, barlineOrdinal: barlineOrdinal,
              elementOrdinal: elementOrdinal)
    }

    public var markID: String {
        let measure = measureOccurrenceID.sourceMeasureID
        return "barline-\(measure.partID)-\(measure.sourceMeasureIndex)-\(measureOccurrenceID.occurrenceIndex)-\(barlineOrdinal)-\(elementOrdinal)"
    }

}

/// Associated source and traversal spans, without source matching rules.
public struct ScoreEndingPairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let start: ScoreWrittenEndingEndpoint
        public let end: ScoreWrittenEndingEndpoint
        public init(start: ScoreWrittenEndingEndpoint, end: ScoreWrittenEndingEndpoint) {
            self.start = start
            self.end = end
        }
    }

    public let sourceSpans: [Span]
    public let performedSpans: [Span]
    public let unresolvedSourceEndpoints: [ScoreWrittenEndingEndpoint]

    public init(sourceSpans: [Span] = [], performedSpans: [Span] = [],
                unresolvedSourceEndpoints: [ScoreWrittenEndingEndpoint] = []) {
        self.sourceSpans = sourceSpans
        self.performedSpans = performedSpans
        self.unresolvedSourceEndpoints = unresolvedSourceEndpoints
    }
}
