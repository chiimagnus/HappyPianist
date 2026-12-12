import MusicCore
import Testing

@Test func writtenNoteheadResolvesCanonicalNamedGlyphsWithoutChangingBaseSemantics() {
    #expect(ScoreNamedNoteheadGlyph.allCases.count == 158)
    for glyph in ScoreNamedNoteheadGlyph.allCases {
        #expect(ScoreWrittenNotehead(shape: nil, smuflName: glyph.rawValue) == .named(glyph))
        #expect(ScoreWrittenNotehead(shape: .diamond, smuflName: glyph.rawValue) == .named(glyph))
    }
    #expect(ScoreNamedClusterGlyph.allCases.count == 40)
    for glyph in ScoreNamedClusterGlyph.allCases {
        #expect(ScoreWrittenNotehead(shape: nil, smuflName: glyph.rawValue) == .namedCluster(glyph))
        #expect(ScoreWrittenNotehead(shape: .normal, smuflName: glyph.rawValue) == .namedCluster(glyph))
    }
    for shape in ScoreNoteheadShape.allCases {
        #expect(ScoreWrittenNotehead(shape: shape) == .shape(shape))
    }
    #expect(ScoreWrittenNotehead(shape: .normal) == .shape(.normal))
    for name in ["gClef", "noteheadUnknown", "noteheadParenthesisLeft", "noteheadParenthesisRight", ""] {
        #expect(ScoreWrittenNotehead(shape: .normal, smuflName: name) == nil)
    }
    #expect(ScoreWrittenNotehead(shape: nil) == nil)
}

@Test
func explicitPrintoutComponentsOverrideBodyVisibility() {
    for body in [false, true] {
        for dots in [nil, true, false] as [Bool?] {
            for ledger in [nil, true, false] as [Bool?] {
                let appearance = ScoreNoteAppearance(printDots: dots, printLedgerLines: ledger)
                #expect(appearance.printsDots(isObjectVisible: body) == (dots ?? body))
                #expect(appearance.printsLedgerLines(isObjectVisible: body) == (ledger ?? body))
            }
        }
    }
}
