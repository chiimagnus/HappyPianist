import SwiftUI
import MusicCore

/// Baseline-relative clef ink in staff spaces, shared by layout and Canvas.
struct GrandStaffClefInk: Equatable, Sendable {
    let path: Path
    let advance: Double
    var bounds: CGRect { path.isEmpty ? .zero : path.boundingRect }

    /// One measured clef. Layout and Canvas share its ink, anchor and appearance.
    struct Placement: Equatable, Sendable {
        let source: ScoreClef
        let glyph: GrandStaffGlyphToken
        let ink: GrandStaffClefInk
        private(set) var x: Double
        let staffStep: Int
        let verticalOffset: Double
        let scale: Double
        let argb: UInt32?
        let dimensions: GrandStaffStaffGeometry.Dimensions

        init?(_ source: ScoreClef, x: Double, headerStaff: Int? = nil, beforeBarline: Bool = false,
              dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
              metrics: GrandStaffEngravingMetrics = .init()) {
            guard source.isPrintObjectVisible, dimensions.hasStaffCoordinates, dimensions.hasInkCoordinates else { return nil }
            guard let baseGlyph = GrandStaffClefPlacement.glyphToken(signToken: source.signToken,
                octaveChange: source.octaveChange) else { return nil }
            let glyph = metrics.glyph(for: baseGlyph)
            self.source = source
            self.dimensions = dimensions
            self.glyph = glyph
            let baseInk = GrandStaffClefInk.make(glyph: glyph.glyph, signToken: source.signToken,
                octaveChange: source.octaveChange, attributes: source.style, metrics: metrics)
            let enclosure = metrics.editorialEnclosurePath(bounds: baseInk.bounds, editorial: source.editorial)
            if enclosure.isEmpty {
                ink = baseInk
            } else {
                var path = baseInk.path
                path.addPath(enclosure)
                ink = .init(path: path, advance: max(baseInk.advance, path.boundingRect.maxX))
            }
            let defaultLine = GrandStaffClefPlacement.defaultLine(signToken: source.signToken)
            let line = source.line.flatMap { (1...max(1, dimensions.lineCount)).contains($0) ? $0 : nil } ?? defaultLine
            guard let resolvedStep = Int(exactly: Double(line - 1) * 2) else { return nil }
            staffStep = resolvedStep
            let baseScale = headerStaff != nil ? 1 : source.isAdditional
                ? metrics.noteSizeRatio(source.style.symbolSize ?? .full)
                : 0.78
            let editorialScale = source.isAdditional && source.style.declaredFields.contains(.symbolSize)
                ? 1 : metrics.editorialScale(source.editorial)
            scale = baseScale * editorialScale * metrics.musicFontRatio(source.style.fontSize) * dimensions.inkScale
            let written = GrandStaffWrittenPosition(source.style)
            let automaticX = beforeBarline ? x - max(ink.advance, ink.bounds.maxX) * scale : x
            self.x = written?.x(automatic: automaticX, origin: beforeBarline ? automaticX : 0) ?? automaticX
            let baseline = dimensions.baseline(staffStep)
            verticalOffset = (written?.y(automatic: baseline, origin: dimensions.height) ?? baseline) - baseline
            argb = source.style.color
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([scale, self.x, verticalOffset,
                minX, maxX, baseline + verticalOffset + ink.bounds.minY * scale,
                baseline + verticalOffset + ink.bounds.maxY * scale]) else { return nil }
        }

        var minX: Double { x + Double(ink.bounds.minX) * scale }
        var maxX: Double { x + Double(ink.bounds.maxX) * scale }
        var nextX: Double { max(maxX, x + ink.advance * scale) + 0.2 }
        var staffSteps: [Int] {
            let baseline = dimensions.baseline(staffStep) + verticalOffset
            return dimensions.staffSteps(lower: baseline + scale * ink.bounds.minY,
                                         upper: baseline + scale * ink.bounds.maxY)
        }

        func translatedX(by offset: Double) -> Self {
            var result = self
            result.x += offset
            return result
        }
    }

    private struct Key: Hashable, Sendable {
        let glyph: String
        let number: String?
        let above: Bool
    }

    private static let catalog: [Key: Self] = {
        var result: [Key: Self] = [:]
        for sign in ["G", "F", "C"] {
            for shift in -9...9 {
                guard let token = GrandStaffClefPlacement.glyphToken(signToken: sign, octaveChange: shift) else { continue }
                let alternatives = GrandStaffEngravingMetrics.clefAlternatives(for: token)?.glyphs ?? []
                for glyph in [token] + alternatives {
                    let key = key(glyph: glyph.glyph, signToken: sign, octaveChange: shift)
                    if result[key] == nil { result[key] = measure(key) }
                }
            }
        }
        return result
    }()

    static func make(glyph: String, signToken: String?, octaveChange: Int?, attributes: ScoreWrittenStyle = .init(),
                     metrics: GrandStaffEngravingMetrics = .init()) -> Self {
        guard !glyph.isEmpty else { return .init(path: Path(), advance: 0) }
        let key = key(glyph: glyph, signToken: signToken, octaveChange: octaveChange)
        let textAttributes = metrics.wordAttributes(.init(fontFamilies: attributes.fontFamilies, fontSize: attributes.fontSize,
            fontStyle: attributes.fontStyle, fontWeight: attributes.fontWeight,
            declaredFields: attributes.declaredFields.intersection([.fontFamilies, .fontSize, .fontStyle, .fontWeight])))
        if key.number != nil, !textAttributes.isEmpty {
            return measure(key, textAttributes: textAttributes, metrics: metrics,
                           outerFontScale: metrics.musicFontRatio(attributes.fontSize))
        }
        return catalog[key] ?? measure(key)
    }

    private static func key(glyph: String, signToken: String?, octaveChange: Int?) -> Key {
        let canonical = GrandStaffClefPlacement.glyphToken(signToken: signToken, octaveChange: octaveChange)
        let shift = GrandStaffClefPlacement.displayOctaveChange(octaveChange)
        let separateOctave = shift != 0 && canonical?.glyph != glyph &&
            ["F", "C"].contains(signToken?.uppercased() ?? "")
        let number = separateOctave ? String(7 * abs(shift) + 1) :
            GrandStaffClefPlacement.supplementalOctaveNumber(signToken: signToken, octaveChange: octaveChange)
        return Key(glyph: glyph, number: number, above: number != nil && shift > 0)
    }

    private static func measure(_ key: Key, textAttributes: ScoreWrittenStyle = .init(),
                                metrics: GrandStaffEngravingMetrics = .init(), outerFontScale: Double = 1) -> Self {
        let base = GrandStaffWrittenTextInk.measure(key.glyph, attributes: .init(), musicFont: true,
            referenceEmStaffSpaces: 4)
        var path = Path(base.path)
        if let number = key.number {
            let numeral = GrandStaffWrittenTextInk.measure(number, attributes: ScoreWrittenStyle(fontFamilies: ["TimesNewRomanPSMT"]).merging(textAttributes),
                referenceEmStaffSpaces: 1.05, metrics: metrics, normalizedBy: outerFontScale)
            let baseBounds = path.boundingRect
            let numeralPath = Path(numeral.path)
            let numberBounds = numeralPath.boundingRect
            let x = baseBounds.midX - numberBounds.midX
            let y = key.above ? baseBounds.maxY + 0.18 - numberBounds.minY
                : baseBounds.minY - 0.18 - numberBounds.maxY
            path.addPath(numeralPath, transform: .init(translationX: x, y: y))
        }
        return .init(path: path, advance: path.isEmpty ? base.advance : max(base.advance, path.boundingRect.maxX))
    }

    func staffSteps(anchor: Int, scale: Double) -> [Int] {
        staffSteps(anchor: Double(anchor), scale: scale)
    }

    private func staffSteps(anchor: Double, scale: Double) -> [Int] {
        [floor(anchor + 2 * scale * bounds.minY),
         ceil(anchor + 2 * scale * bounds.maxY)].compactMap { Int(exactly: $0) }
    }
}
