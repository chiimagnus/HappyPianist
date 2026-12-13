import ScorePerformance
@testable import ScorePreparation
import Foundation
import MusicCore
@testable import MusicXML
@testable import HappyPianistAVP
import Testing

@Test
func tempoMapFixedBPMTickToSeconds() {
    let map = MusicXMLTempoAdapter.makeMap(
        tempoEvents: [
            MusicXMLTempoEvent(
                tick: 0,
                quarterBPM: 120,
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
        ]
    )

    #expect(abs(map.timeSeconds(atTick: 0) - 0) < 0.000_1)
    #expect(abs(map.timeSeconds(atTick: ScoreTimebase.ticksPerQuarter) - 0.5) < 0.000_1)
    #expect(abs(map.timeSeconds(atTick: ScoreTimebase.ticksPerQuarter * 2) - 1.0) < 0.000_1)
    #expect(abs(map.durationSeconds(fromTick: ScoreTimebase.ticksPerQuarter, toTick: ScoreTimebase.ticksPerQuarter * 2) - 0.5) < 0.000_1)
}

@Test
func tempoMapIntegratesAcrossTempoChange() {
    let map = MusicXMLTempoAdapter.makeMap(
        tempoEvents: [
            MusicXMLTempoEvent(
                tick: 0,
                quarterBPM: 120,
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
            MusicXMLTempoEvent(
                tick: ScoreTimebase.ticksPerQuarter,
                quarterBPM: 60,
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
        ]
    )

    #expect(abs(map.durationSeconds(fromTick: 0, toTick: ScoreTimebase.ticksPerQuarter) - 0.5) < 0.000_1)
    #expect(abs(map.durationSeconds(fromTick: ScoreTimebase.ticksPerQuarter, toTick: ScoreTimebase.ticksPerQuarter * 2) - 1.0) < 0.000_1)
    #expect(abs(map.timeSeconds(atTick: ScoreTimebase.ticksPerQuarter * 2) - 1.5) < 0.000_1)
}

@Test
func tempoMapInsertsTickZeroWhenFirstEventIsLater() {
    let map = MusicXMLTempoAdapter.makeMap(
        tempoEvents: [
            MusicXMLTempoEvent(
                tick: ScoreTimebase.ticksPerQuarter,
                quarterBPM: 60,
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
        ]
    )

    #expect(abs(map.timeSeconds(atTick: ScoreTimebase.ticksPerQuarter) - 1.0) < 0.000_1)
}

@Test
func tempoMapIntegratesAcrossLinearRitardandoRamp() {
    let map = MusicXMLTempoAdapter.makeMap(
        tempoEvents: [
            MusicXMLTempoEvent(
                tick: 0,
                quarterBPM: 120,
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
            MusicXMLTempoEvent(
                tick: ScoreTimebase.ticksPerQuarter,
                quarterBPM: 60,
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
        ],
        tempoRamps: [
            MusicXMLTempoAdapter.TempoRamp(startTick: 0, endTick: ScoreTimebase.ticksPerQuarter, startQuarterBPM: 120, endQuarterBPM: 60),
        ]
    )

    #expect(abs(map.durationSeconds(fromTick: 0, toTick: ScoreTimebase.ticksPerQuarter) - log(2)) < 0.000_1)
}

@Test
func tempoMapReportsTickDomainBPMInsideRamp() {
    let scope = MusicXMLScope(partID: "P1", staff: nil, voice: nil)
    let map = MusicXMLTempoAdapter.makeMap(
        tempoEvents: [
            MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: scope),
            MusicXMLTempoEvent(tick: ScoreTimebase.ticksPerQuarter, quarterBPM: 60, scope: scope),
        ],
        tempoRamps: [
            MusicXMLTempoAdapter.TempoRamp(
                startTick: 0,
                endTick: ScoreTimebase.ticksPerQuarter,
                startQuarterBPM: 120,
                endQuarterBPM: 60,
                scope: MusicXMLCoreMapping.scope(scope)
            ),
        ]
    )

    #expect(map.quarterBPM(atTick: 0) == 120)
    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter / 4) == 105)
    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter / 2) == 90)
    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter * 3 / 4) == 75)
    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter) == 60)
}

@Test
func tempoMapDerivedFromPerformancePlanKeepsRampEndpointTempo() {
    let map = ScoreTempoMap(performanceEvents: [
        ScorePerformanceTempoEvent(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: 0,
            quarterBPM: 120,
            endTick: nil,
            endQuarterBPM: nil
        ),
        ScorePerformanceTempoEvent(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: ScoreTimebase.ticksPerQuarter,
            quarterBPM: 120,
            endTick: ScoreTimebase.ticksPerQuarter * 2,
            endQuarterBPM: 60
        ),
    ])

    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter * 3 / 2) == 90)
    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter * 2) == 60)
    #expect(map.quarterBPM(atTick: ScoreTimebase.ticksPerQuarter * 3) == 60)
    #expect(abs(map.durationSeconds(fromTick: ScoreTimebase.ticksPerQuarter * 2, toTick: ScoreTimebase.ticksPerQuarter * 3) - 1) < 0.000_1)
}
