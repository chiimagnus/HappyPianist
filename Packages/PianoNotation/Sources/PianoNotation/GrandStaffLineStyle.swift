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
        if fraction == 0 { return .init(x: x, staffAnchor: staffAnchor, y: y) }
        if fraction == 1 { return .init(x: x, staffAnchor: other.staffAnchor, y: other.y) }
        return .init(x: x, staffAnchor: staffAnchor.interpolated(to: other.staffAnchor, fraction: fraction),
            y: y + (other.y - y) * fraction)
    }
}

/// Shared geometry for a continuous line, including phase after clipping.
struct GrandStaffLineBody: Equatable, Sendable {
    let start: GrandStaffLinePoint
    let end: GrandStaffLinePoint
    let phase: Double

    /// Coordinate-only clipping is also used after actual staff anchors have
    /// been resolved to native points. It does not invent another staff frame.
    struct ClippedCoordinates {
        let start: CGPoint
        let end: CGPoint
        let startFraction: Double
        let endFraction: Double
        let leadingDistance: Double
    }

    static func clippedCoordinates(start: CGPoint, end: CGPoint, lower: Double, upper: Double) -> ClippedCoordinates? {
        let x1 = Double(start.x), x2 = Double(end.x)
        let y1 = Double(start.y), y2 = Double(end.y)
        let width = x2 - x1, height = y2 - y1
        guard lower < upper, [x1, x2, y1, y2, lower, upper, width, height].allSatisfy(\.isFinite) else { return nil }
        if width == 0 {
            guard (lower...upper).contains(x1) else { return nil }
            return .init(start: start, end: end, startFraction: 0, endFraction: 1, leadingDistance: 0)
        }
        // Intersect in the visible coordinate domain. Two small viewport edges
        // can otherwise round to the same fraction of a very long source line.
        let low = max(min(x1, x2), lower), high = min(max(x1, x2), upper)
        guard low < high else { return nil }
        let firstX = width > 0 ? low : high, lastX = width > 0 ? high : low
        // Form the intercept numerator from a compensated difference of
        // products. Rounding a slope first can move a small visible crossing
        // by whole staff spaces when the authored endpoints are very distant.
        let product = x1 * y2
        let productError = (-product).addingProduct(x1, y2)
        let determinant = (-product).addingProduct(x2, y1) - productError
        func point(_ x: Double) -> CGPoint {
            if x == x1 { return start }
            if x == x2 { return end }
            // A horizontal source keeps its exact height through clipping.
            if height == 0 { return .init(x: x, y: y1) }
            return .init(x: x, y: determinant.addingProduct(height, x) / width)
        }
        let first = point(firstX), last = point(lastX)
        guard [first.x, first.y, last.x, last.y].allSatisfy(\.isFinite) else { return nil }
        return .init(start: first, end: last, startFraction: (firstX - x1) / width,
            endFraction: (lastX - x1) / width, leadingDistance: abs(firstX - x1))
    }

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        guard GrandStaffStaffGeometry.Dimensions.canRepresent(
            [start.x, start.y, end.x, end.y, lower, upper, origin]), phase.isFinite,
            let coordinates = Self.clippedCoordinates(start: .init(x: start.x, y: start.y),
                end: .init(x: end.x, y: end.y), lower: lower, upper: upper) else { return nil }
        let firstX = Double(coordinates.start.x) - origin, lastX = Double(coordinates.end.x) - origin
        let nextPhase = phase + coordinates.leadingDistance
        guard nextPhase.isFinite, GrandStaffStaffGeometry.Dimensions.canRepresent(
            [firstX, lastX, Double(coordinates.start.y), Double(coordinates.end.y)]) else { return nil }
        return .init(
            start: .init(x: firstX, staffAnchor: start.staffAnchor.interpolated(to: end.staffAnchor,
                fraction: coordinates.startFraction), y: Double(coordinates.start.y)),
            end: .init(x: lastX, staffAnchor: start.staffAnchor.interpolated(to: end.staffAnchor,
                fraction: coordinates.endFraction), y: Double(coordinates.end.y)), phase: nextPhase)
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

    static func periodicPhase(_ phase: Double, period: Double) -> Double? {
        guard phase.isFinite, period.isFinite, period > 0 else { return nil }
        let remainder = phase.truncatingRemainder(dividingBy: period)
        return remainder < 0 ? remainder + period : remainder
    }

    static func dashLength(_ value: Double?) -> Double? {
        guard let length = staffSpaces(value), length > 0 else { return nil }
        return length
    }
}
