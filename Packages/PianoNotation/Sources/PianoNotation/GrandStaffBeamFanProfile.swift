import MusicCore

/// Resolve the complete written group before viewport clipping. Values multiply
/// the ordinary secondary-beam separation; the primary beam is never fanned.
enum GrandStaffBeamFanProfile {
    static func spacingFactors(positions: [Double], changes: [Int: ScoreBeamFan]) -> [Double] {
        guard positions.count >= 2 else { return [] }
        var runs: [(index: Int, mode: ScoreBeamFan)] = [(0, .none)]
        for (index, mode) in changes.sorted(by: { $0.key < $1.key }) {
            guard positions.indices.contains(index), index < positions.count - 1 else { continue }
            if index == 0 {
                runs[0].mode = mode
            } else if runs.last?.mode != mode {
                runs.append((index, mode))
            }
        }
        var values = Array(repeating: 0.0, count: positions.count)
        var parallelValues: [Double] = []
        for (runIndex, run) in runs.enumerated() {
            let end = runIndex + 1 < runs.count ? runs[runIndex + 1].index : positions.count - 1
            let initial = values[run.index]
            let delta: Double = switch run.mode {
            case .accel: 1
            case .rit: -1
            case .none: 0
            }
            if run.mode == .none { parallelValues.append(initial) }
            let span = positions[end] - positions[run.index]
            for index in run.index...end {
                let fraction = span > 0 ? (positions[index] - positions[run.index]) / span
                    : Double(index - run.index) / Double(end - run.index)
                values[index] = initial + delta * fraction
            }
        }
        guard let minimum = values.min(), let maximum = values.max(), maximum > minimum else { return [] }
        let range = maximum - minimum
        // An explicit return to parallel beams must retain individually legible
        // lines. Shift the entire continuous profile, not just the flat segment.
        let offset = parallelValues.map { 1 - ($0 - minimum) / range }.max() ?? 0
        return values.map { ($0 - minimum) / range + offset }
    }
}
