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

    let body: Path
    let runs: [Run]
    let bounds: GrandStaffGlyphBounds

    static func make(
        base: GrandStaffNoteheadInk?, source: [ScoreNoteheadTextRun],
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize
    ) -> Self? {
        guard !source.isEmpty else { return nil }
        var measured: [Run] = []
        var cursor = 0.0
        var extent = CGRect.null
        for run in source {
            let text: String
            let music: Bool
            switch run.kind {
            case .displayText:
                text = run.text
                music = false
            case .accidentalText:
                let explicit = run.attributes["smufl"].flatMap { name in
                    name.hasPrefix("accidental") ? GrandStaffGlyphToken(rawValue: name) : nil
                }
                let token = explicit ?? ScoreAccidentalKind(sourceToken: run.text.trimmingCharacters(in: .whitespacesAndNewlines), alter: 0).glyphToken
                guard let token else { continue }
                text = token.glyph
                music = true
            }
            let ink = GrandStaffWrittenTextInk.measure(text, attributes: run.attributes, musicFont: music)
            let relativeX = GrandStaffWrittenTextInk.finiteNumber(run.attributes["relative-x"]).map { $0 / 10 } ?? 0
            let relativeY = GrandStaffWrittenTextInk.finiteNumber(run.attributes["relative-y"]).map { $0 / 10 } ?? 0
            var transform = CGAffineTransform(translationX: cursor + relativeX, y: relativeY)
            if !ink.path.isEmpty, let path = ink.path.copy(using: &transform) {
                extent = extent.union(path.boundingBoxOfPath)
                measured.append(.init(path: Path(path), argb: GrandStaffWrittenColor.argb(run.attributes["color"])))
            }
            cursor += ink.advance
        }
        guard !extent.isNull, !measured.isEmpty, extent.height > 0 else { return nil }
        let baseBounds = base?.baseBounds(metrics: metrics, staffStep: staffStep, noteSize: noteSize)
            ?? metrics.noteheadViewportBounds
        let head = bodyPath(base, bounds: baseBounds, metrics: metrics, staffStep: staffStep, noteSize: noteSize)
        let horizontal = CGRect(x: min(0, extent.minX), y: extent.minY,
            width: max(cursor, extent.maxX) - min(0, extent.minX), height: extent.height)
        let labelScale = min(1, baseBounds.height * 0.52 / extent.height)
        let widthScale = head.isEmpty ? 1 : max(1, horizontal.width * labelScale / (baseBounds.width * 0.66))
        let center = (baseBounds.minX + baseBounds.maxX) / 2
        let centerY = (baseBounds.minY + baseBounds.maxY) / 2
        var stretch = CGAffineTransform(translationX: center, y: 0)
            .scaledBy(x: widthScale, y: 1).translatedBy(x: -center, y: 0)
        guard let body = head.copy(using: &stretch) else { return nil }
        let place = CGAffineTransform(translationX: center, y: centerY)
            .scaledBy(x: labelScale, y: labelScale)
            .translatedBy(x: -horizontal.midX, y: -extent.midY)
        let runs = measured.map { Run(path: $0.path.applying(place), argb: $0.argb) }
        let bounds = runs.reduce(body.isEmpty ? CGRect.null : body.boundingBoxOfPath) { $0.union($1.path.cgPath.boundingBoxOfPath) }
        guard !bounds.isNull else { return nil }
        return .init(body: Path(body), runs: runs, bounds: .init(
            minX: bounds.minX, minY: bounds.minY, maxX: bounds.maxX, maxY: bounds.maxY))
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
            path.addPath(outline, transform: transform)
        }
        return path
    }
}
