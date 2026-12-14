import CoreGraphics
import MusicCore

/// Miniature rhythm ink shares the point-mark shaper, engraving dimensions and
/// curve outlines. It does not create score notes or a second rendering pipeline.
enum GrandStaffMetronomeInk {
    private struct Head {
        let center: Double
        let upper: Double
        /// A descending mensural stem occupies the lower side of this glyph.
        let lower: Double?
        let hasUpStem: Bool
    }

    static func rhythm(_ value: ScoreMetronomeRhythm, attributes: ScoreWrittenStyle,
                       metrics: GrandStaffEngravingMetrics) -> GrandStaffWrittenTextInk? {
        func valid(_ span: ScoreMetronomeRhythm.Span) -> Bool {
            value.notes.indices.contains(span.start) && value.notes.indices.contains(span.end) && span.start <= span.end
        }
        guard !value.notes.isEmpty, value.notes.allSatisfy({ $0.dotCount >= 0 }),
              value.ties.allSatisfy({ valid($0) && $0.start < $0.end }),
              value.beams.allSatisfy({ valid($0.span) && (1...8).contains($0.level)
                  && ($0.hook == nil ? $0.span.start < $0.span.end : $0.span.start == $0.span.end) }),
              value.tuplets.allSatisfy({ valid($0.span) && $0.span.start < $0.span.end
                  && $0.actualNotes >= 0 && $0.normalNotes >= 0 && $0.normalDots >= 0 }) else { return nil }
        let fontRatio = metrics.musicFontRatio(attributes.fontSize)
        guard fontRatio.isFinite, fontRatio > 0,
              GrandStaffStaffGeometry.Dimensions.canRepresent([
                metrics.stemThickness, metrics.beamThickness, metrics.beamSpacing,
                metrics.lineWidth(.tieTip, fallback: 0.06), metrics.lineWidth(.tieMiddle, fallback: 0.16),
                metrics.lineWidth(.tupletBracket, fallback: 0.12)]) else { return nil }
        // Shape at an ordinary scale. Check the measured result before creating
        // any native path with the author's potentially enormous font transform.
        var shapingStyle = attributes
        shapingStyle.fontSize = nil
        let shapingMetrics = metrics.withMusicSizeRatio(1)
        let miniature = 0.5
        let beamed = Set(value.beams.flatMap { Array($0.span.start...$0.span.end) })
        let path = CGMutablePath()
        var pen = 0.0
        var boxes: [CGRect] = []
        var stems: [Double] = []
        var heads: [Head] = []
        let stemWidth = metrics.stemThickness * miniature
        // The intersection of the paired up/down glyph bounds isolates the
        // shared head, excluding both stems and any flags on the current note.
        let quarterHeadLimit = GrandStaffWrittenTextInk.measure(GrandStaffGlyphToken.metNoteQuarterDown.glyph,
            attributes: shapingStyle, musicFont: true, referenceEmStaffSpaces: 2, metrics: shapingMetrics).path.boundingBoxOfPath
        let halfHeadLimit = GrandStaffWrittenTextInk.measure(GrandStaffGlyphToken.metNoteHalfDown.glyph,
            attributes: shapingStyle, musicFont: true, referenceEmStaffSpaces: 2, metrics: shapingMetrics).path.boundingBoxOfPath
        func append(_ ink: CGPath, x: Double = 0, y: Double = 0) {
            var transform = CGAffineTransform(translationX: x, y: y)
            if let positioned = ink.copy(using: &transform) { path.addPath(positioned) }
        }
        for (index, note) in value.notes.enumerated() {
            let token: GrandStaffGlyphToken
            switch note.noteType {
            case .maxima, .long, .breve, .whole, .half:
                token = note.noteType.tupletUnitGlyph
            default:
                token = beamed.contains(index) ? .metNoteQuarterUp : note.noteType.tupletUnitGlyph
            }
            let ink = GrandStaffWrittenTextInk.measure(token.glyph, attributes: shapingStyle,
                musicFont: true, referenceEmStaffSpaces: 2, metrics: shapingMetrics)
            append(ink.path, x: pen)
            let box = ink.path.boundingBoxOfPath.offsetBy(dx: pen, dy: 0)
            boxes.append(box)
            stems.append(box.maxX - stemWidth / 2)
            let descending = note.noteType == .maxima || note.noteType == .long
            let stemless = note.noteType == .whole || note.noteType == .breve
            let head: CGRect
            if descending || stemless { head = box }
            else {
                let limit = note.noteType == .half ? halfHeadLimit : quarterHeadLimit
                head = box.intersection(limit.offsetBy(dx: pen, dy: 0))
            }
            guard !head.isEmpty, !head.isNull else { return nil }
            heads.append(.init(center: head.midX, upper: head.maxY,
                lower: descending ? nil : head.minY,
                hasUpStem: beamed.contains(index) || (!descending && !stemless)))
            pen += ink.advance
            if note.dotCount > 0 {
                let dots = GrandStaffWrittenTextInk.measure(
                    String(repeating: GrandStaffGlyphToken.metAugmentationDot.glyph, count: note.dotCount),
                    attributes: shapingStyle, musicFont: true, referenceEmStaffSpaces: 2, metrics: shapingMetrics)
                append(dots.path, x: pen)
                pen += dots.advance
            }
            if index < value.notes.count - 1 { pen += 0.65 }
        }
        // Every authored level retains its vertical rank, including isolated hooks.
        // Extend stems for deep stacks before placing beams, keeping the head clear.
        let deepest = value.beams.map(\.level).max() ?? 1
        let beamSpacing = metrics.beamSpacing * miniature
        let beamWidth = metrics.beamThickness * miniature
        let highestStem = beamed.map { boxes[$0].maxY }.max() ?? 0
        let beamTop = max(highestStem, Double(deepest - 1) * beamSpacing + 0.9 + beamWidth)
        for index in beamed {
            let bottom = boxes[index].maxY - stemWidth
            if beamTop > bottom {
                path.addRect(.init(x: stems[index] - stemWidth / 2, y: bottom,
                    width: stemWidth, height: beamTop - bottom))
            }
        }
        for beam in value.beams {
            var left = stems[beam.span.start], right = stems[beam.span.end]
            switch beam.hook {
            case .forward: right += 0.55
            case .backward: left -= 0.55
            case nil: break
            }
            path.addRect(.init(x: left - stemWidth / 2,
                y: beamTop - Double(beam.level - 1) * beamSpacing - beamWidth,
                width: right - left + stemWidth, height: beamWidth))
        }
        var upperTies: [(ClosedRange<Int>, Double)] = []
        for tie in value.ties {
            let first = heads[tie.start], last = heads[tie.end]
            let above: Bool, baseline: Double
            if let lowerStart = first.lower, let lowerEnd = last.lower {
                above = false; baseline = min(lowerStart, lowerEnd) - 0.15
            } else {
                above = true; baseline = max(first.upper, last.upper) + 0.15
            }
            let left = above && first.hasUpStem
                ? boxes[tie.start].maxX + metrics.articulationStemClearance * miniature : first.center
            let right = last.center
            let curve = GrandStaffCurveGeometry(start: .init(x: left, y: baseline),
                end: .init(x: right, y: baseline),
                quadraticControl: .init(x: (left + right) / 2, y: baseline + (above ? 0.55 : -0.55)))
            let outline = curve.outline(points: (0...32).map { curve.point(at: Double($0) / 32) },
                tip: metrics.lineWidth(.tieTip, fallback: 0.06) * miniature,
                middle: metrics.lineWidth(.tieMiddle, fallback: 0.16) * miniature,
                leadingContinuation: false, trailingContinuation: false)
            path.addPath(outline)
            if above { upperTies.append((tie.start...tie.end, outline.boundingBoxOfPath.maxY)) }
        }
        var placedTuplets: [(ClosedRange<Int>, Double)] = []
        for tuplet in value.tuplets {
            let range = tuplet.span.start...tuplet.span.end
            let mode = tuplet.showNumber ?? .actual
            let label = mode == .none ? "" : String(tuplet.actualNotes)
                + (mode == .both ? ":" + String(tuplet.normalNotes) : "")
            var style = metrics.wordAttributes(attributes)
            style.fontSize = nil
            if !style.declaredFields.contains(.fontWeight) { style.fontWeight = .bold }
            let number = GrandStaffWrittenTextInk.measure(label, attributes: style,
                referenceEmStaffSpaces: 0.65, metrics: metrics)
            let center = (heads[tuplet.span.start].center + heads[tuplet.span.end].center) / 2
            let noteTop = range.map { beamed.contains($0) ? beamTop : boxes[$0].maxY }.max() ?? 0
            let tieTop = upperTies.filter { $0.0.overlaps(range) }.map(\.1).max() ?? noteTop
            let earlierTop = placedTuplets.filter { $0.0.overlaps(range) }.map(\.1).max() ?? noteTop
            let y = max(noteTop, max(tieTop, earlierTop)) + 0.45
            let box = number.path.boundingBoxOfPath
            let labelWidth = number.path.isEmpty ? 0 : box.width
            if !number.path.isEmpty { append(number.path, x: center - box.midX, y: y - box.midY) }
            let primaryBeam = value.beams.contains {
                $0.level == 1 && $0.hook == nil && $0.span.start <= tuplet.span.start && $0.span.end >= tuplet.span.end
            }
            if tuplet.bracket ?? !primaryBeam {
                let left = min(boxes[tuplet.span.start].minX, center - labelWidth / 2 - 0.25)
                let right = max(boxes[tuplet.span.end].maxX, center + labelWidth / 2 + 0.25)
                let bracket = CGMutablePath()
                bracket.move(to: .init(x: left, y: y - 0.25))
                bracket.addLine(to: .init(x: left, y: y))
                bracket.addLine(to: .init(x: labelWidth > 0 ? center - labelWidth / 2 - 0.12 : right, y: y))
                if labelWidth > 0 {
                    bracket.move(to: .init(x: center + labelWidth / 2 + 0.12, y: y))
                    bracket.addLine(to: .init(x: right, y: y))
                }
                bracket.addLine(to: .init(x: right, y: y - 0.25))
                path.addPath(bracket.copy(strokingWithWidth: metrics.lineWidth(.tupletBracket, fallback: 0.12) * miniature,
                    lineCap: .butt, lineJoin: .miter, miterLimit: 2))
            }
            placedTuplets.append((range, y + (number.path.isEmpty ? 0 : box.height / 2)))
        }
        return scaled(path, advance: max(pen, path.boundingBoxOfPath.maxX), by: fontRatio)
    }

    static func arrow(isLeading: Bool, attributes: ScoreWrittenStyle,
                      metrics: GrandStaffEngravingMetrics) -> GrandStaffWrittenTextInk? {
        let fontRatio = metrics.musicFontRatio(attributes.fontSize)
        let path = CGMutablePath()
        let left = 0.15, right = 1.05, y = 0.32
        path.move(to: .init(x: left, y: y)); path.addLine(to: .init(x: right, y: y))
        let tip = isLeading ? left : right
        let back = tip + (isLeading ? 0.22 : -0.22)
        path.move(to: .init(x: back, y: y + 0.16))
        path.addLine(to: .init(x: tip, y: y))
        path.addLine(to: .init(x: back, y: y - 0.16))
        let ink = path.copy(strokingWithWidth: 0.065, lineCap: .round, lineJoin: .round, miterLimit: 2)
        return scaled(ink, advance: 1.2, by: fontRatio)
    }

    private static func scaled(_ path: CGPath, advance: Double, by scale: Double) -> GrandStaffWrittenTextInk? {
        let box = path.boundingBoxOfPath
        guard scale.isFinite, scale > 0, !path.isEmpty,
              GrandStaffStaffGeometry.Dimensions.canRepresent(
                [box.minX, box.minY, box.maxX, box.maxY, box.width, box.height, advance].map { $0 * scale })
        else { return nil }
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        guard let result = path.copy(using: &transform) else { return nil }
        return .init(path: result, advance: advance * scale, alignmentPoint: .zero)
    }
}
