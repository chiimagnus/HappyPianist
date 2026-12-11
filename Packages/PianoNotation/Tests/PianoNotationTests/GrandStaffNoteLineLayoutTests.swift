import MusicCore
import SwiftUI
@testable import PianoNotation
import Testing

@Test func everyWrittenLineGlyphHasItsExactMeasuredFontAdvance() throws {
    let metrics = GrandStaffEngravingMetrics()
    let glyphs = ScoreNoteLineGlyph.allCases
    #expect(glyphs.count == 84)
    var codepoints = Set<UInt32>()
    for glyph in glyphs {
        let token = try #require(GrandStaffGlyphToken(rawValue: glyph.rawValue))
        let ink = try #require(metrics.lineGlyphMetrics(for: token))
        #expect(codepoints.insert(token.smuflCodePoint).inserted)
        #expect(ink.advance > 0 && ink.bounds.width > 0 && ink.bounds.height > 0)
        #expect(metrics.bounds(for: token) == ink.bounds)
        #expect(ink.bounds.minX.isFinite && ink.bounds.maxX.isFinite)
        #expect(ink.bounds.minY.isFinite && ink.bounds.maxY.isFinite)
    }
    #expect(codepoints == Set(0xEAA0...0xEAF3))
}

@Test func noteLineClippingKeepsSourcePhaseCrossStaffSlopeAndSingleTextAnchor() throws {
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let end = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 2, voice: 1, sourceOrdinal: 1)
    let startID = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 0)
    let endID = ScoreNotationSourceID(sourceNoteID: end, sourceOrdinal: 0)
    let segment = GrandStaffNoteLineSegment(kind: .slide,
        startIdentity: .note(source: startID, visit: .init(sourceID: source, occurrenceIndex: 1)),
        endIdentity: .note(source: endID, visit: .init(sourceID: end, occurrenceIndex: 1)),
        startTick: 0, endTick: 960,
        start: .init(x: 10, staffBlend: 0, y: 3), end: .init(x: 30, staffBlend: 1, y: 1),
        appearance: .init(lineType: .dashed, dashLength: 0.8, spaceLength: 0.4, argb: 0xFF123456),
        wave: nil, label: .init(text: "slide", path: Path(GrandStaffWrittenTextInk.measure(
            "slide", attributes: ["font-style": "italic"], referenceEmStaffSpaces: 0.85).path)),
        sourceWidth: 20, phase: 0)
    let left = try #require(segment.clipped(lower: 12, upper: 20, origin: 12))
    let right = try #require(segment.clipped(lower: 20, upper: 28, origin: 20))
    #expect(left.start.x == 0 && left.end.x == 8 && left.phase == 2)
    #expect(right.start.x == 0 && right.end.x == 8 && right.phase == 10)
    #expect(abs(left.start.staffBlend - 0.1) < 1e-9)
    #expect(left.end.staffBlend == right.start.staffBlend)
    #expect(left.end.y == right.start.y)
    #expect(left.labelFraction == nil)
    #expect(right.labelFraction == 0)
    #expect(left.startIdentity == right.startIdentity && left.endIdentity == right.endIdentity)
    #expect(left.appearance == segment.appearance && right.appearance == segment.appearance)
    #expect(left.label == segment.label && right.label == segment.label)
    #expect(segment.clipped(lower: 30, upper: 40, origin: 30) == nil)
    #expect(segment.clipped(lower: 0, upper: 10, origin: 0) == nil)
}
