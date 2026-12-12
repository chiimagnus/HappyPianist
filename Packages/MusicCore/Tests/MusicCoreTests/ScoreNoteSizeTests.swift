import MusicCore
import Testing

@Test func explicitNoteSizeOverridesEveryContextualDefault() {
    let contexts: [(Bool, Bool, ScoreNoteSize)] = [
        (false, false, .full), (true, false, .grace),
        (false, true, .cue), (true, true, .graceCue)
    ]
    for (grace, cue, expected) in contexts {
        #expect(ScoreNoteAppearance().effectiveSize(isGrace: grace, isCue: cue) == expected)
        for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
            let appearance = ScoreNoteAppearance(noteTypeSize: size)
            #expect(appearance.effectiveSize(isGrace: grace, isCue: cue) == (size == .cue && grace ? .grace : size))
        }
        let unsupported = ScoreNoteAppearance(noteTypeSize: nil)
        #expect(unsupported.noteTypeSize == nil)
        #expect(unsupported.effectiveSize(isGrace: grace, isCue: cue) == expected)
    }
}
