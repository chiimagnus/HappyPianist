@testable import MusicXML
@testable import Notation
import Testing

@Test
func notationContextFollowsPreparedAttributesAtTheirExactBoundary() {
    let scope = MusicXMLEventScope(partID: "P1", staff: nil, voice: nil)
    let treble = MusicXMLEventScope(partID: "P1", staff: 1, voice: nil)
    let bass = MusicXMLEventScope(partID: "P1", staff: 2, voice: nil)
    let timeline = MusicXMLAttributeTimeline(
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
        ])
    for tick in [0, 479, 480, 481] {
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let changed = tick >= 480
        #expect(context.trebleClefGlyphToken == (changed ? .cClef : .gClef))
        #expect(context.trebleClefLine == (changed ? 3 : 2))
        #expect(context.bassClefGlyphToken == (changed ? .gClef : .fClef))
        #expect(context.bassClefLine == (changed ? 2 : 4))
        #expect(context.keySignatureFifths == (changed ? -3 : 2))
        #expect(context.keySignatureText == String(
            repeating: (changed ? GrandStaffGlyphToken.accidentalFlat : .accidentalSharp).glyph,
            count: changed ? 3 : 2))
        #expect(context.timeSignatureText == (changed ? "6/8" : "4/4"))
    }
}

@Test(arguments: [Int.min, -7, -1, 0, 1, 7, Int.max])
func notationContextPreservesKeyFactsAndBoundsDisplayedGlyphs(fifths: Int) {
    let timeline = MusicXMLAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [
        .init(tick: 0, fifths: fifths, modeToken: nil,
              scope: .init(partID: "P1", staff: nil, voice: nil))
    ], clefEvents: [])
    let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
    #expect(context.keySignatureFifths == fifths)
    if fifths == 0 { #expect(context.keySignatureText == nil) }
    else { #expect(context.keySignatureText?.count == abs(min(7, max(-7, fifths)))) }
}

@Test
func notationContextKeepsMissingAttributesDistinctFromWrittenFacts() {
    let timeline = MusicXMLAttributeTimeline(timeSignatureEvents: [], keySignatureEvents: [], clefEvents: [])
    let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
    #expect(context.trebleClefSymbol == GrandStaffGlyphToken.gClef.glyph)
    #expect(context.bassClefSymbol == GrandStaffGlyphToken.fClef.glyph)
    #expect(context.trebleClefSignToken == nil)
    #expect(context.bassClefSignToken == nil)
    #expect(context.keySignatureFifths == nil)
    #expect(context.timeSignatureText == nil)
}
