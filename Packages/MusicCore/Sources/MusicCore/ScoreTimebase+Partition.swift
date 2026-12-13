public extension ScoreTimebase {
    /// Divides a nonnegative duration evenly, assigning the remainder to the earliest entries.
    /// Nonpositive counts return an empty array; callers apply any minimum-duration policy.
    static func partitionTicks(duration: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let base = duration / count
        let remainder = duration % count
        return (0 ..< count).map { index in
            base + (index < remainder ? 1 : 0)
        }
    }
}
