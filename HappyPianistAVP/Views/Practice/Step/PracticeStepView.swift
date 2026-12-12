import MusicXML
import MusicCore
import PianoNotation
import Practice
import SwiftUI

struct PracticeStepView: View {
    @Bindable var viewModel: ARGuideViewModel
    let onPracticeFinished: () -> Void
    var onSpaceClaim: @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    @State private var isStepVisible = false
    @State private var spaceClaim: AppState.ImmersiveSpaceClaim?
    @State private var openTask: Task<Void, Never>?
    @State private var openIdentity = UUID()
    @State private var isAudioErrorAlertPresented = false
    @State private var isAutoplayErrorAlertPresented = false
    @State private var isSessionReplacementErrorAlertPresented = false
    @State private var isRoundCompletionAlertPresented = false
    @State private var isTakeLibraryPresented = false
    @State private var isSettingsPresented = false
    @State private var practiceViewHeight: CGFloat = 640
    @State private var isAutoplayEnabled = false
    @AppStorage(PianoDemonstrationHandsSettings.userDefaultsKey)
    private var pianoDemonstrationHandsEnabled = PianoDemonstrationHandsSettings.defaultValue

    var body: some View {
        let session = viewModel.practiceSessionViewModel
        let currentGuide = session.currentPianoHighlightGuide
        let practiceHandMode = session.practiceHandMode
        let manualAdvanceMode = session.manualAdvanceMode

        VStack(spacing: 30) {
            GrandStaffNotationView(
                projection: session.notationProjection ?? .empty,
                overlay: session.activeNotationOverlay,
                measureSpans: session.notationMeasureSpans,
                context: session.currentGrandStaffNotationContext,
                focusedHand: practiceHandMode.focusedHand,
                scrollTickProvider: session.notationViewportTick
            )
            .frame(minHeight: 350, maxHeight: .infinity)

            PianoKeyboard88View(
                highlightByMIDINote: highlightByMIDINote,
                highlightOccurrenceID: currentGuide?.id,
                fingeringByMIDINote: fingeringByMIDINote
            )
            .aspectRatio(PianoKeyboard88View.aspectRatio, contentMode: .fit)
        }
        .containerRelativeFrame(.horizontal, count: 100, span: 95, spacing: 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 30)
        .overlay(alignment: .top) {
            if let cue = viewModel.practiceFeedbackViewModel.cue {
                PracticeFeedbackCueView(
                    event: cue,
                    coachingPresentation: viewModel.practiceFeedbackViewModel.coachingPresentation
                )
                .transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
            practiceViewHeight = height
        }
        .ornament(
            visibility: isSettingsPresented ? .visible : .hidden,
            attachmentAnchor: .scene(.trailing),
            contentAlignment: .leading
        ) {
            PracticeSettingsView(
                roundConfigurationController: session.roundConfigurationController,
                virtualPerformerEnabled: virtualPerformerEnabled,
                pianoDemonstrationHandsEnabled: $pianoDemonstrationHandsEnabled,
                backendStatusText: viewModel.backendStatusText,
                companionDecisionBackendStatusText: viewModel.companionDecisionBackendStatusText,
                lastImprovStatusText: viewModel.lastImprovStatusText,
                recordingSourceText: viewModel.recordingSourceText,
                isAIPerformanceActive: viewModel.isAIPerformanceActive,
                isBluetoothMIDIMode: viewModel.isBluetoothMIDIMode,
                isRecording: viewModel.isRecording,
                recordingElapsedText: viewModel.recordingElapsedText,
                canStartRecording: viewModel.canRecord && viewModel.isAIPerformanceActive == false && viewModel.takePlaybackViewModel.isPlaying == false,
                onStartRecording: {
                    viewModel.startRecording()
                },
                onStopRecording: {
                    viewModel.stopRecording()
                },
                onOpenTakeLibrary: {
                    isTakeLibraryPresented = true
                },
                onApplyPendingConfiguration: {
                    let requiresSessionRebuild = session.applyPendingRoundConfiguration()
                    if requiresSessionRebuild {
                        Task { await viewModel.replacePracticeSessionViewModel() }
                    }
                },
                onDebugInjectAIImprovPhrase: {
                    #if DEBUG
                        viewModel.debugInjectAIImprovPhrase()
                    #endif
                },
                measureMap: PracticeMeasureMapViewModel(
                    measureSpans: session.measureSpans,
                    progress: session.sessionProgress,
                    handMode: session.practiceHandMode,
                    currentPassage: session.activeRoundConfiguration?.passage,
                    currentMeasure: session.measureIndex?.occurrenceID(forStepIndex: session.currentStepIndex)?.sourceMeasureID,
                    coachingDecision: session.currentCoachingDecision
                )
            )
            .frame(width: 400, height: practiceViewHeight)
            .glassBackgroundEffect()
        }
        .toolbar {
            ToolbarItemGroup(placement: .bottomOrnament) {
                if isAutoplayEnabled == false {
                    Button(manualAdvanceMode.nextButtonTitle, systemImage: "forward.fill") {
                        viewModel.skipStep()
                    }
                    .disabled(viewModel.isAIPerformanceActive || viewModel.hasImportedSteps == false || viewModel
                        .practiceSessionViewModel.state == .completed)

                    Button(manualAdvanceMode.replayButtonTitle, systemImage: "speaker.wave.2.fill") {
                        if manualAdvanceMode == .measure {
                            viewModel.replayCurrentPracticeUnit()
                        } else {
                            viewModel.playCurrentPracticeStepSound()
                        }
                    }
                    .disabled(
                        viewModel.isAIPerformanceActive ||
                            session.state == .ready ||
                            session.currentStep == nil
                    )
                }

                Toggle("自动播放", isOn: $isAutoplayEnabled)
                    .toggleStyle(.button)
                    .disabled(viewModel.isAIPerformanceActive)

                Button("设置", systemImage: "gearshape") {
                    isSettingsPresented.toggle()
                }

                Text("进度 \(viewModel.practiceProgressText)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                if viewModel.isVirtualPianoMode, viewModel.practiceLocalizationState != .ready {
                    if let status = viewModel.practiceLocalizationStatusText {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                    if viewModel.canRetryPracticeLocalization || viewModel.immersiveSpaceState == .closed
                        || viewModel.practiceLocalizationState == .waitingForProviders {
                        Button("重新打开钢琴", systemImage: "arrow.clockwise") {
                            if viewModel.practicePianoClaim != nil { viewModel.stopHandTracking() }
                            requestSpace()
                        }
                        .disabled(openTask != nil)
                    }
                }
            }
        }
        .onAppear {
            isStepVisible = true
            requestSpace()
        }
        .onChange(of: viewModel.immersiveSpaceState) {
            if viewModel.isVirtualPianoMode, viewModel.immersiveSpaceState == .closed,
               spaceClaim != nil, viewModel.appState.immersiveSpaceClaim == nil {
                if viewModel.practiceLocalizationState == .ready {
                    viewModel.practiceLocalizationViewModel.setPracticeLocalizationState(.failed(reason:
                        .virtualPianoUnavailable("练习空间已关闭。")))
                }
                dismissWindow(id: WindowID.recital)
                self.spaceClaim = nil
            }
        }
        .onChange(of: isAutoplayEnabled) {
            viewModel.setPracticeAutoplayEnabled(isAutoplayEnabled)
        }
        .onChange(of: isSettingsPresented) {
            session.setPracticeSettingsPresented(isSettingsPresented)
        }
        .onChange(of: session.latestFeedbackEvent) {
            viewModel.practiceFeedbackViewModel.present(
                session.latestFeedbackEvent,
                coachingDecision: session.currentCoachingDecision
            )
            isRoundCompletionAlertPresented = session.state == .completed
                && session.latestFeedbackEvent != nil
        }
        .onChange(of: session.state, initial: true) { _, state in
            isRoundCompletionAlertPresented = state == .completed
                && session.latestFeedbackEvent != nil
        }
        .alert(
            "这一轮练习完成",
            isPresented: $isRoundCompletionAlertPresented,
            presenting: roundSummary
        ) { summary in
            Button(summary.actionTitle) {
                performRoundAction(summary.nextAction)
            }
            if summary.coachingPresentation != nil {
                Button("跳过建议并继续") {
                    viewModel.practiceSessionViewModel.skipCoachingDecisionAndContinue()
                }
            }
            Button("返回曲库", action: onPracticeFinished)
        } message: { summary in
            Text(summary.detailText)
        }
        .onChange(of: session.audioErrorMessage) {
            isAudioErrorAlertPresented = session.audioErrorMessage != nil
        }
        .alert("音频不可用", isPresented: $isAudioErrorAlertPresented) {
            Button("知道了") {
                session.clearAudioError()
            }
        } message: {
            Text(session.audioErrorMessage ?? "")
        }
        .onChange(of: session.autoplayErrorMessage) {
            isAutoplayErrorAlertPresented = session.autoplayErrorMessage != nil
        }
        .alert("无法自动播放", isPresented: $isAutoplayErrorAlertPresented) {
            Button("知道了") {
                session.clearAutoplayError()
            }
        } message: {
            Text(session.autoplayErrorMessage ?? "")
        }
        .onChange(of: viewModel.practiceProgressSaveErrorMessage) {
            isSessionReplacementErrorAlertPresented = viewModel.practiceProgressSaveErrorMessage != nil
        }
        .alert("练习进度尚未保存", isPresented: $isSessionReplacementErrorAlertPresented) {
            Button("知道了") {
                viewModel.clearPracticeProgressSaveError()
            }
        } message: {
            Text(viewModel.practiceProgressSaveErrorMessage ?? "")
        }
        .onDisappear {
            viewModel.practiceFeedbackViewModel.cancel()
            session.setPracticeSettingsPresented(false)
            isStepVisible = false
            openTask?.cancel()
            let claim = spaceClaim
            if let claim, viewModel.practicePianoClaim == claim { dismissWindow(id: WindowID.recital) }
            spaceClaim = nil
            Task { @MainActor in
                await viewModel.closeImmersiveForStep(expectedClaim: claim,
                    dismissImmersiveSpace: makePracticeImmersiveDismissHandler(dismissImmersiveSpace))
            }
        }
        .sheet(isPresented: $isTakeLibraryPresented) {
            NavigationStack {
                TakeLibraryView(
                    takes: viewModel.takeLibraryTakes,
                    playbackViewModel: viewModel.takePlaybackViewModel,
                    isRecording: viewModel.isRecording,
                    errorMessage: viewModel.takeLibraryErrorMessage,
                    alignmentDiagnostics: viewModel.takeAlignmentDiagnostics,
                    onErrorDismiss: { viewModel.dismissTakeLibraryError() },
                    onRename: { id, name in viewModel.renameTake(id: id, name: name) },
                    onDelete: { id in viewModel.deleteTake(id: id) },
                    onClearAll: { viewModel.clearAllTakes() },
                    makeMIDIExport: { take in try viewModel.makeMIDIExport(for: take) }
                )
                .navigationTitle("录制库")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") {
                            isTakeLibraryPresented = false
                        }
                    }
                }
            }
            .frame(minWidth: 400, minHeight: 500)
        }
    }

    private func requestSpace() {
        guard openTask == nil, isStepVisible else { return }
        let identity = UUID()
        openIdentity = identity
        openTask = Task { @MainActor in
            var acquiredClaim: AppState.ImmersiveSpaceClaim?
            let openHandler = makePracticeImmersiveOpenHandler(openImmersiveSpace)
            let dismissHandler = makePracticeImmersiveDismissHandler(dismissImmersiveSpace)
            viewModel.setPracticeAutoplayEnabled(isAutoplayEnabled)
            await viewModel.enterPracticeStep(
                openImmersiveSpace: openHandler,
                dismissImmersiveSpace: dismissHandler,
                onClaim: { claim in
                    acquiredClaim = claim
                    if openIdentity == identity {
                        spaceClaim = claim
                        onSpaceClaim(claim)
                    }
                }
            )
            if Task.isCancelled || !isStepVisible || openIdentity != identity {
                await viewModel.closeImmersiveForStep(expectedClaim: acquiredClaim, dismissImmersiveSpace: dismissHandler)
            } else if let acquiredClaim, acquiredClaim == viewModel.practicePianoClaim {
                viewModel.startTrackingIfNeeded()
                viewModel.practicePianoRetry += 1
                openWindow(id: WindowID.recital)
            }
            if openIdentity == identity { openTask = nil }
        }
    }

    private var virtualPerformerEnabled: Binding<Bool> {
        Binding(
            get: { viewModel.aiPerformanceViewModel.isVirtualPerformerEnabled },
            set: { viewModel.setPracticeVirtualPerformerEnabled($0) }
        )
    }

    private var roundSummary: PracticeRoundSummaryViewModel? {
        let session = viewModel.practiceSessionViewModel
        guard session.state == .completed else { return nil }
        return PracticeRoundSummaryViewModel(
            progress: session.sessionProgress,
            configuration: session.activeRoundConfiguration,
            passageOccurrences: session.activeRange?.measureSpans.map(\.occurrenceID) ?? [],
            isFullPassage: session.activeRange?.measureSpans.count == session.measureSpans.count,
            coachingDecision: session.currentCoachingDecision
        )
    }

    private func performRoundAction(_ action: PracticeNextAction) {
        if viewModel.practiceSessionViewModel.perform(action) == false {
            onPracticeFinished()
        }
    }

    private var fingeringByMIDINote: [Int: String] {
        viewModel.practiceSessionViewModel.currentFingeringByMIDINote(isAutoplayEnabled: isAutoplayEnabled)
    }

    private var highlightByMIDINote: [Int: PianoKeyboard88Highlight] {
        let session = viewModel.practiceSessionViewModel
        guard let guide = session.currentPianoHighlightGuide else { return [:] }

        let resolver = PianoGuideKeyHighlightResolver()
        let highlightTokenByMidi = resolver.resolveHighlights(guide: guide)

        return Dictionary(uniqueKeysWithValues: highlightTokenByMidi.map { midiNote, token in
            let style = PianoGuideHighlightStyle.resolve(
                staffNumber: token.staffNumber,
                phase: token.phase,
                keyKind: PianoKeyboard88View.keyKind(for: midiNote)
            )
            return (midiNote, PianoKeyboard88Highlight(fill: .guide(style)))
        })
    }
}
