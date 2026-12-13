/// A half-open interval in score ticks.
public struct ScorePerformanceRange: Equatable, Sendable {
    public let tickRange: Range<Int>

    public init(tickRange: Range<Int>) {
        self.tickRange = tickRange
    }
}
