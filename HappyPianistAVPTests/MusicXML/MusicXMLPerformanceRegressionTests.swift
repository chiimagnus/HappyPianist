import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import ScorePreparation
@testable import HappyPianistAVP
import Testing

@Test
@MainActor
func realScorePerformanceTimelineKeepsNoteOnAndNotationAnchorSynchronized() throws {
    let fixture = try PianoPerformanceFixtureLoader().fixture(id: "musicxml-autoplay-regression")
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: fixture.url)
    let plan = makeTestScorePerformancePlan(from: score, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true,
        arpeggiateEnabled: true, wordsSemanticsEnabled: true))
    let words = MusicXMLWordsSemanticsInterpreter().interpret(wordsEvents: score.wordsEvents, tempoEvents: score.tempoEvents)
    let tempo = MusicXMLTempoAdapter.makeMap(
        tempoEvents: score.tempoEvents + words.derivedTempoEvents, tempoRamps: words.derivedTempoRamps, partID: "P1")
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
    let first = try #require(plan.noteEvents.first)
    let firstNoteOn = try #require(schedule.orderedScheduledEvents.first {
        $0.event.sourceEventID == first.id.description && $0.event.kind == .noteOn(midi: first.midiNote, velocity: first.velocity)
    })
    let firstAnchor = try #require(schedule.notationAnchors.first)
    #expect(firstNoteOn.event.tick == first.performedOnTick)
    #expect(firstAnchor.tick == firstNoteOn.event.tick)
    #expect(firstAnchor.timeSeconds == firstNoteOn.timeSeconds)
    #expect(score.wordsEvents.contains { $0.text == "rit." })
    #expect(score.notes.contains { $0.attackTicks != nil && $0.releaseTicks != nil })
    #expect(score.notes.contains { $0.articulations.contains(.staccato) })
    #expect(score.fermataEvents.isEmpty == false)
}
