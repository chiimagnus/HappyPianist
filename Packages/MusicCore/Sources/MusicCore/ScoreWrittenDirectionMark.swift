/// A visible, source-authored point direction. Geometry is resolved by the
/// notation engine, never by the playback interpretation of this mark.
public struct ScoreWrittenDirectionMark: Equatable, Sendable {
    public enum Run: Equatable, Sendable {
        case text(String)
        case dynamic(String)
        case beat(ScoreNoteType, dots: Int)
        case symbol(String)
    }

    public let occurrenceID: ScoreDirectionOccurrenceID
    public let sourceElementOrdinal: Int
    public let measureStartTick: Int
    public let attributes: [String: String]
    public let runs: [Run]

    public init(occurrenceID: ScoreDirectionOccurrenceID, sourceElementOrdinal: Int,
                measureStartTick: Int, attributes: [String: String], runs: [Run]) {
        self.occurrenceID = occurrenceID
        self.sourceElementOrdinal = sourceElementOrdinal
        self.measureStartTick = measureStartTick
        self.attributes = attributes
        self.runs = runs
    }
}
