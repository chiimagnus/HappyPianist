import MusicCore
import ScorePerformance
import Foundation
@testable import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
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
        let (entered, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let loading = Task {
            defer { signal.finish() }
            await owner.load(input: first) { input in
                let value = try await model.prepareOffMain(input: input)
                await gate.wait(entered: signal)
                return value
            }
        }
        defer { loading.cancel(); gate.release(); owner.clear() }
        var entry = entered.makeAsyncIterator()
        guard let _ = await entry.next() else { throw NotationPreparationFailure.gateNotReached }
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

    @Test(arguments: ["failure", "cancel"])
    func p2BoundaryPreparationGateFinishesWhenLoadingEndsBeforeEntry(_ exit: String) async throws {
        let input = try preparationInput("NotationFidelityPiano.musicxml")
        let owner = GrandStaffNotationPreparation()
        let gate = NotationPreparationGate()
        let (entered, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let loading = Task {
            defer { signal.finish() }
            await owner.load(input: input) { _ in
                await gate.recordPreparationAttempt()
                throw NotationPreparationFailure.expected
            }
        }
        if exit == "cancel" { loading.cancel() }
        defer { loading.cancel(); gate.release(); owner.clear() }
        var entry = entered.makeAsyncIterator()
        if let _ = await entry.next() { Issue.record("Failed or initially cancelled loading reached the release gate") }
        await loading.value
        #expect(gate.preparationAttempted == (exit == "failure"))
        #expect(gate.continuation == nil)
        #expect(owner.prepared == nil)
    }
}

private enum NotationPreparationFailure: Error {
    case expected
    case gateNotReached
}

@MainActor
private final class NotationPreparationGate {
    private(set) var continuation: CheckedContinuation<Void, Never>?
    private(set) var preparationAttempted = false
    private var isOpen = false

    func recordPreparationAttempt() { preparationAttempted = true }

    func wait(entered signal: AsyncStream<Void>.Continuation) async {
        guard !isOpen else { return }
        await withCheckedContinuation {
            continuation = $0
            signal.yield(())
        }
    }

    func release() {
        isOpen = true
        let pending = continuation
        continuation = nil
        pending?.resume()
    }
}

private func preparationInput(_ name: String) throws -> GrandStaffNotationLayoutService.Input {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL(name))
    return try .init(projection: ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score),
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure))
}
