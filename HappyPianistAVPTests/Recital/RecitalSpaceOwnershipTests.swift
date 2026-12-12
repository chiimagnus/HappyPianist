import Diagnostics
import Foundation
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
@MainActor
struct RecitalSpaceOwnershipTests {
    @Test func oldPracticeWindowsCannotDismissOrClaimAnotherSpace() async throws {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        let recital = try #require(state.claimImmersiveSpace(id: "test-other-space"))
        var dismisses = 0, opens = 0
        await model.closeImmersiveForStep(expectedClaim: state.immersiveSpaceClaim, dismissImmersiveSpace: { dismisses += 1 })
        let error = await model.openImmersiveForStep(mode: .calibration, openImmersiveSpace: { _ in
            opens += 1
            return .opened
        })
        #expect(error != nil)
        #expect(dismisses == 0 && opens == 0)
        #expect(state.immersiveSpaceClaim == recital)
    }

    @Test(arguments: [PracticeImmersiveOpenResult.userCancelled, .error, .unknown])
    func failedOpenReleasesOnlyItsOwnClaimAndCanRetry(_ result: PracticeImmersiveOpenResult) async {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        let error = await model.openImmersiveForStep(mode: .practice, openImmersiveSpace: { _ in result })
        #expect(error != nil)
        #expect(state.immersiveSpaceClaim == nil)
        #expect(state.immersiveSpaceState == .closed)
        #expect(await model.openImmersiveForStep(mode: .practice, openImmersiveSpace: { _ in .opened }) == nil)
        var dismisses = 0
        await model.closeImmersiveForStep(expectedClaim: state.immersiveSpaceClaim, dismissImmersiveSpace: { dismisses += 1 })
        #expect(dismisses == 1)
        #expect(state.immersiveSpaceClaim == nil)
    }

    @Test(arguments: [PracticeImmersiveOpenResult.opened, .error, .userCancelled])
    func closingAnInFlightOpenWaitsAndCoalesces(_ result: PracticeImmersiveOpenResult) async throws {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        let gate = SpaceOpenGate()
        let opening = Task { await model.openImmersiveForStep(mode: .practice, openImmersiveSpace: { _ in await gate.wait() }) }
        try await waitForRecitalState { gate.continuation != nil }
        var dismisses = 0
        let first = Task { await model.closeImmersiveForStep(expectedClaim: state.immersiveSpaceClaim, dismissImmersiveSpace: { dismisses += 1 }) }
        let second = Task { await model.closeImmersiveForStep(expectedClaim: state.immersiveSpaceClaim, dismissImmersiveSpace: { dismisses += 1 }) }
        opening.cancel()
        gate.continuation?.resume(returning: result)
        gate.continuation = nil
        await first.value
        await second.value
        _ = await opening.value
        #expect(dismisses == (result == .opened ? 1 : 0))
        #expect(state.immersiveSpaceClaim == nil)
        #expect(state.immersiveSpaceState == .closed)
    }

    @Test func staleCallbacksCannotReleaseAReopenedSpace() throws {
        let state = AppState()
        let old = try #require(state.claimImmersiveSpace(id: "test-other-space"))
        #expect(state.releaseImmersiveSpace(old))
        let current = try #require(state.claimImmersiveSpace(id: "test-other-space"))
        #expect(old != current)
        #expect(!state.releaseImmersiveSpace(old))
        state.finishImmersiveDismiss(old)
        #expect(state.immersiveSpaceClaim == current)
    }

    @Test func sceneDisappearanceCannotHandOffBeforeDismissReturns() throws {
        let state = AppState()
        let recital = try #require(state.claimImmersiveSpace(id: "test-other-space"))
        #expect(state.beginImmersiveDismiss(recital))
        #expect(!state.beginImmersiveDismiss(recital))
        #expect(!state.releaseImmersiveSpace(recital))
        #expect(state.claimImmersiveSpace(id: state.immersiveSpaceID) == nil)
        #expect(state.claimImmersiveSpace(id: "test-other-space") == nil)
        state.finishImmersiveDismiss(recital)
        let practice = try #require(state.claimImmersiveSpace(id: state.immersiveSpaceID))
        state.finishImmersiveDismiss(recital)
        #expect(state.immersiveSpaceClaim == practice)
    }

    @Test func lateOpenResultDoesNotRestoreOrDismissTheNewOwner() async throws {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        let gate = SpaceOpenGate()
        let opening = Task { await model.openImmersiveForStep(mode: .practice, openImmersiveSpace: { _ in await gate.wait() }) }
        try await waitForRecitalState { gate.continuation != nil }
        let previous = try #require(state.immersiveSpaceClaim)
        #expect(state.releaseImmersiveSpace(previous))
        let recital = try #require(state.claimImmersiveSpace(id: "test-other-space"))
        gate.continuation?.resume(returning: .opened)
        gate.continuation = nil
        #expect(await opening.value != nil)
        var dismisses = 0
        await model.closeImmersiveForStep(expectedClaim: previous, dismissImmersiveSpace: { dismisses += 1 })
        #expect(dismisses == 0)
        #expect(state.immersiveSpaceClaim == recital)
        #expect(state.immersiveSpaceState == .closed)
    }
    @Test func lateEntryCleanupCannotCloseTheNextPracticeRequest() async throws {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        var old: AppState.ImmersiveSpaceClaim?
        _ = await model.openImmersiveForStep(mode: .calibration, openImmersiveSpace: { _ in .opened },
                                            onClaim: { old = $0 })
        var dismisses = 0
        await model.closeImmersiveForStep(expectedClaim: old, dismissImmersiveSpace: { dismisses += 1 })
        var current: AppState.ImmersiveSpaceClaim?
        _ = await model.openImmersiveForStep(mode: .practice, openImmersiveSpace: { _ in .opened },
                                            onClaim: { current = $0 })
        #expect(current != nil && current != old)
        await model.closeImmersiveForStep(expectedClaim: old, dismissImmersiveSpace: { dismisses += 1 })
        #expect(dismisses == 1)
        #expect(state.immersiveSpaceClaim == current)
        await model.closeImmersiveForStep(expectedClaim: current, dismissImmersiveSpace: {})
    }

    @Test func cancelledVirtualPracticeCannotOpenAfterPreviousDismiss() async throws {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        var old: AppState.ImmersiveSpaceClaim?
        _ = await model.openImmersiveForStep(mode: .calibration, openImmersiveSpace: { _ in .opened },
                                            onClaim: { old = $0 })
        let gate = SpaceDismissGate()
        let closing = Task { await model.closeImmersiveForStep(expectedClaim: old, dismissImmersiveSpace: { await gate.wait() }) }
        try await waitForRecitalState { gate.continuation != nil }
        var opens = 0
        var acquired: AppState.ImmersiveSpaceClaim?
        model.practiceSetupState.selectedPianoModeID = PianoModeID.virtualPiano.rawValue
        model.practiceSetupState.setImportedSteps(from: makeTestPreparedPractice())
        let opening = Task {
            await model.enterPracticeStep(openImmersiveSpace: { _ in opens += 1; return .opened },
                                          dismissImmersiveSpace: {}, onClaim: { acquired = $0 })
        }
        await Task.yield()
        opening.cancel()
        gate.continuation?.resume()
        gate.continuation = nil
        await closing.value
        await opening.value
        #expect(opens == 0 && acquired == nil)
        #expect(state.immersiveSpaceClaim == nil)
    }

    @Test func cancelledVirtualPracticeClosesOnlyItsPendingOpen() async throws {
        let state = AppState()
        let model = ARGuideViewModel(appState: state, practiceSetupState: PracticeSetupState())
        let gate = SpaceOpenGate()
        var acquired: AppState.ImmersiveSpaceClaim?
        model.practiceSetupState.selectedPianoModeID = PianoModeID.virtualPiano.rawValue
        model.practiceSetupState.setImportedSteps(from: makeTestPreparedPractice())
        let opening = Task {
            await model.enterPracticeStep(openImmersiveSpace: { _ in await gate.wait() },
                                          dismissImmersiveSpace: {}, onClaim: { acquired = $0 })
        }
        try await waitForRecitalState { gate.continuation != nil }
        opening.cancel()
        let captured = try #require(acquired)
        var dismisses = 0
        let closing = Task { await model.closeImmersiveForStep(expectedClaim: captured, dismissImmersiveSpace: { dismisses += 1 }) }
        gate.continuation?.resume(returning: .opened)
        gate.continuation = nil
        await opening.value
        await closing.value
        let recital = try #require(state.claimImmersiveSpace(id: "test-other-space"))
        await model.closeImmersiveForStep(expectedClaim: captured, dismissImmersiveSpace: { dismisses += 1 })
        #expect(dismisses == 1)
        #expect(state.immersiveSpaceClaim == recital)
    }

    @Test func oldRecitalWindowCannotCloseOrSuspendReopenedPlayback() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(
            loader: fixture.loader, diagnostics: InMemoryDiagnosticsReporter(), initiallyMuted: true
        )
        let old = UUID(), current = UUID()
        session.presentWindow(old)
        session.select(fixture.entry)
        try await waitForRecitalState { session.canPlay }
        let gate = SpaceDismissGate()
        let closing = Task {
            await gate.wait()
            return await session.close(window: old)
        }
        try await waitForRecitalState { gate.continuation != nil }
        session.presentWindow(current)
        session.select(fixture.entry)
        try await waitForRecitalState { session.canPlay }
        session.togglePlayback()
        try await waitForRecitalState { session.isPlaying && !session.isBusy }
        let program = session.spatialProgramID
        gate.continuation?.resume()
        gate.continuation = nil
        #expect(await closing.value == false)
        session.suspend(window: old)
        try await Task.sleep(for: .milliseconds(80))
        #expect(session.windowPresentationID == current)
        #expect(session.spatialProgramID == program && session.program != nil)
        #expect(session.isPlaying)
        #expect(await session.close(window: current))
    }
}

@MainActor
private final class SpaceDismissGate {
    var continuation: CheckedContinuation<Void, Never>?
    func wait() async { await withCheckedContinuation { continuation = $0 } }
}

@MainActor
private final class SpaceOpenGate {
    var continuation: CheckedContinuation<PracticeImmersiveOpenResult, Never>?
    func wait() async -> PracticeImmersiveOpenResult {
        await withCheckedContinuation { continuation = $0 }
    }
}
