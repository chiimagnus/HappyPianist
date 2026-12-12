/// Relative glyph sizing and the fallback for scores without a physical scale.
/// Numeric written word sizes use the score's staff-space scale instead.
enum GrandStaffWrittenFontSize {
    static func ratio(_ token: String?) -> Double { explicitRatio(token) ?? 1 }

    static func explicitRatio(_ token: String?) -> Double? {
        guard let token else { return nil }
        if let size = Double(token), size.isFinite, size > 0 {
            let ratio = size / 9
            return ratio > 0 ? ratio : nil
        }
        return ["xx-small": 0.6, "x-small": 0.75, "small": 0.85, "medium": 1,
                "large": 1.2, "x-large": 1.44, "xx-large": 1.73][token]
    }
}
