import Foundation
import Diagnostics
import MusicXML
import Practice

@MainActor
final class PracticeManualReplayService {
    private let sleeper: SleeperProtocol
    private let sequencerPlaybackService: PracticeSequencerPlaybackServiceProtocol
    private let playbackSequenceBuilder: any PlaybackSequenceBuildingProtocol
    private let stateStore: PracticeSessionHostState
    private let diagnosticsReporter: (any DiagnosticsReporting)?
    private weak var effectHandler: (any PracticeSessionEffectHandlerProtocol)?

    private(set) var piano = PracticePianoSequence()
    private var manualReplayTask: Task<Void, Never>?
    private var pendingStopTask: Task<Void, Never>?
    private var hasShutdown = false

    init(
        sleeper: SleeperProtocol,
        sequencerPlaybackService: PracticeSequencerPlaybackServiceProtocol,
        playbackSequenceBuilder: any PlaybackSequenceBuildingProtocol,
        stateStore: PracticeSessionHostState,
        effectHandler: any PracticeSessionEffectHandlerProtocol,
        diagnosticsReporter: (any DiagnosticsReporting)? = nil
    ) {
        self.sleeper = sleeper
        self.sequencerPlaybackService = sequencerPlaybackService
        self.playbackSequenceBuilder = playbackSequenceBuilder
        self.stateStore = stateStore
        self.effectHandler = effectHandler
        self.diagnosticsReporter = diagnosticsReporter
    }

    func shutdown() {
        guard hasShutdown == false else { return }
        hasShutdown = true
        stopManualReplayTask(restoreAudioRecognition: false)
    }

    func startManualReplay(with plan: ManualReplayPlan) {
        guard !hasShutdown, stateStore.isActiveRangeInvalid == false else { return }
        guard let performancePlan = stateStore.performancePlan else { return }
        let shouldResumeRecognitionWhenReplayEnds = stateStore.isManualReplayPlaying
            ? stateStore.shouldResumeAudioRecognitionAfterManualReplay
            : stateStore.isAudioRecognitionRunning

        stopManualReplayTask(restoreAudioRecognition: false)

        let effectiveStepRange: Range<Int>
        if let activeRange = stateStore.activeRange {
            guard let clampedRange = activeRange.clampedStepRange(plan.stepRange) else { return }
            effectiveStepRange = clampedRange
        } else {
            effectiveStepRange = plan.stepRange
        }
        guard effectiveStepRange.isEmpty == false else { return }
        guard stateStore.steps.indices.contains(effectiveStepRange.lowerBound) else { return }

        stateStore.shouldResumeAudioRecognitionAfterManualReplay = shouldResumeRecognitionWhenReplayEnds

        effectHandler?.handle(effect: .stopAudioRecognition)

        stateStore.manualReplayGeneration += 1
        let generation = stateStore.manualReplayGeneration
        let startIndex = effectiveStepRange.lowerBound
        let stepRangeSnapshot = effectiveStepRange
        let stepsSnapshot = stateStore.steps
        let tempoMapSnapshot = stateStore.tempoMap
        let handModeSnapshot = stateStore.activeRoundConfiguration?.handMode ?? .both
        let activeRangeSnapshot = stateStore.activeRange
        let startTick = stepsSnapshot[startIndex].tick
        let endTick = stepsSnapshot.indices.contains(stepRangeSnapshot.upperBound)
            ? stepsSnapshot[stepRangeSnapshot.upperBound].tick
            : stateStore.activeRange?.tickRange.upperBound
        let leadInSeconds: TimeInterval = 0.05

        stateStore.isManualReplayPlaying = true
        stateStore.currentStepIndex = startIndex
        setCurrentHighlightGuideForStepIndex(startIndex)

        let pendingStopTask = self.pendingStopTask
        manualReplayTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await pendingStopTask?.value
            guard isCurrent(generation) else { return }
            var completedReplay = false
            defer {
                if stateStore.manualReplayGeneration == generation {
                    if completedReplay, stateStore.steps.indices.contains(startIndex) {
                        stateStore.currentStepIndex = startIndex
                        setCurrentHighlightGuideForStepIndex(startIndex)
                    }

                    piano = .init()
                    manualReplayTask = nil
                    stateStore.isManualReplayPlaying = false

                    if stateStore.shouldResumeAudioRecognitionAfterManualReplay {
                        effectHandler?.handle(effect: .refreshAudioRecognition)
                    }
                    stateStore.shouldResumeAudioRecognitionAfterManualReplay = false
                }
            }

            let timelineSnapshot = await AutoplayPerformanceTimeline.buildOffMain(
                plan: performancePlan,
                guideProjection: [],
                stepProjection: [],
                tempoMap: tempoMapSnapshot,
                practiceHandMode: handModeSnapshot,
                activeRange: activeRangeSnapshot,
                transportStartTick: startTick
            )
            guard isCurrent(generation) else { return }
            timelineSnapshot.recordTransportDiagnostics(
                using: diagnosticsReporter,
                stage: "manualReplay.timeline"
            )

            do {
                try await sequencerPlaybackService.warmUp()
            } catch {
                guard isCurrent(generation) else { return }
                stateStore.recordPlaybackError(error)
                return
            }

            guard isCurrent(generation) else { return }

            let sequence: PracticeSequencerSequence
            do {
                sequence = try await playbackSequenceBuilder.buildPerformanceSequence(
                    timeline: timelineSnapshot,
                    tempoMap: tempoMapSnapshot,
                    startTick: startTick,
                    endTick: endTick,
                    leadInSeconds: leadInSeconds
                )
            } catch {
                guard isCurrent(generation) else { return }
                stateStore.recordPlaybackError(error)
                return
            }

            guard isCurrent(generation) else { return }

            do {
                await sequencerPlaybackService.stop(resetCommands: PerformanceTransportReducer.fullResetCommands)
                guard isCurrent(generation) else { return }
                try await sequencerPlaybackService.load(sequence: sequence)
                guard isCurrent(generation) else { return }
                try await sequencerPlaybackService.play(fromSeconds: 0)
            } catch {
                guard isCurrent(generation) else { return }
                stateStore.recordPlaybackError(error)
                return
            }

            guard isCurrent(generation) else { return }
            piano = PracticePianoSequence(sequence.events)
            var cursor = ManualReplayTimeCursor(
                steps: stepsSnapshot,
                tempoMap: tempoMapSnapshot,
                stepRange: stepRangeSnapshot,
                leadInSeconds: leadInSeconds
            )
            let sequenceEndSeconds = max(0, sequence.durationSeconds)

            while isCurrent(generation) {
                guard stateStore.isManualReplayPlaying else { break }

                let nowSeconds = await sequencerPlaybackService.currentSeconds()
                guard isCurrent(generation) else { return }
                piano.advance(to: nowSeconds)

                if let stepIndex = cursor.advance(toSeconds: nowSeconds) {
                    stateStore.currentStepIndex = stepIndex
                    setCurrentHighlightGuideForStepIndex(stepIndex)
                }

                if nowSeconds >= sequenceEndSeconds, cursor.isFinished {
                    break
                }

                try? await sleeper.sleep(for: .milliseconds(33))
            }

            if isCurrent(generation) {
                await sequencerPlaybackService.stop(resetCommands: PerformanceTransportReducer.fullResetCommands)
            }

            completedReplay = true
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        !Task.isCancelled && stateStore.manualReplayGeneration == generation
    }

    func stopManualReplayTask(restoreAudioRecognition: Bool = true) {
        stateStore.manualReplayGeneration += 1
        manualReplayTask?.cancel()
        piano = .init()
        manualReplayTask = nil

        if stateStore.isManualReplayPlaying {
            stateStore.isManualReplayPlaying = false
            let previousStopTask = pendingStopTask
            pendingStopTask = Task { [sequencerPlaybackService] in
                await previousStopTask?.value
                await sequencerPlaybackService.stop(
                    resetCommands: PerformanceTransportReducer.fullResetCommands
                )
            }
            if restoreAudioRecognition, stateStore.shouldResumeAudioRecognitionAfterManualReplay {
                effectHandler?.handle(effect: .refreshAudioRecognition)
            }
        }

        stateStore.shouldResumeAudioRecognitionAfterManualReplay = false
    }

    func resetAndFlushOutput() async {
        stopManualReplayTask(restoreAudioRecognition: false)
        await pendingStopTask?.value
    }

    private func setCurrentHighlightGuideForStepIndex(_ stepIndex: Int) {
        guard stateStore.steps.indices.contains(stepIndex) else {
            stateStore.currentHighlightGuideIndex = nil
            return
        }
        stateStore.currentHighlightGuideIndex = stateStore.strictTriggerGuideIndex(forStepIndex: stepIndex)
    }
}

private struct ManualReplayTimeCursor: Equatable {
    private let scheduledStepIndices: [Int]
    private let scheduledSeconds: [TimeInterval]
    private var nextIndex: Int

    var isFinished: Bool {
        nextIndex >= scheduledSeconds.count
    }

    init(
        steps: [PracticeStep],
        tempoMap: MusicXMLTempoMap,
        stepRange: Range<Int>,
        leadInSeconds: TimeInterval = 0
    ) {
        guard stepRange.isEmpty == false, steps.indices.contains(stepRange.lowerBound) else {
            scheduledStepIndices = []
            scheduledSeconds = []
            nextIndex = 0
            return
        }

        let baseTick = steps[stepRange.lowerBound].tick
        let baseSeconds = tempoMap.timeSeconds(atTick: baseTick)

        var indices: [Int] = []
        var seconds: [TimeInterval] = []
        indices.reserveCapacity(stepRange.count)
        seconds.reserveCapacity(stepRange.count)

        for index in stepRange {
            guard steps.indices.contains(index) else { break }
            indices.append(index)
            seconds.append(tempoMap.timeSeconds(atTick: steps[index].tick) - baseSeconds + leadInSeconds)
        }

        scheduledStepIndices = indices
        scheduledSeconds = seconds
        nextIndex = 0
    }

    mutating func advance(toSeconds nowSeconds: TimeInterval) -> Int? {
        var latestIndex: Int?
        while nextIndex < scheduledSeconds.count {
            if nowSeconds + 0.000_5 < scheduledSeconds[nextIndex] { break }
            latestIndex = scheduledStepIndices[nextIndex]
            nextIndex += 1
        }
        return latestIndex
    }
}
