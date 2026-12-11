import Foundation
import MusicCore

struct GrandStaffLinePoint: Equatable, Sendable {
    let x: Double
    let staffBlend: Double
    /// Positive down from the corresponding top staff line.
    let y: Double

    func interpolated(to other: Self, fraction: Double, x: Double) -> Self {
        .init(x: x, staffBlend: staffBlend + (other.staffBlend - staffBlend) * fraction,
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

    static func token(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func staffSpaces(
        _ value: String?, within range: ClosedRange<Double> = -Double.infinity...Double.infinity
    ) -> Double? {
        guard let value = token(value), !value.isEmpty,
              value.utf8.allSatisfy({ (48...57).contains($0) || $0 == 43 || $0 == 45 || $0 == 46 }),
              let tenths = Double(value), tenths.isFinite else { return nil }
        let spaces = tenths / 10
        return range.contains(spaces) ? spaces : nil
    }

    static func dashLength(_ value: String?) -> Double? {
        guard let length = staffSpaces(value, within: 0...64), length > 0 else { return nil }
        return length
    }
}
