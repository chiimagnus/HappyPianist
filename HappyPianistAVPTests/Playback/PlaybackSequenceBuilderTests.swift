@testable import ScorePerformance
import Foundation
import MusicCore
@testable import HappyPianistAVP
import Testing


@Test
func playbackSequenceBuilderBuildsPlanDerivedPerformanceSequence() async throws {
    let builder = RecitalMIDISequenceBuilder()
    let tempoMap = ScoreTempoMap(performanceEvents: [])
    let timeline = ScorePerformanceTimeline(
        events: [
            ScorePerformanceTimeline.Event(
                id: 0,
                sourceEventID: "note-1",
                tick: 0,
                kind: .noteOn(midi: 60, velocity: 96)
            ),
            ScorePerformanceTimeline.Event(
                id: 1,
                sourceEventID: "note-1",
                tick: 480,
                kind: .noteOff(midi: 60)
            ),
        ]
    )

    let sequence = try builder.buildSequence(from: ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempoMap.timeSeconds(atTick:), startTick: 0, leadInSeconds: 0.05).channelEvents(tickToSeconds: tempoMap.timeSeconds(atTick:), endTick: nil))

    #expect(sequence.midiData.isEmpty == false)
    #expect(sequence.durationSeconds > 0)
    #expect(sequence.events.map(\.sourceEventID) == ["note-1", "note-1"])
}

@Test
func playbackSequenceBuilderClosesPlanNotesAtReplayBoundary() async throws {
    let builder = RecitalMIDISequenceBuilder()
    let tempoMap = ScoreTempoMap(performanceEvents: [])
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 0, sourceEventID: "note-1", tick: 0, kind: .noteOn(midi: 60, velocity: 96)),
        .init(id: 1, sourceEventID: "note-1", tick: 480, kind: .noteOff(midi: 60)),
        .init(id: 2, sourceEventID: "note-2", tick: 480, kind: .noteOn(midi: 62, velocity: 80)),
    ])

    let sequence = try builder.buildSequence(from: ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempoMap.timeSeconds(atTick:), startTick: 0, leadInSeconds: 0.05).channelEvents(tickToSeconds: tempoMap.timeSeconds(atTick:), endTick: 240))

    #expect(sequence.events.map(\.kind) == [
        .noteOn(midi: 60, velocity: 96),
        .noteOff(midi: 60),
    ])
    #expect(sequence.events.map(\.sourceEventID) == ["note-1", "note-1"])
}

@Test
func playbackSequenceBuilderPreservesPolyphonicIdentityAtReplayBoundary() async throws {
    let timeline = ScorePerformanceTimeline(events: [
        .init(id: 0, sourceEventID: "voice-1", tick: 0, kind: .noteOn(midi: 60, velocity: 72)),
        .init(id: 1, sourceEventID: "voice-2", tick: 0, kind: .noteOn(midi: 60, velocity: 88)),
        .init(id: 2, sourceEventID: "voice-1", tick: 480, kind: .noteOff(midi: 60)),
        .init(id: 3, sourceEventID: "voice-2", tick: 480, kind: .noteOff(midi: 60)),
    ])

    let builder = RecitalMIDISequenceBuilder()
    let tempoMap = ScoreTempoMap(performanceEvents: [])
    let sequence = try builder.buildSequence(from: ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempoMap.timeSeconds(atTick:), startTick: 0, leadInSeconds: 0).channelEvents(tickToSeconds: tempoMap.timeSeconds(atTick:), endTick: 240))

    #expect(sequence.events.map(\.sourceEventID) == ["voice-1", "voice-2", "voice-1", "voice-2"])
    #expect(sequence.events.map(\.kind) == [
        .noteOn(midi: 60, velocity: 72),
        .noteOn(midi: 60, velocity: 88),
        .noteOff(midi: 60),
        .noteOff(midi: 60),
    ])
}
