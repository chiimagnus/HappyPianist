import MusicCore
@testable import PianoNotation
import Testing

@Test
func notationContextFollowsPreparedAttributesAtTheirExactBoundary() {
    let scope = ScoreEventScope(partID: "P1", staff: nil, voice: nil)
    let treble = ScoreEventScope(partID: "P1", staff: 1, voice: nil)
    let bass = ScoreEventScope(partID: "P1", staff: 2, voice: nil)
    let timeline = ScoreAttributeTimeline(
        timeSignatureEvents: [
            .init(tick: 0, beats: 4, beatType: 4, scope: scope),
            .init(tick: 480, beats: 6, beatType: 8, scope: scope)
        ],
        keySignatureEvents: [
            .init(tick: 0, fifths: 2, modeToken: nil, scope: scope),
            .init(tick: 480, fifths: -3, modeToken: nil, scope: scope)
        ],
        clefEvents: [
            .init(tick: 0, signToken: "G", line: 2, octaveChange: nil, numberToken: "1", scope: treble),
            .init(tick: 0, signToken: "F", line: 4, octaveChange: nil, numberToken: "2", scope: bass),
            .init(tick: 480, signToken: "C", line: 3, octaveChange: nil, numberToken: "1", scope: treble),
            .init(tick: 480, signToken: "G", line: 2, octaveChange: nil, numberToken: "2", scope: bass)
        ], displayStaffScopes: [1: treble, 2: bass])
    for tick in [0, 479, 480, 481] {
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let changed = tick >= 480
        #expect(context.trebleClefGlyphToken == (changed ? .cClef : .gClef))
        #expect(context.trebleClef?.line == (changed ? 3 : 2))
        #expect(context.bassClefGlyphToken == (changed ? .gClef : .fClef))
        #expect(context.bassClef?.line == (changed ? 2 : 4))
        #expect(context.keySignatures.compactMapValues(\.fifths) == [1: changed ? -3 : 2, 2: changed ? -3 : 2])
        #expect(context.meters[1]?.displayText == (changed ? "6/8" : "4/4"))
    }
}

@Test(arguments: [Int.min, -7, -1, 0, 1, 7, Int.max])
func notationContextPreservesRawKeyFactsOnBothStaves(fifths: Int) {
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [
        .init(tick: 0, fifths: fifths, modeToken: nil,
              scope: .init(partID: "P1", staff: nil, voice: nil))
    ], clefEvents: [], displayStaffScopes: [1: .init(partID: "P1", staff: 1, voice: nil),
        2: .init(partID: "P1", staff: 2, voice: nil)])
    let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
    #expect(context.keySignatures.compactMapValues(\.fifths) == [1: fifths, 2: fifths])
}

@Test
func notationContextKeepsMissingAttributesDistinctFromWrittenFacts() {
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [], clefEvents: [])
    let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
    #expect(context.trebleClefSymbol == GrandStaffGlyphToken.gClef.glyph)
    #expect(context.bassClefSymbol == GrandStaffGlyphToken.fClef.glyph)
    #expect(context.trebleClef?.signToken == nil)
    #expect(context.bassClef?.signToken == nil)
    #expect(context.keySignatures.isEmpty)
    #expect(context.meters[1]?.displayText == nil)
}

@Test
func fixedHeaderPreservesIndependentStaffMetersAndTheirSharedRestoration() {
    let shared = ScoreEventScope(partID: "P1", staff: nil, voice: nil)
    let lower = ScoreEventScope(partID: "P1", staff: 2, voice: nil)
    let common = ScoreMeter(beats: 4, beatType: 4, symbol: .common)
    let cut = ScoreMeter(beats: 2, beatType: 2, symbol: .cut)
    let triple = ScoreMeter(beats: 3, beatType: 4)
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [
        .init(tick: 0, meter: common, scope: shared),
        .init(tick: 480, meter: cut, scope: lower),
        .init(tick: 960, meter: triple, scope: shared)
    ], keySignatureEvents: [], clefEvents: [], displayStaffScopes: [
        1: .init(partID: "P1", staff: 1, voice: nil), 2: lower])
    #expect(GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0).meters == [1: common, 2: common])
    #expect(GrandStaffNotationContext(attributeTimeline: timeline, atTick: 480).meters == [1: common, 2: cut])
    #expect(GrandStaffNotationContext(attributeTimeline: timeline, atTick: 960).meters == [1: triple, 2: triple])
}

@Test
func fixedHeaderPreservesIndependentStaffKeysAndTheirSharedRestoration() {
    let shared = ScoreEventScope(partID: "P1", staff: nil, voice: nil)
    let upper = ScoreEventScope(partID: "P1", staff: 1, voice: nil)
    let lower = ScoreEventScope(partID: "P1", staff: 2, voice: nil)
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [
        .init(tick: 0, fifths: 2, modeToken: nil, scope: shared),
        .init(tick: 480, fifths: -5, modeToken: nil, scope: lower),
        .init(tick: 960, fifths: -1, modeToken: nil, scope: shared),
        .init(tick: 960, fifths: 0, modeToken: nil, scope: upper),
        .init(tick: 1440, fifths: 3, modeToken: nil, scope: shared)
    ], clefEvents: [], displayStaffScopes: [1: upper, 2: lower])
    for (tick, expected) in [(0, [1: 2, 2: 2]), (479, [1: 2, 2: 2]),
        (480, [1: 2, 2: -5]), (959, [1: 2, 2: -5]), (960, [1: 0, 2: -1]),
        (1439, [1: 0, 2: -1]), (1440, [1: 3, 2: 3])] {
        #expect(GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick).keySignatures.compactMapValues(\.fifths) == expected)
    }
}

@Test
func splitPartHeaderNeverBorrowsAttributesFromAnotherPart() {
    let upper = ScoreEventScope(partID: "upper", staff: 1, voice: nil)
    let lower = ScoreEventScope(partID: "lower", staff: 1, voice: nil)
    let foreign = ScoreEventScope(partID: "foreign", staff: nil, voice: nil)
    let meters: [ScoreTimeSignatureEvent] = [
        .init(tick: 0, beats: 3, beatType: 4, scope: upper),
        .init(tick: 0, beats: 7, beatType: 8, scope: foreign),
        .init(tick: 480, beats: 6, beatType: 8, scope: lower)
    ]
    let keys: [ScoreKeySignatureEvent] = [
        .init(tick: 0, fifths: 2, modeToken: nil, scope: upper),
        .init(tick: 0, fifths: 5, modeToken: nil, scope: foreign),
        .init(tick: 480, fifths: -2, modeToken: nil, scope: lower)
    ]
    let clefs: [ScoreClefEvent] = [
        .init(tick: 0, signToken: "C", line: 3, octaveChange: nil, numberToken: "1", scope: upper),
        .init(tick: 0, signToken: "G", line: 1, octaveChange: nil, numberToken: "1", scope: foreign),
        .init(tick: 480, signToken: "F", line: 4, octaveChange: nil, numberToken: "1", scope: lower)
    ]
    let raw = ScoreAttributeTimeline(timeSignatureEvents: meters, keySignatureEvents: keys, clefEvents: clefs)
    let unmapped = GrandStaffNotationContext(attributeTimeline: raw, atTick: 480)
    #expect(unmapped.keySignatures.isEmpty && unmapped.meters.isEmpty)
    #expect(unmapped.trebleClef?.signToken == nil && unmapped.bassClef?.signToken == nil)

    let timeline = ScoreAttributeTimeline(timeSignatureEvents: meters, keySignatureEvents: keys,
        clefEvents: clefs, displayStaffScopes: [1: upper, 2: lower])
    for tick in [0, 479, 480, 481] {
        let header = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        #expect(header.keySignatures[1]?.fifths == 2)
        #expect(header.keySignatures[2]?.fifths == (tick >= 480 ? -2 : nil))
        #expect(header.meters[1]?.displayText == "3/4")
        #expect(header.meters[2]?.displayText == (tick >= 480 ? "6/8" : nil))
        #expect(header.trebleClef?.signToken == "C")
        #expect(header.bassClef?.signToken == (tick >= 480 ? "F" : nil))
    }
    // The display binding must not alter source queries used outside notation.
    #expect(timeline.keySignature(atTick: 480, partID: "foreign", staffNumber: 1) ==
            raw.keySignature(atTick: 480, partID: "foreign", staffNumber: 1))
    #expect(timeline.timeSignature(atTick: 480, partID: "lower", staffNumber: 1) ==
            raw.timeSignature(atTick: 480, partID: "lower", staffNumber: 1))
    #expect(timeline.clef(atTick: 480, partID: "lower", staffNumber: 1) ==
            raw.clef(atTick: 480, partID: "lower", staffNumber: 1))
}
