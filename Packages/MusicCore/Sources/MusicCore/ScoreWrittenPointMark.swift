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

    public enum OctaveDirection: String, Equatable, Hashable, Sendable {
        case up, down
    }

    public enum Run: Equatable, Sendable {
        case text(String, style: ScoreWrittenStyle = .init())
        case dynamic(String)
        case beat(ScoreNoteType, dots: Int)
        case rhythm(ScoreMetronomeRhythm)
        case metronomeArrow(isLeading: Bool)
        case symbol(String)
        case octaveShift(size: Int, direction: OctaveDirection, continuation: Bool)
        case fermata
    }

    public let owner: Owner
    public let sourceElementOrdinal: Int
    /// Absolute-x positions are relative to this owner's musical origin.
    public let horizontalOriginTick: Int
    public let style: ScoreWrittenStyle
    public let runs: [Run]
    public let editorial: ScoreEditorial?

    public init(owner: Owner, sourceElementOrdinal: Int,
                horizontalOriginTick: Int, style: ScoreWrittenStyle, runs: [Run],
                editorial: ScoreEditorial? = nil) {
        self.owner = owner
        self.sourceElementOrdinal = sourceElementOrdinal
        self.horizontalOriginTick = horizontalOriginTick
        self.style = style
        self.runs = runs
        self.editorial = editorial
    }
}
