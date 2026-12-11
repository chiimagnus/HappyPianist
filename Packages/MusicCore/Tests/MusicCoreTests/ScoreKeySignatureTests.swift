import MusicCore
import Testing

@Test
func keyContentsDistinguishTraditionalEmptyAndOrderedMixedDeclarations() {
    let traditional = ScoreKeySignature(fifths: 3, modeToken: "major",
        octaves: [.init(number: 1, octave: 2)])
    #expect(traditional.content == .traditional(fifths: 3, modeToken: "major"))
    #expect(traditional.alterations.map(\.step) == ["F", "C", "G"])
    #expect(traditional.alteration(forStep: "F") == 1)
    #expect(traditional.alteration(forStep: "B") == 0)

    let alterations: [ScoreKeyAlteration] = [
        .init(step: "B", alter: -1, accidentalToken: "flat"),
        .init(step: "F", alter: 0.5, accidentalToken: "quarter-sharp"),
        .init(step: "D", alter: 0, accidentalToken: "natural"),
        .init(step: "F", alter: 0.5, accidentalToken: "other", smuflName: "accidentalQuarterToneSharpStein")
    ]
    let mixed = ScoreKeySignature(alterations: alterations,
        octaves: [.init(number: 4, octave: 8)])
    #expect(mixed.content == .nonTraditional(alterations))
    #expect(mixed.fifths == nil && mixed.modeToken == nil)
    #expect(mixed.alterations == alterations)
    #expect(mixed.alteration(forStep: "B") == -1)
    #expect(mixed.alteration(forStep: "F") == 0.5)
    #expect(mixed.alteration(forStep: "D") == 0)
    #expect(mixed.alteration(forStep: "G") == 0)
    let conflicting = ScoreKeySignature(alterations: alterations + [.init(step: "F", alter: 1)])
    #expect(conflicting.alteration(forStep: "F") == nil)
    let empty = ScoreKeySignature(alterations: [])
    #expect(empty.content == .nonTraditional([]))
    #expect(empty != ScoreKeySignature(fifths: 0))
    #expect(empty.alteration(forStep: "F") == 0)
}
