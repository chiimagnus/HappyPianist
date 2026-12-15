import Foundation

/// A notated boundary in a particular visit to a source measure.
/// Its appearance is independent of the repeat traversal.
public struct ScoreWrittenBarline: Equatable, Sendable {
    public enum Style: String, CaseIterable, Sendable {
        case regular, dotted, dashed, heavy
        case lightLight = "light-light"
        case lightHeavy = "light-heavy"
        case heavyLight = "heavy-light"
        case heavyHeavy = "heavy-heavy"
        case tick, short, none
    }

    public enum Location: String, Sendable { case left, middle, right }

    public enum RepeatDirection: String, Sendable {
        case forward, backward
    }

    public enum RepeatWing: String, CaseIterable, Sendable {
        case none, straight, curved
        case doubleStraight = "double-straight"
        case doubleCurved = "double-curved"
    }

    public let measureOccurrenceID: ScoreMeasureOccurrenceID
    public let sourceOrdinal: Int
    public let tick: Int
    /// Nil denotes all staves in the displayed part.
    public let staff: Int?
    public let location: Location
    public let style: Style
    /// Distinguishes an explicitly declared style from an inferred boundary style.
    public let hasExplicitStyle: Bool
    public let color: UInt32?
    public let repeatDirection: RepeatDirection?
    public let repeatWing: RepeatWing
    public let editorial: ScoreEditorial?
    public let sourceElementPath: [Int]?
    public var sourceLocation: ScoreSourceLocation { .init(measure: measureOccurrenceID, elementPath: sourceElementPath) }

    public init(
        measureOccurrenceID: ScoreMeasureOccurrenceID,
        sourceOrdinal: Int,
        tick: Int,
        staff: Int?,
        location: Location,
        style: Style,
        hasExplicitStyle: Bool = true,
        color: UInt32?,
        repeatDirection: RepeatDirection?,
        repeatWing: RepeatWing = .none,
        editorial: ScoreEditorial? = nil,
        sourceElementPath: [Int]? = nil
    ) {
        self.measureOccurrenceID = measureOccurrenceID
        self.sourceOrdinal = sourceOrdinal
        self.tick = tick
        self.staff = staff
        self.location = location
        self.style = style
        self.hasExplicitStyle = hasExplicitStyle
        self.color = color
        self.repeatDirection = repeatDirection
        self.repeatWing = repeatWing
        self.editorial = editorial
        self.sourceElementPath = sourceElementPath
    }

}
