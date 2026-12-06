import Foundation
import Observation
import Practice

@MainActor
@Observable
final class ARGuidePracticeViewModel {
    typealias PracticeLocalizationFailure = PracticeLocalizationViewModel.PracticeLocalizationFailure
    typealias PracticeLocalizationState = PracticeLocalizationViewModel.PracticeLocalizationState

    private let appState: AppState
    private let practiceSetupState: PracticeSetupState
    private let practiceLocalizationViewModel: PracticeLocalizationViewModel
    private let placementViewModel: VirtualPianoPlacementViewModel
    private var spaceClaim: AppState.ImmersiveSpaceClaim?
    private var spaceOpening: Task<String?, Never>?
    private var spaceClosing: Task<Void, Never>?

    var practiceSessionViewModel: PracticeSessionViewModel

    init(
        appState: AppState,
        practiceSetupState: PracticeSetupState,
        practiceSessionViewModel: PracticeSessionViewModel,
        practiceLocalizationViewModel: PracticeLocalizationViewModel,
        placementViewModel: VirtualPianoPlacementViewModel
    ) {
        self.appState = appState
        self.practiceSetupState = practiceSetupState
        self.practiceSessionViewModel = practiceSessionViewModel
        self.practiceLocalizationViewModel = practiceLocalizationViewModel
        self.placementViewModel = placementViewModel
    }

    var practiceLocalizationState: PracticeLocalizationState {
        practiceLocalizationViewModel.practiceLocalizationState
    }

    var practiceLocalizationStatusText: String? {
        switch practiceLocalizationState {
        case .idle:
            nil
        case let .blocked(reason), let .failed(reason):
            reason.message
        case .openingImmersive:
            "正在打开沉浸空间…"
        case .waitingForProviders:
            "正在启动追踪服务…"
        case let .locating(elapsedSeconds, totalSeconds):
            "正在定位钢琴…（\(elapsedSeconds)/\(totalSeconds)s）"
        case .ready:
            "定位成功，已开始引导。"
        }
    }

    var canRetryPracticeLocalization: Bool {
        if case .failed = practiceLocalizationState {
            return true
        }
        return false
    }

    var shouldSuggestCalibrationStep: Bool {
        let reason: PracticeLocalizationFailure
        switch practiceLocalizationState {
        case let .blocked(blockingReason), let .failed(blockingReason):
            reason = blockingReason
        default:
            return false
        }

        switch reason {
        case .missingStoredCalibration, .anchorMissing, .anchorNotTracked, .anchorsTooClose:
            return true
        default:
            return false
        }
    }

    var step3ARStatusText: String {
        let worldState = appState.arTrackingService.providerStateByName["world"] ?? .idle
        switch worldState {
        case .running:
            return "AR 定位：可用"
        case .unsupported:
            return "AR 定位：不可用（设备/环境不支持）"
        case let .failed(reason):
            return "AR 定位：失败（\(reason)）"
        default:
            return "AR 定位：初始化中"
        }
    }

    var step3HandAssistStatusText: String {
        let handState = appState.arTrackingService.providerStateByName["hand"] ?? .idle
        switch handState {
        case .running:
            return "手势辅助：可用（boost + fallback）"
        case .disabled:
            return "手势辅助：已关闭（Bluetooth MIDI 模式）"
        case .unauthorized:
            return "手势辅助：不可用（未授权）"
        case let .failed(reason):
            return "手势辅助：不可用（\(reason)）"
        default:
            return "手势辅助：初始化中"
        }
    }

    var step3AudioStatusText: String {
        switch practiceSessionViewModel.audioRecognitionStatus {
        case .idle:
            "音频识别：空闲"
        case .requestingPermission:
            "音频识别：请求麦克风权限"
        case .permissionDenied:
            "音频识别：权限被拒绝"
        case .running:
            "音频识别：运行中"
        case let .engineFailed(reason):
            "音频识别：引擎失败（\(reason)）"
        case .stopped:
            "音频识别：已停止"
        }
    }

    var practiceProgressText: String {
        guard practiceSetupState.importedSteps.isEmpty == false else { return "0 / 0" }
        let total = practiceSetupState.importedSteps.count
        switch practiceSessionViewModel.state {
        case .idle, .ready:
            return "0 / \(total)"
        case let .guiding(index):
            return "\(min(index + 1, total)) / \(total)"
        case .completed:
            return "\(total) / \(total)"
        }
    }

    func updatePracticeSession(_ practiceSessionViewModel: PracticeSessionViewModel) {
        self.practiceSessionViewModel = practiceSessionViewModel
    }

    func practiceEntryBlockingReason() -> PracticeLocalizationFailure? {
        if practiceSetupState.importedSteps.isEmpty {
            return .missingImportedSteps
        }

        if placementViewModel.isVirtualPianoEnabled == false, appState.storedCalibration == nil {
            return .missingStoredCalibration
        }

        return nil
    }

    func enterPracticeStep(
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        dismissImmersiveSpace: @escaping PracticeImmersiveDismissHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async {
        if placementViewModel.isVirtualPianoEnabled {
            placementViewModel.showVirtualPianoForPractice()
        }
        await beginPracticeLocalization(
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
        await beginPracticeLocalization(
            openImmersiveSpace: openImmersiveSpace,
            dismissImmersiveSpace: dismissImmersiveSpace,
            onClaim: onClaim
        )
    }

    func enterVirtualPianoPlacement(
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async {
        if placementViewModel.isVirtualPianoEnabled == false {
            placementViewModel.isVirtualPianoPlaced = false
            placementViewModel.setPracticeVirtualPianoEnabled(true)
        } else {
            #if DEBUG && targetEnvironment(simulator)
                if placementViewModel.practiceSessionViewModel.keyboardGeometry == nil {
                    placementViewModel.applyVirtualPianoGeometryAtDefaultPositionForSimulator()
                }
            #endif
        }

        placementViewModel.showVirtualPianoForPlacement()

        practiceLocalizationViewModel.setPracticeLocalizationState(.openingImmersive)
        let openError = await openImmersiveForStep(mode: .practice, openImmersiveSpace: openImmersiveSpace, onClaim: onClaim)
        guard !Task.isCancelled else { return }
        if let openError {
            practiceLocalizationViewModel.setPracticeLocalizationState(.failed(reason: .immersiveOpenFailed(message: openError)))
            return
        }

        practiceLocalizationViewModel.setPracticeLocalizationState(.ready)
    }

    func resetPracticeLocalizationState() {
        practiceLocalizationViewModel.resetPracticeLocalizationState()
    }

    func practiceLocalizationTimeoutFailure(
        lastRecoverableResolution: AppState.PracticeCalibrationResolutionResult?
    ) -> PracticeLocalizationFailure {
        practiceLocalizationViewModel.practiceLocalizationTimeoutFailure(
            lastRecoverableResolution: lastRecoverableResolution
        )
    }

    func openImmersiveForStep(
        mode: AppState.ImmersiveMode,
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async -> String? {
        guard !Task.isCancelled else { return "本次空间请求已取消。" }
        await spaceClosing?.value
        guard !Task.isCancelled else { return "本次空间请求已取消。" }
        if let spaceOpening, let claim = spaceClaim, appState.immersiveSpaceClaim == claim {
            onClaim(claim)
            appState.immersiveMode = mode
            return await spaceOpening.value
        }
        guard let claim = appState.claimImmersiveSpace(id: appState.immersiveSpaceID) else {
            return "请先退出欣赏空间，再打开练习或校准空间。"
        }
        spaceClaim = claim
        onClaim(claim)
        appState.immersiveMode = mode
        if appState.immersiveSpaceState == .open { return nil }
        appState.immersiveSpaceState = .inTransition
        let task = Task { @MainActor [self] () -> String? in
            defer { spaceOpening = nil }
            let result = await openImmersiveSpace(appState.immersiveSpaceID)
            guard appState.immersiveSpaceClaim == claim else { return "本次空间已关闭。" }
            if result == .opened {
                appState.immersiveSpaceState = .open
                return nil
            }
            appState.releaseImmersiveSpace(claim)
            if spaceClaim == claim { spaceClaim = nil }
            switch result {
            case .userCancelled: return "已取消打开沉浸空间。"
            case .error: return "打开沉浸空间失败，请重试。"
            case .unknown: return "沉浸空间返回未知状态，请重试。"
            case .opened: return nil
            }
        }
        spaceOpening = task
        return await task.value
    }

    func closeImmersiveForStep(
        expectedClaim claim: AppState.ImmersiveSpaceClaim?,
        dismissImmersiveSpace: @escaping PracticeImmersiveDismissHandler
    ) async {
        guard let claim, spaceClaim == claim, appState.immersiveSpaceClaim == claim else { return }
        if let spaceClosing { await spaceClosing.value; return }
        let pending = spaceOpening
        let task = Task { @MainActor [self] in
            defer { spaceClosing = nil }
            _ = await pending?.value
            guard appState.beginImmersiveDismiss(claim) else { return }
            appState.immersiveSpaceState = .inTransition
            await dismissImmersiveSpace()
            appState.finishImmersiveDismiss(claim)
            if spaceClaim == claim { spaceClaim = nil }
        }
        spaceClosing = task
        await task.value
    }

    func recoverImmersiveStateIfStuck() async {
        _ = await spaceOpening?.value
        await spaceClosing?.value
        if appState.immersiveSpaceClaim?.id != appState.immersiveSpaceID {
            appState.immersiveSpaceState = .closed
        }
    }

    private func beginPracticeLocalization(
        openImmersiveSpace: @escaping PracticeImmersiveOpenHandler,
        dismissImmersiveSpace: @escaping PracticeImmersiveDismissHandler,
        onClaim: @escaping @MainActor (AppState.ImmersiveSpaceClaim) -> Void = { _ in }
    ) async {
        var requestClaim: AppState.ImmersiveSpaceClaim?
        await practiceLocalizationViewModel.beginPracticeLocalization(
            isVirtualPianoEnabled: placementViewModel.isVirtualPianoEnabled,
            blockingReason: practiceEntryBlockingReason(),
            openImmersiveSpace: openImmersiveSpace,
            dismissImmersiveSpace: dismissImmersiveSpace,
            openImmersiveForStep: { [weak self] open in
                guard let self else { return "已退出练习流程。" }
                return await self.openImmersiveForStep(mode: .practice, openImmersiveSpace: open, onClaim: { claim in
                    requestClaim = claim
                    onClaim(claim)
                })
            },
            closeImmersiveForStep: { [weak self] dismiss in
                guard let self else { return }
                await self.closeImmersiveForStep(expectedClaim: requestClaim, dismissImmersiveSpace: dismiss)
            },
            recoverImmersiveStateIfStuck: { [weak self] in
                guard let self else { return }
                await self.recoverImmersiveStateIfStuck()
            }
        )
    }
}
