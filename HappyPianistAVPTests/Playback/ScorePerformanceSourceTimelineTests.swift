import Foundation
import MusicCore
@testable import ScorePerformance
@testable import MusicXML
@testable import ScorePreparation
@testable import HappyPianistAVP
import Testing

@Test
func polyphonicUnisonFixturePreservesIdentityAcrossRetriggerAndTie() throws {
    let plan = try timelineFixturePlan(id: "polyphonic-unison-retrigger")
    let unisonNotes = plan.noteEvents.filter { $0.midiNote == 60 }
    let tiedNote = try #require(unisonNotes.first { $0.voice == 1 })
    let firstVoiceTwoNote = try #require(unisonNotes.first {
        $0.voice == 2 && $0.performedOnTick == 0
    })
    let retriggeredNote = try #require(unisonNotes.first {
        $0.voice == 2 && $0.performedOnTick == ScoreTimebase.ticksPerQuarter
    })

    #expect(tiedNote.performedOnTick == 0)
    #expect(tiedNote.performedOffTick == ScoreTimebase.ticksPerQuarter * 5)

    let eventsAtStart = makeTimeline(plan: plan).events.filter { $0.tick == 0 }
    let eventsAtRetrigger = makeTimeline(plan: plan).events.filter { $0.tick == ScoreTimebase.ticksPerQuarter }
    #expect(eventsAtStart.compactMap { event -> String? in
        if case .noteOn(midi: 60, _) = event.kind { event.sourceEventID } else { nil }
    } == [tiedNote.id.description, firstVoiceTwoNote.id.description].sorted())
    #expect(eventsAtRetrigger.map(\.kind) == [
        .noteOff(midi: 60),
        .noteOff(midi: 60),
        .noteOn(midi: 60, velocity: retriggeredNote.velocity),
    ])
    #expect(Set(eventsAtRetrigger.prefix(2).compactMap(\.sourceEventID)) == [
        tiedNote.id.description,
        firstVoiceTwoNote.id.description,
    ])
    #expect(eventsAtRetrigger.last?.sourceEventID == retriggeredNote.id.description)

    let reduction = PerformanceTransportReducer().reduce(notes: plan.noteEvents.map {
        PerformanceTransportReducer.Note(
            eventID: $0.id,
            midiNote: $0.midiNote,
            velocity: $0.velocity,
            onTick: $0.performedOnTick,
            offTick: $0.performedOffTick
        )
    })
    #expect(reduction.retriggeredEventCount == 1)
    #expect(reduction.preventedStaleOffCount == 1)
    #expect(reduction.orphanOffCount == 0)
}

@Test
func rangeStartFixtureRestoresHeldLatchedAndRepedalStateWithResetSnapshot() throws {
    let plan = try timelineFixturePlan(id: "range-start-held-notes")
    let activeRange = try timelineActiveRange(startTick: ScoreTimebase.ticksPerQuarter * 4, endTick: ScoreTimebase.ticksPerQuarter * 8)
    let heldNote = try #require(plan.noteEvents.first { $0.midiNote == 60 })
    let latchedNote = try #require(plan.noteEvents.first { $0.midiNote == 64 })
    let rangeNote = try #require(plan.noteEvents.first { $0.midiNote == 67 })
    let timeline = makeTimeline(plan: plan, activeRange: activeRange)

    let soundEvents = timeline.events.filter {
        if case .noteOn = $0.kind { return true }
        if case .noteOff = $0.kind { return true }
        return false
    }
    #expect(soundEvents.map(\.tick) == [ScoreTimebase.ticksPerQuarter * 4, ScoreTimebase.ticksPerQuarter * 4, ScoreTimebase.ticksPerQuarter * 5, ScoreTimebase.ticksPerQuarter * 5, ScoreTimebase.ticksPerQuarter * 6, ScoreTimebase.ticksPerQuarter * 7])
    #expect(soundEvents.map(\.kind) == [
        .noteOn(midi: 60, velocity: heldNote.velocity),
        .noteOn(midi: 64, velocity: latchedNote.velocity),
        .noteOff(midi: 60),
        .noteOff(midi: 64),
        .noteOn(midi: 67, velocity: rangeNote.velocity),
        .noteOff(midi: 67),
    ])
    #expect(soundEvents.map(\.sourceEventID) == [
        heldNote.id.description,
        latchedNote.id.description,
        heldNote.id.description,
        latchedNote.id.description,
        rangeNote.id.description,
        rangeNote.id.description,
    ])
    #expect(timeline.rangeStartApproximations == [
        .reattackedHeldNote(eventID: heldNote.id),
        .reattackedSustainedNote(eventID: latchedNote.id),
    ])

    let controllers = timeline.events.filter {
        if case .controlChange = $0.kind { return true }
        return false
    }
    #expect(controllers.map(\.tick) == [ScoreTimebase.ticksPerQuarter * 4, ScoreTimebase.ticksPerQuarter * 5, ScoreTimebase.ticksPerQuarter * 6, ScoreTimebase.ticksPerQuarter * 8])
    #expect(controllers.map(\.kind) == [
        .controlChange(controller: 64, value: 127),
        .controlChange(controller: 64, value: 0),
        .controlChange(controller: 64, value: 127),
        .controlChange(controller: 64, value: 0),
    ])
}

@Test
func autoplayPerformanceSnapshotPreservesSourceIdentityAndSortedPositions() {
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 0, sourceEventID: "note-1", tick: 0, kind: .noteOn(midi: 60, velocity: 72)),
        .init(id: 1, sourceEventID: "note-1", tick: 480, kind: .noteOff(midi: 60)),
    ])

    let snapshot = PerformanceEventSnapshot().encode(timeline)
    expectSnapshot(
        snapshot,
        equals: """
        position=0|eventID=0|sourceEventID=note-1|tick=0|kind=noteOn:60:72
        position=1|eventID=1|sourceEventID=note-1|tick=480|kind=noteOff:60
        """
    )
}

private func timelineFixturePlan(id: String) throws -> ScorePerformancePlan {
    let fixture = try PianoPerformanceFixtureLoader().fixture(id: id)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: fixture.url)
    return makeTestScorePerformancePlan(
        from: score,
        expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true,
            arpeggiateEnabled: true, wordsSemanticsEnabled: true)
    )
}

private func makeTimeline(
    plan: ScorePerformancePlan,
    handSelection: ScorePerformanceHandSelection = .both,
    activeRange: ScorePerformanceRange? = nil
) -> ScorePerformanceTimeline {
    ScorePerformanceTimeline.build(
        plan: plan,
        tempoMap: ScoreTempoMap(performanceEvents: []),
        handSelection: handSelection,
        activeRange: activeRange
    )
}

private func timelineActiveRange(startTick: Int = 0, endTick: Int = 480) throws -> ScorePerformanceRange {
    return ScorePerformanceRange(tickRange: startTick ..< endTick)
}
