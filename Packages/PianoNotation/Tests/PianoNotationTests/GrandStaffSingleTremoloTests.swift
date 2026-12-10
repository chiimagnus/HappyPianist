import MusicCore
@testable import PianoNotation
import Testing

private func notation(_ marks: Int, type: String = "single", glyph: String? = nil,
                      visible: Bool = true, ordinal: Int = 0) -> ScorePerformanceNotation {
    .init(sourceID: .init(sourceNoteID: .init(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: ordinal), sourceOrdinal: 0),
        kind: .tremolo, rawElementToken: "tremolo", typeToken: type, numberToken: nil,
        placementToken: "above", textToken: String(marks), attributes: glyph.map { ["smufl": $0] } ?? [:],
        isPrintObjectVisible: visible)
}

@Test func measuredTremoloStackContainsExactlyTheWrittenStrokeCount() throws {
    let metrics = GrandStaffEngravingMetrics()
    #expect(GrandStaffSingleTremolo(notation: notation(0)) == nil)
    #expect(GrandStaffSingleTremolo(notation: notation(3, visible: false)) == nil)
    for count in 1...8 {
        let sign = try #require(GrandStaffSingleTremolo(notation: notation(count)))
        let ink = GrandStaffSingleTremoloEngraving(signs: [sign], metrics: metrics)
        #expect(ink.glyphs.count == count)
        #expect(ink.glyphs.allSatisfy { $0.token == .tremolo1 })
        let height = try #require(metrics.bounds(for: .tremolo1)).height
        #expect(abs(ink.height - Double(count) * height) < 0.000001)
        for (index, glyph) in ink.glyphs.enumerated() {
            #expect(abs(glyph.centerY - ((Double(index) + 0.5) * height - ink.height / 2)) < 0.000001)
        }
        #expect(ink.minimumFreeStemLength(occupiedTip: 2) >= ink.height + 2)
    }
}

@Test func unmeasuredTremoloGlyphsAndChordDeclarationsKeepTheirIdentity() throws {
    let metrics = GrandStaffEngravingMetrics()
    for (index, glyph) in ScoreTremoloGlyph.allCases.enumerated() {
        let sign = try #require(GrandStaffSingleTremolo(notation: notation(0, type: "unmeasured", glyph: glyph.rawValue)))
        let ink = GrandStaffSingleTremoloEngraving(signs: [sign], metrics: metrics)
        let drawn = try #require(ink.glyphs.first)
        #expect(ink.glyphs.count == 1)
        #expect(drawn.token.smuflCodePoint == 0xE220 + UInt32(index))
        #expect(drawn.bounds.width > 0 && drawn.bounds.height > 0)
        #expect(sign.placementToken == "above")
    }
    let first = try #require(GrandStaffSingleTremolo(notation: notation(3)))
    let second = try #require(GrandStaffSingleTremolo(notation: notation(3, ordinal: 1)))
    let other = try #require(GrandStaffSingleTremolo(notation: notation(2, ordinal: 2)))
    let merged = GrandStaffSingleTremolo.merged([first, second, first, other])
    #expect(merged.count == 2)
    #expect(Set(merged[0].sourceIDs) == Set(first.sourceIDs + second.sourceIDs))
    #expect(merged[1] == other)
}
