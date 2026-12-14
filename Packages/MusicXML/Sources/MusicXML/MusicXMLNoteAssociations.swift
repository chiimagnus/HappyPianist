/// Written note relations from one canonical source traversal.
/// Individual relation initializers remain available for consumers that need only one kind.
public struct MusicXMLNoteAssociations: Equatable, Sendable {
    public let chords: MusicXMLChordAssociation
    public let beams: MusicXMLBeamAssociation
    public let curves: MusicXMLCurvePairing
    public let doubleTremolos: MusicXMLDoubleTremoloPairing
    public let noteLines: MusicXMLNoteLinePairing
    public let nonArpeggiates: MusicXMLNonArpeggiatePairing

    public init(notes: [MusicXMLNoteEvent],
                sourceBarlineContinuations: [MusicXMLBarlineLineContinuation] = []) {
        let sources = MusicXMLSourceNotes.canonical(notes)
        chords = MusicXMLChordAssociation(sources: sources)
        beams = MusicXMLBeamAssociation(notes: notes, sources: sources)
        curves = MusicXMLCurvePairing(notes: notes, sources: sources)
        doubleTremolos = MusicXMLDoubleTremoloPairing(notes: notes, sourceNotes: sources)
        noteLines = MusicXMLNoteLinePairing(notes: notes,
            sourceBarlineContinuations: sourceBarlineContinuations, sources: sources)
        nonArpeggiates = MusicXMLNonArpeggiatePairing(notes: notes, sources: sources)
    }
}
