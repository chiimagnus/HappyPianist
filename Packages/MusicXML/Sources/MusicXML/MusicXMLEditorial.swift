import MusicCore

/// An exact source owner in normalized partwise order. The ordinal path is
/// the child-index path of the owner, not a performed occurrence or a tick.
public struct MusicXMLEditorialRecord: Equatable, Sendable {
    public let ownerPath: [String]
    public let childIndices: [Int]
    public let ownerAttributes: [String: String]
    public let sourceMeasureID: ScoreSourceMeasureID?
    public let offsetTicks: Int?
    /// Original direction sound declarations, including attributes that do not produce events.
    public let soundDeclarations: [[String: String]]
    public let editorial: ScoreEditorial
}

/// Written reference attributes are anchored to their source measure. Unlike
/// effective attributes they must never be restored as state at a jump.
public struct MusicXMLReferenceAttributes: Equatable, Sendable {
    public let sourceMeasureID: ScoreSourceMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let editorial: ScoreEditorial
    public let meters: [ScoreTimeSignatureEvent]
    public let keys: [ScoreKeySignatureEvent]
    public let clefs: [ScoreClefEvent]
    public let transposes: [MusicXMLTransposeEvent]
    public let layout: [MusicXMLWrittenAttribute]
}
