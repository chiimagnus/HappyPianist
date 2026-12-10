import Foundation
@testable import MusicXML
@testable import PianoNotation
@testable import Practice
import Testing

@MainActor
@Suite(.serialized)
struct GrandStaffNotationPreparationTests {
    @Test(arguments: ["cancel", "replace", "leave", "reenter-same", "reenter-other", "reenter-and-close"])
    func inFlightResultsRespectCancellationReplacementAndViewLifetime(_ action: String) async throws {
        let first = try preparationInput("NotationFidelityPiano.musicxml")
        let second = try preparationInput("ExpressivePianoSemantics.musicxml")
        let model = GrandStaffNotationPresentationViewModel()
        let owner = GrandStaffNotationPreparation()
        let gate = NotationPreparationGate()
        let loading = Task {
            await owner.load(input: first) { input in
                let value = try await model.prepareOffMain(input: input)
                await gate.wait()
                return value
            }
        }
        defer { loading.cancel(); gate.release(); owner.clear() }
        try await waitForPreparationGate(gate)
        #expect(owner.prepared == nil)
        var expected: GrandStaffNotationLayoutService.Input?
        switch action {
        case "cancel":
            loading.cancel()
        case "replace":
            await owner.load(input: second, using: model.prepareOffMain)
            expected = second
        case "leave":
            owner.clear()
        case "reenter-same":
            owner.clear()
            await owner.load(input: first, using: model.prepareOffMain)
            expected = first
        case "reenter-other":
            owner.clear()
            await owner.load(input: second, using: model.prepareOffMain)
            expected = second
        case "reenter-and-close":
            owner.clear()
            await owner.load(input: first, using: model.prepareOffMain)
            #expect(owner.prepared?.input == first)
            owner.clear()
        default:
            Issue.record("Unknown lifecycle control")
        }
        #expect(owner.prepared?.input == expected)
        gate.release()
        await loading.value
        #expect(owner.prepared?.input == expected)
        await owner.load(input: first, using: model.prepareOffMain)
        #expect(owner.prepared?.input == first)
        owner.clear()
        #expect(owner.prepared == nil)
    }

    @Test
    func alreadyCancelledOldRequestCannotClearPublishedNewSource() async throws {
        let first = try preparationInput("NotationFidelityPiano.musicxml")
        let second = try preparationInput("ExpressivePianoSemantics.musicxml")
        let model = GrandStaffNotationPresentationViewModel()
        let owner = GrandStaffNotationPreparation()
        await owner.load(input: second, using: model.prepareOffMain)
        #expect(owner.prepared?.input == second)
        let cancelled = Task { await owner.load(input: first, using: model.prepareOffMain) }
        cancelled.cancel()
        await cancelled.value
        #expect(owner.prepared?.input == second)
        owner.clear()
        #expect(owner.prepared == nil)
    }

    @Test
    func wrongSourceOrFailedPreparationCannotRestorePreviousLayout() async throws {
        let first = try preparationInput("NotationFidelityPiano.musicxml")
        let second = try preparationInput("ExpressivePianoSemantics.musicxml")
        let model = GrandStaffNotationPresentationViewModel()
        let owner = GrandStaffNotationPreparation()
        await owner.load(input: first, using: model.prepareOffMain)
        #expect(owner.prepared?.input == first)
        let wrong = try await model.prepareOffMain(input: first)
        await owner.load(input: second) { _ in wrong }
        #expect(owner.prepared == nil)
        await owner.load(input: second) { _ in throw NotationPreparationFailure.expected }
        #expect(owner.prepared == nil)
        await owner.load(input: second, using: model.prepareOffMain)
        #expect(owner.prepared?.input == second)
        owner.clear()
        #expect(owner.prepared == nil)
    }
}

private enum NotationPreparationFailure: Error {
    case expected
    case gateTimeout
}

@MainActor
private final class NotationPreparationGate {
    private(set) var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func release() {
        isOpen = true
        let pending = continuation
        continuation = nil
        pending?.resume()
    }
}

@MainActor
private func waitForPreparationGate(_ gate: NotationPreparationGate) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while gate.continuation == nil {
        guard ContinuousClock.now < deadline else { throw NotationPreparationFailure.gateTimeout }
        try await Task.sleep(for: .milliseconds(5))
    }
}

private func preparationInput(_ name: String) throws -> GrandStaffNotationLayoutService.Input {
    let score = try MusicXMLParser().parse(fileURL: testFixtureURL(name))
    return .init(projection: .init(plan: makeTestScorePerformancePlan(from: score), sourceScore: score),
        measureSpans: score.measures)
}
