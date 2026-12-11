/// A written abbreviation in a performed measure occurrence. It never creates
/// or removes performance events; notation consumers choose how to engrave it.
public struct ScoreMeasureStyleSpan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case multipleRest(count: Int, useSymbols: Bool)
        case measureRepeat(count: Int, slashes: Int)
        case beatRepeat(slashes: Int, useDots: Bool, rhythm: ScoreWrittenRhythm?)
        case slash(useStems: Bool, useDots: Bool, rhythm: ScoreWrittenRhythm?)
    }

    public let declarationMeasureID: ScoreSourceMeasureID
    public let declarationOrdinal: Int
    public let measure: ScoreMeasureSpan
    public let staff: Int
    public let startTick: Int
    public let endTick: Int
    /// Written measure distance from the declaration, not performance distance.
    public let groupOffset: Int
    public let kind: Kind
    public let excludedVoices: Set<String>
    public let attributes: [String: String]
    public let meter: ScoreMeter?

    public init(declarationMeasureID: ScoreSourceMeasureID, declarationOrdinal: Int,
                measure: ScoreMeasureSpan, staff: Int, startTick: Int, endTick: Int,
                groupOffset: Int, kind: Kind, excludedVoices: Set<String>,
                attributes: [String: String], meter: ScoreMeter?) {
        self.declarationMeasureID = declarationMeasureID
        self.declarationOrdinal = declarationOrdinal
        self.measure = measure
        self.staff = staff
        self.startTick = startTick
        self.endTick = endTick
        self.groupOffset = groupOffset
        self.kind = kind
        self.excludedVoices = excludedVoices
        self.attributes = attributes
        self.meter = meter
    }
}
