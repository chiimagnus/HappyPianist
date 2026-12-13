import MusicCore

public struct MusicXMLVelocityResolution: Equatable {
    public let baseVelocity: Int
    public let curveVelocity: Double?
    public let articulationDelta: Int
    public let unclampedVelocity: Int
    public let velocity: UInt8
    public let curve: ScoreDynamicCurve?
    public let usesGenericDynamicBaseline: Bool
}
