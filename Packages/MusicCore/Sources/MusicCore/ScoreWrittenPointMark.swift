/// A visible source-authored point mark, independent of playback events.
public struct ScoreWrittenPointMark: Equatable, Sendable {
    public enum Owner: Equatable, Hashable, Sendable {
        case direction(ScoreDirectionOccurrenceID)
        case note(ScoreNoteOccurrenceID)
        case barline(measure: ScoreMeasureOccurrenceID, ordinal: Int)
        case measure(ScoreMeasureOccurrenceID, ordinal: Int)

        public var isBarline: Bool {
            if case .barline = self { return true }
            return false
        }
    }

    public enum HorizontalOrigin: Equatable, Sendable {
        case measureBoundary, musicalPosition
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
        case image(ScoreWrittenImage)
        case harmonic(ScoreHarmonic)
        case technicalArrow(ScoreTechnicalArrow)
        case technicalSign(ScoreTechnicalSign)
        case principalVoice(ScorePrincipalVoice)
        case staffDivide(ScoreStaffDivide)
        case octaveShift(size: Int, direction: OctaveDirection, continuation: Bool)
        case fermata
        case harmony(ScoreHarmony)
        case figuredBass(ScoreFiguredBass)
    }

    public let owner: Owner
    public let sourceElementOrdinal: Int
    /// Absolute-x positions use this column at the recorded source tick.
    public let horizontalOrigin: HorizontalOrigin
    public let horizontalOriginTick: Int
    /// A child with its own musical-position coordinate uses this source position.
    public let musicalOriginTick: Int?
    public let style: ScoreWrittenStyle
    public let runs: [Run]
    public let editorial: ScoreEditorial?

    public init(owner: Owner, sourceElementOrdinal: Int,
                horizontalOriginTick: Int, style: ScoreWrittenStyle, runs: [Run],
                editorial: ScoreEditorial? = nil, horizontalOrigin: HorizontalOrigin? = nil,
                musicalOriginTick: Int? = nil) {
        self.owner = owner
        self.sourceElementOrdinal = sourceElementOrdinal
        self.horizontalOriginTick = horizontalOriginTick
        self.musicalOriginTick = musicalOriginTick
        if let horizontalOrigin {
            self.horizontalOrigin = horizontalOrigin
        } else if case .note = owner {
            self.horizontalOrigin = .musicalPosition
        } else {
            self.horizontalOrigin = .measureBoundary
        }
        self.style = style
        self.runs = runs
        self.editorial = editorial
    }
}
