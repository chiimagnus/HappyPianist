import SwiftUI

struct CalibrationStepView: View {
    @Bindable var viewModel: ARGuideViewModel
    let onExit: () -> Void
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace

    @State private var hasRequestedImmersiveOpen = false
    @State private var isStepVisible = false
    @State private var spaceClaim: AppState.ImmersiveSpaceClaim?
    @State private var openTask: Task<Void, Never>?
    @State private var openIdentity = UUID()

    #if DEBUG && targetEnvironment(simulator)
        @State private var simulatorDemoEnabled = true
        @State private var simulatorDemoTask: Task<Void, Never>?
    #endif

    var body: some View {
        let phase = viewModel.calibrationPhase
        let errorMessage: String? = {
            if case let .error(message) = phase {
                return message
            }
            return nil
        }()

        return CalibrationStageCard(
            stage: CalibrationCardStage(phase: phase),
            phase: phase,
            storedCalibration: viewModel.storedCalibration,
            isReticleReadyToConfirm: isReticleReadyToConfirm,
            errorMessage: errorMessage,
            onReturnHome: { onExit() },
            onRecalibrate: { beginRecalibration() },
            simulatorDemoState: simulatorDemoState,
            onSimulatorDemoAdvance: simulatorDemoState == nil ? nil : { handleSimulatorDemoAdvance() }
        )
        .onAppear {
            isStepVisible = true

            if isSimulatorDemoActive {
                viewModel.endGuidedCalibration()
                #if DEBUG
                    viewModel.setCalibrationPhaseForPreview(.capturingA0)
                #endif
                return
            }

            if viewModel.showCalibrationCompletedIfStoredCalibrationExists() {
                return
            }

            viewModel.beginGuidedCalibration()
            openCalibrationSpace()
        }
        .onDisappear {
            let claim = spaceClaim
            spaceClaim = nil
            openTask?.cancel()
            isStepVisible = false
            hasRequestedImmersiveOpen = false
            #if DEBUG && targetEnvironment(simulator)
                simulatorDemoTask?.cancel()
                simulatorDemoTask = nil
            #endif
            viewModel.endGuidedCalibration()

            if isSimulatorDemoActive == false, let claim {
                Task { @MainActor in
                    let dismissHandler = makePracticeImmersiveDismissHandler(dismissImmersiveSpace)
                    await viewModel.closeImmersiveForStep(expectedClaim: claim, dismissImmersiveSpace: dismissHandler)
                }
            }
        }
    }

    private func beginRecalibration() {
        viewModel.beginGuidedCalibration()
        openCalibrationSpace()
    }

    private func openCalibrationSpace() {
        guard !hasRequestedImmersiveOpen, isStepVisible else { return }
        hasRequestedImmersiveOpen = true
        let identity = UUID()
        openIdentity = identity
        openTask = Task { @MainActor in
            var acquiredClaim: AppState.ImmersiveSpaceClaim?
            let error = await viewModel.openImmersiveForStep(
                mode: .calibration,
                openImmersiveSpace: makePracticeImmersiveOpenHandler(openImmersiveSpace),
                onClaim: { claim in
                    acquiredClaim = claim
                    if openIdentity == identity { spaceClaim = claim }
                }
            )
            if !Task.isCancelled, isStepVisible, openIdentity == identity {
                if let error { viewModel.presentCalibrationError(message: error) }
            } else {
                await viewModel.closeImmersiveForStep(expectedClaim: acquiredClaim,
                    dismissImmersiveSpace: makePracticeImmersiveDismissHandler(dismissImmersiveSpace))
            }
            if openIdentity == identity { openTask = nil }
        }
    }

    private var isReticleReadyToConfirm: Bool {
        #if DEBUG && targetEnvironment(simulator)
            if isSimulatorDemoActive { return true }
        #endif
        return viewModel.calibrationCaptureService.isReticleReadyToConfirm
    }

    private var isSimulatorDemoActive: Bool {
        #if DEBUG && targetEnvironment(simulator)
            return simulatorDemoEnabled
        #else
            return false
        #endif
    }

    private var simulatorDemoState: CalibrationSimulatorDemoState? {
        #if DEBUG && targetEnvironment(simulator)
            return isSimulatorDemoActive ? .enabled : nil
        #else
            return nil
        #endif
    }

    private func handleSimulatorDemoAdvance() {
        #if DEBUG && targetEnvironment(simulator)
            guard isSimulatorDemoActive else { return }

            simulatorDemoTask?.cancel()
            simulatorDemoTask = Task { @MainActor in
                switch viewModel.calibrationPhase {
                case .capturingA0:
                    viewModel.setCalibrationPhaseForPreview(.transitionA0)
                    try? await Task.sleep(for: .seconds(1.25))
                    guard Task.isCancelled == false else { return }
                    viewModel.setCalibrationPhaseForPreview(.capturingC8)

                case .capturingC8:
                    viewModel.setCalibrationPhaseForPreview(.transitionC8)
                    try? await Task.sleep(for: .seconds(0.3))
                    guard Task.isCancelled == false else { return }
                    viewModel.setCalibrationPhaseForPreview(.completed)

                case .completed:
                    onExit()

                case .error:
                    viewModel.setCalibrationPhaseForPreview(.capturingA0)

                default:
                    break
                }
            }
        #endif
    }
}
