import Foundation
import MusicCore
@testable import MusicXML
@testable import Practice
@testable import HappyPianistAVP
import Testing

private let defaultTempoScope = ScoreEventScope(partID: "P1", staff: nil, voice: nil)

@Test
func playbackSequenceBuilderBuildsPlanDerivedPerformanceSequence() async throws {
    let builder = PlaybackSequenceBuilder()
    let tempoMap = MusicXMLTempoMap(
        tempoEvents: [MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: defaultTempoScope)]
    )
    let timeline = AutoplayPerformanceTimeline(
        events: [
            AutoplayPerformanceTimeline.Event(
                id: 0,
                sourceEventID: "note-1",
                tick: 0,
                kind: .noteOn(midi: 60, velocity: 96)
            ),
            AutoplayPerformanceTimeline.Event(
                id: 1,
                sourceEventID: "note-1",
                tick: 480,
                kind: .noteOff(midi: 60)
            ),
        ]
    )

    let sequence = try await builder.buildPerformanceSequence(
        timeline: timeline,
        tempoMap: tempoMap,
        startTick: 0,
        endTick: nil,
        leadInSeconds: 0.05
    )

    #expect(sequence.midiData.isEmpty == false)
    #expect(sequence.durationSeconds > 0)
    #expect(sequence.events.map(\.sourceEventID) == ["note-1", "note-1"])
}

@Test
func nativeSamplerPlaysReferenceAndExportedTakeMIDI() async throws {
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, sourceEventID: "note-1", tick: 0, kind: .noteOn(midi: 60, velocity: 90)),
        .init(id: 1, sourceEventID: "note-1", tick: ScoreTimebase.ticksPerQuarter * 2, kind: .noteOff(midi: 60)),
    ])
    let reference = try await PlaybackSequenceBuilder().buildPerformanceSequence(
        timeline: timeline,
        tempoMap: MusicXMLTempoMap(
            tempoEvents: [MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: defaultTempoScope)]
        ),
        startTick: 0,
        endTick: nil,
        leadInSeconds: 0
    )
    let take = RecordingTake(name: "Native MIDI round trip", events: [
        .init(time: 0, kind: .noteOn(midi: 64, velocity: 90)),
        .init(time: 1, kind: .noteOff(midi: 64)),
    ])
    let takeSequence = try RecordingTakeSequenceAdapter().buildSequence(from: take)
    let exported = try RecordingMIDIExportService().makeMIDIExport(from: take)
    #expect(exported.data == takeSequence.midiData)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent(exported.fileName)
    try exported.data.write(to: url)
    let reopened = PracticeSequencerSequence(
        midiData: try Data(contentsOf: url),
        durationSeconds: takeSequence.durationSeconds,
        events: takeSequence.events,
        outputApproximations: takeSequence.outputApproximations
    )
    for sequence in [reference, reopened] {
        let service = AVAudioSequencerPracticePlaybackService(soundFontResourceName: "SalC5Light2")
        do {
            try await service.load(sequence: sequence)
            try await service.play(fromSeconds: 0)
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(3))
            var elapsed = await service.currentSeconds()
            while elapsed < 0.1, clock.now < deadline {
                try await clock.sleep(for: .milliseconds(20))
                elapsed = await service.currentSeconds()
            }
            #expect(elapsed >= 0.1, "Native sequencer must advance after loading generated MIDI")
        } catch {
            await service.stop(resetCommands: PerformanceTransportReducer.fullResetCommands)
            throw error
        }
        await service.stop(resetCommands: PerformanceTransportReducer.fullResetCommands)
    }
}

@Test
func playbackSequenceBuilderClosesPlanNotesAtReplayBoundary() async throws {
    let builder = PlaybackSequenceBuilder()
    let tempoMap = MusicXMLTempoMap(
        tempoEvents: [MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: defaultTempoScope)]
    )
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, sourceEventID: "note-1", tick: 0, kind: .noteOn(midi: 60, velocity: 96)),
        .init(id: 1, sourceEventID: "note-1", tick: 480, kind: .noteOff(midi: 60)),
        .init(id: 2, sourceEventID: "note-2", tick: 480, kind: .noteOn(midi: 62, velocity: 80)),
    ])

    let sequence = try await builder.buildPerformanceSequence(
        timeline: timeline,
        tempoMap: tempoMap,
        startTick: 0,
        endTick: 240,
        leadInSeconds: 0.05
    )

    #expect(sequence.events.map(\.kind) == [
        .noteOn(midi: 60, velocity: 96),
        .noteOff(midi: 60),
    ])
    #expect(sequence.events.map(\.sourceEventID) == ["note-1", "note-1"])
}

@Test
func playbackSequenceBuilderPreservesPolyphonicIdentityAtReplayBoundary() async throws {
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, sourceEventID: "voice-1", tick: 0, kind: .noteOn(midi: 60, velocity: 72)),
        .init(id: 1, sourceEventID: "voice-2", tick: 0, kind: .noteOn(midi: 60, velocity: 88)),
        .init(id: 2, sourceEventID: "voice-1", tick: 480, kind: .noteOff(midi: 60)),
        .init(id: 3, sourceEventID: "voice-2", tick: 480, kind: .noteOff(midi: 60)),
    ])

    let sequence = try await PlaybackSequenceBuilder().buildPerformanceSequence(
        timeline: timeline,
        tempoMap: MusicXMLTempoMap(
            tempoEvents: [MusicXMLTempoEvent(tick: 0, quarterBPM: 120, scope: defaultTempoScope)]
        ),
        startTick: 0,
        endTick: 240,
        leadInSeconds: 0
    )

    #expect(sequence.events.map(\.sourceEventID) == ["voice-1", "voice-2", "voice-1", "voice-2"])
    #expect(sequence.events.map(\.kind) == [
        .noteOn(midi: 60, velocity: 72),
        .noteOn(midi: 60, velocity: 88),
        .noteOff(midi: 60),
        .noteOff(midi: 60),
    ])
}
