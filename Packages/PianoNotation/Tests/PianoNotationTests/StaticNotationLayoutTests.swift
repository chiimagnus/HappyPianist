import MusicCore
@testable import PianoNotation
import Testing

@Test func staticLayoutAndPlaybackOverlayShareWrittenGeometry() throws {
    let sourceID = ScoreSourceNoteID(
        partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0
    )
    let note = ScoreNotationProjection.SourceNote(
        id: sourceID, chordID: sourceID,
        writtenOnTick: 0, writtenDurationTicks: ScoreTimebase.ticksPerQuarter,
        writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter)
    )
    let score = ScoreNotationProjection(sourceNotes: [note])
    let service = GrandStaffNotationLayoutService()
    let staticItem = try #require(service.makeLayout(projection: score, scrollTick: 0).items.first)
    #expect(staticItem.staffStep == -2)
    #expect(!staticItem.isHighlighted)
    let occurrence = try #require(score.performedOccurrences.first)
    let eventID = ScorePerformanceNoteEventID(performedNoteID: occurrence.id, generatedOrdinal: nil)
    let linked = ScoreNotationProjection(
        sourceNotes: score.sourceNotes,
        performedOccurrences: [.init(
            id: occurrence.id, sourceNoteID: sourceID, performanceEventIDs: [eventID],
            writtenOnTick: 0, handAssignment: .unknown
        )]
    )
    let inactive = try #require(service.makeLayout(projection: linked, scrollTick: 0).items.first)
    let active = try #require(service.makeLayout(
        projection: linked,
        overlay: .init(activeEventIDs: [eventID], activeTickRange: nil),
        scrollTick: 0
    ).items.first)
    #expect(inactive == staticItem)
    #expect(active.isHighlighted)
    #expect(active.staffStep == inactive.staffStep)
    #expect(active.xPosition == inactive.xPosition)
    #expect(linked.sourceNotes == score.sourceNotes)
}
