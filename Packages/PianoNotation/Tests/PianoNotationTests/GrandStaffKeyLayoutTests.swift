import CoreGraphics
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
    #expect(before.beforeBarline?.glyphs.map(\.sourceIndex) == Array(0..<abs(cancelled)))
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
                #expect(cancellation.glyphs.map(\.sourceIndex) == Array(common..<abs(old)))
                #expect(cancellation.glyphs.allSatisfy { $0.ink.glyphName == GrandStaffGlyphToken.accidentalNatural.rawValue })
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
            #expect(newKey?.glyphs.count ?? 0 == abs(new))
            if let newKey {
                let token: GrandStaffGlyphToken = new > 0 ? .accidentalSharp : .accidentalFlat
                #expect(newKey.glyphs.allSatisfy { $0.ink.glyphName == token.rawValue })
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
            let run = GrandStaffKeyLayout.Run.make(signature: .init(fifths: fifths), clef: clef)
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

@Test(arguments: ["G", "F", "C"])
func explicitKeyOctavesApplyToNumberedGlyphsAcrossAllTraditionalClefs(sign: String) {
    for line in 1...5 {
        let clef = GrandStaffClefPlacement(signToken: sign, line: line, staffNumber: 1)
        for fifths in [-7, 7] {
            let pitches = fifths > 0 ? ["F", "C", "G", "D", "A", "E", "B"] : ["B", "E", "A", "D", "G", "C", "F"]
            let defaults = clef.traditionalKeySteps(sharps: fifths > 0)
            for number in 1...7 {
                for octave in 0...9 {
                    let run = GrandStaffKeyLayout.Run.make(signature: .init(fifths: fifths,
                        octaves: [.init(number: number, octave: octave)]), clef: clef)
                    var expected = defaults
                    expected[number - 1] = clef.staffStep(step: pitches[number - 1], octave: octave)
                    #expect(run.staffSteps == expected)
                    #expect(run.width == 7 * GrandStaffKeyLayout.Run.traditionalStride)
                    #expect(run.additionalInkStaffSteps(scale: 1).isEmpty == (expected == defaults))
                }
            }
        }
    }
}

@Test(arguments: ["left", "right", "before-barline"])
func numberedCancellationOctavesOverrideInheritedOctavesWithoutReindexing(location: String) throws {
    let prior = ScoreKeySignature(fifths: 3, octaves: [
        .init(number: 2, octave: 4), .init(number: 3, octave: 6)
    ])
    let new = ScoreKeySignature(fifths: 1, octaves: [.init(number: 1, octave: 4)])
    let layout = GrandStaffKeyLayout.make(signature: new, previous: prior,
        cancellation: .init(fifths: 3, locationToken: location, octaves: [.init(number: 3, octave: 4, cancelToken: "yes")]),
        clef: treblePlacement, precedingClef: bassPlacement, origin: -1, barlineExtent: 0.6)
    let cancellation = try #require(layout.beforeBarline ?? layout.inline.first(where: \.cancellation))
    #expect(cancellation.glyphs.map(\.sourceIndex) == [1, 2])
    #expect(cancellation.staffSteps == (location == "before-barline" ? [10, 14] : [-2, 2]))
    #expect(layout.inline.first { !$0.cancellation }?.staffSteps == [1])
    let implicit = GrandStaffKeyLayout.make(signature: .init(fifths: 0), previous: prior,
        cancellation: nil, clef: treblePlacement, origin: -1, barlineExtent: nil)
    #expect(implicit.inline.first?.staffSteps == [8, -2, 16])
    let invalid = GrandStaffKeyLayout.Run.make(signature: .init(fifths: 3,
        octaves: [.init(number: 0, octave: 4), .init(number: Int.max, octave: 4),
            .init(number: 1, octave: Int.min), .init(number: 1, octave: 4), .init(number: 1, octave: 5)]),
        clef: treblePlacement)
    #expect(invalid.staffSteps == [8, 5, 9])
    #expect(invalid.additionalInkStaffSteps(scale: 1).isEmpty)
}

@Test(arguments: [0, 9])
func extremeExplicitHeaderKeyOctavesReserveTheirVerticalInk(octave: Int) throws {
    for fifths in [-7, 7] {
        for width in [480, 800, 1600] {
            for lineSpacing in [8, 14, 22] {
                let key = ScoreKeySignature(fifths: fifths,
                    octaves: (1...7).map { .init(number: $0, octave: octave) })
                let context = GrandStaffNotationContext(keySignatures: [1: key, 2: key])
                let layout = GrandStaffNotationViewportLayoutService().makeLayout(
                    size: CGSize(width: width, height: 320), lineSpacing: CGFloat(lineSpacing),
                    items: [], context: context)
                for staff in [1, 2] {
                    let run = try #require(context.keyRun(staffNumber: staff))
                    let steps = run.additionalInkStaffSteps(scale: 1)
                    #expect(steps.count == 14)
                    for step in steps {
                        let y = layout.yPosition(staffStep: step, staffNumber: staff) + layout.canvasYOffset
                        #expect(y >= 0 && y <= layout.requiredHeight)
                    }
                }
            }
        }
    }
}


@Test
func nonTraditionalKeysUseTheSharedAccidentalCatalogAndMeasuredMixedGlyphWidths() throws {
    try PianoNotationFont.register()
    let kinds = ScoreAccidentalKind.allCases.filter { $0 != .unsupported }
    let alterations = kinds.map {
        ScoreKeyAlteration(step: "F", alter: 1, accidentalToken: $0.rawValue)
    } + [.init(step: "C", alter: 0.5, accidentalToken: "other", smuflName: "accSagittal5CommaUp")]
    let run = GrandStaffKeyLayout.Run.make(signature: .init(alterations: alterations), clef: treblePlacement)
    #expect(run.glyphs.count == alterations.count)
    #expect(run.glyphs.map(\.sourceIndex) == Array(alterations.indices))
    #expect(run.glyphs.map(\.ink.glyphName) == kinds.compactMap { $0.glyphToken?.rawValue } + ["accSagittal5CommaUp"])
    #expect(run.glyphs.allSatisfy { $0.centeredOnAdvance })
    for pair in zip(run.glyphs, run.glyphs.dropFirst()) {
        #expect(pair.0.x + pair.0.ink.bounds.maxX <= pair.1.x + pair.1.ink.bounds.minX)
    }
    if let last = run.glyphs.last {
        #expect(last.x + last.ink.bounds.maxX <= run.width)
    }

    let mixed = ScoreKeySignature(alterations: [
        .init(step: "F", alter: 1), .init(step: "C", alter: 0.5, accidentalToken: "other", smuflName: "not-a-smufl-glyph"),
        .init(step: "B", alter: -1), .init(step: "D", alter: 2)
    ], octaves: [.init(number: 3, octave: 6)])
    let visible = GrandStaffKeyLayout.Run.make(signature: mixed, clef: treblePlacement)
    #expect(visible.glyphs.map(\.sourceIndex) == [0, 2, 3])
    #expect(visible.staffSteps == [8, 18, 6])
    #expect(visible.additionalInkStaffSteps(scale: 1).count == 6)
    #expect(mixed.alterations.count == 4)

    let reset = GrandStaffKeyLayout.make(signature: .init(alterations: []), previous: mixed,
        cancellation: nil, clef: treblePlacement, origin: 0, barlineExtent: nil)
    let cancelled = try #require(reset.inline.first)
    #expect(cancelled.cancellation)
    #expect(cancelled.glyphs.map(\.sourceIndex) == [0, 1, 2, 3])
    #expect(cancelled.glyphs.allSatisfy { $0.ink.glyphName == GrandStaffGlyphToken.accidentalNatural.rawValue })
}
