import MusicCore

/// Relative glyph sizing and the fallback without a physical staff-space scale.
enum GrandStaffWrittenFontSize {
    static func ratio(_ size: ScoreFontSize?) -> Double { explicitRatio(size) ?? 1 }

    static func explicitRatio(_ size: ScoreFontSize?) -> Double? {
        switch size {
        case let .points(points) where points.isFinite && points >= 0:
            let ratio = points / 9
            return ratio >= 0 ? ratio : nil
        case let .relative(size):
            return switch size {
            case .xxSmall: 0.6
            case .xSmall: 0.75
            case .small: 0.85
            case .medium: 1
            case .large: 1.2
            case .xLarge: 1.44
            case .xxLarge: 1.73
            }
        default: return nil
        }
    }
}
