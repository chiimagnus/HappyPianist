import MusicCore

/// Traditional key signature runs share the same ordering and horizontal
/// advance between preparation and rendering. A cancellation before a barline
/// has a different coordinate origin from the new key.
struct GrandStaffKeyLayout: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        let fifths: Int
        let cancellation: Bool
        let x: Double
        let firstIndex: Int
        let clef: GrandStaffClefPlacement
        let octaves: [ScoreKeyOctave]

        init(fifths: Int, cancellation: Bool, x: Double, firstIndex: Int,
             clef: GrandStaffClefPlacement, octaves: [ScoreKeyOctave] = []) {
            self.fifths = fifths
            self.cancellation = cancellation
            self.x = x
            self.firstIndex = firstIndex
            self.clef = clef
            self.octaves = octaves
        }

        static let stride = 0.78

        var indices: Range<Int> { firstIndex..<Self.count(fifths) }
        var width: Double { Double(indices.count) * Self.stride }
        var glyphToken: GrandStaffGlyphToken {
            cancellation ? .accidentalNatural : (fifths > 0 ? .accidentalSharp : .accidentalFlat)
        }

        static func count(_ fifths: Int) -> Int {
            abs(min(7, max(-7, fifths)))
        }

        var staffSteps: [Int] {
            let defaults = clef.traditionalKeySteps(sharps: fifths > 0)
            let pitches = fifths > 0 ? ["F", "C", "G", "D", "A", "E", "B"] : ["B", "E", "A", "D", "G", "C", "F"]
            return indices.map { index in
                guard let octave = octaves.last(where: { $0.number == index + 1 && (0...9).contains($0.octave) })
                else { return defaults[index] }
                return clef.staffStep(step: pitches[index], octave: octave.octave)
            }
        }

        /// Only explicit displacements extend the ordinary canvas geometry.
        /// A redundant override at the default pitch is visually equivalent.
        func displacedInkStaffSteps(scale: Double) -> [Int] {
            guard !octaves.isEmpty, let bounds = GrandStaffEngravingMetrics().bounds(for: glyphToken)
            else { return [] }
            let defaults = clef.traditionalKeySteps(sharps: fifths > 0)
            return zip(indices, staffSteps).flatMap { index, step -> [Int] in
                guard step != defaults[index] else { return [] }
                return [Int((Double(step) + 2 * bounds.minY * scale).rounded(.down)),
                        Int((Double(step) + 2 * bounds.maxY * scale).rounded(.up))]
            }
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
        let fifths = signature.fifths
        // MusicXML requires cancellation when returning to a key without
        // accidentals; other transitions use the written cancel declaration.
        let cancelled = cancellation?.fifths ?? (fifths == 0 ? previous?.fifths ?? 0 : 0)
        let oldCount = Run.count(cancelled)
        let newCount = Run.count(fifths)
        let sameDirection = (cancelled > 0 && fifths > 0) || (cancelled < 0 && fifths < 0)
        let sharedCount = sameDirection ? min(oldCount, newCount) : 0
        let cancellationCount = oldCount - sharedCount
        let inheritedOctaves = previous?.fifths == cancelled ? previous?.octaves ?? [] : []
        let cancelledOctaves = inheritedOctaves + (cancellation?.octaves ?? [])
        let location = cancellation?.locationToken
        var beforeBarline: Run?
        var inline: [Run] = []
        var x = origin

        func append(_ value: Int, cancellation: Bool, firstIndex: Int = 0) {
            guard firstIndex < Run.count(value) else { return }
            if !inline.isEmpty { x += 0.3 }
            let run = Run(fifths: value, cancellation: cancellation, x: x, firstIndex: firstIndex,
                clef: clef, octaves: cancellation ? cancelledOctaves : signature.octaves)
            inline.append(run)
            x += run.width
        }

        if location == "before-barline", let barlineExtent, cancellationCount > 0 {
            beforeBarline = .init(fifths: cancelled, cancellation: true,
                x: -barlineExtent - Double(cancellationCount) * Run.stride - 0.3,
                firstIndex: sharedCount, clef: precedingClef ?? clef, octaves: cancelledOctaves)
        } else if location != "right" {
            append(cancelled, cancellation: true, firstIndex: sharedCount)
        }
        append(fifths, cancellation: false)
        if location == "right" {
            append(cancelled, cancellation: true, firstIndex: sharedCount)
        }
        if !inline.isEmpty { x += 0.4 }
        return .init(inline: inline, beforeBarline: beforeBarline, advance: x - origin)
    }
}
