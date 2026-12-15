import CoreText
import MusicCore
import SwiftUI

/// A single measured written head containing ordered text and music glyphs.
/// The body is derived from the existing head outline, not a substitute symbol.
struct GrandStaffTextNoteheadInk: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        let path: Path
        let argb: UInt32?
    }

    struct Member {
        let staffStep: Int
        let source: [ScoreNoteheadTextRun]
    }

    private struct Label {
        let staffStep: Int
        let runs: [(path: Path, anchor: CGPoint, style: ScoreWrittenStyle)]
        let extent: CGRect
        let horizontal: CGRect
        let referenceHeight: Double
    }

    private struct Geometry: Equatable, Sendable {
        let body: Path
        let runs: [Run]
        let bounds: GrandStaffGlyphBounds
        let bodyBounds: GrandStaffGlyphBounds?
    }

    private let geometry: Geometry
    private let yOffset: Double
    let clusterSpan: GrandStaffNoteheadInk.ClusterSpan?

    var body: Path { yOffset == 0 ? geometry.body : geometry.body.applying(translation) }
    var runs: [Run] {
        yOffset == 0 ? geometry.runs : geometry.runs.map { Run(path: $0.path.applying(translation), argb: $0.argb) }
    }
    var bounds: GrandStaffGlyphBounds { translating(geometry.bounds) }
    var bodyBounds: GrandStaffGlyphBounds? { geometry.bodyBounds.map(translating) }

    private var translation: CGAffineTransform { .init(translationX: 0, y: yOffset) }

    private func translating(_ bounds: GrandStaffGlyphBounds) -> GrandStaffGlyphBounds {
        .init(minX: bounds.minX, minY: bounds.minY + yOffset,
              maxX: bounds.maxX, maxY: bounds.maxY + yOffset)
    }

    static func make(
        base: GrandStaffNoteheadInk?, source: [ScoreNoteheadTextRun],
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize
    ) -> Self? {
        make(base: base, members: [.init(staffStep: staffStep, source: source)],
            metrics: metrics, staffStep: staffStep, noteSize: noteSize)
    }

    static func make(
        base: GrandStaffNoteheadInk?, members: [Member],
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize
    ) -> Self? {
        let glyphScale = metrics.glyphScale(size: noteSize)
        guard glyphScale.isFinite, glyphScale > 0 else { return nil }
        let labels = members.compactMap { measureLabel($0, metrics: metrics) }
        guard !labels.isEmpty else { return nil }
        let baseBounds = base?.baseBounds(metrics: metrics, staffStep: staffStep, noteSize: noteSize)
            ?? metrics.noteheadViewportBounds
        let head = bodyPath(base, bounds: baseBounds, metrics: metrics, staffStep: staffStep, noteSize: noteSize)
        let shared = members.count > 1
        let pitches = Set(members.map(\.staffStep)).sorted()
        let gap = zip(pitches, pitches.dropFirst()).map { Double($1 - $0) / (2 * glyphScale) }.min()
        // Automatic labels occupy their own written pitches. Their common
        // body widens for the widest label, rather than splitting the cluster.
        let labelHeight = min(baseBounds.height * 0.52, gap.map { $0 * 0.8 } ?? .infinity)
        let fitted = labels.map { label in (label, min(1, labelHeight / label.referenceHeight)) }
        let widthScale = head.isEmpty ? 1 : max(1, fitted.map { label, scale in
            label.horizontal.width * scale / (baseBounds.width * 0.66)
        }.max() ?? 1)
        let center = (baseBounds.minX + baseBounds.maxX) / 2
        var stretch = CGAffineTransform(translationX: center, y: 0)
            .scaledBy(x: widthScale, y: 1).translatedBy(x: -center, y: 0)
        guard let body = head.copy(using: &stretch) else { return nil }
        let noteLeft = body.isEmpty ? baseBounds.minX : body.boundingBoxOfPath.minX
        let staffTop = Double(8 - staffStep) / (2 * glyphScale)
        let runs = fitted.flatMap { label, labelScale in
            let centerY = shared ? Double(label.staffStep - staffStep) / (2 * glyphScale)
                : (baseBounds.minY + baseBounds.maxY) / 2
            let place = CGAffineTransform(translationX: center, y: centerY)
                .scaledBy(x: labelScale, y: labelScale)
                .translatedBy(x: -label.horizontal.midX, y: -label.extent.midY)
            // Fit automatic text first; written position overrides its anchor
            // afterwards, in global tenths rather than font units.
            return label.runs.map { run -> Run in
                let path = run.path.applying(place)
                let anchor = run.anchor.applying(place)
                let box = path.cgPath.boundingBoxOfPath
                func offset(_ value: Double?) -> Double? {
                    GrandStaffWrittenTextInk.finiteNumber(value).map { $0 / (10 * glyphScale) }
                }
                let horizontal = run.style.declaredFields.contains(.horizontalAlignment)
                    || run.style.declaredFields.contains(.justification)
                let vertical = run.style.declaredFields.contains(.verticalAlignment)
                let x = offset(run.style.position.defaultX).map { noteLeft + $0 }
                    ?? (horizontal ? box.midX : anchor.x)
                let y = offset(run.style.position.defaultY).map { staffTop + $0 }
                    ?? (vertical ? box.midY : anchor.y)
                let translation = CGAffineTransform(translationX: x - anchor.x + (offset(run.style.position.relativeX) ?? 0),
                    y: y - anchor.y + (offset(run.style.position.relativeY) ?? 0))
                return Run(path: path.applying(translation), argb: run.style.color)
            }
        }
        let path = Path(body)
        let box = path.cgPath.boundingBoxOfPath
        let bodyBounds = path.isEmpty ? nil : GrandStaffGlyphBounds(minX: box.minX, minY: box.minY,
            maxX: box.maxX, maxY: box.maxY)
        let geometry = Geometry(body: path, runs: runs, bounds: measuredBounds(body: path, runs: runs), bodyBounds: bodyBounds)
        return .init(geometry: geometry, yOffset: 0, clusterSpan: base?.clusterSpan)
    }

    func translatedVertically(by dy: Double) -> Self {
        .init(geometry: geometry, yOffset: yOffset + dy, clusterSpan: clusterSpan)
    }

    private static func measureLabel(_ member: Member, metrics: GrandStaffEngravingMetrics) -> Label? {
        var measured: [(path: Path, anchor: CGPoint, style: ScoreWrittenStyle)] = []
        var cursor = 0.0
        var extent = CGRect.null
        var referenceMinY = Double.infinity
        var referenceMaxY = -Double.infinity
        for run in member.source {
            let text: String
            let music: Bool
            switch run.kind {
            case .displayText:
                text = run.text
                music = false
            case .accidentalText:
                guard let glyph = run.writtenAccidental?.glyph else { continue }
                text = glyph
                music = true
            }
            let attributes = music ? run.style : metrics.wordAttributes(run.style)
            // The head supplies the outer music-font scale. Keep run sizing local
            // so an inherited accidental glyph is not enlarged a second time.
            let outer = music ? metrics.musicSizeRatio : 1
            let ink = GrandStaffWrittenTextInk.measure(text, attributes: attributes, musicFont: music,
                metrics: metrics, normalizedBy: outer)
            var transform = CGAffineTransform(translationX: cursor, y: 0)
            if !ink.path.isEmpty, let path = ink.path.copy(using: &transform) {
                let bounds = path.boundingBoxOfPath
                extent = extent.union(bounds)
                let ratio = music ? metrics.musicFontRatio(attributes.fontSize) / outer
                    : metrics.wordFontRatio(attributes.fontSize, referenceEmStaffSpaces: 0.72)
                referenceMinY = min(referenceMinY, bounds.minY / ratio)
                referenceMaxY = max(referenceMaxY, bounds.maxY / ratio)
                measured.append((Path(path), ink.alignmentPoint.applying(transform), run.style))
            }
            cursor += ink.advance
        }
        guard !extent.isNull, !measured.isEmpty, extent.height > 0 else { return nil }
        let horizontal = CGRect(x: min(0, extent.minX), y: extent.minY,
            width: max(cursor, extent.maxX) - min(0, extent.minX), height: extent.height)
        // Fit the default-size label, then keep the actual written size of
        // every run. The resulting extent participates in spacing as usual.
        return .init(staffStep: member.staffStep, runs: measured, extent: extent,
            horizontal: horizontal, referenceHeight: referenceMaxY - referenceMinY)
    }

    private static func measuredBounds(body: Path, runs: [Run]) -> GrandStaffGlyphBounds {
        // All constructed inks have at least one measured run. Preserve its
        // extrema directly instead of CGRect's origin + width reconstruction.
        let boxes = (body.isEmpty ? [] : [body.cgPath.boundingBoxOfPath]) + runs.map { $0.path.cgPath.boundingBoxOfPath }
        return boxes.reduce(GrandStaffGlyphBounds(minX: .infinity, minY: .infinity,
            maxX: -.infinity, maxY: -.infinity)) { result, box in
            .init(minX: min(result.minX, box.minX), minY: min(result.minY, box.minY),
                maxX: max(result.maxX, box.maxX), maxY: max(result.maxY, box.maxY))
        }
    }

    private static func bodyPath(
        _ base: GrandStaffNoteheadInk?, bounds: GrandStaffGlyphBounds,
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize
    ) -> CGPath {
        let path = CGMutablePath()
        guard let base else { return path }
        if let primitive = base.primitive {
            let rect = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height)
            func add(_ rect: CGRect) {
                if primitive.rounded {
                    let radius = min(rect.width, rect.height) / 2
                    path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
                } else {
                    path.addRect(rect)
                }
            }
            add(rect)
            if !primitive.filled {
                add(rect.insetBy(dx: metrics.stemThickness, dy: metrics.stemThickness))
            }
            return path
        }
        let components: [GrandStaffEnclosedGlyph.Component]
        if case let .namedCluster(name, span) = base {
            components = name.assembly(span: span, staffStep: staffStep, noteSize: noteSize, metrics: metrics)?.components ?? []
        } else if let token = base.glyphToken, token != .noteheadNull {
            components = [.init(token: token, x: 0, y: 0, scale: 1)]
        } else {
            return path
        }
        try? PianoNotationFont.register()
        var combined: CGPath?
        let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 4, nil)
        for component in components {
            let characters = Array(component.token.glyph.utf16)
            guard characters.count == 1 else { continue }
            var glyph = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, characters, &glyph, 1),
                  let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            let transform = CGAffineTransform(translationX: component.x, y: component.y)
                .scaledBy(x: component.scale, y: component.scale)
                .translatedBy(x: -advance.width / 2, y: 0)
            var placement = transform
            guard let piece = outline.copy(using: &placement) else { continue }
            // Interlocking named pieces form a union, not an even-odd XOR
            // at their overlaps. The same body can then receive labels.
            combined = combined.map { $0.union(piece, using: .evenOdd) } ?? piece
        }
        return combined ?? path
    }
}
