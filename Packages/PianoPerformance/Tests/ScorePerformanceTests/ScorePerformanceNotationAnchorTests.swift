import Foundation
import MusicCore
@testable import ScorePerformance
import Testing

@Test
func notationAnchorsKeepNoteTimesAcrossPause() {
    let quarter = ScoreTimebase.ticksPerQuarter
    let tempo = ScoreTempoMap(performanceEvents: [])
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 2, tick: quarter, kind: .pauseSeconds(1.0)),
        .init(id: 3, sourceEventID: "note-60", tick: quarter, kind: .noteOn(midi: 60, velocity: 96)),
        .init(id: 6, sourceEventID: "note-60", tick: quarter * 2, kind: .noteOff(midi: 60)),
    ], notationAnchorTicks: [0, quarter, quarter * 2])
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
    #expect(schedule.timeSeconds(atTick: quarter) == 1.5)
    #expect(schedule.timeSeconds(atTick: quarter * 2) == 2.0)
    #expect(schedule.timeSeconds(forEventID: 3) == 1.5)
    #expect(schedule.timeSeconds(forEventID: 6) == 2.0)
    #expect(schedule.notationAnchors.map(\.timeSeconds) == [0, 1.5, 2.0])
    #expect(schedule.notationAnchors.map(\.tick) == [0, quarter, quarter * 2])
}
