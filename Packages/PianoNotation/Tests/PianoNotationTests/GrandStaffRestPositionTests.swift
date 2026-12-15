import MusicCore
@testable import PianoNotation
import Testing

@Test
func restGlyphsRetainLedgerLineWhereTheWrittenPositionRequiresIt() {
    let cases: [(ScoreNoteType, GrandStaffGlyphToken, GrandStaffGlyphToken)] = [
        (.breve, .restDoubleWhole, .restDoubleWholeLegerLine),
        (.whole, .restWhole, .restWholeLegerLine),
        (.half, .restHalf, .restHalfLegerLine),
        (.quarter, .restQuarter, .restQuarter),
        (.eighth, .restEighth, .restEighth),
    ]
    for (type, ordinary, outside) in cases {
        for step in [-64, -2, -1, 0, 1, 4, 5, 8, 9, 10, 64] {
            let rest = GrandStaffNotationRest(id: "rest", staffNumber: 1, voice: 1, tick: 0,
                xPosition: 0.5, noteType: type,
                anchorGlyphToken: GrandStaffNotationRest.anchorGlyphToken(noteType: type, staffStep: step, lineCount: 5),
                durationTicks: 3_840, augmentationDots: [],
                isMeasureRest: false, isHighlighted: false, staffStep: step, noteSize: .full)
            #expect(rest.glyphToken == ((0...8).contains(step) ? ordinary : outside))
            #expect(rest.staffStep == step)
            #expect(rest.glyphToken.flatMap(GrandStaffEngravingMetrics().bounds)?.width ?? 0 > 0)
        }
    }
}
