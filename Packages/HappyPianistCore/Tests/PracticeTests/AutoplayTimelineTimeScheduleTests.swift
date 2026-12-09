import Foundation
import MusicCore
@testable import MusicXML
@testable import Practice
import Testing

private let scheduleQuarter = ScoreTimebase.ticksPerQuarter
private let scheduleScope = ScoreEventScope(partID: "P1", staff: nil, voice: nil)

private func scheduleTempo() -> MusicXMLTempoMap {
    MusicXMLTempoMap(tempoEvents: [
        MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: scheduleScope)
    ])
}

@Test(arguments: [-960, 0, 480, 960], [0.0, 1.25])
func arbitraryBoundaryWithoutEventsRetainsScheduleOrigin(startTick: Int, leadIn: Double) {
    let tempo = scheduleTempo()
    let schedule = AutoplayTimelineTimeSchedule(timeline: .empty,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: startTick, leadInSeconds: leadIn)
    for tick in [0, 240, 960, 1920] {
        #expect(schedule.timeSeconds(atTick: tick) == nil)
        #expect(schedule.timeSeconds(atTick: tick, tickToSeconds: tempo.timeSeconds(atTick:))
            == tempo.timeSeconds(atTick: tick) - tempo.timeSeconds(atTick: max(0, startTick)) + leadIn)
    }
}

@Test
func arbitraryBoundaryKeepsPauseOrderAndEventIdentity() {
    let q = scheduleQuarter
    let tempo = scheduleTempo()
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, tick: q, kind: .advanceStep(index: 0)),
        .init(id: 1, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 2, tick: q, kind: .noteOff(midi: 60)),
        .init(id: 3, tick: q, kind: .pauseSeconds(0.75)),
        .init(id: 4, tick: q, kind: .advanceGuide(index: 0, guideID: 0)),
        .init(id: 5, tick: 3 * q, kind: .pauseSeconds(0.5))
    ])
    let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
    let times = [0.5, 0.75, 0.75, 1.5, 1.5, 3.0]
    for (event, seconds) in zip(timeline.events, times) {
        #expect(schedule.timeSeconds(forEventID: event.id) == seconds)
    }
    #expect(schedule.timeSeconds(atTick: q) == 1.5)
    #expect(schedule.timeSeconds(atTick: q, tickToSeconds: tempo.timeSeconds(atTick:)) == 1.5)
    #expect(schedule.timeSeconds(atTick: q - 1, tickToSeconds: tempo.timeSeconds(atTick:))
        == tempo.timeSeconds(atTick: q - 1))
    #expect(schedule.timeSeconds(atTick: q + 1, tickToSeconds: tempo.timeSeconds(atTick:))
        == tempo.timeSeconds(atTick: q + 1) + 1)
    #expect(schedule.timeSeconds(atTick: 2 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 2)
    #expect(schedule.timeSeconds(atTick: 4 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 3.5)
    #expect(schedule.scheduledCursorEvents.map(\.timeSeconds) == [0.5, 1.5])
    #expect(schedule == AutoplayTimelineTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0))
}

@Test(arguments: [0.0, 0.75])
func arbitraryBoundaryExcludesPausesBeforeRestart(leadIn: Double) {
    let q = scheduleQuarter
    let tempo = scheduleTempo()
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 1, tick: 3 * q, kind: .pauseSeconds(0.5))
    ])
    let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 2 * q, leadInSeconds: leadIn)
    #expect(schedule.timeSeconds(forEventID: 0) == nil)
    #expect(schedule.timeSeconds(atTick: 0, tickToSeconds: tempo.timeSeconds(atTick:)) == -1 + leadIn)
    #expect(schedule.timeSeconds(atTick: 2 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == leadIn)
    #expect(schedule.timeSeconds(forEventID: 1) == 1 + leadIn)
    #expect(schedule.timeSeconds(atTick: 4 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 1.5 + leadIn)

    let atPause = AutoplayTimelineTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: q, leadInSeconds: leadIn)
    #expect(atPause.timeSeconds(atTick: q, tickToSeconds: tempo.timeSeconds(atTick:)) == 0.25 + leadIn)
    #expect(atPause.timeSeconds(atTick: 2 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 0.75 + leadIn)
}

@Test
func arbitraryBoundaryUsesTempoChangesAndKeepsFinalRestPause() {
    let q = scheduleQuarter
    let tempo = MusicXMLTempoMap(tempoEvents: [
        MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: scheduleScope),
        MusicXMLTempoEvent(tick: 2 * q, quarterBPM: 60, scope: scheduleScope)
    ])
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, tick: 0, kind: .noteOn(midi: 60, velocity: 80)),
        .init(id: 1, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 2, tick: q, kind: .noteOff(midi: 60)),
        .init(id: 3, tick: 2 * q, kind: .tempo(quarterBPM: 60, endTick: nil, endQuarterBPM: nil))
    ])
    let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0, leadInSeconds: 1)
    #expect(schedule.timeSeconds(forEventID: 2) == 1.75)
    #expect(schedule.timeSeconds(atTick: 4 * q) == nil)
    #expect(schedule.timeSeconds(atTick: 4 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 4.25)
    #expect(schedule.timeSeconds(atTick: 3 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 3.25)
}
