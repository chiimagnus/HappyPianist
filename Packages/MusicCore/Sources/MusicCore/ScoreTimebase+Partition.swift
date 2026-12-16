public extension ScoreTimebase {
    /// Divides a nonnegative duration evenly, assigning the remainder to the earliest entries.
    /// Nonpositive counts return an empty array; callers apply any minimum-duration policy.
    static func partitionTicks(duration: Int, count: Int) -> [Int] {
        partition(duration, count: count)
    }

    /// Both sides of a grace group can lend time even when their sum exceeds Int.
    static func partitionTicks(duration: Int128, count: Int) -> [Int128] {
        partition(duration, count: count)
    }

    private static func partition<T: BinaryInteger>(_ duration: T, count: Int) -> [T] {
        guard count > 0 else { return [] }
        let divisor = T(count)
        let base = duration / divisor
        let remainder = Int(duration % divisor)
        return (0 ..< count).map { index in
            base + (index < remainder ? 1 : 0)
        }
    }
}
