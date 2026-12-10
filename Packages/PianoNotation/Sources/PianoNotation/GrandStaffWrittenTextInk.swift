import CoreText
import Foundation

/// Native shaped text in staff-space coordinates. The same paths are measured
/// during layout and drawn by Canvas; font substitution is CoreText's job.
struct GrandStaffWrittenTextInk: Equatable {
    let path: CGPath
    let advance: Double

    static func measure(
        _ text: String, attributes: [String: String], musicFont: Bool = false
    ) -> Self {
        let size = 32 * fontSizeRatio(attributes["font-size"])
        let font = resolvedFont(attributes, size: size, musicFont: musicFont)
        let string = attributes["xml:space"] == "preserve" ? text :
            text.replacingOccurrences(of: "[\\t\\r\\n ]+", with: " ", options: .regularExpression)
        let tracking = finiteNumber(attributes["letter-spacing"]) ?? 0
        var styles: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking * size
        ]
        if let language = attributes["xml:lang"] {
            styles[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language
        }
        if let direction = attributes["dir"],
           let value = ["ltr": 0, "rtl": 1, "lro": 2, "rlo": 3][direction] {
            styles[NSAttributedString.Key(kCTWritingDirectionAttributeName as String)] = [value]
        }

        let path = CGMutablePath()
        var width = 0.0
        let lineHeight = size * (finiteNumber(attributes["line-height"]) ?? 110) / 100
        for (index, lineText) in string.components(separatedBy: "\n").enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: lineText, attributes: styles))
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            width = max(width, lineWidth)
            let baseline = -Double(index) * lineHeight
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let count = CTRunGetGlyphCount(run)
                guard count > 0 else { continue }
                let face = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                for (glyph, position) in zip(glyphs, positions) {
                    if let outline = CTFontCreatePathForGlyph(face, glyph, nil) {
                        path.addPath(outline, transform: CGAffineTransform(translationX: position.x, y: position.y + baseline))
                    }
                }
            }
            let thickness = max(CTFontGetUnderlineThickness(font), size * 0.025)
            for (key, y) in [
                ("underline", CTFontGetUnderlinePosition(font)),
                ("overline", CTFontGetCapHeight(font)),
                ("line-through", CTFontGetXHeight(font) / 2)
            ] {
                let lines = min(3, max(0, attributes[key].flatMap(Int.init) ?? 0))
                for index in 0..<lines {
                    path.addRect(CGRect(x: 0, y: baseline + y - Double(index) * thickness * 2,
                        width: lineWidth, height: thickness))
                }
            }
        }
        var transform = CGAffineTransform(scaleX: 0.72 / 32, y: 0.72 / 32)
        let scaled = path.copy(using: &transform) ?? path
        let advance = width * 0.72 / 32
        guard let rotation = finiteNumber(attributes["rotation"]), rotation != 0,
              !scaled.isEmpty else { return .init(path: scaled, advance: advance) }
        let center = scaled.boundingBoxOfPath
        var rotated = CGAffineTransform(translationX: center.midX, y: center.midY)
            .rotated(by: -rotation * .pi / 180)
            .translatedBy(x: -center.midX, y: -center.midY)
        let result = scaled.copy(using: &rotated) ?? scaled
        return .init(path: result, advance: max(advance, result.boundingBoxOfPath.maxX))
    }

    private static func resolvedFont(
        _ attributes: [String: String], size: Double, musicFont: Bool
    ) -> CTFont {
        if musicFont {
            try? PianoNotationFont.register()
            return CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, size, nil)
        }
        let language = attributes["xml:lang"].map { $0 as CFString }
        let system = CTFontCreateUIFontForLanguage(.system, size, language) ??
            CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let families = attributes["font-family"]?.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) } ?? []
        var selected = system
        for family in families {
            let name: String = switch family.lowercased() {
            case "serif": "Times New Roman"
            case "sans-serif": "Helvetica"
            case "monospace": "Menlo"
            default: family
            }
            let font = CTFontCreateWithName(name as CFString, size, nil)
            if (CTFontCopyFamilyName(font) as String).compare(name, options: .caseInsensitive) == .orderedSame ||
               (CTFontCopyPostScriptName(font) as String).compare(name, options: .caseInsensitive) == .orderedSame {
                selected = font
                break
            }
        }
        var traits: CTFontSymbolicTraits = []
        if attributes["font-weight"] == "bold" { traits.insert(.boldTrait) }
        if attributes["font-style"] == "italic" { traits.insert(.italicTrait) }
        return traits.isEmpty ? selected :
            CTFontCreateCopyWithSymbolicTraits(selected, size, nil, traits, traits) ?? selected
    }

    static func finiteNumber(_ token: String?) -> Double? {
        guard let value = token.flatMap(Double.init), value.isFinite else { return nil }
        return value
    }

    private static func fontSizeRatio(_ token: String?) -> Double {
        guard let token else { return 1 }
        if let size = finiteNumber(token), size > 0 { return size / 9 }
        return ["xx-small": 0.6, "x-small": 0.75, "small": 0.85, "medium": 1,
                "large": 1.2, "x-large": 1.44, "xx-large": 1.73][token] ?? 1
    }
}
