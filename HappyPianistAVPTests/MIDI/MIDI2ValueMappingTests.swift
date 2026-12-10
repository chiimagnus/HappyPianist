@testable import MusicXML
import MusicCore
import MIDIIO
@testable import Practice
@testable import HappyPianistAVP
import Testing

private let hostTimeTestScope = ScoreEventScope(partID: "P1", staff: nil, voice: nil)

@Test
func midiHostTimeConverterConsumesTempoPauseAndSeekAdjustedTransportTime() {
    let tempoMap = MusicXMLTempoMap(tempoEvents: [
        MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: hostTimeTestScope),
        MusicXMLTempoEvent(tick: ScoreTimebase.ticksPerQuarter, quarterBPM: 60, scope: hostTimeTestScope),
    ])
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, tick: 0, kind: .noteOn(midi: 60, velocity: 90)),
        .init(id: 1, tick: ScoreTimebase.ticksPerQuarter, kind: .pauseSeconds(1)),
        .init(id: 2, tick: ScoreTimebase.ticksPerQuarter, kind: .noteOn(midi: 62, velocity: 90)),
        .init(id: 3, tick: ScoreTimebase.ticksPerQuarter * 2, kind: .noteOff(midi: 62)),
    ])
    let schedule = PracticeSequencerSequenceBuilder().buildPerformanceEventSchedule(
        timeline: timeline,
        tempoMap: tempoMap,
        startTick: 0
    )
    let converter = MIDIHostTimeConverter(
        currentHostTime: { 10000 },
        hostTicksPerSecond: 1000
    )
    let origin = converter.origin(atTransportSeconds: schedule[1].timeSeconds)

    #expect(schedule.map(\.timeSeconds) == [0, 1.5, 2.5])
    #expect(converter.hostTime(atTransportSeconds: schedule[1].timeSeconds, relativeTo: origin) == 10000)
    #expect(converter.hostTime(atTransportSeconds: schedule[2].timeSeconds, relativeTo: origin) == 11000)
}
