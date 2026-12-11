import MusicCore
@testable import PianoNotation
import Testing

@Test(arguments: [-7, -2, 0, 2, 7, Int.min, Int.max])
func traditionalKeyLayoutKeepsExplicitCancellationOrderAndBounds(fifths: Int) {
    let signature = ScoreKeySignature(fifths: fifths)
    let previous = ScoreKeySignature(fifths: 3)
    let left = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: -2, locationToken: "left"), origin: -1, barlineExtent: 0.6)
    let right = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: -2, locationToken: "right"), origin: -1, barlineExtent: 0.6)
    let before = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: -2, locationToken: "before-barline"), origin: -1, barlineExtent: 0.6)
    let midMeasure = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: -2, locationToken: "before-barline"), origin: -1, barlineExtent: nil)
    #expect(left.inline.first?.cancellation == true)
    #expect(right.inline.last?.cancellation == true)
    #expect(left.inline.count == (fifths == 0 ? 1 : 2))
    #expect(right.inline.count == left.inline.count)
    #expect(before.inline.count == (fifths == 0 ? 0 : 1))
    #expect(before.beforeBarline?.fifths == -2)
    #expect(before.beforeBarline?.cancellation == true)
    if let run = before.beforeBarline { #expect(abs(run.x + run.width + 0.9) < 1e-8) }
    #expect(midMeasure == left)
    let zero = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: 0), origin: -1, barlineExtent: 0.6)
    #expect(zero.inline.allSatisfy { !$0.cancellation })
    #expect(zero.inline.count == (fifths == 0 ? 0 : 1))
    #expect(zero.advance.isFinite)
    let hidden = GrandStaffKeyLayout.make(signature: .init(fifths: fifths, attributes: ["print-object": "no"]),
        previous: previous, cancellation: .init(fifths: -2, locationToken: "before-barline"),
        origin: -1, barlineExtent: 0.6)
    #expect(hidden.inline.isEmpty && hidden.beforeBarline == nil && hidden.advance == 0)
}
