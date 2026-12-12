/// A written wavy-line continuation belongs to a barline, never a synthetic note.
public struct ScoreBarlineLineContinuation: Equatable, Sendable {
    public struct SourceID: Hashable, Sendable {
        public let measure: ScoreSourceMeasureID
        public let barlineOrdinal: Int
        public let elementOrdinal: Int
    }

    public struct OccurrenceID: Hashable, Sendable {
        public let sourceID: SourceID
        public let measureOccurrenceID: ScoreMeasureOccurrenceID
    }

    public let measureOccurrenceID: ScoreMeasureOccurrenceID
    public let barlineOrdinal: Int
    public let elementOrdinal: Int
    public let tick: Int
    public let displayStaff: Int?
    public let attributes: [String: String]
    public let editorial: ScoreEditorial?

    public init(measureOccurrenceID: ScoreMeasureOccurrenceID, barlineOrdinal: Int,
                elementOrdinal: Int, tick: Int, displayStaff: Int?,
                attributes: [String: String], editorial: ScoreEditorial? = nil) {
        self.measureOccurrenceID = measureOccurrenceID
        self.barlineOrdinal = barlineOrdinal
        self.elementOrdinal = elementOrdinal
        self.tick = tick
        self.displayStaff = displayStaff
        self.attributes = attributes
        self.editorial = editorial
    }

    public var sourceID: SourceID {
        .init(measure: measureOccurrenceID.sourceMeasureID, barlineOrdinal: barlineOrdinal,
              elementOrdinal: elementOrdinal)
    }

    public var occurrenceID: OccurrenceID {
        .init(sourceID: sourceID, measureOccurrenceID: measureOccurrenceID)
    }

    public var number: Int? {
        guard let value = Int(attributes["number"] ?? "1"), (1...16).contains(value) else { return nil }
        return value
    }

    public var isValid: Bool {
        attributes["type"] == "continue" && number != nil
            && (attributes["smufl"].map { ScoreNoteLineGlyph(rawValue: $0) != nil } ?? true)
    }
}
