import MusicCore
import Testing

@Test func explicitNoteSizeOverridesEveryContextualDefault() {
    let contexts: [(Bool, Bool, ScoreNoteSize)] = [
        (false, false, .full), (true, false, .cue),
        (false, true, .cue), (true, true, .graceCue)
    ]
    for (grace, cue, expected) in contexts {
        #expect(ScoreNoteAppearance().effectiveSize(isGrace: grace, isCue: cue) == expected)
        for size in ScoreNoteSize.allCases {
            let appearance = ScoreNoteAppearance(noteTypeSizeToken: size.rawValue)
            #expect(appearance.effectiveSize(isGrace: grace, isCue: cue) == size)
        }
        let unsupported = ScoreNoteAppearance(noteTypeSizeToken: "unknown")
        #expect(unsupported.noteTypeSizeToken == "unknown")
        #expect(unsupported.effectiveSize(isGrace: grace, isCue: cue) == expected)
    }
}
