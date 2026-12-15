import Foundation
import MusicCore
import SwiftUI

/// Measured written point-mark ink. Each SMuFL run uses the package font;
/// text runs use the same native shaping as written notehead text.
struct GrandStaffPointInk: Equatable {
    let source: ScoreWrittenPointMark
    let path: Path
    let bounds: GrandStaffGlyphBounds
    struct ColoredRun: Equatable {
        let path: Path
        let argb: UInt32?
    }
    let coloredRuns: [ColoredRun]
    var imageInk: GrandStaffImageInk? = nil
    var harmonicGeometry: GrandStaffHarmonicInk? = nil
    var harmonicRows: [GrandStaffHarmonicInk.Row] = []
    var harmonicBaseline: Double? = nil
    var harmonicAnchor: GrandStaffHarmonicInk.Anchor? = nil

    static func make(source: ScoreWrittenPointMark, kind: GrandStaffNotationMark.Kind,
                     fermataAppearance: ScoreFermataAppearance? = nil,
                     metrics: GrandStaffEngravingMetrics = .init(),
                     dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
                     imageResolution: Result<GrandStaffImageInk, GrandStaffImageInk.Failure>? = nil,
                     onSymbolFailure: ((GrandStaffSymbolInk.Failure) -> Void)? = nil) -> Self? {
        if case let .image(value) = source.runs.first {
            guard source.runs.count == 1,
                  case let .success(image) = imageResolution ?? GrandStaffImageInk.resolve(value,
                    metrics: metrics, editorial: source.editorial) else { return nil }
            let rectangle = CGRect(x: image.bounds.minX, y: image.bounds.minY,
                width: image.bounds.width, height: image.bounds.height)
            let enclosure = metrics.editorialEnclosurePath(bounds: rectangle, editorial: source.editorial)
            let box = enclosure.isEmpty ? rectangle : rectangle.union(enclosure.boundingRect)
            return .init(source: source, path: enclosure,
                bounds: .init(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY),
                coloredRuns: [], imageInk: image)
        }
        guard dimensions.inkScale > 0 else { return nil }
        if source.runs.contains(where: { if case .harmony = $0 { return true }; if case .figuredBass = $0 { return true }; return false }) {
            return GrandStaffHarmonicInk.make(source: source, metrics: metrics, dimensions: dimensions)
        }
        var attributes = source.style
        let enclosure = attributes.enclosure
        let rotation = GrandStaffWrittenTextInk.finiteNumber(attributes.rotation)
        let horizontal = attributes.horizontalAlignment
            ?? (attributes.declaredFields.contains(.horizontalAlignment) ? nil : attributes.justification)
        let vertical = attributes.verticalAlignment
        attributes.enclosure = nil
        attributes.rotation = nil
        attributes.horizontalAlignment = nil
        attributes.verticalAlignment = nil
        attributes.declaredFields.subtract([.enclosure, .rotation, .horizontalAlignment, .verticalAlignment])
        var sizeRatio = 0.0
        // The native shaper is shared by all written text; the caller owns the
        // font's reference em in staff spaces.
        let path = CGMutablePath()
        var components: [(CGPath, UInt32?)] = []
        let defaultARGB = source.style.color
        var pen: Double = 0
        let pedal = kind == .pedalStart || kind == .pedalStop || kind == .pedalChange
        for run in source.runs {
            let shaped: GrandStaffWrittenTextInk
            var reflected = false
            var argb = defaultARGB
            switch run {
            case let .text(text, local):
                var style = metrics.wordAttributes(attributes.merging(local))
                argb = local.color ?? defaultARGB
                if kind == .dynamic {
                    let declared = style.declaredFields
                    if !declared.contains(.fontStyle) { style.fontStyle = .italic }
                    if !declared.contains(.fontWeight) { style.fontWeight = .bold }
                }
                let em = kind == .dynamic ? 1.15 : 0.92
                sizeRatio = max(sizeRatio, metrics.wordFontRatio(style.fontSize, referenceEmStaffSpaces: em))
                shaped = GrandStaffWrittenTextInk.measure(text, attributes: style,
                    referenceEmStaffSpaces: em, metrics: metrics)
            case let .dynamic(token):
                guard let glyphs = dynamicGlyphs(token) else { return nil }
                shaped = GrandStaffWrittenTextInk.measure(glyphs.map(\.glyph).joined(),
                    attributes: attributes, musicFont: true, referenceEmStaffSpaces: 2.7, metrics: metrics)
            case let .beat(type, dots):
                let glyphs = type.tupletUnitGlyph.glyph +
                    String(repeating: GrandStaffGlyphToken.metAugmentationDot.glyph, count: dots)
                shaped = GrandStaffWrittenTextInk.measure(glyphs, attributes: attributes,
                    musicFont: true, referenceEmStaffSpaces: 2.0, metrics: metrics)
            case let .rhythm(value):
                guard let ink = GrandStaffMetronomeInk.rhythm(value, attributes: attributes, metrics: metrics) else { return nil }
                shaped = ink
            case let .metronomeArrow(isLeading):
                guard let ink = GrandStaffMetronomeInk.arrow(isLeading: isLeading, attributes: attributes, metrics: metrics) else { return nil }
                shaped = ink
            case let .technicalArrow(value):
                guard let ink = GrandStaffSymbolInk.arrow(value, attributes: attributes, metrics: metrics,
                    onFailure: onSymbolFailure) else { return nil }
                shaped = ink
            case .symbol, .harmonic, .principalVoice, .staffDivide, .technicalSign:
                if let name = GrandStaffSymbolInk.canonicalName(run, placement: attributes.placement) {
                    guard let ink = GrandStaffSymbolInk.glyph(name, attributes: attributes, metrics: metrics,
                        referenceEmStaffSpaces: pedal ? 3 : 2.88, onFailure: onSymbolFailure) else { return nil }
                    shaped = ink
                } else if case let .technicalSign(.stringNumber(digits)) = run,
                          let ink = GrandStaffSymbolInk.stringNumber(digits, attributes: attributes, metrics: metrics) {
                    shaped = ink
                } else { return nil }
            case let .octaveShift(size, direction, continuation):
                guard let glyph = metrics.octaveGlyph(size: size, direction: direction, continuation: continuation) else { return nil }
                shaped = GrandStaffWrittenTextInk.measure(glyph.glyph, attributes: attributes,
                    musicFont: true, referenceEmStaffSpaces: 2.88, metrics: metrics)
            case .harmony, .figuredBass, .image: return nil
            case .fermata:
                guard let appearance = fermataAppearance,
                      let orientation = appearance.orientation,
                      let glyph = appearance.glyphToken(placement: orientation == .upright ? .above : .below) else { return nil }
                shaped = GrandStaffWrittenTextInk.measure(glyph.glyph, attributes: attributes,
                    musicFont: true, referenceEmStaffSpaces: 4 * metrics.ordinaryMarkScale, metrics: metrics)
                reflected = glyph == .curlewSign && orientation == .inverted
            }
            switch run {
            case .text: break
            default: sizeRatio = max(sizeRatio, metrics.musicFontRatio(attributes.fontSize))
            }
            var placement = CGAffineTransform(a: 1, b: 0, c: 0,
                d: reflected ? -1 : 1, tx: pen, ty: 0)
            if !shaped.path.isEmpty, let ink = shaped.path.copy(using: &placement) {
                path.addPath(ink)
                components.append((ink, argb))
            }
            pen += shaped.advance
        }
        guard !path.isEmpty else { return nil }
        let enclosureWidth = metrics.lineWidth(.enclosure, fallback: 0.065 * sizeRatio)
        if let enclosure, enclosureWidth > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([enclosureWidth]),
           let outline = GrandStaffWrittenTextInk.enclosurePath(enclosure,
                bounds: path.boundingBoxOfPath.insetBy(dx: -0.18 * sizeRatio, dy: -0.18 * sizeRatio)) {
            let ink = outline.copy(strokingWithWidth: enclosureWidth,
                lineCap: .butt, lineJoin: .round, miterLimit: 2)
            path.addPath(ink)
            components.append((ink, defaultARGB))
        }
        let editorialInk = metrics.editorialEnclosurePath(bounds: path.boundingBoxOfPath, editorial: source.editorial)
        if !editorialInk.isEmpty {
            path.addPath(editorialInk.cgPath)
            components.append((editorialInk.cgPath, defaultARGB))
        }
        let editorialScale = dimensions.globalInk(metrics.editorialScale(source.editorial))
        let box = path.boundingBoxOfPath
        let defaultLeading = kind == .text || kind == .tempo || kind == .rehearsal || pedal
        let x: Double = switch horizontal {
        case .left: box.minX
        case .center: box.midX
        case .right: box.maxX
        default: defaultLeading ? box.minX : box.midX
        }
        let y: Double = switch vertical {
        case .top: box.maxY
        case .bottom: box.minY
        case .baseline: 0
        case .middle: box.midY
        default: pedal ? 0 : box.midY
        }
        var transform = CGAffineTransform(a: editorialScale, b: 0, c: 0, d: editorialScale,
            tx: -x * editorialScale, ty: -y * editorialScale)
        if let rotation, (-180...180).contains(rotation) {
            transform = transform.concatenating(.init(rotationAngle: -rotation * .pi / 180))
        }
        guard let positioned = path.copy(using: &transform) else { return nil }
        let bounds = positioned.boundingBoxOfPath
        guard [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy(\.isFinite) else { return nil }
        let coloredRuns: [ColoredRun] = components.contains { $0.1 != defaultARGB }
            ? components.compactMap { ink, color in
                ink.copy(using: &transform).map { ColoredRun(path: Path($0), argb: color) }
            } : []
        return .init(source: source, path: Path(positioned),
            bounds: .init(minX: bounds.minX, minY: bounds.minY, maxX: bounds.maxX, maxY: bounds.maxY),
            coloredRuns: coloredRuns)
    }

    static func dynamicGlyphs(_ token: String) -> [GrandStaffGlyphToken]? {
        let combined: GrandStaffGlyphToken? = switch token {
        case "p": .dynamicPiano
        case "pp": .dynamicPP
        case "ppp": .dynamicPPP
        case "pppp": .dynamicPPPP
        case "ppppp": .dynamicPPPPP
        case "pppppp": .dynamicPPPPPP
        case "f": .dynamicForte
        case "ff": .dynamicFF
        case "fff": .dynamicFFF
        case "ffff": .dynamicFFFF
        case "fffff": .dynamicFFFFF
        case "ffffff": .dynamicFFFFFF
        case "mp": .dynamicMP
        case "mf": .dynamicMF
        case "pf": .dynamicPF
        case "fp": .dynamicFortePiano
        case "fz": .dynamicForzando
        case "sf": .dynamicSforzando1
        case "sfp": .dynamicSforzandoPiano
        case "sfpp": .dynamicSforzandoPianissimo
        case "sfz": .dynamicSforzato
        case "sfzp": .dynamicSforzatoPiano
        case "sffz": .dynamicSforzatoFF
        case "rf": .dynamicRinforzando1
        case "rfz": .dynamicRinforzando2
        case "n": .dynamicNiente
        default: nil
        }
        return combined.map { [$0] }
    }
}
