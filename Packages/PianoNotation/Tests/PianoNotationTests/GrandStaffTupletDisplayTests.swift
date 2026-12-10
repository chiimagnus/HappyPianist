import MusicCore
@testable import PianoNotation
import Testing

@Test
func tupletNumberAndUnitVisibilityAreIndependent() {
    let modes = ["actual", "both", "none"]
    let rhythm = ScoreWrittenRhythm(noteType: .eighth, dotCount: 1,
        timeModification: .init(actualNotes: 3, normalNotes: 2, normalTypeToken: "quarter", normalDotCount: 2))
    for number in modes {
        for type in modes {
            let source = ScoreTuplet(sourceID: nil, typeToken: "start", numberToken: "1",
                bracketToken: "yes", placementToken: nil, showNumberToken: number, showTypeToken: type)
            let result = GrandStaffTupletDisplay(tuplet: source, rhythm: rhythm)
            #expect(result.actual.number == (number == "none" ? nil : 3))
            #expect(result.normal.number == (number == "both" ? 2 : nil))
            #expect(result.actual.noteType == (type == "none" ? nil : .eighth))
            #expect(result.actual.dotCount == (type == "none" ? 0 : 1))
            #expect(result.normal.noteType == (type == "both" ? .quarter : nil))
            #expect(result.normal.dotCount == (type == "both" ? 2 : 0))
        }
    }
}

@Test
func tupletGraphicalUnitsCoverEveryWrittenNoteType() {
    #expect(Set(ScoreNoteType.allCases.map(\.tupletUnitGlyph)).count == 14)
    #expect(ScoreNoteType.quarter.tupletUnitGlyph == .metNoteQuarterUp)
    #expect(ScoreNoteType.eighth.tupletUnitGlyph == .metNoteEighthUp)
}
