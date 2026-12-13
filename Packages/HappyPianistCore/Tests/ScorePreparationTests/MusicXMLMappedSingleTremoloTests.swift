import MusicCore
@testable import ScorePreparation
import Testing

@Test func mappedWrittenSingleTremoloClassifiesMarksAndGlyphsWithoutChangingRawFacts() {
    func notation(_ marks: String?, type: String? = nil, glyph: String? = nil, visible: Bool = true) -> ScorePerformanceNotation {
        mappedRawNotationFixture(sourceID: nil, kind: .tremolo, rawElementToken: "tremolo", typeToken: type,
            numberToken: nil, placementToken: nil, textToken: marks,
            attributes: glyph.map { ["smufl": $0] } ?? [:], isPrintObjectVisible: visible)
    }
    for count in 0...8 {
        let expected = ScoreSingleTremolo.measured(strokes: count)
        #expect(notation(String(count)).writtenSingleTremolo == expected)
        #expect(notation(" \(count) ", type: "single", visible: false).writtenSingleTremolo == expected)
    }
    #expect(notation("0", type: "unmeasured").writtenSingleTremolo == .unmeasured(glyph: .buzzRoll))
    for glyph in ScoreTremoloGlyph.allCases {
        let source = notation("0", type: "unmeasured", glyph: glyph.rawValue)
        #expect(source.writtenSingleTremolo == .unmeasured(glyph: glyph))
        #expect(source.lineAppearance.style.smuflName == glyph.rawValue)
    }
    for marks in [nil, "-1", "9", "1.5", "x"] as [String?] {
        #expect(notation(marks).writtenSingleTremolo == nil)
    }
    #expect(notation("1", type: "unmeasured").writtenSingleTremolo == nil)
    #expect(notation("0", type: "unmeasured", glyph: "gClef").writtenSingleTremolo == nil)
    for type in ["start", "stop", "unknown"] {
        #expect(notation("3", type: type).writtenSingleTremolo == nil)
    }
}
