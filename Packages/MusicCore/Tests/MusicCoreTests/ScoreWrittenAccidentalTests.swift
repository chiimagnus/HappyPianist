@testable import MusicCore
import Testing

@Test
func canonicalAccidentalNamesAreUniqueAndIndependentOfSoundingAlteration() throws {
    let catalog = ScoreNamedAccidentalGlyph.allCases
    #expect(catalog.count == 491)
    #expect(Set(catalog.map(\.name)).count == catalog.count)
    #expect(Set(catalog.map(\.codePoint)).count == catalog.count)
    for glyph in catalog {
        #expect(ScoreNamedAccidentalGlyph(name: glyph.name) == glyph)
        #expect(ScoreWrittenAccidental(sourceToken: "other", alter: 0, smuflName: glyph.name) == .named(glyph))
        #expect(ScoreWrittenAccidental(sourceToken: "sharp", alter: -1, smuflName: glyph.name) == .named(glyph))
    }
    let examples: [String: UInt32] = ["accidentalSharp": 0xE262, "accSagittal5CommaUp": 0xE302,
        "medRenFlatHardB": 0xE9E1, "kievanAccidentalFlat": 0xEC3E]
    for (name, codePoint) in examples {
        #expect(ScoreNamedAccidentalGlyph(name: name)?.codePoint == codePoint)
    }
    for name in ["accSagittalUnused1", "accSagittalUnused2", "accSagittalUnused3", "accSagittalUnused4",
                 "accidentalNotARealGlyph", "noteheadBlack", ""] {
        #expect(ScoreNamedAccidentalGlyph(name: name) == nil)
        #expect(ScoreWrittenAccidental(sourceToken: "sharp", alter: 1, smuflName: name) == nil)
    }
    #expect(ScoreWrittenAccidental(sourceToken: "sharp", alter: 0, smuflName: nil) == .standard(.sharp))
    #expect(ScoreWrittenAccidental(sourceToken: "other", alter: 0, smuflName: nil) == nil)
    #expect(ScoreNoteheadTextRun(kind: .displayText, text: "sharp").writtenAccidental == nil)
}
