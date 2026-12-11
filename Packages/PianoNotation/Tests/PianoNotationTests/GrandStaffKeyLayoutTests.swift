import MusicCore
@testable import PianoNotation
import Testing

private let treblePlacement = GrandStaffClefPlacement(signToken: "G", line: 2, staffNumber: 1)
private let bassPlacement = GrandStaffClefPlacement(signToken: "F", line: 4, staffNumber: 2)

@Test(arguments: [-7, -2, 0, 2, 7, Int.min, Int.max])
func traditionalKeyLayoutKeepsExplicitCancellationOrderAndBounds(fifths: Int) {
    let signature = ScoreKeySignature(fifths: fifths)
    let previous = ScoreKeySignature(fifths: 3)
    let cancelled = fifths < 0 ? 2 : -2
    let left = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "left"), clef: treblePlacement, origin: -1, barlineExtent: 0.6)
    let right = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "right"), clef: treblePlacement, origin: -1, barlineExtent: 0.6)
    let before = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "before-barline"), clef: treblePlacement, origin: -1, barlineExtent: 0.6)
    let midMeasure = GrandStaffKeyLayout.make(signature: signature, previous: previous,
        cancellation: .init(fifths: cancelled, locationToken: "before-barline"), clef: treblePlacement, origin: -1, barlineExtent: nil)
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
        cancellation: .init(fifths: 0), clef: treblePlacement, origin: -1, barlineExtent: 0.6)
    #expect(zero.inline.allSatisfy { !$0.cancellation })
    #expect(zero.inline.count == (fifths == 0 ? 0 : 1))
    #expect(zero.advance.isFinite)
    let hidden = GrandStaffKeyLayout.make(signature: .init(fifths: fifths, attributes: ["print-object": "no"]),
        previous: previous, cancellation: .init(fifths: cancelled, locationToken: "before-barline"),
        clef: treblePlacement, origin: -1, barlineExtent: 0.6)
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
                clef: treblePlacement, origin: -1, barlineExtent: 0.6)
            let cancellation = layout.beforeBarline ?? layout.inline.first(where: \.cancellation)
            #expect(abs((cancellation?.width ?? 0) - Double(expectedCount) * 0.78) < 1e-8,
                "old=\(old), new=\(new), location=\(location)")
            #expect((cancellation != nil) == (expectedCount > 0))
            if let cancellation {
                #expect(cancellation.indices == common..<abs(old))
                #expect(cancellation.glyphToken == .accidentalNatural)
                let upper = old > 0 ? [8, 5, 9, 6, 3, 7, 4] : [4, 7, 3, 6, 2, 5, 1]
                let lower = old > 0 ? [6, 3, 7, 4, 1, 5, 2] : [2, 5, 1, 4, 0, 3, -1]
                #expect(cancellation.staffSteps == Array(upper[common..<abs(old)]))
                let bass = GrandStaffKeyLayout.make(signature: .init(fifths: new),
                    previous: .init(fifths: old), cancellation: .init(fifths: old, locationToken: location),
                    clef: bassPlacement, origin: -1, barlineExtent: 0.6)
                let bassCancellation = bass.beforeBarline ?? bass.inline.first(where: \.cancellation)
                #expect(bassCancellation?.staffSteps == Array(lower[common..<abs(old)]))
            }
            let newKey = layout.inline.first { !$0.cancellation }
            #expect(newKey?.indices.count ?? 0 == abs(new))
            if let newKey {
                #expect(newKey.glyphToken == (new > 0 ? .accidentalSharp : .accidentalFlat))
            }
        }
        let implicit = GrandStaffKeyLayout.make(signature: .init(fifths: new),
            previous: .init(fifths: old), cancellation: nil, clef: treblePlacement, origin: -1, barlineExtent: 0.6)
        let expectedCount = new == 0 ? abs(old) : 0
        let cancelled = implicit.inline.first(where: \.cancellation)
        #expect(abs((cancelled?.width ?? 0) - Double(expectedCount) * 0.78) < 1e-8,
            "implicit old=\(old), new=\(new)")
    }
}

@Test(arguments: ["G", "F", "C"])
func allTraditionalClefsPreserveWrittenAccidentalPitchClasses(sign: String) {
    // Reference pitch classes: G, F, C. MusicXML clef line counts from bottom.
    let reference = ["G": 4, "F": 3, "C": 0][sign]!
    for line in 1...5 {
        let bottom = (reference - 2 * (line - 1) + 14) % 7
        for fifths in -7...7 {
            let clef = GrandStaffClefPlacement(signToken: sign, line: line, staffNumber: 1)
            let run = GrandStaffKeyLayout.Run(fifths: fifths, cancellation: false, x: 0, firstIndex: 0, clef: clef)
            let expected = fifths > 0 ? [3, 0, 4, 1, 5, 2, 6] : [6, 2, 5, 1, 4, 0, 3]
            #expect(run.staffSteps.map { (bottom + $0 + 14) % 7 } == Array(expected.prefix(abs(fifths))))
            #expect(run.staffSteps.allSatisfy { (-1...9).contains($0) })
            // Swapping the same clef to the other staff cannot change its written coordinates.
            let lower = GrandStaffClefPlacement(signToken: sign, line: line, staffNumber: 2)
            #expect(clef == lower)
        }
    }
}

@Test
func headerKeyUsesActualClefAndSharesDefaultPlacementWithNotes() {
    let context = GrandStaffNotationContext(trebleClefSignToken: "F", trebleClefLine: 4,
        bassClefSignToken: "G", bassClefLine: 2,
        keySignatures: [1: .init(fifths: 7), 2: .init(fifths: -7)])
    #expect(context.keyRun(staffNumber: 1)?.staffSteps == [6, 3, 7, 4, 1, 5, 2])
    #expect(context.keyRun(staffNumber: 2)?.staffSteps == [4, 7, 3, 6, 2, 5, 1])
    #expect(treblePlacement.staffStep(step: "E", octave: 4) == 0)
    #expect(bassPlacement.staffStep(step: "G", octave: 2) == 0)
    #expect(GrandStaffClefPlacement(signToken: "F", line: nil, staffNumber: 1) == bassPlacement)
    #expect(GrandStaffClefPlacement(signToken: "G", line: nil, staffNumber: 2) == treblePlacement)
}
