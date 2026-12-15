import MusicCore
import PianoNotation
import SwiftUI
import Testing

@MainActor
@Test func publicViewAcceptsOnlyWrittenScoreFacts() throws {
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let note = ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: 0,
        writtenDurationTicks: ScoreTimebase.ticksPerQuarter, writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter), appearance: .init(articulationAppearances:
            [ScoreWrittenArticulation.scoop, .plop, .doit, .falloff].map {
                .init(writtenArticulation: $0,
                    pitchGesture: .init(shape: .curved, length: .long, lineType: .dashed, dashLength: 5, spaceLength: 3))
            }))
    let score = ScoreNotationProjection(sourceNotes: [note])
    try PianoNotationFont.register()
    let _: GrandStaffNotationView = GrandStaffNotationView(projection: score, measureSpans: [], context: GrandStaffNotationContext())
    #expect(score.sourceNotes.count == 1 && score.sourceNotes[0].writtenArticulations.count == 4)
}
