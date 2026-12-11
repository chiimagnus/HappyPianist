import MusicCore
import Testing

@Test func explicitNoteSizeOverridesEveryContextualDefault() {
    let contexts: [(Bool, Bool, ScoreNoteSize)] = [
        (false, false, .full), (true, false, .grace),
        (false, true, .cue), (true, true, .graceCue)
    ]
    for (grace, cue, expected) in contexts {
        #expect(ScoreNoteAppearance().effectiveSize(isGrace: grace, isCue: cue) == expected)
        for size in ScoreNoteSize.writtenSizes {
            let appearance = ScoreNoteAppearance(noteTypeSizeToken: size.rawValue)
            #expect(appearance.effectiveSize(isGrace: grace, isCue: cue) == (size == .cue && grace ? .grace : size))
        }
        let unsupported = ScoreNoteAppearance(noteTypeSizeToken: "unknown")
        #expect(unsupported.noteTypeSizeToken == "unknown")
        #expect(unsupported.effectiveSize(isGrace: grace, isCue: cue) == expected)
    }
}

@Test func contextualGraceIsNotAnExplicitMusicXMLSize() {
    #expect(ScoreNoteSize(writtenToken: "grace") == nil)
    #expect(ScoreNoteAppearance(noteTypeSizeToken: "grace").effectiveSize(isGrace: false, isCue: false) == .full)
    #expect(ScoreNoteAppearance(noteTypeSizeToken: "cue").effectiveSize(isGrace: true, isCue: false) == .grace)
}
