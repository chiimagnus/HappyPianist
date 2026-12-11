/// Relative glyph sizing and the fallback for scores without a physical scale.
/// Numeric written word sizes use the score's staff-space scale instead.
enum GrandStaffWrittenFontSize {
    static func ratio(_ token: String?) -> Double {
        guard let token else { return 1 }
        if let size = Double(token), size.isFinite, size > 0 { return size / 9 }
        return ["xx-small": 0.6, "x-small": 0.75, "small": 0.85, "medium": 1,
                "large": 1.2, "x-large": 1.44, "xx-large": 1.73][token] ?? 1
    }
}
