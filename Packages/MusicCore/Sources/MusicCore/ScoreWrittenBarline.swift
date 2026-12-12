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
    /// Nil denotes the complete grand staff; a split-staff part specifies its display staff.
    public let staff: Int?
    public let locationToken: String
    public let styleToken: String?
    public let colorToken: String?
    public let repeatDirection: RepeatDirection?
    public let repeatWingToken: String?
    public let editorial: ScoreEditorial?

    public init(
        measureOccurrenceID: ScoreMeasureOccurrenceID,
        sourceOrdinal: Int,
        tick: Int,
        staff: Int?,
        locationToken: String,
        styleToken: String?,
        colorToken: String?,
        repeatDirection: RepeatDirection?,
        repeatWingToken: String? = nil,
        editorial: ScoreEditorial? = nil
    ) {
        self.measureOccurrenceID = measureOccurrenceID
        self.sourceOrdinal = sourceOrdinal
        self.tick = tick
        self.staff = staff
        self.locationToken = locationToken
        self.styleToken = styleToken
        self.colorToken = colorToken
        self.repeatDirection = repeatDirection
        self.repeatWingToken = repeatWingToken
        self.editorial = editorial
    }

    public var repeatWing: RepeatWing {
        guard repeatDirection != nil, let token = repeatWingToken?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return .none
        }
        return RepeatWing(rawValue: token) ?? .none
    }

    public var style: Style {
        if let token = styleToken?.trimmingCharacters(in: .whitespacesAndNewlines),
           let explicit = Style(rawValue: token) {
            return explicit
        }
        switch repeatDirection {
        case .forward: return .heavyLight
        case .backward: return .lightHeavy
        case nil: return .regular
        }
    }
}
