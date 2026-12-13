@testable import ScorePerformance
import Foundation
import MusicCore
import Testing

private let scheduleQuarter = ScoreTimebase.ticksPerQuarter

private func scheduleTempo() -> ScoreTempoMap {
    ScoreTempoMap(performanceEvents: [
        ScorePerformanceTempoEvent(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: 0, quarterBPM: 120, endTick: nil, endQuarterBPM: nil)
    ])
}

@Test(arguments: [-960, 0, 480, 960], [0.0, 1.25])
func arbitraryBoundaryWithoutEventsRetainsScheduleOrigin(startTick: Int, leadIn: Double) {
    let tempo = scheduleTempo()
    let schedule = ScorePerformanceTimeSchedule(timeline: .empty,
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
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 0, tick: q, kind: .noteOn(midi: 60, velocity: 80)),
        .init(id: 1, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 2, tick: q, kind: .noteOff(midi: 60)),
        .init(id: 3, tick: q, kind: .pauseSeconds(0.75)),
        .init(id: 4, tick: q, kind: .controlChange(controller: 64, value: 127)),
        .init(id: 5, tick: 3 * q, kind: .pauseSeconds(0.5))
    ])
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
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
    #expect(schedule.orderedScheduledEvents.map(\.timeSeconds) == times)
    #expect(schedule == ScorePerformanceTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0))
}

@Test(arguments: [0.0, 0.75])
func arbitraryBoundaryExcludesPausesBeforeRestart(leadIn: Double) {
    let q = scheduleQuarter
    let tempo = scheduleTempo()
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 0, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 1, tick: 3 * q, kind: .pauseSeconds(0.5))
    ])
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 2 * q, leadInSeconds: leadIn)
    #expect(schedule.timeSeconds(forEventID: 0) == nil)
    #expect(schedule.timeSeconds(atTick: 0, tickToSeconds: tempo.timeSeconds(atTick:)) == -1 + leadIn)
    #expect(schedule.timeSeconds(atTick: 2 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == leadIn)
    #expect(schedule.timeSeconds(forEventID: 1) == 1 + leadIn)
    #expect(schedule.timeSeconds(atTick: 4 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 1.5 + leadIn)

    let atPause = ScorePerformanceTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: q, leadInSeconds: leadIn)
    #expect(atPause.timeSeconds(atTick: q, tickToSeconds: tempo.timeSeconds(atTick:)) == 0.25 + leadIn)
    #expect(atPause.timeSeconds(atTick: 2 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 0.75 + leadIn)
}

@Test
func arbitraryBoundaryUsesTempoChangesAndKeepsFinalRestPause() {
    let q = scheduleQuarter
    let tempo = ScoreTempoMap(performanceEvents: [
        ScorePerformanceTempoEvent(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: 0, quarterBPM: 120, endTick: nil, endQuarterBPM: nil),
        ScorePerformanceTempoEvent(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: 2 * q, quarterBPM: 60, endTick: nil, endQuarterBPM: nil)
    ])
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 0, tick: 0, kind: .noteOn(midi: 60, velocity: 80)),
        .init(id: 1, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 2, tick: q, kind: .noteOff(midi: 60)),
        .init(id: 3, tick: 2 * q, kind: .tempo(quarterBPM: 60, endTick: nil, endQuarterBPM: nil))
    ])
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0, leadInSeconds: 1)
    #expect(schedule.timeSeconds(forEventID: 2) == 1.75)
    #expect(schedule.timeSeconds(atTick: 4 * q) == nil)
    #expect(schedule.timeSeconds(atTick: 4 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 4.25)
    #expect(schedule.timeSeconds(atTick: 3 * q, tickToSeconds: tempo.timeSeconds(atTick:)) == 3.25)
}

@Test
func orderedScheduleRetainsDuplicateIDsAcrossSameTickPauses() {
    let q = scheduleQuarter
    let tempo = scheduleTempo()
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 91, sourceEventID: "before", tick: q, kind: .noteOn(midi: 60, velocity: 80)),
        .init(id: -7, tick: q, kind: .pauseSeconds(0.125)),
        .init(id: 91, sourceEventID: "middle", tick: q, kind: .noteOn(midi: 62, velocity: 81)),
        .init(id: 500, tick: q, kind: .pauseSeconds(0.25)),
        .init(id: 91, sourceEventID: "after", tick: q, kind: .noteOn(midi: 64, velocity: 82)),
    ])
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: q, leadInSeconds: 0.5)
    #expect(schedule.timeSeconds(forEventID: 91) == 0.875)
    #expect(schedule.orderedScheduledEvents.map(\.timeSeconds) == [0.5, 0.625, 0.625, 0.875, 0.875])
    #expect(schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:)) == [
        .init(sourceEventID: "before", timeSeconds: 0.5, kind: .noteOn(midi: 60, velocity: 80)),
        .init(sourceEventID: "middle", timeSeconds: 0.625, kind: .noteOn(midi: 62, velocity: 81)),
        .init(sourceEventID: "after", timeSeconds: 0.875, kind: .noteOn(midi: 64, velocity: 82)),
    ])
}

@Test
func cutClosesNilSourceBeforeLaterPauseAndKeepsNegativeTimes() {
    let q = scheduleQuarter
    let tempo = scheduleTempo()
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 2, tick: 0, kind: .pauseSeconds(9)),
        .init(id: 44, tick: q, kind: .noteOn(midi: 60, velocity: 80)),
        .init(id: 100, tick: 3 * q, kind: .pauseSeconds(0.5)),
    ])
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
        tickToSeconds: tempo.timeSeconds(atTick:), startTick: q, leadInSeconds: -0.75)
    #expect(schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:), endTick: q + q / 2) == [
        .init(timeSeconds: -0.75, kind: .noteOn(midi: 60, velocity: 80)),
        .init(sourceEventID: "timeline:44", timeSeconds: -0.5, kind: .noteOff(midi: 60)),
    ])
    #expect(schedule.timeSeconds(forEventID: 2) == nil)
}
