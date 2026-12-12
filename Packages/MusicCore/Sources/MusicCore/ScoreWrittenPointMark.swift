/// A visible source-authored point mark, independent of playback events.
public struct ScoreWrittenPointMark: Equatable, Sendable {
    public enum Owner: Equatable, Hashable, Sendable {
        case direction(ScoreDirectionOccurrenceID)
        case note(ScoreNoteOccurrenceID)
        case barline(measure: ScoreMeasureOccurrenceID, ordinal: Int)

        public var isBarline: Bool {
            if case .barline = self { return true }
            return false
        }
    }

    public enum OctaveDirection: String, Equatable, Sendable {
        case up, down
    }

    public enum Run: Equatable, Sendable {
        case text(String, attributes: [String: String] = [:])
        case dynamic(String)
        case beat(ScoreNoteType, dots: Int)
        case symbol(String)
        case octaveShift(size: Int, direction: OctaveDirection, continuation: Bool)
        case fermata
    }

    public let owner: Owner
    public let sourceElementOrdinal: Int
    /// Absolute-x positions are relative to this owner's musical origin.
    public let horizontalOriginTick: Int
    public let attributes: [String: String]
    public let runs: [Run]
    public let editorial: ScoreEditorial?

    public init(owner: Owner, sourceElementOrdinal: Int,
                horizontalOriginTick: Int, attributes: [String: String], runs: [Run],
                editorial: ScoreEditorial? = nil) {
        self.owner = owner
        self.sourceElementOrdinal = sourceElementOrdinal
        self.horizontalOriginTick = horizontalOriginTick
        self.attributes = attributes
        self.runs = runs
        self.editorial = editorial
    }
}
