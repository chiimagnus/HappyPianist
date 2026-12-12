import MusicCore
import Testing

@Test func canonicalTremoloNamesStayWithinTheWrittenCatalog() {
    #expect(ScoreTremoloGlyph.allCases.count == 21)
    #expect(Set(ScoreTremoloGlyph.allCases.map(\.rawValue)).count == 21)
    for glyph in ScoreTremoloGlyph.allCases {
        #expect(ScoreTremoloGlyph(rawValue: glyph.rawValue) == glyph)
    }
    #expect(ScoreTremoloGlyph(rawValue: "gClef") == nil)
}
