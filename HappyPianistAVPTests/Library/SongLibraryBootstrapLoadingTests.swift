import Foundation
import Library
@testable import HappyPianistAVP
import Testing

@MainActor
@Test
func songLibraryBootstrapAppliesLoadedSnapshot() async {
    let entry = SongLibraryEntry(
        id: UUID(),
        displayName: "Bundled",
        musicXMLFileName: "Bundled.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .now,
        audioFileName: nil,
        isBundled: true
    )
    let viewModel = SongLibraryViewModelTestHarness.make(
        bundledEntries: [entry],
        deferInitialLoad: true
    )

    #expect(viewModel.entries.isEmpty)

    await viewModel.loadLibrary()

    #expect(viewModel.entries == [entry])
}

@Test
func liveBootstrapUsesInjectedStoreAndProvider() async throws {
    let recorder = BootstrapEventRecorder()
    let storedEntry = SongLibraryEntry(
        id: UUID(),
        displayName: "Stored",
        musicXMLFileName: "stored.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .distantPast,
        audioFileName: nil
    )
    let bundledEntry = SongLibraryEntry(
        id: UUID(),
        displayName: "Bundled",
        musicXMLFileName: "bundled.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .distantPast,
        audioFileName: nil,
        isBundled: true
    )
    let store = BootstrapRecordingIndexStore(
        index: SongLibraryIndex(entries: [storedEntry], lastSelectedEntryID: storedEntry.id),
        recorder: recorder
    )
    let provider = BootstrapBundledProvider(entries: [bundledEntry])
    let recovery = BootstrapRecordingRecovery(result: .recovered, recorder: recorder)
    let loader = LiveSongLibraryBootstrapLoader(
        transactionRecovery: recovery,
        indexStore: store,
        bundledProvider: provider
    )

    let result = try await loader.load()

    #expect(
        result == SongLibraryBootstrapSnapshot(
            index: SongLibraryIndex(entries: [storedEntry], lastSelectedEntryID: storedEntry.id),
            bundledEntries: [bundledEntry]
        )
    )
    #expect(await store.loadCount == 1)
    #expect(recorder.events == ["recover", "load"])
}

@Test
func blockedTransactionRecoveryPreventsIndexSnapshotPublication() async {
    let recorder = BootstrapEventRecorder()
    let store = BootstrapRecordingIndexStore(index: .empty, recorder: recorder)
    let recovery = BootstrapRecordingRecovery(
        result: .blocked(
            SongLibraryBlockedImport(operationID: UUID(), message: "recovery blocked")
        ),
        recorder: recorder
    )
    let loader = LiveSongLibraryBootstrapLoader(
        transactionRecovery: recovery,
        indexStore: store,
        bundledProvider: BootstrapBundledProvider(entries: [])
    )

    await #expect(throws: SongLibraryBlockedImport.self) {
        _ = try await loader.load()
    }
    #expect(await store.loadCount == 0)
    #expect(recorder.events == ["recover"])
}

private actor BootstrapRecordingIndexStore: SongLibraryIndexStoreProtocol {
    private var index: SongLibraryIndex
    private let recorder: BootstrapEventRecorder?
    private(set) var loadCount = 0

    init(index: SongLibraryIndex, recorder: BootstrapEventRecorder? = nil) {
        self.index = index
        self.recorder = recorder
    }

    func load() throws -> SongLibraryIndex {
        recorder?.record("load")
        loadCount += 1
        return index
    }

    func setLastSelectedEntryID(_ entryID: UUID?) throws -> SongLibraryIndex {
        index.lastSelectedEntryID = entryID
        return index
    }

    func appendUserEntry(_ entry: SongLibraryEntry) throws -> SongLibraryIndex {
        index.entries.append(entry)
        return index
    }

    func removeUserEntry(
        id: UUID,
        fallbackLastSelectedEntryID: UUID?
    ) throws -> SongLibraryEntryMutationResult {
        guard let entryIndex = index.entries.firstIndex(where: { $0.id == id }) else {
            return .notFound(index: index)
        }
        let entry = index.entries.remove(at: entryIndex)
        if index.lastSelectedEntryID == id {
            index.lastSelectedEntryID = fallbackLastSelectedEntryID
        }
        return .applied(index: index, entry: entry)
    }

}

private actor BootstrapRecordingRecovery: SongLibraryImportTransactionRecovering {
    var result: SongLibraryTransactionRecoveryResult
    let recorder: BootstrapEventRecorder

    init(result: SongLibraryTransactionRecoveryResult, recorder: BootstrapEventRecorder) {
        self.result = result
        self.recorder = recorder
    }

    func setResult(_ result: SongLibraryTransactionRecoveryResult) { self.result = result }

    func recoverPendingTransactions() -> SongLibraryTransactionRecoveryResult {
        recorder.record("recover")
        return result
    }
}

private final class BootstrapEventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var events: [String] {
        lock.withLock { storage }
    }

    func record(_ event: String) {
        lock.withLock { storage.append(event) }
    }
}

private struct BootstrapBundledProvider: BundledSongLibraryProviderProtocol {
    let entries: [SongLibraryEntry]

    func bundledEntries() -> [SongLibraryEntry] {
        entries
    }

    func musicXMLURL(fileName _: String) -> URL? {
        nil
    }

}

@MainActor
@Test
func reopeningLibraryNeverReplacesItsPendingSelectionOrRecoversAgain() async throws {
    let first = SongLibraryEntry(id: UUID(), displayName: "First", musicXMLFileName: "first.musicxml", scoreFileVersionID: UUID(), importedAt: .distantPast, audioFileName: nil)
    let second = SongLibraryEntry(id: UUID(), displayName: "Second", musicXMLFileName: "second.musicxml", scoreFileVersionID: UUID(), importedAt: .distantPast, audioFileName: nil)
    let index = SongLibraryIndex(entries: [first, second], lastSelectedEntryID: first.id)
    let recorder = BootstrapEventRecorder()
    let store = BootstrapRecordingIndexStore(index: index, recorder: recorder)
    let recovery = BootstrapRecordingRecovery(result: .recovered, recorder: recorder)
    let loader = LiveSongLibraryBootstrapLoader(transactionRecovery: recovery, indexStore: store, bundledProvider: BootstrapBundledProvider(entries: []))
    let model = SongLibraryViewModelTestHarness.make(index: index, indexStore: store, bootstrapLoader: loader, deferInitialLoad: true, selectionPersistenceDelay: .seconds(60))
    await model.loadLibrary()
    model.selectEntry(second.id)
    #expect(model.selectedEntryID == second.id)
    await model.loadLibrary()
    #expect(model.selectedEntryID == second.id)
    #expect(recorder.events == ["recover", "load"])
    await model.flushPendingSelectionPersistence()
    #expect(try await store.load().lastSelectedEntryID == second.id)
}

@MainActor
@Test
func concurrentLibraryAppearancesShareOneBootstrap() async {
    let recorder = BootstrapEventRecorder()
    let store = BootstrapRecordingIndexStore(index: .empty, recorder: recorder)
    let recovery = BootstrapRecordingRecovery(result: .recovered, recorder: recorder)
    let loader = LiveSongLibraryBootstrapLoader(transactionRecovery: recovery, indexStore: store, bundledProvider: BootstrapBundledProvider(entries: []))
    let model = SongLibraryViewModelTestHarness.make(indexStore: store, bootstrapLoader: loader, deferInitialLoad: true)
    async let first: Void = model.loadLibrary()
    async let second: Void = model.loadLibrary()
    _ = await (first, second)
    #expect(recorder.events == ["recover", "load"])
}

@MainActor
@Test
func failedLibraryBootstrapBlocksImportAndCanRetry() async {
    let recorder = BootstrapEventRecorder()
    let store = BootstrapRecordingIndexStore(index: .empty, recorder: recorder)
    let recovery = BootstrapRecordingRecovery(result: .blocked(.init(operationID: nil, message: "recovery blocked")), recorder: recorder)
    let loader = LiveSongLibraryBootstrapLoader(transactionRecovery: recovery, indexStore: store, bundledProvider: BootstrapBundledProvider(entries: []))
    let model = SongLibraryViewModelTestHarness.make(indexStore: store, bootstrapLoader: loader, deferInitialLoad: true)
    model.didTapImportMusicXML()
    #expect(!model.isMusicXMLImporterPresented)
    await model.importMusicXML(from: [URL(fileURLWithPath: "/tmp/blocked-bootstrap.musicxml")])
    #expect(model.importState == .idle)
    await model.loadLibrary()
    #expect(model.errorMessage?.contains("recovery blocked") == true)
    #expect(model.bootstrapState == .failed)
    model.didTapImportMusicXML()
    #expect(!model.isMusicXMLImporterPresented)
    #expect(await store.loadCount == 0)
    await recovery.setResult(.recovered)
    await model.loadLibrary()
    #expect(model.errorMessage == nil)
    #expect(model.bootstrapState == .ready)
    await model.loadLibrary()
    model.didTapImportMusicXML()
    #expect(model.isMusicXMLImporterPresented)
    #expect(recorder.events == ["recover", "recover", "load"])
}

@MainActor
@Test
func cancelledLibraryAppearanceDoesNotCancelAppOwnedBootstrap() async {
    let (entered, signal) = AsyncStream<Void>.makeStream()
    let loader = GatedBootstrapLoader(entered: { signal.yield() })
    let model = SongLibraryViewModelTestHarness.make(bootstrapLoader: loader, deferInitialLoad: true)
    let first = Task { await model.loadLibrary() }
    var iterator = entered.makeAsyncIterator()
    _ = await iterator.next()
    #expect(model.bootstrapState == .loading)
    first.cancel()
    let next = Task { await model.loadLibrary() }
    await loader.finish()
    await first.value
    await next.value
    #expect(model.bootstrapState == .ready)
    #expect(await loader.calls == 1)
    #expect(await loader.wasCancelled == false)
}

private actor GatedBootstrapLoader: SongLibraryBootstrapLoading {
    let entered: @Sendable () -> Void
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var calls = 0
    private(set) var wasCancelled = false

    init(entered: @escaping @Sendable () -> Void) { self.entered = entered }

    func load() async throws -> SongLibraryBootstrapSnapshot {
        calls += 1
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            entered()
        }
        wasCancelled = Task.isCancelled
        try Task.checkCancellation()
        return .init(index: .empty, bundledEntries: [])
    }

    func finish() {
        continuation?.resume()
        continuation = nil
    }
}
