public enum ScoreDynamicCurveProvenance: Equatable {
    case explicitWedge(
        startSourceID: ScoreDirectionSourceID?,
        stopSourceID: ScoreDirectionSourceID?,
        targetSourceID: ScoreDirectionSourceID?
    )
    case approximation(reason: String)
}

/// A curve over caller-selected integer ticks and velocities.
/// Tick and velocity differences must fit in Int; interpolation does not clamp velocities.
public struct ScoreDynamicCurve: Equatable {
    public let startTick: Int
    public let endTick: Int
    public let startVelocity: Int
    public let endVelocity: Int
    public let scope: ScoreEventScope
    public let numberToken: String
    public let kind: ScoreWedgeKind
    public let provenance: ScoreDynamicCurveProvenance

    public init(
        startTick: Int,
        endTick: Int,
        startVelocity: Int,
        endVelocity: Int,
        scope: ScoreEventScope,
        numberToken: String,
        kind: ScoreWedgeKind,
        provenance: ScoreDynamicCurveProvenance
    ) {
        self.startTick = startTick
        self.endTick = endTick
        self.startVelocity = startVelocity
        self.endVelocity = endVelocity
        self.scope = scope
        self.numberToken = numberToken
        self.kind = kind
        self.provenance = provenance
    }

    /// Empty/reversed intervals and ticks outside the closed interval return nil.
    public func interpolatedVelocity(at tick: Int) -> Double? {
        guard endTick > startTick,
              startTick <= tick,
              tick <= endTick
        else {
            return nil
        }
        let progress = Double(tick - startTick) / Double(endTick - startTick)
        return Double(startVelocity) + Double(endVelocity - startVelocity) * progress
    }
}
