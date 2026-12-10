import Foundation
import MusicCore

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

    static func argb(_ value: String?) -> UInt32? {
        guard let value = token(value), value.first == "#", [7, 9].contains(value.utf8.count),
              value.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
              let color = UInt32(value.dropFirst(), radix: 16) else { return nil }
        return value.utf8.count == 7 ? 0xff000000 | color : color
    }
}
