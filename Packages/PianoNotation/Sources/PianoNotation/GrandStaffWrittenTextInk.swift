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

    static var empty: Self { .init(path: CGMutablePath(), advance: 0, alignmentPoint: .zero) }

    static func scaled(_ path: CGPath, advance: Double, by scale: Double) -> GrandStaffWrittenTextInk? {
        guard scale.isFinite, scale >= 0 else { return nil }
        if scale == 0 || path.isEmpty { return .empty }
        let box = path.boundingBoxOfPath
        guard
              GrandStaffStaffGeometry.Dimensions.canRepresent(
                [box.minX, box.minY, box.maxX, box.maxY, box.width, box.height, advance].map { $0 * scale })
        else { return nil }
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        guard let result = path.copy(using: &transform) else { return nil }
        return .init(path: result, advance: advance * scale, alignmentPoint: .zero)
    }

    static func measure(
        _ text: String, attributes local: ScoreWrittenStyle, musicFont: Bool = false,
        referenceEmStaffSpaces: Double = 0.72, metrics: GrandStaffEngravingMetrics = .init(),
        normalizedBy outerScale: Double = 1, lyricVerse: ScoreWrittenLyric.Verse? = nil
    ) -> Self {
        let attributes = musicFont ? local : lyricVerse.map { metrics.lyricAttributes($0, local: local) }
            ?? metrics.wordAttributes(local)
        let ratio = musicFont ? metrics.musicFontRatio(attributes.fontSize)
            : metrics.wordFontRatio(attributes.fontSize, referenceEmStaffSpaces: referenceEmStaffSpaces)
        // Zero is an authored size. CoreText size zero selects its own default,
        // so retain the reference face and produce empty ink in this shared layer.
        guard ratio.isFinite, ratio > 0, outerScale.isFinite, outerScale > 0,
              referenceEmStaffSpaces.isFinite, referenceEmStaffSpaces > 0 else { return .empty }
        // Shape in one reference em; explicit point/CSS sizes scale the
        // measured ink rather than selecting a second automatic fit.
        let size = 32.0
        let font = resolvedFont(attributes, size: size, musicFont: musicFont, metrics: metrics)
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let string = attributes.preservesWhitespace == true ? normalized :
            normalized.replacingOccurrences(of: "[\\t ]+", with: " ", options: .regularExpression)
        let tracking = finiteNumber(attributes.letterSpacing) ?? 0
        var styles: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking * size
        ]
        if let language = attributes.language {
            styles[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language
        }
        if let direction = attributes.textDirection {
            let value: Int = switch direction {
            case .leftToRight: 0
            case .rightToLeft: 1
            case .leftToRightOverride: 2
            case .rightToLeftOverride: 3
            }
            styles[NSAttributedString.Key(kCTWritingDirectionAttributeName as String)] = [value]
        }

        let lines = string.components(separatedBy: "\n").map {
            CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: styles))
        }
        let widths = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }
        let width = widths.max() ?? 0
        let fontHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        let lineHeight = fontHeight * (finiteNumber(attributes.lineHeight) ?? 110) / 100
        let path = CGMutablePath()
        let thickness = max(CTFontGetUnderlineThickness(font), size * 0.025)
        for (index, line) in lines.enumerated() {
            let lineWidth = widths[index]
            let originX: Double = switch attributes.justification {
            case .center: (width - lineWidth) / 2
            case .right: width - lineWidth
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
            for (count, y) in [
                (attributes.underline, CTFontGetUnderlinePosition(font)),
                (attributes.overline, CTFontGetCapHeight(font)),
                (attributes.lineThrough, CTFontGetXHeight(font) / 2)
            ] {
                let lines = min(3, max(0, count ?? 0))
                for index in 0..<lines {
                    path.addRect(CGRect(x: originX, y: baseline + y - Double(index) * thickness * 2,
                        width: lineWidth, height: thickness))
                }
            }
        }
        if let shape = attributes.enclosure, !path.isEmpty,
           let outline = enclosurePath(shape, bounds: path.boundingBoxOfPath.insetBy(dx: -size * 0.12, dy: -size * 0.12)) {
            path.addPath(outline.copy(strokingWithWidth: thickness, lineCap: .butt, lineJoin: .round, miterLimit: 2))
        }
        // Composite marks apply their own outer scale. Normalize the scalar
        // before creating paths instead of undoing a rounded path transform.
        let unit = referenceEmStaffSpaces / size * (ratio / outerScale)
        let unscaled = path.boundingBoxOfPath
        guard unit.isFinite, GrandStaffStaffGeometry.Dimensions.canRepresent(
            [width * unit] + (path.isEmpty ? [] :
                [unscaled.minX, unscaled.minY, unscaled.maxX, unscaled.maxY, unscaled.width, unscaled.height].map { $0 * unit }))
        else { return .empty }
        var transform = CGAffineTransform(scaleX: unit, y: unit)
        let scaled = path.copy(using: &transform) ?? path
        guard !scaled.isEmpty else { return .init(path: scaled, advance: width * unit, alignmentPoint: .zero) }
        let bounds = scaled.boundingBoxOfPath
        let advance = max(width * unit, bounds.maxX)
        // Position and rotation use the same written alignment point.
        // Baseline refers to the last line's baseline, not the ink center.
        let horizontal = attributes.horizontalAlignment
            ?? (attributes.declaredFields.contains(.horizontalAlignment) ? nil : attributes.justification)
        let x: Double = switch horizontal {
        case .left: bounds.minX
        case .right: bounds.maxX
        default: bounds.midX
        }
        let y: Double = switch attributes.verticalAlignment {
        case .top: bounds.maxY
        case .bottom: bounds.minY
        case .baseline: -Double(lines.count - 1) * lineHeight * unit
        default: bounds.midY
        }
        let anchor = CGPoint(x: x, y: y)
        guard let rotation = finiteNumber(attributes.rotation), rotation != 0,
              (-180...180).contains(rotation) else {
            return .init(path: scaled, advance: advance, alignmentPoint: anchor)
        }
        var rotated = CGAffineTransform(translationX: x, y: y)
            .rotated(by: -rotation * .pi / 180)
            .translatedBy(x: -x, y: -y)
        let result = scaled.copy(using: &rotated) ?? scaled
        return .init(path: result, advance: max(advance, result.boundingBoxOfPath.maxX), alignmentPoint: anchor)
    }

    static func enclosurePath(_ shape: ScoreTextEnclosure, bounds: CGRect) -> CGPath? {
        let path = CGMutablePath()
        func centeredRect(width: Double, height: Double) -> CGRect {
            CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
        }
        switch shape {
        case .rectangle: path.addRect(bounds)
        case .square:
            let side = max(bounds.width, bounds.height)
            path.addRect(centeredRect(width: side, height: side))
        case .oval:
            path.addEllipse(in: centeredRect(width: bounds.width * sqrt(2), height: bounds.height * sqrt(2)))
        case .circle:
            let diameter = hypot(bounds.width, bounds.height)
            path.addEllipse(in: centeredRect(width: diameter, height: diameter))
        case .bracket, .invertedBracket:
            let openY = shape == .bracket ? bounds.minY : bounds.maxY
            let closedY = shape == .bracket ? bounds.maxY : bounds.minY
            path.move(to: CGPoint(x: bounds.minX, y: openY))
            path.addLine(to: CGPoint(x: bounds.minX, y: closedY))
            path.addLine(to: CGPoint(x: bounds.maxX, y: closedY))
            path.addLine(to: CGPoint(x: bounds.maxX, y: openY))
        default:
            let sides: Int
            switch shape {
            case .triangle: sides = 3
            case .diamond: sides = 4
            case .pentagon: sides = 5
            case .hexagon: sides = 6
            case .heptagon: sides = 7
            case .octagon: sides = 8
            case .nonagon: sides = 9
            case .decagon: sides = 10
            default: return nil
            }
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
        _ attributes: ScoreWrittenStyle, size: Double, musicFont: Bool, metrics: GrandStaffEngravingMetrics
    ) -> CTFont {
        if musicFont {
            try? PianoNotationFont.register()
            return CTFontCreateWithName(metrics.musicFont(local: attributes).postScriptName as CFString, size, nil)
        }
        var mask: CTFontSymbolicTraits = []
        var traits: CTFontSymbolicTraits = []
        if attributes.fontWeight != nil { mask.insert(.boldTrait) }
        if attributes.fontStyle != nil { mask.insert(.italicTrait) }
        if attributes.fontWeight == .bold { traits.insert(.boldTrait) }
        if attributes.fontStyle == .italic { traits.insert(.italicTrait) }
        func styled(_ font: CTFont) -> CTFont {
            guard !mask.isEmpty else { return font }
            return CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, mask) ?? font
        }
        func systemFont() -> CTFont {
            CTFontCreateUIFontForLanguage(.system, size, attributes.language.map { $0 as CFString }) ??
                CTFontCreateWithName("Helvetica" as CFString, size, nil)
        }
        var primary: CTFont?
        var cascade: [CTFontDescriptor] = []
        let requiredName = NSSet(object: kCTFontNameAttribute) as CFSet
        for family in attributes.fontFamilies ?? [] {
            let generic = family.lowercased()
            let selected: CTFont
            if generic == "text" {
                selected = systemFont()
            } else {
                let name: String
                switch generic {
                case "serif": name = "Times New Roman"
                case "sans-serif": name = "Helvetica"
                case "monospace": name = "Menlo"
                case "cursive": name = "Snell Roundhand"
                case "fantasy": name = "Chalkduster"
                case "music", "engraved", "handwritten": continue
                default: name = family
                }
                let requested = CTFontDescriptorCreateWithNameAndSize(name as CFString, size)
                guard let match = CTFontDescriptorCreateMatchingFontDescriptor(requested, requiredName) else { continue }
                selected = CTFontCreateWithFontDescriptor(match, size, nil)
            }
            let font = styled(selected)
            if primary == nil {
                primary = font
            } else {
                cascade.append(CTFontCopyFontDescriptor(font))
            }
        }
        guard let primary else { return styled(systemFont()) }
        guard !cascade.isEmpty else { return primary }
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontCascadeListAttribute: cascade] as CFDictionary)
        return CTFontCreateCopyWithAttributes(primary, size, nil, descriptor)
    }

    static func finiteNumber(_ token: Double?) -> Double? {
        guard let value = token, value.isFinite else { return nil }
        return value
    }

}
