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

        static let stride = 0.78

        var indices: Range<Int> { firstIndex..<Self.count(fifths) }
        var width: Double { Double(indices.count) * Self.stride }
        var glyphToken: GrandStaffGlyphToken {
            cancellation ? .accidentalNatural : (fifths > 0 ? .accidentalSharp : .accidentalFlat)
        }

        static func count(_ fifths: Int) -> Int {
            abs(min(7, max(-7, fifths)))
        }

        func staffSteps(staffNumber: Int) -> [Int] {
            let steps: [Int]
            if staffNumber >= 2 {
                steps = fifths > 0 ? [6, 3, 7, 4, 8, 5, 9] : [2, 5, 1, 4, 0, 3, -1]
            } else {
                steps = fifths > 0 ? [8, 5, 2, 6, 3, 7, 4] : [4, 7, 3, 6, 2, 5, 8]
            }
            return Array(steps[indices])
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
        cancellation: ScoreKeyCancellation?, origin: Double,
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
        let location = cancellation?.locationToken
        var beforeBarline: Run?
        var inline: [Run] = []
        var x = origin

        func append(_ value: Int, cancellation: Bool, firstIndex: Int = 0) {
            guard firstIndex < Run.count(value) else { return }
            if !inline.isEmpty { x += 0.3 }
            let run = Run(fifths: value, cancellation: cancellation, x: x, firstIndex: firstIndex)
            inline.append(run)
            x += run.width
        }

        if location == "before-barline", let barlineExtent, cancellationCount > 0 {
            beforeBarline = .init(fifths: cancelled, cancellation: true,
                x: -barlineExtent - Double(cancellationCount) * Run.stride - 0.3,
                firstIndex: sharedCount)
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
