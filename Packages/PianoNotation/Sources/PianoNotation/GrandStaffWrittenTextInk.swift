import CoreText
import Foundation
import MusicCore

/// Native shaped text in staff-space coordinates. The same paths are measured
/// during layout and drawn by Canvas; font substitution is CoreText's job.
struct GrandStaffWrittenTextInk: Equatable {
    let path: CGPath
    let advance: Double
    /// Written alignment point, retained in the same coordinates through rotation.
    let alignmentPoint: CGPoint

    static func measure(
        _ text: String, attributes local: [String: String], musicFont: Bool = false,
        referenceEmStaffSpaces: Double = 0.72, metrics: GrandStaffEngravingMetrics = .init(),
        normalizedBy outerScale: Double = 1, lyricVerse: ScoreWrittenLyric.Verse? = nil
    ) -> Self {
        let attributes = musicFont ? local : lyricVerse.map { metrics.lyricAttributes($0, local: local) }
            ?? metrics.wordAttributes(local)
        // Shape in one reference em; explicit point/CSS sizes scale the
        // measured ink rather than selecting a second automatic fit.
        let size = 32.0
        let font = resolvedFont(attributes, size: size, musicFont: musicFont, metrics: metrics)
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let string = attributes["xml:space"] == "preserve" ? normalized :
            normalized.replacingOccurrences(of: "[\\t ]+", with: " ", options: .regularExpression)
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

        let lines = string.components(separatedBy: "\n").map {
            CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: styles))
        }
        let widths = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }
        let width = widths.max() ?? 0
        let fontHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        let lineHeight = fontHeight * (finiteNumber(attributes["line-height"]) ?? 110) / 100
        let path = CGMutablePath()
        let thickness = max(CTFontGetUnderlineThickness(font), size * 0.025)
        for (index, line) in lines.enumerated() {
            let lineWidth = widths[index]
            let originX: Double = switch attributes["justify"] {
            case "center": (width - lineWidth) / 2
            case "right": width - lineWidth
            default: 0
            }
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
                        path.addPath(outline, transform: CGAffineTransform(translationX: position.x + originX, y: position.y + baseline))
                    }
                }
            }
            for (key, y) in [
                ("underline", CTFontGetUnderlinePosition(font)),
                ("overline", CTFontGetCapHeight(font)),
                ("line-through", CTFontGetXHeight(font) / 2)
            ] {
                let lines = min(3, max(0, attributes[key].flatMap(Int.init) ?? 0))
                for index in 0..<lines {
                    path.addRect(CGRect(x: originX, y: baseline + y - Double(index) * thickness * 2,
                        width: lineWidth, height: thickness))
                }
            }
        }
        if let shape = attributes["enclosure"], !path.isEmpty,
           let outline = enclosurePath(shape, bounds: path.boundingBoxOfPath.insetBy(dx: -size * 0.12, dy: -size * 0.12)) {
            path.addPath(outline.copy(strokingWithWidth: thickness, lineCap: .butt, lineJoin: .round, miterLimit: 2))
        }
        let ratio = musicFont ? metrics.musicFontRatio(attributes["font-size"])
            : metrics.wordFontRatio(attributes["font-size"], referenceEmStaffSpaces: referenceEmStaffSpaces)
        // Composite marks apply their own outer scale. Normalize the scalar
        // before creating paths instead of undoing a rounded path transform.
        let unit = referenceEmStaffSpaces / size * (ratio / outerScale)
        var transform = CGAffineTransform(scaleX: unit, y: unit)
        let scaled = path.copy(using: &transform) ?? path
        guard !scaled.isEmpty else { return .init(path: scaled, advance: width * unit, alignmentPoint: .zero) }
        let bounds = scaled.boundingBoxOfPath
        let advance = max(width * unit, bounds.maxX)
        // Position and rotation use the same written alignment point.
        // Baseline refers to the last line's baseline, not the ink center.
        let x: Double = switch attributes["halign"] ?? attributes["justify"] {
        case "left": bounds.minX
        case "right": bounds.maxX
        default: bounds.midX
        }
        let y: Double = switch attributes["valign"] {
        case "top": bounds.maxY
        case "bottom": bounds.minY
        case "baseline": -Double(lines.count - 1) * lineHeight * unit
        default: bounds.midY
        }
        let anchor = CGPoint(x: x, y: y)
        guard let rotation = finiteNumber(attributes["rotation"]), rotation != 0,
              (-180...180).contains(rotation) else {
            return .init(path: scaled, advance: advance, alignmentPoint: anchor)
        }
        var rotated = CGAffineTransform(translationX: x, y: y)
            .rotated(by: -rotation * .pi / 180)
            .translatedBy(x: -x, y: -y)
        let result = scaled.copy(using: &rotated) ?? scaled
        return .init(path: result, advance: max(advance, result.boundingBoxOfPath.maxX), alignmentPoint: anchor)
    }

    static func enclosurePath(_ shape: String, bounds: CGRect) -> CGPath? {
        let path = CGMutablePath()
        func centeredRect(width: Double, height: Double) -> CGRect {
            CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
        }
        switch shape {
        case "rectangle": path.addRect(bounds)
        case "square":
            let side = max(bounds.width, bounds.height)
            path.addRect(centeredRect(width: side, height: side))
        case "oval":
            path.addEllipse(in: centeredRect(width: bounds.width * sqrt(2), height: bounds.height * sqrt(2)))
        case "circle":
            let diameter = hypot(bounds.width, bounds.height)
            path.addEllipse(in: centeredRect(width: diameter, height: diameter))
        case "bracket", "inverted-bracket":
            let openY = shape == "bracket" ? bounds.minY : bounds.maxY
            let closedY = shape == "bracket" ? bounds.maxY : bounds.minY
            path.move(to: CGPoint(x: bounds.minX, y: openY))
            path.addLine(to: CGPoint(x: bounds.minX, y: closedY))
            path.addLine(to: CGPoint(x: bounds.maxX, y: closedY))
            path.addLine(to: CGPoint(x: bounds.maxX, y: openY))
        default:
            guard let sides = ["triangle": 3, "diamond": 4, "pentagon": 5, "hexagon": 6,
                "heptagon": 7, "octagon": 8, "nonagon": 9, "decagon": 10][shape] else { return nil }
            // Circumscribe the padded text rectangle in normalized coordinates.
            let radius = sqrt(2) / cos(.pi / Double(sides))
            for index in 0..<sides {
                let angle = .pi / 2 + Double(index) * 2 * .pi / Double(sides)
                let point = CGPoint(x: bounds.midX + cos(angle) * radius * bounds.width / 2,
                    y: bounds.midY + sin(angle) * radius * bounds.height / 2)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
        return path
    }

    private static func resolvedFont(
        _ attributes: [String: String], size: Double, musicFont: Bool, metrics: GrandStaffEngravingMetrics
    ) -> CTFont {
        if musicFont {
            try? PianoNotationFont.register()
            return CTFontCreateWithName(metrics.musicFont(local: attributes).postScriptName as CFString, size, nil)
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

}
