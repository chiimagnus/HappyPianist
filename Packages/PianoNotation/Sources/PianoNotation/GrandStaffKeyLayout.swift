import MusicCore

/// A key's ordered glyph placements are shared by fixed headers and changes
/// within the score. A cancellation before a barline uses its own origin.
struct GrandStaffKeyLayout: Equatable, Sendable {
    struct Glyph: Equatable, Sendable {
        let sourceIndex: Int
        let ink: GrandStaffAccidentalInk
        let staffStep: Int
        let x: Double
        let centeredOnAdvance: Bool
        let measuresExtraInk: Bool
    }

    struct Run: Equatable, Sendable {
        let cancellation: Bool
        let x: Double
        let glyphs: [Glyph]
        let width: Double

        static let traditionalStride = 0.78

        var staffSteps: [Int] { glyphs.map(\.staffStep) }

        func placed(at x: Double) -> Self {
            .init(cancellation: cancellation, x: x, glyphs: glyphs, width: width)
        }

        static func make(signature: ScoreKeySignature, cancellation: Bool = false,
                         selectedIndices: [Int]? = nil, clef: GrandStaffClefPlacement) -> Self {
            let alterations = signature.alterations
            let traditional = signature.fifths != nil
            let metrics = GrandStaffEngravingMetrics()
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
                    x = Double(glyphs.count) * traditionalStride
                } else {
                    // Mixed glyphs may have very different ink widths. Reserve
                    // the same measured centered bounds used by note accidentals.
                    let left = max(0, -ink.bounds.minX)
                    let right = max(0, ink.bounds.maxX)
                    x = cursor + left
                    cursor += max(traditionalStride, left + right + metrics.accidentalColumnGap)
                }
                glyphs.append(.init(sourceIndex: index, ink: ink, staffStep: step, x: x,
                    centeredOnAdvance: !traditional, measuresExtraInk: !traditional || step != defaultStep))
            }
            return .init(cancellation: cancellation, x: 0, glyphs: glyphs,
                width: traditional ? Double(glyphs.count) * traditionalStride : cursor)
        }

        /// Traditional default placements retain their established geometry;
        /// displaced symbols and mixed key glyphs contribute their actual ink.
        func additionalInkStaffSteps(scale: Double) -> [Int] {
            var steps: [Int] = []
            for glyph in glyphs where glyph.measuresExtraInk {
                let center = Double(glyph.staffStep)
                let lower = center + 2 * glyph.ink.bounds.minY * scale
                let upper = center + 2 * glyph.ink.bounds.maxY * scale
                steps.append(Int(lower.rounded(.down)))
                steps.append(Int(upper.rounded(.up)))
            }
            return steps
        }
    }

    let inline: [Run]
    let beforeBarline: Run?
    let advance: Double

    var inlineWidth: Double {
        guard let first = inline.first, let last = inline.last else { return 0 }
        return last.x + last.width - first.x
    }

    static func make(
        signature: ScoreKeySignature?, previous: ScoreKeySignature?,
        cancellation: ScoreKeyCancellation?, clef: GrandStaffClefPlacement,
        precedingClef: GrandStaffClefPlacement? = nil, origin: Double,
        barlineExtent: Double?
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
        let location = cancellation?.locationToken
        let isBeforeBarline = location == "before-barline" && barlineExtent != nil
        let cancelledRun = cancelledKey.map { key in
            let alterations = key.alterations
            let indices = alterations.indices.filter {
                let element = alterations[$0]
                return element.alter != 0 && signature.alteration(forStep: element.step) != element.alter
            }
            return Run.make(signature: key, cancellation: true, selectedIndices: indices,
                clef: isBeforeBarline ? precedingClef ?? clef : clef)
        }
        var beforeBarline: Run?
        var inline: [Run] = []
        var x = origin

        func append(_ run: Run?) {
            guard let run, !run.glyphs.isEmpty else { return }
            if !inline.isEmpty { x += 0.3 }
            inline.append(run.placed(at: x))
            x += run.width
        }

        if isBeforeBarline, let extent = barlineExtent,
           let run = cancelledRun, !run.glyphs.isEmpty {
            beforeBarline = run.placed(at: -extent - run.width - 0.3)
        } else if location != "right" {
            append(cancelledRun)
        }
        append(Run.make(signature: signature, clef: clef))
        if location == "right" { append(cancelledRun) }
        if !inline.isEmpty { x += 0.4 }
        return .init(inline: inline, beforeBarline: beforeBarline, advance: x - origin)
    }
}
