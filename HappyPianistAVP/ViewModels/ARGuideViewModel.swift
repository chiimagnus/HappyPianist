import ARKit
import Diagnostics
import Foundation
import Observation
import simd
import Practice

enum PracticeSessionReplacementResult: Equatable {
    case replaced
    case progressSaveFailed
}

@MainActor
@Observable
final class ARGuideViewModel: PracticeLaunchApplying {
    typealias CalibrationPhase = CalibrationGuideViewModel.CalibrationPhase
    typealias PracticeLocalizationFailure = PracticeLocalizationViewModel.PracticeLocalizationFailure
    typealias PracticeLocalizationState = PracticeLocalizationViewModel.PracticeLocalizationState

    // MARK: - App-level dependencies

    let appState: AppState
    let practiceSetupState: PracticeSetupState
    let pianoModeRegistry: PianoModeRegistryProtocol
    let diagnosticsReporter: (any DiagnosticsReporting)?
    private let makePracticeSessionViewModel: @MainActor (String?) -> PracticeSessionViewModel

    // MARK: - Child view models

    let calibrationGuideViewModel: CalibrationGuideViewModel
    let practiceLocalizationViewModel: PracticeLocalizationViewModel
    let practiceViewModel: ARGuidePracticeViewModel
    let recordingViewModel: ARGuideRecordingViewModel
    let aiPerformanceViewModel: ARGuideAIPerformanceViewModel
    let practiceFeedbackViewModel = PracticeFeedbackViewModel()

    // MARK: - Practice session facade state

    var practiceSessionViewModel: PracticeSessionViewModel
    var latestPreparedPractice: PreparedPractice?
    var practiceProgressSaveErrorMessage: String?
    @ObservationIgnored private var latestPracticeRestorePolicy: PracticeLaunchRestorePolicy?
    @ObservationIgnored private var practiceGuidingStartIsBlocked = false

    @ObservationIgnored private var handTrackingConsumerTask: Task<Void, Never>?
    @ObservationIgnored private var preparedPracticeApplicationID: UUID?
    @ObservationIgnored private var configuredPianoModeID: String?
    @ObservationIgnored private var currentTrackingRequirements: ARTrackingRequirements = []
    @ObservationIgnored private var isImmersiveRuntimeSuspended = false
    @ObservationIgnored private var shouldResumeVirtualPerformer = false

    init(
        appState: AppState,
        practiceSetupState: PracticeSetupState,
        pianoModeRegistry: PianoModeRegistryProtocol,
        makePracticeSessionViewModel: @escaping @MainActor (String?) -> PracticeSessionViewModel,
        aiPlaybackServiceFactory: (@MainActor () -> DuetAIPlaybackServiceFactory)? = nil,
        takeLibraryViewModel: TakeLibraryViewModel? = nil,
        takePlaybackViewModel: TakePlaybackViewModel? = nil,
        diagnosticsReporter: (any DiagnosticsReporting)? = nil
    ) {
        self.appState = appState
        self.practiceSetupState = practiceSetupState
        self.pianoModeRegistry = pianoModeRegistry
        self.diagnosticsReporter = diagnosticsReporter
        self.makePracticeSessionViewModel = makePracticeSessionViewModel

        configuredPianoModeID = practiceSetupState.selectedPianoModeID
        let initialSession = makePracticeSessionViewModel(configuredPianoModeID)
        practiceSessionViewModel = initialSession

        let calibration = CalibrationGuideViewModel(appState: appState)
        let localization = PracticeLocalizationViewModel(appState: appState)
        let ai = ARGuideAIPerformanceViewModel(
            aiPlaybackServiceFactory: aiPlaybackServiceFactory,
            diagnosticsReporter: diagnosticsReporter
        )

        calibrationGuideViewModel = calibration
        practiceLocalizationViewModel = localization
        aiPerformanceViewModel = ai
        recordingViewModel = ARGuideRecordingViewModel(
            takeLibraryViewModel: takeLibraryViewModel,
            takePlaybackViewModel: takePlaybackViewModel,
            onMIDI1Event: { [weak ai] event in
                ai?.recordMIDI1EventForPhraseRecordingIfNeeded(event)
            },
            onMIDI2Event: { [weak ai] event in
                ai?.recordMIDI2EventForPhraseRecordingIfNeeded(event)
            },
            diagnosticsReporter: diagnosticsReporter
        )
        practiceViewModel = ARGuidePracticeViewModel(
            appState: appState,
            practiceSetupState: practiceSetupState,
            practiceSessionViewModel: initialSession,
            practiceLocalizationViewModel: localization
        )

        setupAppStateCallbacks()

        // Ensure Bluetooth MIDI input events are subscribed immediately for the initial practice session.
        // Otherwise, AI improv (and recording) won't receive any MIDI events until the session is rebuilt.
        recordingViewModel.refreshMIDISubscriptionIfNeeded(
            usesBluetoothMIDIInput: PianoModeID(rawValue: practiceSetupState.selectedPianoModeID ?? "") == .bluetoothMIDI,
            eventSource: initialSession.practiceInputEventSource
        )
    }

    var selectedPianoMode: (any PianoModeProtocol)? {
        pianoModeRegistry.mode(for: practiceSetupState.selectedPianoModeID)
    }

    var isVirtualPianoMode: Bool {
        selectedPianoMode?.isVirtualPianoMode == true
    }

    var isBluetoothMIDIMode: Bool {
        PianoModeID(rawValue: practiceSetupState.selectedPianoModeID ?? "") == .bluetoothMIDI
    }

    var takeLibraryViewModel: TakeLibraryViewModel {
        recordingViewModel.takeLibraryViewModel
    }

    var takePlaybackViewModel: TakePlaybackViewModel {
        recordingViewModel.takePlaybackViewModel
    }

    private func setupAppStateCallbacks() {
        appState.onCalibrationCleared = { [weak self] in
            self?.practiceSessionViewModel.clearCalibration()
        }
        appState.onSessionReset = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                await self.practiceSessionViewModel.suspendAndFlushProgress()
                self.practiceSessionViewModel.resetSession()
            }
        }
        appState.onApplyKeyboardGeometry = { [weak self] geometry, calibration in
            guard let self, !self.isVirtualPianoMode else { return }
            self.practiceSessionViewModel.applyKeyboardGeometry(geometry, calibration: calibration)
            if self.immersiveMode == .practice, self.immersiveSpaceState == .open,
               self.appState.immersiveSpaceClaim?.id == self.appState.immersiveSpaceID {
                self.practiceSessionViewModel.startGuidingIfReady()
            }
        }
    }

    func applyPreparedPracticeForLaunch(
        _ prepared: PreparedPractice,
        restorePolicy: PracticeLaunchRestorePolicy,
        isCurrent: @escaping @MainActor () -> Bool
    ) async -> PracticeLaunchApplyOutcome? {
        let applicationID = UUID()
        let session = practiceSessionViewModel
        preparedPracticeApplicationID = applicationID
        guard isCurrent() else {
            preparedPracticeApplicationID = nil
            return nil
        }
        guard await applyPreparedPractice(
            prepared,
            restorePolicy: restorePolicy,
            to: session,
            applicationID: applicationID,
            isCurrent: isCurrent
        ) else { return nil }
        guard practiceSessionViewModel === session,
              preparedPracticeApplicationID == applicationID,
              isCurrent()
        else {
            clearStalePreparedPractice(applicationID: applicationID, session: session)
            return nil
        }

        practiceSetupState.setImportedSteps(from: prepared)
        if !isVirtualPianoMode { appState.applySessionIfPossible() }
        latestPreparedPractice = prepared
        latestPracticeRestorePolicy = restorePolicy
        preparedPracticeApplicationID = nil
        if isVirtualPerformerEnabled {
            setPracticeVirtualPerformerEnabled(true)
        }
        return switch practiceSessionViewModel.lastProgressRestoreOutcome {
        case .repairedInvalidSavedState:
            .appliedWithRepairedSavedState
        case .repairPersistenceFailed:
            .appliedWithUnpersistedRepair
        case .none, .restored:
            .applied
        }
    }

    func setPracticeGuidingStartBlocked(_ isBlocked: Bool) {
        practiceGuidingStartIsBlocked = isBlocked
        practiceSessionViewModel.setGuidingStartBlocked(isBlocked)
    }

    private func applyPreparedPractice(
        _ prepared: PreparedPractice,
        restorePolicy: PracticeLaunchRestorePolicy,
        to session: PracticeSessionViewModel,
        applicationID: UUID,
        isCurrent: @escaping @MainActor () -> Bool
    ) async -> Bool {
        guard practiceSessionViewModel === session,
              preparedPracticeApplicationID == applicationID,
              isCurrent()
        else { return false }
        session.installPreparedSteps(
            prepared.steps,
            identity: prepared.identity,
            performancePlan: prepared.performancePlan,
            notationProjection: prepared.notationProjection,
            attributeTimeline: prepared.attributeTimeline,
            highlightGuides: prepared.highlightGuides,
            measureSpans: prepared.measureSpans
        )
        guard practiceSessionViewModel === session,
              preparedPracticeApplicationID == applicationID,
              isCurrent()
        else {
            clearStalePreparedPractice(applicationID: applicationID, session: session)
            return false
        }
        await session.applyLaunchRestorePolicy(restorePolicy)
        guard practiceSessionViewModel === session,
              preparedPracticeApplicationID == applicationID,
              isCurrent()
        else {
            clearStalePreparedPractice(applicationID: applicationID, session: session)
            return false
        }
        return true
    }

    private func clearStalePreparedPractice(
        applicationID: UUID,
        session: PracticeSessionViewModel
    ) {
        guard preparedPracticeApplicationID == applicationID else { return }
        session.clearPreparedSong()
        preparedPracticeApplicationID = nil
    }

    @discardableResult
    func clearPreparedPracticeForLaunch() async -> PracticeProgressSaveStatus {
        preparedPracticeApplicationID = nil
        invalidatePracticeFeedbackPresentation()

        var finalStatus: PracticeProgressSaveStatus = .idle
        var session = practiceSessionViewModel
        while true {
            let flushStatus = await session.suspendAndFlushProgress()
            if case .failed = flushStatus {
                session.resumeAfterSuspension()
                publishPracticeProgressSaveFailure()
                return flushStatus
            }
            let finishStatus = await session.finishProgressSession()
            if case .failed = finishStatus {
                session.resumeAfterSuspension()
                publishPracticeProgressSaveFailure()
                return finishStatus
            }
            finalStatus = finishStatus == .idle ? flushStatus : finishStatus
            session.clearPreparedSong()
            guard practiceSessionViewModel !== session else { break }
            session = practiceSessionViewModel
        }

        latestPreparedPractice = nil
        latestPracticeRestorePolicy = nil
        practiceSetupState.clearSongAndSteps()
        if practiceSessionViewModel.hasShutdown || configuredPianoModeID != practiceSetupState.selectedPianoModeID {
            let replacementResult = await replacePracticeSessionViewModel()
            if replacementResult == .progressSaveFailed {
                return .failed(message: "Practice progress could not be saved.")
            }
        }
        practiceProgressSaveErrorMessage = nil
        return finalStatus
    }

    func commitPreparedPracticeReturn() {
        preparedPracticeApplicationID = nil
        invalidatePracticeFeedbackPresentation()
        practiceSessionViewModel.clearPreparedSong()
        latestPreparedPractice = nil
        latestPracticeRestorePolicy = nil
        practiceSetupState.clearSongAndSteps()
        practiceProgressSaveErrorMessage = nil
    }

    @discardableResult
    func replacePracticeSessionViewModel() async -> PracticeSessionReplacementResult {
        let hadCurrentProgress = practiceSessionViewModel.progressCoordinator != nil &&
            practiceSessionViewModel.sessionProgress != nil
        let saveStatus = await practiceSessionViewModel.flushAndShutdown()
        if case .failed = saveStatus {
            practiceProgressSaveErrorMessage = "练习进度尚未保存，设置没有应用。请检查存储空间后重试。"
            return .progressSaveFailed
        }
        practiceProgressSaveErrorMessage = nil
        configuredPianoModeID = practiceSetupState.selectedPianoModeID
        let next = makePracticeSessionViewModel(configuredPianoModeID)
        next.setGuidingStartBlocked(practiceGuidingStartIsBlocked)
        practiceSessionViewModel = next
        practiceViewModel.updatePracticeSession(next)
        aiPerformanceViewModel.updatePracticeSession(next)

        if let prepared = latestPreparedPractice,
           let previousRestorePolicy = latestPracticeRestorePolicy
        {
            let restorePolicy: PracticeLaunchRestorePolicy = hadCurrentProgress
                ? .exactAvailable
                : previousRestorePolicy
            let applicationID = UUID()
            preparedPracticeApplicationID = applicationID
            _ = await applyPreparedPractice(
                prepared,
                restorePolicy: restorePolicy,
                to: next,
                applicationID: applicationID,
                isCurrent: { true }
            )
            latestPracticeRestorePolicy = restorePolicy
            preparedPracticeApplicationID = nil
        }

        if !isVirtualPianoMode { appState.applySessionIfPossible() }
        if isVirtualPerformerEnabled {
            setPracticeVirtualPerformerEnabled(true)
        }

        recordingViewModel.refreshMIDISubscriptionIfNeeded(
            usesBluetoothMIDIInput: selectedPianoMode?.usesBluetoothMIDIInput == true,
            eventSource: next.practiceInputEventSource
        )
        return .replaced
    }

    func clearPracticeProgressSaveError() {
        practiceProgressSaveErrorMessage = nil
    }

    private func publishPracticeProgressSaveFailure() {
        practiceProgressSaveErrorMessage = "练习进度尚未保存。请检查存储空间后重试。"
    }

    var calibration: PianoCalibration? {
        appState.calibration
    }

    var storedCalibration: StoredWorldAnchorCalibration? {
        appState.storedCalibration
    }

    var calibrationPhase: CalibrationPhase {
        calibrationGuideViewModel.calibrationPhase
    }

    var calibrationCaptureService: CalibrationPointCaptureService {
        appState.calibrationCaptureService
    }

    var arTrackingService: ARTrackingServiceProtocol {
        appState.arTrackingService
    }

    var hasImportedSteps: Bool {
        practiceSetupState.importedSteps.isEmpty == false
    }

    var immersiveMode: AppState.ImmersiveMode {
        appState.immersiveMode
    }

    var immersiveSpaceState: AppState.ImmersiveSpaceState {
        appState.immersiveSpaceState
    }

    var a0OverlayPoint: SIMD3<Float>? {
        let anchorID = calibrationCaptureService.a0AnchorID ?? storedCalibration?.a0AnchorID
        return resolvedTrackedWorldAnchorPoint(anchorID: anchorID)
    }

    var c8OverlayPoint: SIMD3<Float>? {
        let anchorID = calibrationCaptureService.c8AnchorID ?? storedCalibration?.c8AnchorID
        return resolvedTrackedWorldAnchorPoint(anchorID: anchorID)
    }

    var pendingCalibrationCaptureAnchor: CalibrationAnchorPoint? {
        get { appState.pendingCalibrationCaptureAnchor }
        set { appState.pendingCalibrationCaptureAnchor = newValue }
    }

    var calibrationStatusMessage: String? {
        get { appState.calibrationStatusMessage }
        set { appState.calibrationStatusMessage = newValue }
    }

    func saveCalibration() {
        _ = appState.saveCalibrationIfPossible()
    }

    func beginCalibrationRecapture() {
        appState.beginCalibrationRecapture()
    }

    func beginGuidedCalibration() {
        calibrationGuideViewModel.beginGuidedCalibration()
    }

    func presentCalibrationError(message: String) {
        calibrationGuideViewModel.presentCalibrationError(message: message)
    }

    func endGuidedCalibration() {
        calibrationGuideViewModel.endGuidedCalibration()
    }

    @discardableResult
    func showCalibrationCompletedIfStoredCalibrationExists() -> Bool {
        calibrationGuideViewModel.showCalibrationCompletedIfStoredCalibrationExists()
    }

    func skipStep() {
        practiceSessionViewModel.skip()
    }

    func playCurrentPracticeStepSound() {
        practiceSessionViewModel.previewCurrentStepPitches()
    }

    func replayCurrentPracticeUnit() {
        practiceSessionViewModel.replayCurrentUnit()
    }

    func setPracticeAutoplayEnabled(_ isEnabled: Bool) {
        practiceSessionViewModel.setAutoplayEnabled(isEnabled)
    }

    var practicePianoClaim: AppState.ImmersiveSpaceClaim? {
        guard isVirtualPianoMode, immersiveMode == .practice, immersiveSpaceState == .open,
              appState.immersiveSpaceClaim?.id == appState.immersiveSpaceID else { return nil }
        return appState.immersiveSpaceClaim
    }

    var practicePianoRetry = 0

    func disconnectPracticePiano() {
        guard isVirtualPianoMode, practiceSessionViewModel.keyboardGeometry != nil else { return }
        endVirtualContacts()
        practiceSessionViewModel.clearCalibration()
    }

    /// Finish the same contacts in the sampler, recorder and assessment before changing coordinates.
    private func endVirtualContacts() {
        let session = practiceSessionViewModel
        if session.latestKeyContactObservations.contains(where: { $0.phase != .ended }) {
            _ = session.handleFingerTipPositions(.empty, isVirtualPiano: true)
            recordPhraseIfNeeded()
            recordTakeIfNeeded()
        }
        session.keyContactDetectionService.reset()
        session.handGateController?.reset()
    }

    func updatePracticePiano(_ geometry: PianoKeyboardGeometry?, claim: AppState.ImmersiveSpaceClaim) {
        guard practicePianoClaim == claim, !isImmersiveRuntimeSuspended else { return }
        let session = practiceSessionViewModel
        guard let geometry else {
            disconnectPracticePiano()
            practiceLocalizationViewModel.setPracticeLocalizationState(.failed(reason:
                .virtualPianoUnavailable("未定位到钢琴，请重新打开。")))
            return
        }
        if session.keyboardGeometry?.cacheID != geometry.cacheID {
            if session.keyboardGeometry != nil { endVirtualContacts() }
            session.applyVirtualKeyboardGeometry(geometry)
        } else if session.keyboardGeometry?.frame != geometry.frame {
            endVirtualContacts()
            session.keyboardGeometry = geometry
        }
        let state: PracticeLocalizationState = switch arTrackingService.providerStateByName["hand"] {
        case .running: .ready
        case .unauthorized: .failed(reason: .handTrackingDenied)
        case .unsupported: .failed(reason: .virtualPianoUnavailable("当前设备不支持手部追踪。"))
        case .failed, .stopped: .failed(reason: .virtualPianoUnavailable("手部追踪已停止，请重试。"))
        default: .waitingForProviders
        }
        practiceLocalizationViewModel.setPracticeLocalizationState(state)
        // Playback needs a located piano, not permission to observe the player's fingers.
        if session.state == .ready, state == .ready || session.autoplayState == .playing {
            session.startGuidingIfReady()
        }
    }

    var isVirtualPerformerEnabled: Bool {
        aiPerformanceViewModel.isVirtualPerformerEnabled
    }

    var isAIPerformanceActive: Bool {
        aiPerformanceViewModel.isAIPerformanceActive
    }

    var latestAIPerformanceSchedule: [PracticeSequencerMIDIEvent] {
        aiPerformanceViewModel.latestAIPerformanceSchedule
    }

    var lastImprovStatusText: String? {
        aiPerformanceViewModel.lastImprovStatusText
    }

    var backendStatusText: String? {
        aiPerformanceViewModel.backendStatusText
    }

    var companionDecisionBackendStatusText: String? {
        aiPerformanceViewModel.companionDecisionBackendStatusText
    }

    func setPracticeVirtualPerformerEnabled(_ isEnabled: Bool) {
        aiPerformanceViewModel.setVirtualPerformerEnabled(
            isEnabled,
            practiceSessionViewModel: practiceSessionViewModel
        )
    }

    #if DEBUG
        func debugInjectAIImprovPhrase() {
            aiPerformanceViewModel.debugInjectImprovTestPhraseIfPossible()
        }
    #endif

    var practiceLocalizationState: PracticeLocalizationState {
        practiceViewModel.practiceLocalizationState
    }

    var practiceLocalizationStatusText: String? {
        practiceViewModel.practiceLocalizationStatusText
    }

    var canRetryPracticeLocalization: Bool {
        practiceViewModel.canRetryPracticeLocalization
    }

    var shouldSuggestCalibrationStep: Bool {
        practiceViewModel.shouldSuggestCalibrationStep
    }

    var step3ARStatusText: String {
        practiceViewModel.step3ARStatusText
    }

    var step3HandAssistStatusText: String {
        practiceViewModel.step3HandAssistStatusText
    }

    var step3AudioStatusText: String {
        practiceViewModel.step3AudioStatusText
    }

    var practiceProgressText: String {
        practiceViewModel.practiceProgressText
    }

    func practiceEntryBlockingReason() -> PracticeLocalizationFailure? {
        practiceViewModel.practiceEntryBlockingReason()
    }

    func enterPracticeStep(
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        dismissImmersiveSpace: @escaping PracticeImmersiveDismissHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async {
        await practiceViewModel.enterPracticeStep(
            openImmersiveSpace: openImmersiveSpace,
            dismissImmersiveSpace: dismissImmersiveSpace,
            onClaim: onClaim
        )
    }

    func retryPracticeLocalization(
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        dismissImmersiveSpace: @escaping PracticeImmersiveDismissHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async {
        await practiceViewModel.retryPracticeLocalization(
            openImmersiveSpace: openImmersiveSpace,
            dismissImmersiveSpace: dismissImmersiveSpace,
            onClaim: onClaim
        )
    }

    func resetPracticeLocalizationState() {
        practiceViewModel.resetPracticeLocalizationState()
    }

    func practiceLocalizationTimeoutFailure(
        lastRecoverableResolution: AppState.PracticeCalibrationResolutionResult?
    ) -> PracticeLocalizationFailure {
        practiceViewModel.practiceLocalizationTimeoutFailure(lastRecoverableResolution: lastRecoverableResolution)
    }

    func openImmersiveForStep(
        mode: AppState.ImmersiveMode,
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async -> String? {
        await practiceViewModel.openImmersiveForStep(mode: mode, openImmersiveSpace: openImmersiveSpace, onClaim: onClaim)
    }

    func closeImmersiveForStep(
        expectedClaim: AppState.ImmersiveSpaceClaim?,
        dismissImmersiveSpace: @escaping PracticeImmersiveDismissHandler
    ) async {
        await practiceViewModel.closeImmersiveForStep(expectedClaim: expectedClaim, dismissImmersiveSpace: dismissImmersiveSpace)
    }

    func recoverImmersiveStateIfStuck() async {
        await practiceViewModel.recoverImmersiveStateIfStuck()
    }

    func suspendPracticeAndFlushProgress() async {
        invalidatePracticeFeedbackPresentation()
        await practiceSessionViewModel.suspendAndFlushProgress()
    }

    func invalidatePracticeFeedbackPresentation() {
        practiceFeedbackViewModel.cancel()
        practiceSessionViewModel.invalidateFeedbackPresentation()
    }

    func resumePracticeAfterSuspension() {
        practiceSessionViewModel.resumeAfterSuspension()
    }

    @discardableResult
    func flushPracticeProgressForReturn() async -> PracticeProgressSaveStatus {
        let saveStatus = await practiceSessionViewModel.suspendAndFlushProgress()
        if case .failed = saveStatus {
            practiceSessionViewModel.resumeAfterSuspension()
            publishPracticeProgressSaveFailure()
            return saveStatus
        }
        practiceProgressSaveErrorMessage = nil
        return saveStatus
    }

    func discardUnsavedPracticeProgressForReturn() async {
        await practiceSessionViewModel.discardPendingProgress()
        practiceProgressSaveErrorMessage = nil
    }

    func completePracticeExit() {
        practiceSessionViewModel.shutdown()
        cleanUpPracticePresentation()
    }

    func closePracticeStepForSystemDisappear() async {
        _ = await practiceSessionViewModel.suspendAndFlushProgress()
        practiceSessionViewModel.shutdown()
        cleanUpPracticePresentation()
    }

    private func cleanUpPracticePresentation() {
        recordingViewModel.stop()
        setPracticeAutoplayEnabled(false)
        disconnectPracticePiano()
        setPracticeVirtualPerformerEnabled(false)
        resetPracticeLocalizationState()
    }

    var recordingElapsedText: String {
        recordingViewModel.recordingElapsedText
    }

    var canRecord: Bool {
        isVirtualPianoMode == false
    }

    var recordingSourceText: String? {
        selectedPianoMode?.recordingSourceText()
    }

    var isRecording: Bool {
        recordingViewModel.isRecording
    }

    var takeLibraryTakes: [RecordingTake] {
        recordingViewModel.takes
    }

    var takeLibraryErrorMessage: String? {
        recordingViewModel.errorMessage
    }

    var takeAlignmentDiagnostics: [UUID: RecordedTakeAlignmentDiagnostics] {
        recordingViewModel.alignmentDiagnosticsByTakeID
    }

    func startRecording() {
        let performancePlan = latestPreparedPractice?.performancePlan
        let measureSpans = latestPreparedPractice?.measureSpans ?? []
        Task {
            await recordingViewModel.startRecording(
                canRecord: canRecord,
                performancePlan: performancePlan,
                measureSpans: measureSpans
            )
        }
    }

    func stopRecording() {
        recordingViewModel.stopRecording()
    }

    func dismissTakeLibraryError() {
        recordingViewModel.dismissError()
    }

    func renameTake(id: UUID, name: String) {
        recordingViewModel.renameTake(id: id, name: name)
    }

    func deleteTake(id: UUID) {
        Task { await recordingViewModel.deleteTake(id: id) }
    }

    func clearAllTakes() {
        Task { await recordingViewModel.clearAllTakes() }
    }

    func makeMIDIExport(for take: RecordingTake) throws -> RecordingMIDIExport {
        try recordingViewModel.makeMIDIExport(for: take)
    }

    func onImmersiveAppear() {
        isImmersiveRuntimeSuspended = false
        switch appState.immersiveMode {
        case .calibration:
            startTrackingIfNeeded()
            calibrationGuideViewModel.onImmersiveAppear()
        case .practice:
            startTrackingIfNeeded()
        }
        if isVirtualPerformerEnabled {
            setPracticeVirtualPerformerEnabled(true)
        }
    }

    func onImmersiveDisappear() {
        isImmersiveRuntimeSuspended = false
        shouldResumeVirtualPerformer = false
        calibrationGuideViewModel.shutdown()
        practiceLocalizationViewModel.shutdown()
        if isVirtualPianoMode { disconnectPracticePiano() }
        else { practiceSessionViewModel.stopVirtualPianoInput() }
        recordingViewModel.stop()
        aiPerformanceViewModel.shutdown()
        stopTracking()
    }

    func suspendImmersiveRuntime() {
        guard isImmersiveRuntimeSuspended == false else { return }
        isImmersiveRuntimeSuspended = true
        shouldResumeVirtualPerformer = isVirtualPerformerEnabled
        calibrationGuideViewModel.shutdown()
        practiceLocalizationViewModel.shutdown()
        if isVirtualPianoMode { disconnectPracticePiano() }
        else { practiceSessionViewModel.stopVirtualPianoInput() }
        recordingViewModel.stop()
        aiPerformanceViewModel.shutdown()
        stopTracking()
    }

    func resumeImmersiveRuntimeIfNeeded() {
        guard isImmersiveRuntimeSuspended else { return }
        isImmersiveRuntimeSuspended = false
        startTrackingIfNeeded()
        if appState.immersiveMode == .calibration {
            calibrationGuideViewModel.onImmersiveAppear()
        }
        if shouldResumeVirtualPerformer {
            setPracticeVirtualPerformerEnabled(true)
        }
        shouldResumeVirtualPerformer = false
    }

    func startTrackingIfNeeded() {
        guard isImmersiveRuntimeSuspended == false else { return }

        let desiredRequirements = trackingRequirementsForCurrentContext()
        if desiredRequirements != currentTrackingRequirements {
            cancelHandTrackingConsumer()
            currentTrackingRequirements = desiredRequirements
        }

        arTrackingService.start(requirements: desiredRequirements)

        guard desiredRequirements.contains(.hand) else {
            cancelHandTrackingConsumer()
            return
        }
        guard handTrackingConsumerTask == nil else { return }

        let updates = arTrackingService.fingerTipUpdatesStream()
        handTrackingConsumerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for await fingerTips in updates {
                guard Task.isCancelled == false else { return }
                handleHandTrackingUpdate(fingerTips)
            }
        }
    }

    func stopHandTracking() {
        stopTracking()
    }

    private func stopTracking() {
        cancelHandTrackingConsumer()
        currentTrackingRequirements = []
        calibrationGuideViewModel.stopHandTracking()
        arTrackingService.stop()
    }

    private func cancelHandTrackingConsumer() {
        handTrackingConsumerTask?.cancel()
        handTrackingConsumerTask = nil
    }

    private func trackingRequirementsForCurrentContext() -> ARTrackingRequirements {
        switch appState.immersiveMode {
        case .calibration:
            .calibration
        case .practice:
            selectedPianoMode?.practiceTrackingRequirements ?? [.hand, .world]
        }
    }

    private func handleHandTrackingUpdate(_ fingerTips: FingerTipsSnapshot) {
        switch appState.immersiveMode {
        case .calibration:
            calibrationGuideViewModel.handleHandUpdates()

        case .practice:
            if isVirtualPianoMode {
                guard practicePianoClaim != nil, practiceSessionViewModel.keyboardGeometry != nil else { return }
                guard arTrackingService.providerStateByName["hand"] == .running else {
                    endVirtualContacts()
                    return
                }
            }
            _ = practiceSessionViewModel.handleFingerTipPositions(fingerTips, isVirtualPiano: isVirtualPianoMode)
            recordPhraseIfNeeded()
            recordTakeIfNeeded()
        }
    }

    private func recordPhraseIfNeeded() {
        aiPerformanceViewModel.recordKeyContactForPhraseRecordingIfNeeded(
            usesBluetoothMIDIInput: selectedPianoMode?.usesBluetoothMIDIInput == true,
            isVirtualPianoEnabled: isVirtualPianoMode,
            observations: practiceSessionViewModel.latestKeyContactObservations
        )
    }

    private func recordTakeIfNeeded() {
        recordingViewModel.recordTakeFromKeyContactIfNeeded(
            usesBluetoothMIDIInput: selectedPianoMode?.usesBluetoothMIDIInput == true,
            isVirtualPianoEnabled: isVirtualPianoMode,
            observations: practiceSessionViewModel.latestKeyContactObservations
        )
    }

    func resolvedTrackedWorldAnchorPoint(anchorID: UUID?) -> SIMD3<Float>? {
        guard let anchorID else { return nil }
        guard let anchor = arTrackingService.worldAnchorsByID[anchorID] else { return nil }
        guard anchor.isTracked else { return nil }

        let transform = anchor.originFromAnchorTransform
        return SIMD3<Float>(
            transform.columns.3.x,
            transform.columns.3.y,
            transform.columns.3.z
        )
    }

    #if DEBUG
        func setCalibrationPhaseForPreview(_ phase: CalibrationPhase) {
            calibrationGuideViewModel.setCalibrationPhaseForPreview(phase)
        }
    #endif
}
