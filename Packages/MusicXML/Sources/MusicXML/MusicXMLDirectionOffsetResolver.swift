import Foundation

public struct MusicXMLDirectionOffsetResolver {
    public let ticksPerQuarter: Int

    public init(ticksPerQuarter: Int) {
        self.ticksPerQuarter = ticksPerQuarter
    }

    public func offsetTicks(rawDivisions: Double, divisions: Int?) -> Int? {
        guard ticksPerQuarter > 0, rawDivisions.isFinite else { return nil }
        let resolvedDivisions = max(1, divisions ?? 1)
        let ticks = rawDivisions * Double(ticksPerQuarter) / Double(resolvedDivisions)
        guard ticks.isFinite else { return nil }
        return Int(exactly: ticks.rounded(.toNearestOrAwayFromZero))
    }

    public func absoluteTick(
        directionStartTick: Int,
        offsetTicks: Int
    ) -> Int {
        let (tick, overflow) = directionStartTick.addingReportingOverflow(offsetTicks)
        return overflow ? (offsetTicks < 0 ? 0 : Int.max) : max(0, tick)
    }
}
