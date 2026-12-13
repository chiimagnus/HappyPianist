import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import ScorePreparation
@testable import HappyPianistAVP
import Testing

@Test
func despacitoFixtureKeepsScheduledReleaseGapAndRepeatedAnchors() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
        .parse(fileURL: testFixtureURL("DESPACITOHighlightRegression.musicxml"))
    let plan = makeTestScorePerformancePlan(from: score, expressivity: MusicXMLExpressivityOptions())
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
    let c4 = plan.noteEvents.filter { $0.midiNote == 60 }
    let q = ScoreTimebase.ticksPerQuarter
    #expect(c4.count == 2)
    #expect(Set(c4.map(\.performedOnTick)) == [0, q * 3 / 2])
    #expect(c4.contains { $0.performedOffTick == q })
    #expect(!c4.contains { $0.performedOnTick <= q && q < $0.performedOffTick })
    #expect(schedule.notationAnchors.contains { $0.tick == q })
    #expect(schedule.notationAnchors.contains { $0.tick == q * 3 / 2 })
    #expect(plan.noteEvents.filter { $0.performedOnTick == q * 3 / 2 }.map(\.midiNote) == [60, 64])
    #expect(plan.noteEvents.count { $0.midiNote == 67 } == 1)
}
