public struct PerformanceRange: Equatable, Sendable {
    public let stepRange: Range<Int>
    public let tickRange: Range<Int>

    public init(stepRange: Range<Int>, tickRange: Range<Int>) {
        self.stepRange = stepRange
        self.tickRange = tickRange
    }
}
