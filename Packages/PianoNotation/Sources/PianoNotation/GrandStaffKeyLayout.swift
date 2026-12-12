import MusicCore
import SwiftUI

/// A key's ordered glyph placements are shared by fixed headers and changes
/// within the score. A cancellation before a barline uses its own origin.
struct GrandStaffKeyLayout: Equatable, Sendable {
    struct Glyph: Equatable, Sendable {
        let sourceIndex: Int
        let ink: GrandStaffAccidentalInk
        let outline: Path
        let advance: Double
        let staffStep: Int
        let x: Double
        let centeredOnAdvance: Bool
        let measuresExtraInk: Bool

        func originX(scale: Double) -> Double {
            x - (centeredOnAdvance ? advance * scale / 2 : 0)
        }
    }

    struct Run: Equatable, Sendable {
        let cancellation: Bool
        let x: Double
        let glyphs: [Glyph]
        let width: Double
        let fontScale: Double
        let verticalOffset: Double
        let argb: UInt32?
        let dimensions: GrandStaffStaffGeometry.Dimensions

        static let traditionalStride = 0.78

        var staffSteps: [Int] { glyphs.map(\.staffStep) }

        func horizontalBounds(scale: Double) -> ClosedRange<Double> {
            let scale = scale * fontScale
            var left = x
            var right = x + width
            for glyph in glyphs {
                let origin = x + glyph.originX(scale: scale)
                left = min(left, origin + glyph.outline.boundingRect.minX * scale)
                right = max(right, origin + max(glyph.advance, glyph.outline.boundingRect.maxX) * scale)
            }
            return left...right
        }

        func placed(at x: Double, verticalOffset: Double = 0) -> Self {
            .init(cancellation: cancellation, x: x, glyphs: glyphs, width: width,
                fontScale: fontScale, verticalOffset: verticalOffset, argb: argb, dimensions: dimensions)
        }

        /// A written y position belongs to the group, not each accidental.
        /// Anchor the group at the first visible accidental's baseline and
        /// preserve the relative pitch positions of its remaining glyphs.
        func verticalOffset(for position: GrandStaffWrittenPosition?) -> Double {
            guard let position, let first = glyphs.first else { return 0 }
            let baseline = dimensions.baseline(first.staffStep)
            return position.y(automatic: baseline, origin: dimensions.height) - baseline
        }

        static func make(signature: ScoreKeySignature, cancellation: Bool = false,
                         selectedIndices: [Int]? = nil, clef: GrandStaffClefPlacement,
                         appearance: [String: String]? = nil,
                         dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
                         metrics: GrandStaffEngravingMetrics = .init()) -> Self {
            let attributes = appearance ?? signature.attributes
            let fontScale = metrics.musicFontRatio(attributes["font-size"]) * dimensions.inkScale
            let alterations = signature.alterations
            let traditional = signature.fifths != nil
            var glyphs: [Glyph] = []
            var cursor = 0.0
            for index in selectedIndices ?? Array(alterations.indices) {
                let element = alterations[index]
                let sharps = element.alter >= 0
                let steps = ScoreKeySignature.traditionalSteps(sharps: sharps)
                guard let pitchIndex = steps.firstIndex(of: element.step) else { continue }
                let defaultStep = clef.traditionalKeySteps(sharps: sharps)[pitchIndex]
                let octave = signature.octaves.last { $0.number == index + 1 && (0...9).contains($0.octave) }
                let step = octave.map { clef.staffStep(step: element.step, octave: $0.octave) } ?? defaultStep
                let written: ScoreWrittenAccidental? = cancellation ? .standard(.natural) :
                    .init(sourceToken: element.accidentalToken, alter: element.alter, smuflName: element.smuflName)
                guard let written, let ink = GrandStaffAccidentalInk(written, enclosures: [], metrics: metrics)
                else { continue }
                let x: Double
                if traditional {
                    x = Double(glyphs.count) * traditionalStride * fontScale
                } else {
                    // Mixed glyphs may have very different ink widths. Reserve
                    // the same measured centered bounds used by note accidentals.
                    let left = max(0, -ink.bounds.minX) * fontScale
                    let right = max(0, ink.bounds.maxX) * fontScale
                    x = cursor + left
                    cursor += max(traditionalStride * fontScale,
                        left + right + metrics.accidentalColumnGap)
                }
                let outline = GrandStaffWrittenTextInk.measure(ink.glyph, attributes: [:],
                    musicFont: true, referenceEmStaffSpaces: 4)
                glyphs.append(.init(sourceIndex: index, ink: ink, outline: Path(outline.path), advance: outline.advance,
                    staffStep: step, x: x,
                    centeredOnAdvance: !traditional, measuresExtraInk: !traditional || step != defaultStep))
            }
            return .init(cancellation: cancellation, x: 0, glyphs: glyphs,
                width: traditional ? Double(glyphs.count) * traditionalStride * fontScale : cursor,
                fontScale: fontScale, verticalOffset: 0,
                argb: GrandStaffWrittenColor.argb(attributes["color"]), dimensions: dimensions)
        }

        /// Traditional default placements retain their established geometry;
        /// displaced symbols and mixed key glyphs contribute their actual ink.
        func additionalInkStaffSteps(scale: Double) -> [Int] {
            var steps: [Int] = []
            let glyphScale = scale * fontScale
            for glyph in glyphs where glyph.measuresExtraInk || fontScale != 1 || verticalOffset != 0 || dimensions != .standard {
                let center = dimensions.baseline(glyph.staffStep) + verticalOffset
                steps += dimensions.staffSteps(lower: center + glyph.outline.boundingRect.minY * glyphScale,
                                              upper: center + glyph.outline.boundingRect.maxY * glyphScale)
            }
            return steps
        }
    }

    let inline: [Run]
    let beforeBarline: Run?
    let advance: Double

    var inlineMinX: Double? { inline.map { $0.horizontalBounds(scale: 0.82).lowerBound }.min() }
    var inlineMaxX: Double? { inline.map { $0.horizontalBounds(scale: 0.82).upperBound }.max() }

    static func make(
        signature: ScoreKeySignature?, previous: ScoreKeySignature?,
        cancellation: ScoreKeyCancellation?, clef: GrandStaffClefPlacement,
        precedingClef: GrandStaffClefPlacement? = nil, origin: Double,
        barlineExtent: Double?,
        dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
        metrics: GrandStaffEngravingMetrics = .init()
    ) -> Self {
        guard let signature, signature.isPrintObjectVisible else {
            return .init(inline: [], beforeBarline: nil, advance: 0)
        }
        // Explicit cancel describes an old traditional signature. Otherwise
        // returning to a key without accidentals implicitly cancels the old key.
        let cancelledKey: ScoreKeySignature?
        if let cancellation {
            let inherited = previous?.fifths == cancellation.fifths ? previous?.octaves ?? [] : []
            cancelledKey = .init(fifths: cancellation.fifths, octaves: inherited + cancellation.octaves)
        } else {
            cancelledKey = signature.alterations.isEmpty ? previous : nil
        }
        let position = GrandStaffWrittenPosition(signature.attributes)
        let location = cancellation?.locationToken
        let isBeforeBarline = location == "before-barline" && barlineExtent != nil
        let cancelledRun = cancelledKey.map { key in
            let alterations = key.alterations
            let indices = alterations.indices.filter {
                let element = alterations[$0]
                return element.alter != 0 && signature.alteration(forStep: element.step) != element.alter
            }
            return Run.make(signature: key, cancellation: true, selectedIndices: indices,
                clef: isBeforeBarline ? precedingClef ?? clef : clef,
                appearance: signature.attributes, dimensions: dimensions, metrics: metrics)
        }
        var beforeBarline: Run?
        var inline: [Run] = []
        var x = position?.x(automatic: origin, origin: 0) ?? origin

        func append(_ run: Run?) {
            guard let run, !run.glyphs.isEmpty else { return }
            if !inline.isEmpty { x += 0.3 }
            inline.append(run.placed(at: x))
            x += run.width
        }

        if isBeforeBarline, let extent = barlineExtent,
           let run = cancelledRun, !run.glyphs.isEmpty {
            let anchor = -extent - run.width - 0.3
            beforeBarline = run.placed(
                at: position?.x(automatic: anchor, origin: anchor) ?? anchor,
                verticalOffset: run.verticalOffset(for: position))
        } else if location != "right" {
            append(cancelledRun)
        }
        append(Run.make(signature: signature, clef: clef, dimensions: dimensions, metrics: metrics))
        if location == "right" { append(cancelledRun) }
        let verticalOffset = inline.first?.verticalOffset(for: position) ?? 0
        inline = inline.map { $0.placed(at: $0.x, verticalOffset: verticalOffset) }
        let advance = inline.isEmpty ? 0 : max(0, x + 0.4 - origin)
        return .init(inline: inline, beforeBarline: beforeBarline, advance: advance)
    }
}
