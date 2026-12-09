import Foundation
import MusicCore
import Testing

private func sourceID(_ ordinal: Int = 0) -> ScoreSourceNoteID {
    ScoreSourceNoteID(
        partID: "P1",
        sourceMeasureIndex: 1,
        sourceMeasureNumberToken: "2",
        staff: 1,
        voice: 1,
        sourceOrdinal: ordinal
    )
}

@Test func writtenPitchAndOccurrenceKeepWireIdentity() throws {
    let pitch = ScoreWrittenPitch(step: "c", octave: 4, alter: 0.5, accidentalToken: "quarter-sharp")
    #expect(pitch.step == "C")
    let encoded = try JSONEncoder().encode(pitch)
    let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(Set(fields.keys) == ["step", "octave", "alter", "accidentalToken"])
    #expect(try JSONDecoder().decode(ScoreWrittenPitch.self, from: encoded) == pitch)
    let source = sourceID()
    let occurrence = ScoreNoteOccurrenceID(sourceID: source, occurrenceIndex: 2)
    let event = ScorePerformanceNoteEventID(performedNoteID: occurrence, generatedOrdinal: 3)
    #expect(source.description == "P1:1:2:1:1:0")
    #expect(event.description == "\(occurrence.description)#3")
    #expect(try JSONDecoder().decode(ScorePerformanceNoteEventID.self, from: JSONEncoder().encode(event)) == event)
    #expect(ScoreTimebase.ticksPerQuarter == 3_840)
}

@Test func staticNotationNeedsNoPerformancePlan() {
    let source = sourceID()
    let note = ScoreNotationProjection.SourceNote(
        id: source,
        chordID: source,
        writtenOnTick: 0,
        writtenDurationTicks: 3_840,
        writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter)
    )
    let staticScore = ScoreNotationProjection(sourceNotes: [note])
    #expect(staticScore.sourceNotes == [note])
    #expect(staticScore.performedOccurrences.count == 1)
    #expect(staticScore.performedOccurrences.first?.performanceEventIDs == [])
    #expect(staticScore.performedOccurrences.first?.sourceNoteID == source)
    #expect(staticScore.performedOccurrences.first?.handAssignment == .unknown)
    #expect(ScoreNotationProjection.Overlay.empty.activeEventIDs.isEmpty)

    let repeatID = ScoreNoteOccurrenceID(sourceID: source, occurrenceIndex: 1)
    let event = ScorePerformanceNoteEventID(performedNoteID: repeatID, generatedOrdinal: nil)
    let repeatOccurrence = ScoreNotationProjection.PerformedOccurrence(
        id: repeatID, sourceNoteID: source, performanceEventIDs: [event],
        writtenOnTick: 15_360, handAssignment: .init(hand: .right, provenance: .score)
    )
    let repeated = ScoreNotationProjection(
        sourceNotes: [note],
        performedOccurrences: staticScore.performedOccurrences + [repeatOccurrence]
    )
    let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [event], activeTickRange: 15_360..<19_200)
    #expect(repeated.sourceNotes == staticScore.sourceNotes)
    #expect(repeated.performedOccurrences.count == 2)
    #expect(repeated.performedOccurrences.last?.performanceEventIDs == [event])
    #expect(overlay.activeEventIDs == [event])
}

@Test func meterAndAttributesRetainStaffScope() {
    let global = ScoreEventScope(partID: "P1", staff: nil, voice: nil)
    let lower = ScoreEventScope(partID: "P1", staff: 2, voice: nil)
    let additive = ScoreMeter(
        components: [.init(beatGroups: [3, 2, 3], beatType: 8)],
        symbolToken: nil, isSenzaMisura: false, approximation: nil
    )
    let timeline = ScoreAttributeTimeline(
        timeSignatureEvents: [
            .init(tick: 0, meter: additive, scope: global),
            .init(tick: 3_840, beats: 3, beatType: 4, scope: lower)
        ],
        keySignatureEvents: [],
        clefEvents: []
    )
    #expect(timeline.meter(atTick: 3_840, partID: "P1", staffNumber: 1) == additive)
    #expect(timeline.meter(atTick: 3_840, partID: "P1", staffNumber: 2)?.displayText == "3/4")
    #expect(timeline.meter(atTick: 0, partID: "P2", staffNumber: 1) == nil)
}
