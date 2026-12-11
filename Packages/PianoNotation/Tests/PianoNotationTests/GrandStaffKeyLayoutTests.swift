import MusicCore
@testable import PianoNotation
import Testing

@Test(arguments: [-7, -2, 0, 2, 7, Int.min, Int.max])
func traditionalKeyLayoutKeepsExplicitCancellationOrderAndBounds(fifths: Int) {
    let signature = ScoreKeySignature(fifths: fifths)
    let previous = ScoreKeySignature(fifths: 3)
    let cancelled = fifths < 0 ? 2 : -2
    let left = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "left"), origin: -1, barlineExtent: 0.6)
    let right = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "right"), origin: -1, barlineExtent: 0.6)
    let before = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "before-barline"), origin: -1, barlineExtent: 0.6)
    let midMeasure = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "before-barline"), origin: -1, barlineExtent: nil)
    #expect(left.inline.first?.cancellation == true)
    #expect(right.inline.last?.cancellation == true)
    #expect(left.inline.count == (fifths == 0 ? 1 : 2))
    #expect(right.inline.count == left.inline.count)
    #expect(before.inline.count == (fifths == 0 ? 0 : 1))
    #expect(before.beforeBarline?.fifths == cancelled)
    #expect(before.beforeBarline?.cancellation == true)
    if let run = before.beforeBarline { #expect(abs(run.x + run.width + 0.9) < 1e-8) }
    #expect(midMeasure == left)
    let zero = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: 0), origin: -1, barlineExtent: 0.6)
    #expect(zero.inline.allSatisfy { !$0.cancellation })
    #expect(zero.inline.count == (fifths == 0 ? 0 : 1))
    #expect(zero.advance.isFinite)
    let hidden = GrandStaffKeyLayout.make(signature: .init(fifths: fifths, attributes: ["print-object": "no"]),
        previous: previous, cancellation: .init(fifths: cancelled, locationToken: "before-barline"),
        origin: -1, barlineExtent: 0.6)
    #expect(hidden.inline.isEmpty && hidden.beforeBarline == nil && hidden.advance == 0)
}

@Test(arguments: [-7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7])
func traditionalKeyCancelsOnlyAccidentalsThatCeaseToApply(old: Int) {
    for new in -7...7 {
        for location in ["left", "right", "before-barline"] {
            let sameDirection = old * new > 0
            let common = sameDirection ? min(abs(old), abs(new)) : 0
            let expectedCount = abs(old) - common
            let layout = GrandStaffKeyLayout.make(signature: .init(fifths: new),
                previous: .init(fifths: old), cancellation: .init(fifths: old, locationToken: location),
                origin: -1, barlineExtent: 0.6)
            let cancellation = layout.beforeBarline ?? layout.inline.first(where: \.cancellation)
            #expect(abs((cancellation?.width ?? 0) - Double(expectedCount) * 0.78) < 1e-8,
                "old=\(old), new=\(new), location=\(location)")
            #expect((cancellation != nil) == (expectedCount > 0))
            if let cancellation {
                #expect(cancellation.indices == common..<abs(old))
                #expect(cancellation.glyphToken == .accidentalNatural)
                let upper = old > 0 ? [8, 5, 2, 6, 3, 7, 4] : [4, 7, 3, 6, 2, 5, 8]
                let lower = old > 0 ? [6, 3, 7, 4, 8, 5, 9] : [2, 5, 1, 4, 0, 3, -1]
                #expect(cancellation.staffSteps(staffNumber: 1) == Array(upper[common..<abs(old)]))
                #expect(cancellation.staffSteps(staffNumber: 2) == Array(lower[common..<abs(old)]))
            }
            let newKey = layout.inline.first { !$0.cancellation }
            #expect(newKey?.indices.count ?? 0 == abs(new))
            if let newKey {
                #expect(newKey.glyphToken == (new > 0 ? .accidentalSharp : .accidentalFlat))
            }
        }
        let implicit = GrandStaffKeyLayout.make(signature: .init(fifths: new),
            previous: .init(fifths: old), cancellation: nil, origin: -1, barlineExtent: 0.6)
        let expectedCount = new == 0 ? abs(old) : 0
        let cancelled = implicit.inline.first(where: \.cancellation)
        #expect(abs((cancelled?.width ?? 0) - Double(expectedCount) * 0.78) < 1e-8,
            "implicit old=\(old), new=\(new)")
    }
}
