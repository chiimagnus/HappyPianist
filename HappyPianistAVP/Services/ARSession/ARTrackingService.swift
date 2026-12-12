import ARKit
import Foundation
import simd

enum ARTrackingServiceError: LocalizedError {
    case worldTrackingNotRunning

    var errorDescription: String? {
        switch self {
        case .worldTrackingNotRunning:
            "世界追踪尚未运行，无法管理空间锚点。"
        }
    }
}

@MainActor
final class ARTrackingService: ARTrackingServiceProtocol {
    // ARKit provider 停止后不可再次运行，因此每个运行时只能拥有一个启动代次。
    final class Runtime {
        let session = ARKitSession()
        let worldTrackingProvider = WorldTrackingProvider()
        let handTrackingProvider = HandTrackingProvider()
    }

    private(set) var fingerTipsSnapshot = FingerTipsSnapshot.empty
    private(set) var handSkeletonSnapshot = HandSkeletonSnapshot.empty
    private(set) var worldAnchorsByID: [UUID: WorldAnchor] = [:]
    private(set) var authorizationStatusByType: [ARKitSession.AuthorizationType: ARKitSession.AuthorizationStatus] = [:]
    private(set) var providerStateByName: [String: ARTrackingProviderState] = [
        "hand": .idle,
        "world": .idle,
    ]
    private(set) var activeRequirements: ARTrackingRequirements = []

    var isWorldTrackingSupported: Bool {
        WorldTrackingProvider.isSupported
    }

    private let fingerTipUpdates = CurrentValueAsyncStreamRelay(FingerTipsSnapshot.empty)
    private let handSkeletonUpdates = CurrentValueAsyncStreamRelay(HandSkeletonSnapshot.empty)

    private(set) var activeRuntime: Runtime?
    private var sessionTask: Task<Void, Never>?
    private var handUpdatesTask: Task<Void, Never>?
    private var worldAnchorUpdatesTask: Task<Void, Never>?
    private var sessionGeneration = 0
    private var isSessionRunning = false

    func fingerTipUpdatesStream() -> AsyncStream<FingerTipsSnapshot> {
        fingerTipUpdates.makeStream()
    }

    func handSkeletonUpdatesStream() -> AsyncStream<HandSkeletonSnapshot> {
        handSkeletonUpdates.makeStream()
    }

    func deviceWorldTransform(atTimestamp timestamp: TimeInterval) -> simd_float4x4? {
        guard providerStateByName["world"] == .running,
              let anchor = activeRuntime?.worldTrackingProvider.queryDeviceAnchor(atTimestamp: timestamp),
              anchor.isTracked else { return nil }
        return anchor.originFromAnchorTransform
    }

    func addWorldAnchor(originFromAnchorTransform: simd_float4x4) async throws -> UUID {
        guard providerStateByName["world"] == .running, let activeRuntime else {
            throw ARTrackingServiceError.worldTrackingNotRunning
        }
        let anchor = WorldAnchor(originFromAnchorTransform: originFromAnchorTransform)
        try await activeRuntime.worldTrackingProvider.addAnchor(anchor)
        return anchor.id
    }

    func removeWorldAnchor(id: UUID) async throws {
        guard providerStateByName["world"] == .running, let activeRuntime else {
            throw ARTrackingServiceError.worldTrackingNotRunning
        }
        try await activeRuntime.worldTrackingProvider.removeAnchor(forID: id)
    }

    func start(requirements: ARTrackingRequirements) {
        if requirements == activeRequirements, sessionTask != nil || isSessionRunning,
           !(requirements == [.hand] && providerStateByName["hand"] == .stopped) {
            return
        }

        sessionGeneration += 1
        let generation = sessionGeneration
        stopProviderRuntime()
        clearAllTrackingState()
        activeRequirements = requirements
        configureInitialProviderStates(requirements: requirements)

        guard requirements.isEmpty == false else { return }
        let runtime = Runtime()
        activeRuntime = runtime

        sessionTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if sessionGeneration == generation {
                    sessionTask = nil
                }
            }

            let includesHand = requirements.contains(.hand)
            let includesWorld = requirements.contains(.world)

            let handSupported = includesHand && HandTrackingProvider.isSupported
            let worldSupported = includesWorld && WorldTrackingProvider.isSupported

            let handAuthorizations = handSupported ? HandTrackingProvider.requiredAuthorizations : []
            let worldAuthorizations = worldSupported ? WorldTrackingProvider.requiredAuthorizations : []
            let requiredAuthorizations = Array(Set(handAuthorizations + worldAuthorizations))
            let statuses: [ARKitSession.AuthorizationType: ARKitSession.AuthorizationStatus] =
                requiredAuthorizations.isEmpty ? [:] : await runtime.session.requestAuthorization(for: requiredAuthorizations)

            guard Task.isCancelled == false, sessionGeneration == generation else { return }
            authorizationStatusByType = statuses

            let handAllowed = handSupported && isAuthorized(
                requiredAuthorizations: handAuthorizations,
                statuses: statuses
            )
            let worldAllowed = worldSupported && isAuthorized(
                requiredAuthorizations: worldAuthorizations,
                statuses: statuses
            )
            updateAuthorizationStates(
                requirements: requirements,
                handSupported: handSupported,
                worldSupported: worldSupported,
                handAllowed: handAllowed,
                worldAllowed: worldAllowed
            )

            var providersToRun: [any DataProvider] = []
            if handAllowed { providersToRun.append(runtime.handTrackingProvider) }
            if worldAllowed { providersToRun.append(runtime.worldTrackingProvider) }
            guard providersToRun.isEmpty == false else { return }

            do {
                try await runtime.session.run(providersToRun)
                guard Task.isCancelled == false, sessionGeneration == generation else {
                    runtime.session.stop()
                    return
                }
                isSessionRunning = true
                if handAllowed { providerStateByName["hand"] = .running }
                if worldAllowed { providerStateByName["world"] = .running }
                startUpdateTasks(runtime: runtime, generation: generation)
                for await event in runtime.session.events {
                    guard !Task.isCancelled, sessionGeneration == generation else { return }
                    switch event {
                    case let .authorizationChanged(type, status):
                        authorizationStatusByType[type] = status
                        if type == .handTracking, status != .allowed, handAllowed {
                            providerStateByName["hand"] = .unauthorized
                            clearHandTrackingState()
                        }
                    case let .dataProviderStateChanged(providers, state, error):
                        let stateValue: ARTrackingProviderState = switch state {
                        case .running: .running
                        case .initialized, .paused: .idle
                        case .stopped: error.map { .failed(reason: $0.localizedDescription) } ?? .stopped
                        @unknown default: .stopped
                        }
                        for provider in providers {
                            if provider === runtime.handTrackingProvider, providerStateByName["hand"] != .unauthorized {
                                providerStateByName["hand"] = stateValue
                                if state != .running { clearHandTrackingState() }
                            } else if provider === runtime.worldTrackingProvider {
                                providerStateByName["world"] = stateValue
                                if state != .running { worldAnchorsByID.removeAll() }
                            }
                        }
                    @unknown default: break
                    }
                    if requirements == [.hand], providerStateByName["hand"] != .running,
                       providerStateByName["hand"] != .idle {
                        isSessionRunning = false
                        return
                    }
                }
            } catch {
                guard sessionGeneration == generation else { return }
                isSessionRunning = false
                if error is CancellationError {
                    markRunningProvidersStopped()
                } else {
                    if handAllowed { providerStateByName["hand"] = .failed(reason: error.localizedDescription) }
                    if worldAllowed { providerStateByName["world"] = .failed(reason: error.localizedDescription) }
                }
            }
        }
    }

    func stop() {
        sessionGeneration += 1
        stopProviderRuntime()
        activeRequirements = []
        clearAllTrackingState()
        fingerTipUpdates.finishSubscribers()
        handSkeletonUpdates.finishSubscribers()
        markRunningProvidersStopped()
    }

    private func stopProviderRuntime() {
        handUpdatesTask?.cancel()
        worldAnchorUpdatesTask?.cancel()
        sessionTask?.cancel()

        handUpdatesTask = nil
        worldAnchorUpdatesTask = nil
        sessionTask = nil

        activeRuntime?.session.stop()
        activeRuntime = nil
        isSessionRunning = false
    }

    private func clearAllTrackingState() {
        clearHandTrackingState()
        worldAnchorsByID.removeAll(keepingCapacity: false)
    }

    private func clearHandTrackingState() {
        fingerTipsSnapshot = .empty
        fingerTipUpdates.yield(.empty)
        handSkeletonSnapshot = .empty
        handSkeletonUpdates.yield(.empty)
    }

    private func configureInitialProviderStates(requirements: ARTrackingRequirements) {
        providerStateByName["hand"] = initialState(
            isRequired: requirements.contains(.hand),
            isSupported: HandTrackingProvider.isSupported
        )
        providerStateByName["world"] = initialState(
            isRequired: requirements.contains(.world),
            isSupported: WorldTrackingProvider.isSupported
        )
    }

    private func initialState(isRequired: Bool, isSupported: Bool) -> ARTrackingProviderState {
        guard isRequired else { return .disabled }
        return isSupported ? .idle : .unsupported
    }

    private func updateAuthorizationStates(
        requirements: ARTrackingRequirements,
        handSupported: Bool,
        worldSupported: Bool,
        handAllowed: Bool,
        worldAllowed: Bool
    ) {
        if requirements.contains(.hand), handSupported, handAllowed == false {
            providerStateByName["hand"] = .unauthorized
        }
        if requirements.contains(.world), worldSupported, worldAllowed == false {
            providerStateByName["world"] = .unauthorized
        }
    }

    private func markRunningProvidersStopped() {
        for name in ["hand", "world"] where providerStateByName[name] == .running {
            providerStateByName[name] = .stopped
        }
    }

    private func startUpdateTasks(runtime: Runtime, generation: Int) {
        if handUpdatesTask == nil, providerStateByName["hand"] == .running {
            handUpdatesTask = Task { [weak self] in
                guard let self else { return }
                for await update in runtime.handTrackingProvider.anchorUpdates {
                    guard Task.isCancelled == false, sessionGeneration == generation else { return }
                    guard providerStateByName["hand"] == .running else { continue }
                    updateHandTracking(from: update.anchor, removed: update.event == .removed, timestamp: update.timestamp)
                }
                guard !Task.isCancelled, sessionGeneration == generation else { return }
                if providerStateByName["hand"] == .running { providerStateByName["hand"] = .stopped }
                clearHandTrackingState()
            }
        }

        if worldAnchorUpdatesTask == nil, providerStateByName["world"] == .running {
            worldAnchorUpdatesTask = Task { [weak self] in
                guard let self else { return }
                for await update in runtime.worldTrackingProvider.anchorUpdates {
                    guard Task.isCancelled == false, sessionGeneration == generation else { return }
                    switch update.event {
                    case .removed:
                        worldAnchorsByID.removeValue(forKey: update.anchor.id)
                    case .added, .updated:
                        worldAnchorsByID[update.anchor.id] = update.anchor
                    @unknown default:
                        worldAnchorsByID[update.anchor.id] = update.anchor
                    }
                }
            }
        }
    }

    private func updateHandTracking(from anchor: HandAnchor, removed: Bool, timestamp: TimeInterval) {
        let side: TrackedHandSide
        switch anchor.chirality {
        case .left:
            side = .left
        case .right:
            side = .right
        @unknown default:
            return
        }

        let tracked = !removed && anchor.isTracked
        let tips = tracked ? extractHandTips(from: anchor) : HandTips()
        if let stale = fingerTipsSnapshot.receive(tips, hand: side, at: timestamp) {
            handSkeletonSnapshot[stale] = TrackedHandSkeleton()
        }
        fingerTipUpdates.yield(fingerTipsSnapshot)
        handSkeletonSnapshot[side] = tracked ? extractHandSkeleton(from: anchor) : TrackedHandSkeleton()
        handSkeletonUpdates.yield(handSkeletonSnapshot)
    }

    private func extractHandSkeleton(from anchor: HandAnchor) -> TrackedHandSkeleton {
        guard anchor.isTracked, let handSkeleton = anchor.handSkeleton else {
            return TrackedHandSkeleton()
        }

        var joints: [TrackedHandJoint: SIMD3<Float>] = [:]
        joints.reserveCapacity(TrackedHandJoint.allCases.count)
        for jointName in TrackedHandJoint.allCases {
            let joint = handSkeleton.joint(jointName.arkitName)
            guard joint.isTracked else { continue }
            let transform = anchor.originFromAnchorTransform * joint.anchorFromJointTransform
            joints[jointName] = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        }
        return TrackedHandSkeleton(isTracked: true, joints: joints)
    }

    private func isAuthorized(
        requiredAuthorizations: [ARKitSession.AuthorizationType],
        statuses: [ARKitSession.AuthorizationType: ARKitSession.AuthorizationStatus]
    ) -> Bool {
        requiredAuthorizations.allSatisfy { statuses[$0] == .allowed }
    }

    private func extractHandTips(from anchor: HandAnchor) -> HandTips {
        guard let handSkeleton = anchor.handSkeleton else { return HandTips() }

        func trackedPoint(_ jointName: HandSkeleton.JointName) -> SIMD3<Float>? {
            let joint = handSkeleton.joint(jointName)
            guard joint.isTracked else { return nil }
            let transform = anchor.originFromAnchorTransform * joint.anchorFromJointTransform
            return SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        }

        var tips = HandTips(
            thumb: trackedPoint(.thumbTip),
            index: trackedPoint(.indexFingerTip),
            middle: trackedPoint(.middleFingerTip),
            ring: trackedPoint(.ringFingerTip),
            little: trackedPoint(.littleFingerTip),
            palm: nil
        )

        var palmSum = SIMD3<Float>(repeating: 0)
        var palmCount: Float = 0
        func includePalmJoint(_ jointName: HandSkeleton.JointName) {
            guard let point = trackedPoint(jointName) else { return }
            palmSum += point
            palmCount += 1
        }

        includePalmJoint(.wrist)
        includePalmJoint(.thumbKnuckle)
        includePalmJoint(.indexFingerMetacarpal)
        includePalmJoint(.middleFingerMetacarpal)
        includePalmJoint(.ringFingerMetacarpal)
        includePalmJoint(.littleFingerMetacarpal)
        if palmCount > 0 {
            tips.palm = palmSum / palmCount
        }
        return tips
    }
}

private extension TrackedHandJoint {
    var arkitName: HandSkeleton.JointName {
        switch self {
        case .forearmArm: .forearmArm
        case .forearmWrist: .forearmWrist
        case .wrist: .wrist
        case .thumbKnuckle: .thumbKnuckle
        case .thumbIntermediateBase: .thumbIntermediateBase
        case .thumbIntermediateTip: .thumbIntermediateTip
        case .thumbTip: .thumbTip
        case .indexFingerMetacarpal: .indexFingerMetacarpal
        case .indexFingerKnuckle: .indexFingerKnuckle
        case .indexFingerIntermediateBase: .indexFingerIntermediateBase
        case .indexFingerIntermediateTip: .indexFingerIntermediateTip
        case .indexFingerTip: .indexFingerTip
        case .middleFingerMetacarpal: .middleFingerMetacarpal
        case .middleFingerKnuckle: .middleFingerKnuckle
        case .middleFingerIntermediateBase: .middleFingerIntermediateBase
        case .middleFingerIntermediateTip: .middleFingerIntermediateTip
        case .middleFingerTip: .middleFingerTip
        case .ringFingerMetacarpal: .ringFingerMetacarpal
        case .ringFingerKnuckle: .ringFingerKnuckle
        case .ringFingerIntermediateBase: .ringFingerIntermediateBase
        case .ringFingerIntermediateTip: .ringFingerIntermediateTip
        case .ringFingerTip: .ringFingerTip
        case .littleFingerMetacarpal: .littleFingerMetacarpal
        case .littleFingerKnuckle: .littleFingerKnuckle
        case .littleFingerIntermediateBase: .littleFingerIntermediateBase
        case .littleFingerIntermediateTip: .littleFingerIntermediateTip
        case .littleFingerTip: .littleFingerTip
        }
    }
}
