import Practice
import RealityKit
import SwiftUI

struct ImmersiveView: View {
    @Bindable var viewModel: ARGuideViewModel
    @State private var overlayController: PianoGuideOverlayController
    @State private var calibrationOverlayController = CalibrationOverlayController()
    @State private var keyboardAxesDebugOverlayController = KeyboardAxesDebugOverlayController()
    @State private var neonHandOverlayController = NeonHandOverlayController()
    @State private var pianoDemonstrationHandsOverlayController: PianoDemonstrationHandsOverlayController?
    @State private var virtualPianoOverlayController: VirtualPianoOverlayController
    @State private var gazePlaneDiskOverlayController = GazePlaneDiskOverlayController()
    @State private var virtualPerformerOverlayController: VirtualPerformerOverlayController
    @AppStorage("debugKeyboardAxesOverlayEnabled") private var debugKeyboardAxesOverlayEnabled = false
    @AppStorage(PianoDemonstrationHandsSettings.userDefaultsKey)
    private var pianoDemonstrationHandsEnabled = PianoDemonstrationHandsSettings.defaultValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var spaceClaim: AppState.ImmersiveSpaceClaim?

    init(viewModel: ARGuideViewModel) {
        self.viewModel = viewModel
        let keyEntityFactory = PianoKeyEntityFactory()
        _overlayController = State(
            initialValue: PianoGuideOverlayController(
                diagnosticsReporter: viewModel.diagnosticsReporter
            )
        )
        _virtualPianoOverlayController = State(
            initialValue: VirtualPianoOverlayController(keyEntityFactory: keyEntityFactory)
        )
        _virtualPerformerOverlayController = State(
            initialValue: VirtualPerformerOverlayController(
                keyEntityFactory: keyEntityFactory,
                diagnosticsReporter: viewModel.diagnosticsReporter
            )
        )
    }

    private var ownsSpace: Bool {
        guard let spaceClaim else { return false }
        return viewModel.appState.immersiveSpaceClaim == spaceClaim
    }

    private var shouldShowCalibrationReticle: Bool {
        guard viewModel.immersiveMode == .calibration else { return false }
        switch viewModel.calibrationPhase {
        case .completed, .error:
            return false
        default:
            return true
        }
    }

    var body: some View {
        RealityView { content in
            updateOverlays(content: content)
        } update: { content in
            updateOverlays(content: content)
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    guard ownsSpace,
                          let midiNote = virtualPianoOverlayController.midiNote(for: value.entity) else { return }
                    viewModel.practiceSessionViewModel.handleVirtualPianoGestureTap(midiNote: midiNote)
                }
        )
        .onAppear {
            guard let claim = viewModel.appState.immersiveSpaceClaim,
                  claim.id == viewModel.appState.immersiveSpaceID else { return }
            spaceClaim = claim
            viewModel.appState.immersiveSpaceState = .open
            updateDemonstrationHandsOverlayController()
            viewModel.onImmersiveAppear()
        }
        .onDisappear {
            resetOverlayControllers()
            guard let claim = spaceClaim else { return }
            let current = viewModel.appState.immersiveSpaceClaim
            if current == claim || current?.id != claim.id { viewModel.onImmersiveDisappear() }
            viewModel.appState.releaseImmersiveSpace(claim)
            spaceClaim = nil
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard ownsSpace else { return }
            switch newPhase {
            case .active:
                updateDemonstrationHandsOverlayController()
                viewModel.resumeImmersiveRuntimeIfNeeded()
            case .inactive, .background:
                resetOverlayControllers()
                viewModel.suspendImmersiveRuntime()
            @unknown default:
                resetOverlayControllers()
                viewModel.suspendImmersiveRuntime()
            }
        }
        .onChange(of: pianoDemonstrationHandsEnabled) {
            guard ownsSpace else { return }
            updateDemonstrationHandsOverlayController()
        }
    }

    private func updateOverlays(content: RealityViewContent) {
        guard ownsSpace else { return }
        let session = viewModel.practiceSessionViewModel
        let keyboardGeometry = session.keyboardGeometry
        let shouldShowPianoDemonstrationHands = pianoDemonstrationHandsEnabled
            && viewModel.immersiveMode == .practice

        calibrationOverlayController.update(
            showsReticle: shouldShowCalibrationReticle,
            reticlePoint: viewModel.calibrationCaptureService.reticlePoint,
            isReticleReadyToConfirm: viewModel.calibrationCaptureService.isReticleReadyToConfirm,
            a0TrackedAnchorPoint: viewModel.a0OverlayPoint,
            c8TrackedAnchorPoint: viewModel.c8OverlayPoint,
            content: content
        )
        keyboardAxesDebugOverlayController.update(
            isEnabled: debugKeyboardAxesOverlayEnabled,
            keyboardFrame: session.calibration?.keyboardFrame,
            content: content
        )
        neonHandOverlayController.update(
            isEnabled: viewModel.immersiveMode == .practice,
            trackingService: viewModel.appState.arTrackingService,
            content: content
        )
        let pianoDemonstrationHandsTiming = session.pianoDemonstrationHandsTiming()
        let suppressedMIDINotes = pianoDemonstrationHandsOverlayController?.update(
            isEnabled: shouldShowPianoDemonstrationHands,
            motionClipSet: session.pianoDemonstrationMotionClipSet(
                for: pianoDemonstrationHandsTiming
            ),
            timing: pianoDemonstrationHandsTiming,
            keyboardGeometry: keyboardGeometry,
            content: content
        ) ?? []
        overlayController.updateHighlights(
            suppressedMIDINotes: suppressedMIDINotes,
            highlightGuide: session.currentPianoHighlightGuide,
            keyboardGeometry: keyboardGeometry,
            content: content
        )
        overlayController.updateRestorationEffect(event: session.latestFeedbackEvent)
        gazePlaneDiskOverlayController.update(
            isVisible: viewModel.isGazePlaneDiskVisible,
            diskWorldTransform: viewModel.gazePlaneDiskWorldTransform,
            statusText: viewModel.gazePlaneDiskOverlayText,
            cameraWorldPosition: viewModel.gazePlaneDiskCameraWorldPosition,
            content: content
        )
        virtualPianoOverlayController.update(
            isEnabled: viewModel.shouldShowVirtualPiano,
            keyboardGeometry: keyboardGeometry,
            content: content
        )
        virtualPerformerOverlayController.update(
            isEnabled: viewModel.isVirtualPerformerEnabled,
            isPerforming: viewModel.isAIPerformanceActive,
            keyboardGeometry: keyboardGeometry,
            performanceSchedule: viewModel.latestAIPerformanceSchedule,
            content: content
        )
    }

    private func resetOverlayControllers() {
        overlayController.reset()
        calibrationOverlayController.reset()
        keyboardAxesDebugOverlayController.reset()
        neonHandOverlayController.reset()
        pianoDemonstrationHandsOverlayController?.reset()
        pianoDemonstrationHandsOverlayController = nil
        virtualPianoOverlayController.reset()
        gazePlaneDiskOverlayController.reset()
        virtualPerformerOverlayController.reset()
    }

    private func updateDemonstrationHandsOverlayController() {
        guard pianoDemonstrationHandsEnabled else {
            pianoDemonstrationHandsOverlayController?.reset()
            pianoDemonstrationHandsOverlayController = nil
            return
        }

        if pianoDemonstrationHandsOverlayController?.requiresReplacement == true {
            pianoDemonstrationHandsOverlayController = nil
        }
        if pianoDemonstrationHandsOverlayController == nil {
            pianoDemonstrationHandsOverlayController = PianoDemonstrationHandsOverlayController(
                diagnosticsReporter: viewModel.diagnosticsReporter
            )
        }
    }
}

#Preview(immersionStyle: .mixed) {
    let worldAnchorCalibrationStore = WorldAnchorCalibrationStore()
    let keyGeometryService = PianoKeyGeometryService()
    let arTrackingService = ARTrackingService()
    let calibrationCaptureService = CalibrationPointCaptureService()
    let calibrationRepository = CalibrationRepository(worldAnchorCalibrationStore: worldAnchorCalibrationStore)
    let pianoModeRegistry: PianoModeRegistryProtocol = PianoModeRegistryService(modes: [])
    let makePracticeSessionViewModel: @MainActor (String?) -> PracticeSessionViewModel = { _ in fatalError("preview only") }
    let practiceSetupState = PracticeSetupState()
    let appState = AppState(
        arTrackingService: arTrackingService,
        calibrationCaptureService: calibrationCaptureService,
        calibrationRepository: calibrationRepository,
        keyGeometryService: keyGeometryService
    )
    let viewModel = ARGuideViewModel(
        appState: appState,
        practiceSetupState: practiceSetupState,
        pianoModeRegistry: pianoModeRegistry,
        makePracticeSessionViewModel: makePracticeSessionViewModel
    )
    ImmersiveView(viewModel: viewModel)
}
