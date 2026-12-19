import Foundation
import Library
import Observation

@MainActor
@Observable
final class SongLibraryViewModel {
    private let indexStore: SongLibraryIndexStoreProtocol
    private let importTransactionService: any SongLibraryImportTransactionServicing
    private let fileStore: SongFileStoreProtocol
    private let bootstrapLoader: any SongLibraryBootstrapLoading
    private var bundledEntries: [SongLibraryEntry]
    @ObservationIgnored private var bootstrapTask: Task<Void, Never>?
    enum BootstrapState { case pending, loading, ready, failed }
    private(set) var bootstrapState = BootstrapState.pending
    @ObservationIgnored private var importActionTask: Task<Void, Never>?
    @ObservationIgnored private var importQueue: [SongLibraryImportBatchItem] = []
    @ObservationIgnored private var importQueueIndex = 0
    @ObservationIgnored private var importQueueGeneration = 0

    private(set) var index: SongLibraryIndex = .empty
    var errorMessage: String?
    private(set) var importState: SongLibraryImportState = .idle
    private(set) var isDeletingEntry = false
    private(set) var versionRevision: UInt = 0

    func didChangeRecitalVersions() { versionRevision &+= 1 }

    var canModifyLibrary: Bool {
        bootstrapState == .ready && !importState.isActive && !isDeletingEntry
    }

    init(
        indexStore: SongLibraryIndexStoreProtocol,
        importTransactionService: any SongLibraryImportTransactionServicing,
        fileStore: SongFileStoreProtocol,
        bootstrapLoader: any SongLibraryBootstrapLoading,
        initialSnapshot: SongLibraryBootstrapSnapshot? = nil
    ) {
        self.indexStore = indexStore
        self.importTransactionService = importTransactionService
        self.fileStore = fileStore
        self.bootstrapLoader = bootstrapLoader
        index = initialSnapshot?.index ?? .empty
        bundledEntries = initialSnapshot?.bundledEntries ?? []
        if initialSnapshot != nil {
            bootstrapState = .ready
        }
    }

    var entries: [SongLibraryEntry] {
        var seenEntryIDs: Set<UUID> = []
        return (bundledEntries + index.entries).filter { entry in
            seenEntryIDs.insert(entry.id).inserted
        }
    }

    /// The app graph owns one recovery and index load for both windows.
    func loadLibrary() async {
        guard bootstrapState != .ready else { return }
        if let bootstrapTask {
            await bootstrapTask.value
            return
        }
        bootstrapState = .loading
        errorMessage = nil
        let task = Task { [weak self] in
            guard let self else { return }
            defer { bootstrapTask = nil }
            do {
                let snapshot = try await bootstrapLoader.load()
                index = snapshot.index
                bundledEntries = snapshot.bundledEntries
                bootstrapState = .ready
            } catch {
                bootstrapState = .failed
                errorMessage = "无法加载曲库：\(error.localizedDescription)"
            }
        }
        bootstrapTask = task
        await task.value
    }

    func dismissError() {
        errorMessage = nil
    }

    func importMusicXML(from selectedURLs: [URL]) async {
        guard canModifyLibrary, !selectedURLs.isEmpty else { return }
        importQueueGeneration += 1
        let generation = importQueueGeneration
        importState = .staging(count: selectedURLs.count)
        await performImportAction {
            let batch = await self.importTransactionService.stageImports(from: selectedURLs)
            // Cancellation owns the returned batch, even when staging finishes late.
            self.importQueue = batch.items
            self.importQueueIndex = 0
            guard generation == self.importQueueGeneration else { return }
            if let blocked = batch.blocked {
                self.importQueue = []
                self.importState = .idle
                self.errorMessage = blocked.message
                return
            }
            await self.drainImportQueue(generation: generation)
        }
    }

    func cancelPendingImport(operationID: UUID) async {
        guard importActionTask == nil,
              case let .awaitingConfirmation(pending, position, count) = importState,
              pending.id == operationID,
              case let .staged(descriptor) = currentImportQueueItem,
              descriptor.id == operationID
        else { return }
        let generation = importQueueGeneration
        importState = .processing(operationID: operationID, index: position, count: count)
        await performImportAction {
            let cancelled = await self.importTransactionService.cancel(operationID: operationID)
            guard generation == self.importQueueGeneration else { return }
            guard cancelled else {
                self.importState = .awaitingConfirmation(pending, index: position, count: count)
                self.errorMessage = "无法安全取消当前导入，请重新启动后恢复。"
                return
            }
            self.importQueueIndex += 1
            await self.drainImportQueue(generation: generation)
        }
    }

    func confirmPendingImport(operationID: UUID) async {
        guard importActionTask == nil,
              case let .awaitingConfirmation(pending, position, count) = importState,
              pending.id == operationID,
              case let .staged(descriptor) = currentImportQueueItem,
              descriptor.id == operationID
        else { return }
        let generation = importQueueGeneration
        importState = .processing(operationID: operationID, index: position, count: count)
        await performImportAction {
            let result = await self.importTransactionService.confirm(operationID: operationID)
            guard generation == self.importQueueGeneration else { return }
            guard self.handleImportResult(
                result,
                descriptor: descriptor,
                position: position,
                count: count
            ) else { return }
            self.importQueueIndex += 1
            await self.drainImportQueue(generation: generation)
        }
    }

    func continueAfterImportFailure() async {
        guard importActionTask == nil, case let .itemFailure(_, position, count) = importState,
              let item = currentImportQueueItem
        else { return }
        let generation = importQueueGeneration
        if case let .staged(descriptor) = item {
            importState = .processing(operationID: descriptor.id, index: position, count: count)
        }
        await performImportAction {
            if case let .staged(descriptor) = item {
                let cancelled = await self.importTransactionService.cancel(operationID: descriptor.id)
                guard generation == self.importQueueGeneration else { return }
                guard cancelled else {
                    self.importState = .itemFailure(
                        SongLibraryImportItemFailure(fileName: descriptor.fileName, message: "无法安全清理当前导入，请重新启动后恢复。"),
                        index: position,
                        count: count
                    )
                    return
                }
                do {
                    let snapshot = try await self.indexStore.load()
                    guard generation == self.importQueueGeneration else { return }
                    self.index = snapshot
                } catch {
                    guard generation == self.importQueueGeneration else { return }
                    self.importState = .itemFailure(
                        SongLibraryImportItemFailure(fileName: descriptor.fileName, message: "清理导入后无法刷新曲库：\(error.localizedDescription)"),
                        index: position,
                        count: count
                    )
                    return
                }
            }
            guard generation == self.importQueueGeneration else { return }
            self.importQueueIndex += 1
            await self.drainImportQueue(generation: generation)
        }
    }

    /// One task owns every call that advances the current queue. Cancellation
    /// waits for it before touching the same transaction's files or journal.
    private func performImportAction(_ action: @escaping @MainActor () async -> Void) async {
        let task = Task { @MainActor [weak self] in
            defer { self?.importActionTask = nil }
            await action()
        }
        importActionTask = task
        await task.value
    }

    func cancelAllImports() async {
        guard importState.isActive, importState != .cancelling else { return }
        let previousState = importState
        importState = .cancelling
        importQueueGeneration += 1
        let actionTask = importActionTask
        if case .staging = previousState {
            actionTask?.cancel()
        }
        // Once a transaction is processing, let the store finish or roll back
        // before cancelling its journal. Never interrupt a committed import.
        await actionTask?.value
        let descriptors = importQueue.dropFirst(importQueueIndex).compactMap { item -> SongLibraryStagedImport? in
            guard case let .staged(descriptor) = item else { return nil }
            return descriptor
        }
        var cleanupFailed = false
        for descriptor in descriptors {
            if await importTransactionService.cancel(operationID: descriptor.id) == false {
                cleanupFailed = true
            }
        }
        if cleanupFailed {
            // Leave all journals intact for the existing startup recovery path.
            importQueue = []
            importQueueIndex = 0
            bootstrapState = .failed
            errorMessage = "无法安全取消导入，请恢复曲库后重试。"
            importState = .idle
            return
        }
        importQueue = []
        importQueueIndex = 0
        do {
            index = try await indexStore.load()
        } catch {
            bootstrapState = .failed
            errorMessage = "取消导入后无法刷新曲库：\(error.localizedDescription)"
        }
        importState = .idle
    }

    private var currentImportQueueItem: SongLibraryImportBatchItem? {
        importQueue.indices.contains(importQueueIndex) ? importQueue[importQueueIndex] : nil
    }

    private func drainImportQueue(generation: Int) async {
        while generation == importQueueGeneration,
              let item = currentImportQueueItem
        {
            let position = importQueueIndex + 1
            let count = importQueue.count
            switch item {
            case let .failure(failure):
                importState = .itemFailure(failure, index: position, count: count)
                return
            case let .staged(descriptor):
                importState = .processing(
                    operationID: descriptor.id,
                    index: position,
                    count: count
                )
                let result = await importTransactionService.process(operationID: descriptor.id)
                guard generation == importQueueGeneration else { return }
                guard handleImportResult(
                    result,
                    descriptor: descriptor,
                    position: position,
                    count: count
                ) else { return }
                importQueueIndex += 1
            }
        }
        guard generation == importQueueGeneration else { return }
        importQueue = []
        importQueueIndex = 0
        importState = .idle
    }

    private func handleImportResult(
        _ result: SongLibraryImportProcessResult,
        descriptor: SongLibraryStagedImport,
        position: Int,
        count: Int
    ) -> Bool {
        switch result {
        case let .committed(updatedIndex, _):
            index = updatedIndex
            return true
        case let .requiresConfirmation(pending):
            importState = .awaitingConfirmation(pending, index: position, count: count)
            return false
        case let .itemFailure(failure):
            importState = .itemFailure(failure, index: position, count: count)
            return false
        case let .blocked(blocked):
            importState = .itemFailure(
                SongLibraryImportItemFailure(
                    fileName: descriptor.fileName,
                    message: blocked.message
                ),
                index: position,
                count: count
            )
            return false
        }
    }

    func deleteEntry(entryID: UUID) async {
        guard canModifyLibrary else {
            if importState.isActive {
                errorMessage = "曲谱导入完成或取消后才能删除曲目。"
            }
            return
        }
        if bundledEntries.contains(where: { $0.id == entryID }) {
            errorMessage = "内置曲目无法删除。"
            return
        }
        guard index.entries.contains(where: { $0.id == entryID }) else {
            return
        }

        // Hold ownership through both index mutation and file removal, not just
        // the first store call. A same-name import must not replace a file we
        // still intend to remove.
        isDeletingEntry = true
        defer { isDeletingEntry = false }
        do {
            let mutation = try await indexStore.removeUserEntry(id: entryID)
            guard case let .applied(updatedIndex, entry) = mutation else {
                index = mutation.index
                return
            }
            index = updatedIndex

            do {
                try await fileStore.deleteScoreFile(named: entry.musicXMLFileName)
            } catch {
                errorMessage = "曲目已从索引移除，但文件删除失败：\(error.localizedDescription)"
            }
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }

}
