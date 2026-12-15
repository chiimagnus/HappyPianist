import CoreGraphics
import MusicCore
import SwiftUI

/// One measured engraving for both the fixed header and inline meter changes.
/// Coordinates are in staff spaces, with y increasing upwards.
struct GrandStaffMeterInk {
    let path: CGPath
    let width: Double
    private let baselineY: Double

    struct Placement: Equatable, Sendable {
        let path: Path
        let bounds: GrandStaffGlyphBounds
        let argb: UInt32?
    }

    static let inlineScale = 0.82

    /// Inline coordinates are relative to the attribute column and staff center.
    static func inlineStart(clef: String?, keyAdvance: Double = 0) -> Double {
        -1.0 + (["G", "F", "C"].contains(clef?.uppercased() ?? "") ? 1.7 : 0) + keyAdvance
    }

    /// Written offsets use global tenths and never scale with the glyph.
    func placed(_ attributes: ScoreWrittenStyle, automaticX: Double, scale: Double,
                dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
                positionOriginY: Double? = nil) -> Placement? {
        let scale = scale * dimensions.inkScale
        let box = path.boundingBoxOfPath
        let anchorX: Double = switch attributes.horizontalAlignment {
        case .center: box.midX
        case .right: box.maxX
        default: box.minX
        }
        let anchorY: Double = switch attributes.verticalAlignment {
        case .top: box.maxY
        case .middle: box.midY
        case .bottom: box.minY
        case .baseline: baselineY
        default: 0
        }
        let written = GrandStaffWrittenPosition(attributes)
        let x = written?.x(automatic: automaticX, origin: 0) ?? automaticX
        let y = written?.y(automatic: 0, origin: positionOriginY ?? dimensions.height / 2) ?? 0
        let tx = x - anchorX * scale, ty = y - anchorY * scale
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([scale, tx, ty,
            tx + box.minX * scale, tx + box.maxX * scale,
            ty + box.minY * scale, ty + box.maxY * scale]) else { return nil }
        var transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty)
        guard let placed = path.copy(using: &transform) else { return nil }
        let bounds = placed.boundingBoxOfPath
        guard [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy(\.isFinite) else { return nil }
        return .init(path: Path(placed), bounds: .init(minX: bounds.minX, minY: bounds.minY,
            maxX: bounds.maxX, maxY: bounds.maxY), argb: attributes.color)
    }

    static func make(_ meter: ScoreMeter, metrics: GrandStaffEngravingMetrics = .init()) -> Self? {
        guard meter.isPrintObjectVisible else { return nil }
        let attributes = meter.style
        let scale = metrics.musicFontRatio(attributes.fontSize)
        let textAttributes = ScoreWrittenStyle(fontFamilies: attributes.fontFamilies, fontSize: attributes.fontSize,
            fontStyle: attributes.fontStyle, fontWeight: attributes.fontWeight,
            declaredFields: attributes.declaredFields.intersection([.fontFamilies, .fontSize, .fontStyle, .fontWeight]))
        // The outer scale applies to the complete music signature. Word ink
        // is measured in the resolved text size and normalized before that scale.
        func word(_ text: String, em: Double) -> CGPath {
            GrandStaffWrittenTextInk.measure(text, attributes: textAttributes,
                referenceEmStaffSpaces: em, metrics: metrics, normalizedBy: scale).path
        }
        func music(_ glyphs: [GrandStaffGlyphToken]) -> CGPath {
            GrandStaffWrittenTextInk.measure(glyphs.map(\.glyph).joined(),
                attributes: .init(), musicFont: true, referenceEmStaffSpaces: 4).path
        }
        func digits(_ value: Int) -> [GrandStaffGlyphToken] {
            guard value > 0 else { return [] }
            return String(value).compactMap { $0.wholeNumberValue.flatMap(GrandStaffGlyphToken.timeSignatureDigit) }
        }
        func downstemNote(_ denominator: Int, dotted: Bool) -> CGPath? {
            let token: GrandStaffGlyphToken
            switch denominator {
            case 1: token = .metNoteWhole
            case 2: token = .metNoteHalfDown
            case 4: token = .metNoteQuarterDown
            case 8: token = .metNoteEighthDown
            case 16: token = .metNoteSixteenthDown
            case 32: token = .metNoteThirtySecondDown
            case 64: token = .metNoteSixtyFourthDown
            case 128: token = .metNoteOneHundredTwentyEighthDown
            case 256: token = .metNoteTwoHundredFiftySixthDown
            case 512: token = .metNoteFiveHundredTwelfthDown
            case 1024: token = .metNoteOneThousandTwentyFourthDown
            default: return nil
            }
            let ink = music([token] + (dotted ? [.metAugmentationDot] : []))
            let bounds = ink.boundingBoxOfPath
            guard !ink.isEmpty, bounds.height > 0 else { return nil }
            let scale = min(0.75, 1.8 / bounds.height)
            var transform = CGAffineTransform(scaleX: scale, y: scale)
            return ink.copy(using: &transform)
        }
        func place(_ ink: CGPath, in path: CGMutablePath, x: Double, y: Double) {
            guard !ink.isEmpty else { return }
            let bounds = ink.boundingBoxOfPath
            path.addPath(ink, transform: CGAffineTransform(translationX: x - bounds.minX, y: y - bounds.midY))
        }
        func centered(_ ink: CGPath, in path: CGMutablePath, x: Double, width: Double, y: Double) {
            place(ink, in: path, x: x + (width - ink.boundingBoxOfPath.width) / 2, y: y)
        }
        func signature(
            components: [ScoreMeter.Component], symbol: ScoreMeter.Symbol?, separator: ScoreMeter.Separator?
        ) -> CGPath? {
            let path = CGMutablePath()
            if components.count == 1,
               let component = components.first,
               component.beatGroups.count == 1,
               let beats = component.beatGroups.first,
               (symbol == .common && beats == 4 && component.beatType == 4) ||
               (symbol == .cut && beats == 2 && component.beatType == 2) {
                place(music([symbol == .common ? .timeSignatureCommon : .timeSignatureCutCommon]),
                    in: path, x: 0, y: 0)
                return path
            }
            var x = 0.0
            for (index, component) in components.enumerated() {
                guard !component.beatGroups.isEmpty, component.beatGroups.allSatisfy({ $0 > 0 }),
                      component.beatType > 0 else { return nil }
                if index > 0 {
                    let plus = music([.timeSignaturePlus])
                    place(plus, in: path, x: x + 0.25, y: 0)
                    x += plus.boundingBoxOfPath.width + 0.5
                }
                let dotted = symbol == .dottedNote && component.beatType.isMultiple(of: 2)
                    && component.beatGroups.allSatisfy { $0.isMultiple(of: 3) }
                let note = symbol == .note || dotted
                let noteDenominator = note ? downstemNote(
                    dotted ? component.beatType / 2 : component.beatType, dotted: dotted) : nil
                let groups = dotted && noteDenominator != nil ? component.beatGroups.map { $0 / 3 } : component.beatGroups
                let numerator = music(groups.enumerated().flatMap { index, beats in
                    (index == 0 ? [] : [GrandStaffGlyphToken.timeSignaturePlusSmall]) + digits(beats)
                })
                guard !numerator.isEmpty else { return nil }
                let numeratorBounds = numerator.boundingBoxOfPath
                if symbol == .singleNumber {
                    place(numerator, in: path, x: x, y: 0)
                    x += numeratorBounds.width
                    continue
                }
                let denominator = noteDenominator ?? music(digits(component.beatType))
                guard !denominator.isEmpty else { return nil }
                let denominatorBounds = denominator.boundingBoxOfPath
                let columnWidth = max(numeratorBounds.width, denominatorBounds.width)
                switch separator {
                case .adjacent, .vertical, .diagonal:
                    let diagonal = separator == .diagonal
                    place(numerator, in: path, x: x, y: diagonal ? 0.65 : 0)
                    x += numeratorBounds.width + 0.25
                    if separator == .vertical {
                        let height = max(numeratorBounds.height, denominatorBounds.height)
                        path.addRect(CGRect(x: x, y: -height / 2, width: 0.12, height: height))
                        x += 0.37
                    } else if diagonal {
                        let line = CGMutablePath()
                        line.move(to: CGPoint(x: x, y: -1.4))
                        line.addLine(to: CGPoint(x: x + 0.9, y: 1.4))
                        path.addPath(line.copy(strokingWithWidth: 0.12, lineCap: .butt, lineJoin: .miter, miterLimit: 10))
                        x += 1.15
                    }
                    place(denominator, in: path, x: x, y: diagonal ? -0.65 : 0)
                    x += denominatorBounds.width
                case .horizontal:
                    centered(numerator, in: path, x: x + 0.1, width: columnWidth,
                        y: numeratorBounds.height / 2 + 0.18)
                    centered(denominator, in: path, x: x + 0.1, width: columnWidth,
                        y: -(denominatorBounds.height / 2 + 0.18))
                    path.addRect(CGRect(x: x, y: -0.06, width: columnWidth + 0.2, height: 0.12))
                    x += columnWidth + 0.2
                default:
                    centered(numerator, in: path, x: x, width: columnWidth, y: 1)
                    centered(denominator, in: path, x: x, width: columnWidth, y: -1)
                    x += columnWidth
                }
            }
            return path.isEmpty ? nil : path
        }

        let path = CGMutablePath()
        var baselineY = 0.0
        if meter.isSenzaMisura {
            guard let text = meter.senzaMisuraText, !text.isEmpty else { return nil }
            let ink = word(text, em: 2)
            baselineY = -ink.boundingBoxOfPath.midY
            place(ink, in: path, x: 0, y: 0)
        } else {
            guard let primary = signature(components: meter.components, symbol: meter.symbol,
                separator: meter.separator) else { return nil }
            path.addPath(primary)
            if let alternate = meter.interchangeable,
               let secondary = signature(components: alternate.components, symbol: alternate.symbol,
                    separator: alternate.separator) {
                var x = path.boundingBoxOfPath.maxX + 0.35
                let relation = alternate.relation ?? .parentheses
                let delimiters: (String, String) = switch relation {
                case .bracket: ("[", "]")
                case .equals: ("=", "")
                case .slash: ("/", "")
                case .space: ("", "")
                case .hyphen: ("-", "")
                default: ("(", ")")
                }
                func appendDelimiter(_ text: String) {
                    guard !text.isEmpty else { return }
                    let ink = word(text, em: 3)
                    place(ink, in: path, x: x, y: 0)
                    x += ink.boundingBoxOfPath.width + 0.15
                }
                appendDelimiter(delimiters.0)
                place(secondary, in: path, x: x, y: 0)
                x += secondary.boundingBoxOfPath.width + 0.15
                appendDelimiter(delimiters.1)
            }
        }
        guard !path.isEmpty else { return nil }
        let editorialInk = metrics.editorialEnclosurePath(bounds: path.boundingBoxOfPath, editorial: meter.editorial)
        if !editorialInk.isEmpty { path.addPath(editorialInk.cgPath) }
        let finalScale = scale * metrics.editorialScale(meter.editorial)
        var transform = CGAffineTransform(scaleX: finalScale, y: finalScale)
        guard let scaled = path.copy(using: &transform) else { return nil }
        return .init(path: scaled, width: scaled.boundingBoxOfPath.width, baselineY: baselineY * finalScale)
    }
}
