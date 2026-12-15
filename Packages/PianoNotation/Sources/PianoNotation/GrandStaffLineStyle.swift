import Foundation
import CoreGraphics
import MusicCore

/// An affine combination of actual owning staves. Retaining the source tick
/// keeps clipped cross-staff spans stable across staff visibility/size changes.
struct GrandStaffStaffAnchor: Equatable, Hashable, Sendable {
    struct Reference: Equatable, Hashable, Sendable {
        let staff: Int
        let tick: Int?
        var sourceLocation: ScoreSourceLocation? = nil
    }
    let weights: [Reference: Double]
    var staffNumbers: Set<Int> { Set(weights.keys.map(\.staff)) }

    init(_ staff: Int, atTick tick: Int? = nil, atSource source: ScoreSourceLocation? = nil) {
        weights = [.init(staff: staff, tick: tick, sourceLocation: source): 1]
    }

    private init(weights: [Reference: Double]) {
        self.weights = weights.filter { $0.value != 0 }
    }

    func interpolated(to other: Self, fraction: Double) -> Self {
        var weights = self.weights.mapValues { $0 * (1 - fraction) }
        for (reference, weight) in other.weights {
            weights[reference, default: 0] += weight * fraction
        }
        return .init(weights: weights)
    }

    func y(_ top: (Reference) -> CGFloat) -> CGFloat {
        let references = weights.keys.sorted {
            if $0.staff != $1.staff { return $0.staff < $1.staff }
            if $0.tick != $1.tick { return ($0.tick ?? Int.min) < ($1.tick ?? Int.min) }
            if let a = $0.sourceLocation, let b = $1.sourceLocation { return b.isAfter(a) }
            return $0.sourceLocation == nil && $1.sourceLocation != nil
        }
        guard let first = references.first else { return 0 }
        let origin = top(first)
        return origin + references.dropFirst().reduce(CGFloat.zero) {
            $0 + (top($1) - origin) * CGFloat(weights[$1] ?? 0)
        }
    }

    func y(in frame: GrandStaffStaffGeometry.Frame) -> CGFloat {
        y { frame.staff($0.staff).top }
    }
}

struct GrandStaffLinePoint: Equatable, Sendable {
    let x: Double
    let staffAnchor: GrandStaffStaffAnchor
    /// Positive down from the owning staff's top line, in global staff spaces.
    let y: Double

    func interpolated(to other: Self, fraction: Double, x: Double) -> Self {
        .init(x: x, staffAnchor: staffAnchor.interpolated(to: other.staffAnchor, fraction: fraction),
            y: y + (other.y - y) * fraction)
    }
}

/// Shared geometry for a continuous line, including phase after clipping.
struct GrandStaffLineBody: Equatable, Sendable {
    let start: GrandStaffLinePoint
    let end: GrandStaffLinePoint
    let phase: Double

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        let a = max(start.x, lower), b = min(end.x, upper)
        guard a < b else { return nil }
        let width = end.x - start.x
        return .init(start: start.interpolated(to: end, fraction: (a - start.x) / width, x: a - origin),
            end: start.interpolated(to: end, fraction: (b - start.x) / width, x: b - origin),
            phase: phase + a - start.x)
    }
}

/// Common written line style used by all staff-space line geometry.
struct GrandStaffLineStyle: Equatable, Sendable {
    let lineType: ScoreWrittenLineType
    let dashLength: Double
    let spaceLength: Double
    let argb: UInt32?

    static func staffSpaces(
        _ value: Double?, within range: ClosedRange<Double> = -Double.infinity...Double.infinity
    ) -> Double? {
        guard let tenths = value, tenths.isFinite else { return nil }
        let spaces = tenths / 10
        return range.contains(spaces) ? spaces : nil
    }

    static func dashLength(_ value: Double?) -> Double? {
        guard let length = staffSpaces(value, within: 0...64), length > 0 else { return nil }
        return length
    }
}
