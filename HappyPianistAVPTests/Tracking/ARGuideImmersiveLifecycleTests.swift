import ARKit
import Foundation
@testable import HappyPianistAVP
import simd
import Testing

@MainActor
@Test
func immersiveSuspendAndResumeAreIdempotentAndRebuildTrackingFromRequirements() {
    let tracking = LifecycleTrackingService()
    let appState = AppState(arTrackingService: tracking)
    appState.immersiveMode = .calibration
    let viewModel = ARGuideViewModel(
        appState: appState,
        practiceSetupState: appState.practiceSetupState
    )

    viewModel.startTrackingIfNeeded()
    #expect(tracking.startCalls == [.calibration])

    viewModel.suspendImmersiveRuntime()
    viewModel.suspendImmersiveRuntime()
    #expect(tracking.stopCallCount == 1)

    viewModel.resumeImmersiveRuntimeIfNeeded()
    viewModel.resumeImmersiveRuntimeIfNeeded()
    #expect(tracking.startCalls == [.calibration, .calibration])

    viewModel.suspendImmersiveRuntime()
    #expect(tracking.stopCallCount == 2)
}

@MainActor
final class LifecycleTrackingService: ARTrackingServiceProtocol {
    var fingerTipsSnapshot = FingerTipsSnapshot.empty
    var handSkeletonSnapshot = HandSkeletonSnapshot.empty
    var worldAnchorsByID: [UUID: WorldAnchor] = [:]
    var authorizationStatusByType: [ARKitSession.AuthorizationType: ARKitSession.AuthorizationStatus] = [:]
    var providerStateByName: [String: ARTrackingProviderState] = [:]
    var activeRequirements: ARTrackingRequirements = []
    var isWorldTrackingSupported = true

    private let relay = CurrentValueAsyncStreamRelay(FingerTipsSnapshot.empty)
    private let handSkeletonRelay = CurrentValueAsyncStreamRelay(HandSkeletonSnapshot.empty)
    private(set) var startCalls: [ARTrackingRequirements] = []
    private(set) var stopCallCount = 0

    func fingerTipUpdatesStream() -> AsyncStream<FingerTipsSnapshot> {
        relay.makeStream()
    }

    func handSkeletonUpdatesStream() -> AsyncStream<HandSkeletonSnapshot> {
        handSkeletonRelay.makeStream()
    }

    func deviceWorldTransform(atTimestamp _: TimeInterval) -> simd_float4x4? {
        nil
    }

    func addWorldAnchor(originFromAnchorTransform _: simd_float4x4) async throws -> UUID {
        UUID()
    }

    func removeWorldAnchor(id _: UUID) async throws {}

    func start(requirements: ARTrackingRequirements) {
        activeRequirements = requirements
        startCalls.append(requirements)
    }

    func stop() {
        activeRequirements = []
        stopCallCount += 1
        relay.finishSubscribers()
        handSkeletonRelay.finishSubscribers()
    }
}

@MainActor
@Test
func virtualPracticeRequiresItsOwnLocatedInstrumentAndLiveHandProvider() async throws {
    let tracking = LifecycleTrackingService()
    let app = AppState(arTrackingService: tracking)
    app.storedCalibration = StoredWorldAnchorCalibration(
        a0AnchorID: UUID(), c8AnchorID: UUID(), touchCalibration: PianoModeTouchCalibrationService.conservativeDefault(for: .realAudio)
    )
    let saved = app.storedCalibration
    let setup = app.practiceSetupState
    setup.selectedPianoModeID = PianoModeID.virtualPiano.rawValue
    setup.setImportedSteps(from: makeTestPreparedPractice())
    let model = ARGuideViewModel(appState: app, practiceSetupState: setup)
    await model.enterPracticeStep(openImmersiveSpace: { _ in .opened }, dismissImmersiveSpace: {})
    let claim = try #require(model.practicePianoClaim)
    model.onImmersiveAppear()
    #expect(tracking.activeRequirements == [.hand])
    let keyboard = try practiceTestKeyboard()
    tracking.providerStateByName["hand"] = .unauthorized
    model.updatePracticePiano(keyboard, claim: claim)
    #expect(model.practiceLocalizationState == .failed(reason: .handTrackingDenied))
    tracking.providerStateByName["hand"] = .running
    model.updatePracticePiano(keyboard, claim: claim)
    #expect(model.practiceLocalizationState == .ready)
    model.updatePracticePiano(nil, claim: claim)
    #expect(model.practiceSessionViewModel.keyboardGeometry == nil)
    #expect(model.canRetryPracticeLocalization)
    model.updatePracticePiano(keyboard, claim: claim)
    model.suspendImmersiveRuntime()
    model.updatePracticePiano(keyboard, claim: claim)
    #expect(model.practiceSessionViewModel.keyboardGeometry == nil)
    model.resumeImmersiveRuntimeIfNeeded()
    model.updatePracticePiano(keyboard, claim: claim)
    #expect(model.practiceSessionViewModel.keyboardGeometry == keyboard)
    model.onImmersiveDisappear()
    await model.closeImmersiveForStep(expectedClaim: claim, dismissImmersiveSpace: {})
    await model.enterPracticeStep(openImmersiveSpace: { _ in .opened }, dismissImmersiveSpace: {})
    let reopened = try #require(model.practicePianoClaim)
    #expect(reopened != claim)
    model.updatePracticePiano(keyboard, claim: claim)
    #expect(model.practiceSessionViewModel.keyboardGeometry == nil)
    #expect(app.storedCalibration == saved)
    await model.closeImmersiveForStep(expectedClaim: reopened, dismissImmersiveSpace: {})
}
