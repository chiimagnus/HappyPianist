import Foundation
import MusicCore
import Practice
import MusicXML
import Diagnostics
@testable import HappyPianistAVP
import Testing

@MainActor
private final class CapturingPracticeSessionEffectHandler: PracticeSessionEffectHandlerProtocol {
    private(set) var effects: [PracticeSessionEffect] = []

    func handle(effect: PracticeSessionEffect) {
        effects.append(effect)
    }
}

@MainActor
private final class FakeSequencerPlaybackService: TestPracticeSequencerPlaybackService {
    private(set) var stopCallCount = 0
    private(set) var loadCallCount = 0
    private(set) var playCallCount = 0
    private(set) var loadedSequence: PracticeSequencerSequence?

    var currentSecondsValue: TimeInterval = 0

    func warmUp() throws {}

    func stop(resetCommands _: [PerformanceTransportCommand]) {
        stopCallCount += 1
    }

    var onLoad: (() throws -> Void)?
    func load(sequence: PracticeSequencerSequence) throws {
        loadCallCount += 1
        loadedSequence = sequence
        try onLoad?()
    }

    func play(fromSeconds _: TimeInterval) throws {
        playCallCount += 1
    }

    func currentSeconds() -> TimeInterval {
        currentSecondsValue
    }

    func playOneShot(commands _: [PracticePlaybackCommand], durationSeconds _: TimeInterval) throws {}
    func execute(commands _: [PracticePlaybackCommand]) throws {}
    func stopAllLiveNotes() {}
}

private struct YieldingSleeper: SleeperProtocol {
    func sleep(for _: Duration) async throws {
        await Task.yield()
    }
}

@Test
@MainActor
func manualReplayProjectsCanonicalPlanAndRestoresRecognitionAfterCompletion() async throws {
    let sequencer = FakeSequencerPlaybackService()
    sequencer.currentSecondsValue = 0.125

    let stateStore = PracticeSessionHostState()
    stateStore.steps = [
        PracticeStep(tick: 0, notes: [PracticeStepNote(midiNote: 60, staff: 1, handAssignment: .unknown)]),
        PracticeStep(tick: ScoreTimebase.ticksPerQuarter, notes: [PracticeStepNote(midiNote: 62, staff: 1, handAssignment: .unknown)]),
        PracticeStep(tick: ScoreTimebase.ticksPerQuarter * 2, notes: [PracticeStepNote(midiNote: 67, staff: 1, handAssignment: .unknown)]),
    ]
    stateStore.performancePlan = makeTestScorePerformancePlan(notes: [
        TestScorePerformanceNote(midiNote: 55, velocity: 70, onTick: 0, offTick: ScoreTimebase.ticksPerQuarter * 3 / 2),
        TestScorePerformanceNote(midiNote: 62, velocity: 31, onTick: ScoreTimebase.ticksPerQuarter, offTick: ScoreTimebase.ticksPerQuarter * 5 / 4),
        TestScorePerformanceNote(midiNote: 65, velocity: 99, onTick: ScoreTimebase.ticksPerQuarter * 9 / 8, offTick: ScoreTimebase.ticksPerQuarter * 3 / 2),
    ], tempoEvents: [
        ScorePerformanceTempoEvent(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: 0,
            quarterBPM: 120,
            endTick: nil,
            endQuarterBPM: nil
        ),
    ], controllerEvents: [
        ScorePerformanceControllerEvent(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: ScoreTimebase.ticksPerQuarter / 2,
            controllerNumber: 64,
            value: 48,
            outputCapabilityRequirement: .continuousControlChange
        ),
        ScorePerformanceControllerEvent(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: ScoreTimebase.ticksPerQuarter * 5 / 4,
            controllerNumber: 64,
            value: 100,
            outputCapabilityRequirement: .continuousControlChange
        ),
    ], annotations: [
        ScorePerformanceAnnotation(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: ScoreTimebase.ticksPerQuarter * 3 / 2,
            durationTicks: ScoreTimebase.ticksPerQuarter / 2,
            kind: .pause,
            text: "fermata",
            provenance: []
        ),
    ])
    stateStore.currentStepIndex = 1
    stateStore.isAudioRecognitionRunning = true

    stateStore.highlightGuides = [
        PianoHighlightGuide(
            id: 0,
            kind: .trigger,
            tick: 0,
            durationTicks: nil,
            practiceStepIndex: 0,
            activeNotes: [],
            triggeredNotes: [],
            releasedMIDINotes: []
        ),
        PianoHighlightGuide(
            id: 1,
            kind: .trigger,
            tick: ScoreTimebase.ticksPerQuarter,
            durationTicks: nil,
            practiceStepIndex: 1,
            activeNotes: [],
            triggeredNotes: [],
            releasedMIDINotes: []
        ),
    ]

    let effectHandler = CapturingPracticeSessionEffectHandler()
    let service = PracticeManualReplayService(
        sleeper: YieldingSleeper(),
        sequencerPlaybackService: sequencer,
        playbackSequenceBuilder: PlaybackSequenceBuilder(),
        stateStore: stateStore,
        effectHandler: effectHandler
    )

    stateStore.pressedNotes = [81] // A silent, observed user contact is not a replayed key.
    service.startManualReplay(with: ManualReplayPlan(stepRange: 1 ..< 2))
    for _ in 0 ..< 240 {
        if service.piano.output.notes == [55, 62, 65] { break }
        try? await Task.sleep(for: .milliseconds(1))
    }
    #expect(service.piano.output.notes == [55, 62, 65])
    #expect(!service.piano.output.sustain)
    sequencer.currentSecondsValue = 0.25
    for _ in 0 ..< 240 {
        if service.piano.output.sustain { break }
        try? await Task.sleep(for: .milliseconds(1))
    }
    #expect(service.piano.output.notes == [55, 65])
    #expect(service.piano.output.sustain)
    #expect(stateStore.pressedNotes == [81])
    sequencer.currentSecondsValue = 999
    for _ in 0 ..< 240 {
        if stateStore.isManualReplayPlaying == false, sequencer.loadCallCount == 1 { break }
        try? await Task.sleep(for: .milliseconds(1))
    }

    #expect(effectHandler.effects.contains(.stopAudioRecognition))
    #expect(effectHandler.effects.contains(.refreshAudioRecognition))
    #expect(stateStore.isManualReplayPlaying == false)
    #expect(stateStore.currentStepIndex == 1)
    #expect(sequencer.loadCallCount == 1)
    #expect(sequencer.playCallCount == 1)
    #expect(service.piano.output == .init())

    let events = try #require(sequencer.loadedSequence?.events)
    #expect(events.map(\.kind) == [
        .controlChange(controller: 64, value: 48),
        .noteOn(midi: 55, velocity: 70),
        .noteOn(midi: 62, velocity: 31),
        .noteOn(midi: 65, velocity: 99),
        .noteOff(midi: 62),
        .controlChange(controller: 64, value: 100),
        .noteOff(midi: 55),
        .noteOff(midi: 65),
    ])
    #expect(events.map(\.timeSeconds) == [0.05, 0.05, 0.05, 0.1125, 0.175, 0.175, 0.55, 0.55])
}

@Test @MainActor
func manualReplayCancelledWhileLoadingCannotPlayOrPublishAnError() async {
    for fails in [false, true] {
        let sequencer = FakeSequencerPlaybackService()
        let state = PracticeSessionHostState()
        state.steps = [PracticeStep(tick: 0, notes: [.init(midiNote: 60, staff: 1, handAssignment: .unknown)])]
        state.performancePlan = makeTestScorePerformancePlan(notes: [
            TestScorePerformanceNote(midiNote: 60, onTick: 0, offTick: 480),
        ])
        let service = PracticeManualReplayService(
            sleeper: YieldingSleeper(), sequencerPlaybackService: sequencer,
            playbackSequenceBuilder: PlaybackSequenceBuilder(), stateStore: state,
            effectHandler: CapturingPracticeSessionEffectHandler()
        )
        sequencer.onLoad = { [weak service] in
            service?.stopManualReplayTask()
            if fails { throw CancellationError() }
        }
        service.startManualReplay(with: ManualReplayPlan(stepRange: 0 ..< 1))
        await TestAsyncWait.until("manual replay is cancelled inside load") { await MainActor.run { sequencer.loadCallCount == 1 } }
        #expect(!state.isManualReplayPlaying)
        #expect(sequencer.playCallCount == 0)
        #expect(state.playbackErrorMessage == nil)
        #expect(service.piano.output == .init())
        service.shutdown()
    }
}

@Test
@MainActor
func practiceManualReplayService_shutdownIsIdempotent() async {
    let sequencer = FakeSequencerPlaybackService()
    sequencer.currentSecondsValue = 0

    let stateStore = PracticeSessionHostState()
    stateStore.steps = [
        PracticeStep(tick: 0, notes: [PracticeStepNote(midiNote: 60, staff: 1, handAssignment: .unknown)]),
        PracticeStep(tick: 480, notes: [PracticeStepNote(midiNote: 62, staff: 1, handAssignment: .unknown)]),
    ]
    stateStore.performancePlan = makeTestScorePerformancePlan(notes: [
        TestScorePerformanceNote(midiNote: 60, onTick: 0, offTick: 480),
        TestScorePerformanceNote(midiNote: 62, onTick: 480, offTick: 960),
    ], tempoEvents: [
        ScorePerformanceTempoEvent(
            sourceDirectionID: nil,
            performedOccurrenceIndex: 0,
            tick: 0,
            quarterBPM: 120,
            endTick: nil,
            endQuarterBPM: nil
        ),
    ])
    stateStore.currentStepIndex = 0

    let effectHandler = CapturingPracticeSessionEffectHandler()
    let service = PracticeManualReplayService(
        sleeper: YieldingSleeper(),
        sequencerPlaybackService: sequencer,
        playbackSequenceBuilder: PlaybackSequenceBuilder(),
        stateStore: stateStore,
        effectHandler: effectHandler
    )

    service.startManualReplay(with: ManualReplayPlan(stepRange: 0 ..< 2))
    for _ in 0 ..< 5 {
        await Task.yield()
    }

    service.shutdown()
    service.shutdown()

    for _ in 0 ..< 10 {
        await Task.yield()
    }

    #expect(stateStore.isManualReplayPlaying == false)
    #expect(sequencer.stopCallCount >= 1)
}
