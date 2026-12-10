import Foundation

/// MusicXML RGB/ARGB values are independent of the glyph and playback overlay.
enum GrandStaffWrittenColor {
    static func argb(_ value: String?) -> UInt32? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.first == "#", [7, 9].contains(value.utf8.count),
              value.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
              let color = UInt32(value.dropFirst(), radix: 16) else { return nil }
        return value.utf8.count == 7 ? 0xff000000 | color : color
    }
}
