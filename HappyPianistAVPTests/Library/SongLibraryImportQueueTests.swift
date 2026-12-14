import Foundation
import Library
@testable import HappyPianistAVP
import Testing

@MainActor
@Test
func importQueueConfirmsOneOperationBeforeProcessingTheNext() async {
    let firstID = UUID()
    let secondID = UUID()
    let firstEntry = queueEntry(name: "first.musicxml")
    let secondEntry = queueEntry(name: "second.musicxml")
    let afterFirst = SongLibraryIndex(entries: [firstEntry])
    let finalIndex = SongLibraryIndex(entries: [firstEntry, secondEntry])
    let service = ImportQueueIntegrationService(
        stageBatches: [[
            .staged(SongLibraryStagedImport(id: firstID, fileName: "first.musicxml")),
            .staged(SongLibraryStagedImport(id: secondID, fileName: "second.musicxml")),
        ]],
        processResults: [
            firstID: .requiresConfirmation(
                SongLibraryPendingImport(
                    id: firstID,
                    fileName: "first.musicxml",
                    conflict: .filesystemOrphan
                )
            ),
            secondID: .committed(index: finalIndex, entry: secondEntry),
        ],
        confirmResults: [
            firstID: .committed(index: afterFirst, entry: firstEntry),
        ]
    )
    let viewModel = SongLibraryViewModelTestHarness.make(importTransactionService: service)

    await viewModel.importMusicXML(from: [
        URL(fileURLWithPath: "/tmp/first.musicxml"),
        URL(fileURLWithPath: "/tmp/second.musicxml"),
    ])
    #expect(await service.processedIDs == [firstID])

    await viewModel.confirmPendingImport(operationID: firstID)

    #expect(viewModel.importState == .idle)
    #expect(viewModel.index == finalIndex)
    #expect(await service.confirmedIDs == [firstID])
    #expect(await service.processedIDs == [firstID, secondID])
}

@MainActor
@Test
func staleImportCallbacksCannotAdvanceOrOverwriteANewerQueue() async {
    let oldID = UUID()
    let newID = UUID()
    let newEntry = queueEntry(name: "new.musicxml")
    let finalIndex = SongLibraryIndex(entries: [newEntry])
    let service = ImportQueueIntegrationService(
        stageBatches: [
            [.staged(SongLibraryStagedImport(id: oldID, fileName: "old.musicxml"))],
            [.staged(SongLibraryStagedImport(id: newID, fileName: "new.musicxml"))],
        ],
        processResults: [
            oldID: .requiresConfirmation(
                SongLibraryPendingImport(
                    id: oldID,
                    fileName: "old.musicxml",
                    conflict: .filesystemOrphan
                )
            ),
            newID: .committed(index: finalIndex, entry: newEntry),
        ],
        confirmResults: [
            oldID: .blocked(
                SongLibraryBlockedImport(operationID: oldID, message: "stale callback")
            ),
        ]
    )
    let viewModel = SongLibraryViewModelTestHarness.make(importTransactionService: service)
    await viewModel.importMusicXML(from: [URL(fileURLWithPath: "/tmp/old.musicxml")])
    await viewModel.cancelAllImports()
    await viewModel.importMusicXML(from: [URL(fileURLWithPath: "/tmp/new.musicxml")])

    await viewModel.confirmPendingImport(operationID: oldID)
    await viewModel.cancelPendingImport(operationID: oldID)

    #expect(viewModel.importState == .idle)
    #expect(viewModel.index == finalIndex)
    #expect(await service.confirmedIDs.isEmpty)
    #expect(await service.cancelledIDs == [oldID])
}

private actor ImportQueueIntegrationService: SongLibraryImportTransactionServicing {
    private var stageBatches: [[SongLibraryImportBatchItem]]
    private let processResults: [UUID: SongLibraryImportProcessResult]
    private let confirmResults: [UUID: SongLibraryImportProcessResult]
    private(set) var processedIDs: [UUID] = []
    private(set) var confirmedIDs: [UUID] = []
    private(set) var cancelledIDs: [UUID] = []

    init(
        stageBatches: [[SongLibraryImportBatchItem]],
        processResults: [UUID: SongLibraryImportProcessResult],
        confirmResults: [UUID: SongLibraryImportProcessResult]
    ) {
        self.stageBatches = stageBatches
        self.processResults = processResults
        self.confirmResults = confirmResults
    }

    func recoverPendingTransactions() -> SongLibraryTransactionRecoveryResult {
        .recovered
    }

    func stageImports(from _: [URL]) -> SongLibraryImportBatchStageResult {
        SongLibraryImportBatchStageResult(
            items: stageBatches.isEmpty ? [] : stageBatches.removeFirst(),
            blocked: nil
        )
    }

    func process(operationID: UUID) -> SongLibraryImportProcessResult {
        processedIDs.append(operationID)
        return processResults[operationID]
            ?? .blocked(SongLibraryBlockedImport(operationID: operationID, message: "missing process result"))
    }

    func confirm(operationID: UUID) -> SongLibraryImportProcessResult {
        confirmedIDs.append(operationID)
        return confirmResults[operationID]
            ?? .blocked(SongLibraryBlockedImport(operationID: operationID, message: "missing confirm result"))
    }

    func cancel(operationID: UUID) -> Bool {
        guard cancelledIDs.contains(operationID) == false else { return true }
        cancelledIDs.append(operationID)
        return true
    }
}

private func queueEntry(name: String) -> SongLibraryEntry {
    SongLibraryEntry(
        id: UUID(),
        displayName: URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent,
        musicXMLFileName: name,
        scoreFileVersionID: UUID(),
        importedAt: .distantPast,
        audioFileName: nil
    )
}

@MainActor
@Test
func cancellingImportRetainsMutationOwnershipUntilIndexReloadFinishes() async {
    let oldID = UUID()
    let newID = UUID()
    let oldEntry = queueEntry(name: "old-index.musicxml")
    let newEntry = queueEntry(name: "new-index.musicxml")
    let oldIndex = SongLibraryIndex(entries: [oldEntry], lastSelectedEntryID: oldEntry.id)
    let finalIndex = SongLibraryIndex(entries: [oldEntry, newEntry], lastSelectedEntryID: oldEntry.id)
    let service = ImportQueueIntegrationService(
        stageBatches: [
            [.staged(.init(id: oldID, fileName: "old.musicxml"))],
            [.staged(.init(id: newID, fileName: "new.musicxml"))],
        ],
        processResults: [
            oldID: .requiresConfirmation(.init(id: oldID, fileName: "old.musicxml", conflict: .filesystemOrphan)),
            newID: .committed(index: finalIndex, entry: newEntry),
        ],
        confirmResults: [:]
    )
    let (entered, signal) = AsyncStream<Void>.makeStream()
    let reloadRelease = DispatchSemaphore(value: 0)
    let store = GatedCancellationReloadStore(index: oldIndex, entered: { signal.yield() }, release: reloadRelease)
    let model = SongLibraryViewModelTestHarness.make(index: oldIndex, indexStore: store, importTransactionService: service)
    await model.importMusicXML(from: [URL(fileURLWithPath: "/tmp/old.musicxml")])
    let cancellation = Task { await model.cancelAllImports() }
    var iterator = entered.makeAsyncIterator()
    _ = await iterator.next()
    #expect(!model.canModifyLibrary)
    await model.importMusicXML(from: [URL(fileURLWithPath: "/tmp/new.musicxml")])
    #expect(await service.processedIDs == [oldID])
    reloadRelease.signal()
    await cancellation.value
    #expect(model.index == oldIndex)
    await model.importMusicXML(from: [URL(fileURLWithPath: "/tmp/new.musicxml")])
    #expect(model.index == finalIndex)
    #expect(await service.processedIDs == [oldID, newID])
    #expect(model.importState == .idle)
}

// The production protocol is synchronous on its actor. Hold precisely one
// snapshot read while exercising a reentrant main-actor user action.
private actor GatedCancellationReloadStore: SongLibraryIndexStoreProtocol {
    var index: SongLibraryIndex
    let entered: @Sendable () -> Void
    let release: DispatchSemaphore
    var gateNextLoad = true
    init(index: SongLibraryIndex, entered: @escaping @Sendable () -> Void, release: DispatchSemaphore) {
        self.index = index
        self.entered = entered
        self.release = release
    }
    func load() throws -> SongLibraryIndex {
        let snapshot = index
        if gateNextLoad {
            gateNextLoad = false
            entered()
            guard release.wait(timeout: .now() + 10) == .success else { throw CocoaError(.fileReadUnknown) }
        }
        return snapshot
    }
    func setLastSelectedEntryID(_ entryID: UUID?) -> SongLibraryIndex { index.lastSelectedEntryID = entryID; return index }
    func appendUserEntry(_ entry: SongLibraryEntry) -> SongLibraryIndex { index.entries.append(entry); return index }
    func removeUserEntry(id: UUID, fallbackLastSelectedEntryID: UUID?) -> SongLibraryEntryMutationResult { .notFound(index: index) }
}

@MainActor
@Test
func cancellationWaitsForInFlightCommitBeforeCleaningItsJournal() async {
    let entry = queueEntry(name: "committed.musicxml")
    let operationID = UUID()
    let (entered, enteredSignal) = AsyncStream<Void>.makeStream()
    let (cancelling, cancellationSignal) = AsyncStream<Void>.makeStream()
    let release = DispatchSemaphore(value: 0)
    release.signal()
    let store = GatedCancellationReloadStore(index: .empty, entered: {}, release: release)
    let service = GatedProcessingImportService(operationID: operationID, entry: entry, store: store, entered: { enteredSignal.yield() })
    let model = SongLibraryViewModelTestHarness.make(indexStore: store, importTransactionService: service)
    let importing = Task { await model.importMusicXML(from: [URL(fileURLWithPath: "/tmp/committed.musicxml")]) }
    var enteredIterator = entered.makeAsyncIterator()
    _ = await enteredIterator.next()
    let cancellation = Task { @MainActor in
        cancellationSignal.yield()
        await model.cancelAllImports()
    }
    var cancellationIterator = cancelling.makeAsyncIterator()
    _ = await cancellationIterator.next()
    #expect(model.importState == .cancelling)
    #expect(!model.canModifyLibrary)
    // Repeated cancellation cannot start a second owner or clear the state.
    await model.cancelAllImports()
    #expect(model.importState == .cancelling)
    #expect(await service.cancelledIDs.isEmpty)
    await service.finishProcessing()
    await importing.value
    await cancellation.value
    #expect(model.importState == .idle)
    #expect(model.index.entries == [entry])
    #expect(await service.cancelledIDs == [operationID])
    #expect(await service.cancelOverlappedProcessing == false)
    await model.flushPendingSelectionPersistence()
}

private actor GatedProcessingImportService: SongLibraryImportTransactionServicing {
    let operationID: UUID
    let entry: SongLibraryEntry
    let store: any SongLibraryIndexStoreProtocol
    let entered: @Sendable () -> Void
    private var continuation: CheckedContinuation<Void, Never>?
    private var processing = false
    private(set) var cancelledIDs: [UUID] = []
    private(set) var cancelOverlappedProcessing = false

    init(operationID: UUID, entry: SongLibraryEntry, store: any SongLibraryIndexStoreProtocol, entered: @escaping @Sendable () -> Void) {
        self.operationID = operationID
        self.entry = entry
        self.store = store
        self.entered = entered
    }
    func recoverPendingTransactions() -> SongLibraryTransactionRecoveryResult { .recovered }
    func stageImports(from _: [URL]) -> SongLibraryImportBatchStageResult {
        .init(items: [.staged(.init(id: operationID, fileName: entry.musicXMLFileName))], blocked: nil)
    }
    func process(operationID: UUID) async -> SongLibraryImportProcessResult {
        processing = true
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            entered()
        }
        defer { processing = false }
        do {
            return .committed(index: try await store.appendUserEntry(entry), entry: entry)
        } catch {
            return .blocked(.init(operationID: operationID, message: error.localizedDescription))
        }
    }
    func confirm(operationID: UUID) -> SongLibraryImportProcessResult {
        .blocked(.init(operationID: operationID, message: "unexpected confirmation"))
    }
    func cancel(operationID: UUID) -> Bool {
        cancelOverlappedProcessing = cancelOverlappedProcessing || processing
        cancelledIDs.append(operationID)
        return true
    }
    func finishProcessing() {
        continuation?.resume()
        continuation = nil
    }
}
