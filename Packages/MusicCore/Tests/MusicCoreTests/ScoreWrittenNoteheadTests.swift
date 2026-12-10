import MusicCore
import Testing

@Test func writtenNoteheadResolvesCanonicalNamedGlyphsWithoutChangingBaseSemantics() {
    #expect(ScoreNamedNoteheadGlyph.allCases.count == 158)
    for glyph in ScoreNamedNoteheadGlyph.allCases {
        #expect(ScoreWrittenNotehead(sourceToken: "other", smuflName: glyph.rawValue) == .named(glyph))
        #expect(ScoreWrittenNotehead(sourceToken: "diamond", smuflName: glyph.rawValue) == .named(glyph))
    }
    #expect(ScoreNamedClusterGlyph.allCases.count == 40)
    for glyph in ScoreNamedClusterGlyph.allCases {
        #expect(ScoreWrittenNotehead(sourceToken: "other", smuflName: glyph.rawValue) == .namedCluster(glyph))
        #expect(ScoreWrittenNotehead(sourceToken: "normal", smuflName: glyph.rawValue) == .namedCluster(glyph))
    }
    for shape in ScoreNoteheadShape.allCases {
        #expect(ScoreWrittenNotehead(sourceToken: shape.rawValue) == .shape(shape))
    }
    #expect(ScoreWrittenNotehead(sourceToken: nil) == .shape(.normal))
    for name in ["gClef", "noteheadUnknown", "noteheadParenthesisLeft", "noteheadParenthesisRight", ""] {
        #expect(ScoreWrittenNotehead(sourceToken: "normal", smuflName: name) == nil)
    }
    #expect(ScoreWrittenNotehead(sourceToken: "other") == nil)
}

@Test func writtenAppearanceRetainsUninterpretedSourceAttributes() {
    let appearance = ScoreNoteAppearance(
        noteheadAttributes: ["filled": "no", "parentheses": "yes", "smufl": "noteheadDiamondBlackWide", "color": "#112233"],
        accidentalAttributes: ["parentheses": "yes", "bracket": "yes", "editorial": "yes", "smufl": "accidentalSharp"])
    #expect(appearance.filled == false)
    #expect(appearance.noteheadParenthesized)
    #expect(appearance.accidentalParenthesized && appearance.accidentalBracketed)
    #expect(appearance.noteheadSMuFLName == "noteheadDiamondBlackWide")
    #expect(appearance.noteheadAttributes["color"] == "#112233")
    #expect(appearance.accidentalAttributes["smufl"] == "accidentalSharp")
}

@Test
func explicitPrintoutComponentsOverrideBodyVisibility() {
    for body in [false, true] {
        for dots in [nil, "yes", "no"] as [String?] {
            for ledger in [nil, "yes", "no"] as [String?] {
                let attributes = ["print-dot": dots, "print-leger": ledger].compactMapValues { $0 }
                let appearance = ScoreNoteAppearance(noteAttributes: attributes)
                #expect(appearance.printsDots(isObjectVisible: body) == (dots.map { $0 == "yes" } ?? body))
                #expect(appearance.printsLedgerLines(isObjectVisible: body) == (ledger.map { $0 == "yes" } ?? body))
            }
        }
    }
}
