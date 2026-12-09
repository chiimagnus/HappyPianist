import Foundation
import MusicCore
import Diagnostics
import Practice
import MusicXML
@testable import HappyPianistAVP
import Testing

@Test
func progressCoordinatorCoalescesCheckpointsAndFlushesLatestValue() async {
    let repository = InMemoryPracticeProgressRepository()
    let clock = FixedPracticeProgressClock(date: Date(timeIntervalSince1970: 200))
    let coordinator = PracticeProgressCoordinator(
        repository: repository,
        clock: clock,
        checkpointDelay: .seconds(60)
    )
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)

    var first = SongPracticeProgress(identity: identity, updatedAt: clock.date)
    first.measureFacts = [makeFacts(successes: 1)]
    var second = first
    second.measureFacts = [makeFacts(successes: 2)]

    await coordinator.checkpoint(first, generation: session.generation)
    await coordinator.checkpoint(second, generation: session.generation)
    #expect(await coordinator.flush(generation: session.generation) == .saved)

    let saved = await repository.progress(for: identity)
    #expect(saved?.measureFacts.first?.successfulAttempts == 2)
    #expect(saved?.updatedAt == clock.date)
    #expect(await repository.upsertCount == 1)
}

@Test
func progressCoordinatorKeepsCheckpointArrivingDuringAnInflightFlush() async {
    let repository = SuspendedUpsertPracticeProgressRepository()
    let clock = FixedPracticeProgressClock(date: Date(timeIntervalSince1970: 200))
    let coordinator = PracticeProgressCoordinator(
        repository: repository,
        clock: clock,
        checkpointDelay: .seconds(60)
    )
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)
    var first = SongPracticeProgress(identity: identity, updatedAt: clock.date)
    first.measureFacts = [makeFacts(successes: 1)]
    var second = first
    second.measureFacts = [makeFacts(successes: 2)]

    await coordinator.checkpoint(first, generation: session.generation)
    async let firstStatus = coordinator.flush(generation: session.generation)
    await repository.waitForUpsert(count: 1)
    await coordinator.checkpoint(second, generation: session.generation)
    await repository.resumeUpsert(at: 0)
    #expect(await firstStatus == .pending)

    async let secondStatus = coordinator.flush(generation: session.generation)
    await repository.waitForUpsert(count: 2)
    await repository.resumeUpsert(at: 1)
    #expect(await secondStatus == .saved)
    #expect(await repository.progress(for: identity)?.measureFacts.first?.successfulAttempts == 2)
}

@Test
func progressCoordinatorDiscardsLateGenerationWrites() async {
    let repository = InMemoryPracticeProgressRepository()
    let coordinator = PracticeProgressCoordinator(
        repository: repository,
        checkpointDelay: .seconds(60)
    )
    let firstIdentity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let firstSession = await coordinator.begin(identity: firstIdentity)
    let secondIdentity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r2")
    _ = await coordinator.begin(identity: secondIdentity)

    await coordinator.checkpoint(
        SongPracticeProgress(identity: firstIdentity, updatedAt: .now),
        generation: firstSession.generation
    )
    _ = await coordinator.flush(generation: firstSession.generation)

    #expect(await repository.progress(for: firstIdentity) == nil)
    #expect(await repository.upsertCount == 0)
}

@Test
func progressCoordinatorClaimsEachAssessmentOncePerCurrentGeneration() async {
    let repository = InMemoryPracticeProgressRepository()
    let coordinator = PracticeProgressCoordinator(repository: repository)
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let firstSession = await coordinator.begin(identity: identity)
    let assessmentID = PracticeProgressAssessmentID(
        analyzerRoundGeneration: 7,
        planID: .init(rawValue: "plan"),
        sourceGeneration: 3
    )

    #expect(await coordinator.claimAssessment(
        assessmentID,
        identity: identity,
        generation: firstSession.generation
    ))
    #expect(await coordinator.claimAssessment(
        assessmentID,
        identity: identity,
        generation: firstSession.generation
    ) == false)

    await coordinator.discardPendingProgress(generation: firstSession.generation)
    #expect(await coordinator.claimAssessment(
        assessmentID,
        identity: identity,
        generation: firstSession.generation
    ) == false)

    let resumedSession = await coordinator.begin(identity: identity)
    #expect(await coordinator.claimAssessment(
        assessmentID,
        identity: identity,
        generation: resumedSession.generation
    ))
}

@Test
func progressCoordinatorDiscardsLateBeginResult() async {
    let repository = SuspendedPracticeProgressRepository()
    let coordinator = PracticeProgressCoordinator(repository: repository)
    let firstIdentity = PracticeSongIdentity(songID: UUID(), scoreRevision: "first")
    let secondIdentity = PracticeSongIdentity(songID: UUID(), scoreRevision: "second")

    async let firstSession = coordinator.begin(identity: firstIdentity)
    await repository.waitForRequest(identity: firstIdentity)
    async let secondSession = coordinator.begin(identity: secondIdentity)
    await repository.waitForRequest(identity: secondIdentity)

    await repository.resume(identity: secondIdentity)
    let second = await secondSession
    await repository.resume(identity: firstIdentity)
    let first = await firstSession

    #expect(second.isCurrent)
    #expect(second.generation == 2)
    #expect(first.isCurrent == false)
    #expect(first.generation == 1)
}

@Test
func progressCoordinatorRejectsOlderSnapshotWithinSameGeneration() async {
    let repository = InMemoryPracticeProgressRepository()
    let coordinator = PracticeProgressCoordinator(repository: repository, checkpointDelay: .seconds(60))
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)
    var newer = SongPracticeProgress(
        identity: identity,
        updatedAt: Date(timeIntervalSince1970: 200)
    )
    newer.measureFacts = [makeFacts(successes: 2)]
    var older = newer
    older.updatedAt = Date(timeIntervalSince1970: 100)
    older.measureFacts = [makeFacts(successes: 1)]

    await coordinator.checkpoint(newer, generation: session.generation)
    await coordinator.checkpoint(older, generation: session.generation)
    _ = await coordinator.flush(generation: session.generation)

    #expect(await repository.progress(for: identity)?.measureFacts.first?.successfulAttempts == 2)
}

@Test
func progressCoordinatorRejectsSnapshotOlderThanTimestampedCheckpoint() async {
    let repository = InMemoryPracticeProgressRepository()
    let clock = FixedPracticeProgressClock(date: Date(timeIntervalSince1970: 300))
    let coordinator = PracticeProgressCoordinator(
        repository: repository,
        clock: clock,
        checkpointDelay: .seconds(60)
    )
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)

    var first = SongPracticeProgress(
        identity: identity,
        updatedAt: Date(timeIntervalSince1970: 100)
    )
    first.measureFacts = [makeFacts(successes: 3)]
    var stale = first
    stale.updatedAt = Date(timeIntervalSince1970: 200)
    stale.measureFacts = [makeFacts(successes: 1)]

    await coordinator.checkpoint(first, generation: session.generation)
    await coordinator.checkpoint(stale, generation: session.generation)
    _ = await coordinator.flush(generation: session.generation)

    let saved = await repository.progress(for: identity)
    #expect(saved?.updatedAt == clock.date)
    #expect(saved?.measureFacts.first?.successfulAttempts == 3)
}

@Test
func progressCoordinatorReportsStoreFailureWithoutCrashingSession() async {
    let repository = InMemoryPracticeProgressRepository(upsertError: TestProgressError.writeFailed)
    let coordinator = PracticeProgressCoordinator(repository: repository, checkpointDelay: .seconds(60))
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)
    await coordinator.checkpoint(
        SongPracticeProgress(identity: identity, updatedAt: .now),
        generation: session.generation
    )

    guard case .failed = await coordinator.flush(generation: session.generation) else {
        Issue.record("Expected recoverable save failure")
        return
    }
}

@Test
func progressCoordinatorFailureResultCannotBeOverwrittenWhileReportingDiagnostics() async {
    let repository = InMemoryPracticeProgressRepository(upsertError: TestProgressError.writeFailed)
    let reporter = SuspendedProgressDiagnosticsReporter()
    let coordinator = PracticeProgressCoordinator(
        repository: repository,
        checkpointDelay: .seconds(60),
        diagnosticsReporter: reporter
    )
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)
    await coordinator.checkpoint(
        SongPracticeProgress(identity: identity, updatedAt: .now),
        generation: session.generation
    )

    async let flushStatus = coordinator.flush(generation: session.generation)
    await reporter.waitUntilRecording()
    await coordinator.discardPendingProgress(generation: session.generation)
    await reporter.resume()

    guard case .failed = await flushStatus else {
        Issue.record("Expected this flush to preserve its own failure result")
        return
    }
}

@Test
func discardingPendingProgressCancelsRetryAndKeepsLastPersistedFact() async {
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let persisted = SongPracticeProgress(
        identity: identity,
        updatedAt: Date(timeIntervalSince1970: 1)
    )
    let repository = InMemoryPracticeProgressRepository(values: [identity: persisted])
    let coordinator = PracticeProgressCoordinator(
        repository: repository,
        checkpointDelay: .seconds(60)
    )
    let session = await coordinator.begin(identity: identity)
    var pending = persisted
    pending.updatedAt = Date(timeIntervalSince1970: 2)
    pending.measureFacts = [makeFacts(successes: 9)]
    await coordinator.checkpoint(pending, generation: session.generation)

    await coordinator.discardPendingProgress(generation: session.generation)
    _ = await coordinator.flush(generation: session.generation)

    #expect(await repository.progress(for: identity) == persisted)
    #expect(await repository.upsertCount == 0)
}

@Test
func progressCoordinatorFinishFailureRetainsPendingProgressForRetry() async {
    let repository = InMemoryPracticeProgressRepository(upsertError: TestProgressError.writeFailed)
    let coordinator = PracticeProgressCoordinator(repository: repository, checkpointDelay: .seconds(60))
    let identity = PracticeSongIdentity(songID: UUID(), scoreRevision: "r1")
    let session = await coordinator.begin(identity: identity)
    var progress = SongPracticeProgress(identity: identity, updatedAt: .now)
    progress.measureFacts = [makeFacts(successes: 3)]
    await coordinator.checkpoint(progress, generation: session.generation)

    guard case .failed = await coordinator.finish(generation: session.generation) else {
        Issue.record("Expected recoverable finish failure")
        return
    }
    await repository.allowWrites()

    #expect(await coordinator.finish(generation: session.generation) == .saved)
    #expect(await repository.progress(for: identity)?.measureFacts.first?.successfulAttempts == 3)
    #expect(await repository.upsertCount == 1)
}

private func makeFacts(successes: Int) -> MeasurePracticeFacts {
    MeasurePracticeFacts(
        sourceMeasureID: ScoreSourceMeasureID(partID: "P1", sourceMeasureIndex: 0),
        handMode: .both,
        successfulAttempts: successes
    )
}

private enum TestProgressError: Error {
    case writeFailed
}

private struct FixedPracticeProgressClock: PracticeProgressClockProtocol {
    let date: Date
    func now() -> Date {
        date
    }
}

private actor InMemoryPracticeProgressRepository: PracticeProgressRepositoryProtocol {
    private var values: [PracticeSongIdentity: SongPracticeProgress]
    private var upsertError: Error?
    private(set) var upsertCount = 0

    init(
        values: [PracticeSongIdentity: SongPracticeProgress] = [:],
        upsertError: Error? = nil
    ) {
        self.values = values
        self.upsertError = upsertError
    }

    func load() -> PracticeProgressLoadResult {
        .loaded(PracticeProgressDocument(songs: Array(values.values)))
    }

    func progress(for identity: PracticeSongIdentity) -> SongPracticeProgress? {
        values[identity]
    }

    func history(for songID: UUID) -> PracticeSongHistoryLoadResult {
        .loaded(PracticeSongHistory(
            songID: songID,
            progresses: values.values.filter { $0.identity.songID == songID },
            scoreMetadata: [],
            sessions: []
        ))
    }

    func allowWrites() {
        upsertError = nil
    }

    func upsert(_ progress: SongPracticeProgress) throws {
        if let upsertError { throw upsertError }
        upsertCount += 1
        values[progress.identity] = progress
    }

    func upsert(_: SongScorePracticeMetadata) {}

    func remove(songID: UUID) {
        values = values.filter { $0.key.songID != songID }
    }
}

private actor SuspendedPracticeProgressRepository: PracticeProgressRepositoryProtocol {
    private var continuations: [PracticeSongIdentity: CheckedContinuation<SongPracticeProgress?, Never>] = [:]

    func load() -> PracticeProgressLoadResult {
        .loaded(PracticeProgressDocument())
    }

    func progress(for identity: PracticeSongIdentity) async -> SongPracticeProgress? {
        await withCheckedContinuation { continuation in
            continuations[identity] = continuation
        }
    }

    func history(for songID: UUID) -> PracticeSongHistoryLoadResult {
        .loaded(PracticeSongHistory(songID: songID, progresses: [], scoreMetadata: [], sessions: []))
    }

    func waitForRequest(identity: PracticeSongIdentity) async {
        await TestAsyncWait.until("progress request for \(identity)") { [self] in
            self.continuations[identity] != nil
        }
    }

    func resume(identity: PracticeSongIdentity) {
        continuations.removeValue(forKey: identity)?.resume(returning: nil)
    }

    func upsert(_: SongPracticeProgress) {}
    func upsert(_: SongScorePracticeMetadata) {}
    func remove(songID _: UUID) {}
}

private actor SuspendedUpsertPracticeProgressRepository: PracticeProgressRepositoryProtocol {
    private var values: [PracticeSongIdentity: SongPracticeProgress] = [:]
    private var requests: [SongPracticeProgress] = []
    private var continuations: [Int: CheckedContinuation<Void, Never>] = [:]

    func load() -> PracticeProgressLoadResult {
        .loaded(PracticeProgressDocument(songs: Array(values.values)))
    }

    func progress(for identity: PracticeSongIdentity) -> SongPracticeProgress? {
        values[identity]
    }

    func history(for songID: UUID) -> PracticeSongHistoryLoadResult {
        .loaded(PracticeSongHistory(
            songID: songID,
            progresses: values.values.filter { $0.identity.songID == songID },
            scoreMetadata: [],
            sessions: []
        ))
    }

    func upsert(_ progress: SongPracticeProgress) async {
        let index = requests.count
        requests.append(progress)
        await withCheckedContinuation { continuations[index] = $0 }
        values[progress.identity] = progress
    }

    func waitForUpsert(count: Int) async {
        await TestAsyncWait.until("progress upsert \(count)") { [self] in
            self.requests.count >= count
        }
    }

    func resumeUpsert(at index: Int) {
        continuations.removeValue(forKey: index)?.resume()
    }

    func upsert(_: SongScorePracticeMetadata) {}
    func remove(songID _: UUID) {}
}

private actor SuspendedProgressDiagnosticsReporter: DiagnosticsReporting {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isRecording = false

    func record(_: DiagnosticEvent) async -> DiagnosticRecordResult {
        isRecording = true
        await withCheckedContinuation { continuation = $0 }
        return DiagnosticRecordResult(persistedForExport: true)
    }

    func waitUntilRecording() async {
        await TestAsyncWait.until("progress diagnostics recording") { [self] in
            self.isRecording
        }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
