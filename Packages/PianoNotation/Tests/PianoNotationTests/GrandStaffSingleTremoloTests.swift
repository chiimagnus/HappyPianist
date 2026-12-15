import MusicCore
@testable import PianoNotation
import Testing

private func notation(_ symbol: ScoreSingleTremolo,
                      visible: Bool = true, ordinal: Int = 0,
                      fontSize: ScoreFontSize? = nil, color: UInt32? = nil,
                      position: ScoreWrittenPosition = .init()) -> ScorePerformanceNotation {
    var style = ScoreWrittenStyle(position: position, placement: .above)
    style.fontSize = fontSize
    style.color = color
    return .init(sourceID: .init(sourceNoteID: .init(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: ordinal), sourceOrdinal: 0),
        kind: .tremolo, lineAppearance: .init(style: style),
        isPrintObjectVisible: visible, writtenSingleTremolo: symbol)
}

@Test func measuredTremoloStackContainsExactlyTheWrittenStrokeCount() throws {
    let metrics = GrandStaffEngravingMetrics()
    #expect(GrandStaffSingleTremolo(notation: notation(.measured(strokes: 0))) == nil)
    #expect(GrandStaffSingleTremolo(notation: notation(.measured(strokes: 3), visible: false)) == nil)
    for count in 1...8 {
        let sign = try #require(GrandStaffSingleTremolo(notation: notation(.measured(strokes: count))))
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
        let sign = try #require(GrandStaffSingleTremolo(notation: notation(.unmeasured(glyph: glyph))))
        let ink = GrandStaffSingleTremoloEngraving(signs: [sign], metrics: metrics)
        let drawn = try #require(ink.glyphs.first)
        #expect(ink.glyphs.count == 1)
        #expect(drawn.token.smuflCodePoint == 0xE220 + UInt32(index))
        #expect(drawn.bounds.width > 0 && drawn.bounds.height > 0)
        #expect(sign.placement == .above)
    }
    let first = try #require(GrandStaffSingleTremolo(notation: notation(.measured(strokes: 3))))
    let second = try #require(GrandStaffSingleTremolo(notation: notation(.measured(strokes: 3), ordinal: 1)))
    let other = try #require(GrandStaffSingleTremolo(notation: notation(.measured(strokes: 2), ordinal: 2)))
    let merged = GrandStaffSingleTremolo.merged([first, second, first, other])
    #expect(merged.count == 2)
    #expect(Set(merged[0].sourceIDs) == Set(first.sourceIDs + second.sourceIDs))
    #expect(merged[1] == other)
}

@Test func singleTremoloLocalFontReplacesInheritedScaleAndPreservesIndependentRuns() throws {
    let metrics = GrandStaffEngravingMetrics()
    let symbol = ScoreSingleTremolo.measured(strokes: 3)
    let red: UInt32 = 0x80FF0000
    let blue: UInt32 = 0xFF0000FF
    let large = ScoreFontSize.relative(.xxLarge)
    let first = try #require(GrandStaffSingleTremolo(notation: notation(symbol, fontSize: large, color: red)))
    let duplicate = try #require(GrandStaffSingleTremolo(notation: notation(symbol, ordinal: 1, fontSize: large, color: red)))
    let differentColor = try #require(GrandStaffSingleTremolo(notation: notation(symbol, ordinal: 2, fontSize: large, color: blue)))
    let inherited = try #require(GrandStaffSingleTremolo(notation: notation(symbol, ordinal: 3, color: red)))
    let merged = GrandStaffSingleTremolo.merged([first, duplicate, differentColor, inherited])
    #expect(merged.count == 3)
    #expect(Set(merged[0].sourceIDs) == Set(first.sourceIDs + duplicate.sourceIDs))
    let ink = GrandStaffSingleTremoloEngraving(signs: merged, metrics: metrics, inheritedMusicRatio: 2)
    #expect(ink.runs.map(\.argb) == [red, blue, red])
    #expect(ink.runs.allSatisfy { $0.glyphs.count == 3 })
    let ratio = try #require(metrics.explicitMusicSizeRatio(large))
    #expect(ink.runs[0].glyphs.allSatisfy { abs($0.scale * 2 - ratio) < 0.000001 })
    #expect(ink.runs[1].glyphs.allSatisfy { abs($0.scale * 2 - ratio) < 0.000001 })
    #expect(ink.runs[2].glyphs.allSatisfy { $0.scale == 1 })
    #expect(GrandStaffSingleTremolo(notation: notation(symbol, fontSize: .points(0))) == nil)
    let plain = GrandStaffSingleTremoloEngraving(signs: [inherited], metrics: metrics)
    let authored = GrandStaffSingleTremoloEngraving(signs: [first], metrics: metrics)
    #expect(authored.height > plain.height)
    #expect(authored.horizontalExtent > plain.horizontalExtent)
}

@Test func singleTremoloPositionAndPositiveSizeSurviveMergingAtZeroBody() throws {
    let metrics = GrandStaffEngravingMetrics()
    let symbol = ScoreSingleTremolo.measured(strokes: 3)
    let plain = try #require(GrandStaffSingleTremolo(notation: notation(symbol)))
    let offsets = [ScoreWrittenPosition(), .init(defaultX: 0), .init(defaultY: 0),
        .init(relativeX: 10), .init(relativeY: -10), .init(defaultX: 10, relativeY: 12)]
    let signs = try offsets.enumerated().map { index, position in
        try #require(GrandStaffSingleTremolo(notation: notation(symbol, ordinal: index, fontSize: .points(18),
            position: position)))
    }
    let merged = GrandStaffSingleTremolo.merged(signs + signs)
    #expect(merged.count == offsets.count)
    let ink = GrandStaffSingleTremoloEngraving(signs: [plain] + merged, metrics: metrics, inheritedMusicRatio: 0)
    #expect(ink.runs.count == offsets.count)
    #expect(ink.glyphs.allSatisfy { $0.scale == 2 })
    #expect(ink.horizontalExtent > 0 && ink.height.isFinite)
}
