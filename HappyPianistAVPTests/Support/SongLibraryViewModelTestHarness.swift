import Foundation
import Library
@testable import HappyPianistAVP

@MainActor
enum SongLibraryViewModelTestHarness {
    static func make(
        index: SongLibraryIndex? = nil,
        indexStore: (any SongLibraryIndexStoreProtocol)? = nil,
        importTransactionService: (any SongLibraryImportTransactionServicing)? = nil,
        fileStore: (any SongFileStoreProtocol)? = nil,
        bootstrapLoader: (any SongLibraryBootstrapLoading)? = nil,
        deferInitialLoad: Bool = false
    ) -> SongLibraryViewModel {
        let resolvedIndex = index ?? .empty
        let resolvedIndexStore = indexStore ?? InMemorySongLibraryIndexStore(index: resolvedIndex)
        let resolvedFileStore = fileStore ?? InMemorySongFileStore()
        let resolvedBootstrapLoader = bootstrapLoader ?? FixedSongLibraryBootstrapLoader(
            index: resolvedIndex
        )
        return SongLibraryViewModel(
            indexStore: resolvedIndexStore,
            importTransactionService: importTransactionService ?? NoopSongLibraryImportTransactionService(),
            fileStore: resolvedFileStore,
            bootstrapLoader: resolvedBootstrapLoader,
            initialIndex: deferInitialLoad ? nil : resolvedIndex
        )
    }
}

private actor FixedSongLibraryBootstrapLoader: SongLibraryBootstrapLoading {
    let index: SongLibraryIndex

    init(index: SongLibraryIndex) { self.index = index }

    func load() -> SongLibraryIndex { index }
}

private actor InMemorySongLibraryIndexStore: SongLibraryIndexStoreProtocol {
    private var index: SongLibraryIndex

    init(index: SongLibraryIndex) {
        self.index = index
    }

    func load() throws -> SongLibraryIndex {
        index
    }

    func appendUserEntry(_ entry: SongLibraryEntry) throws -> SongLibraryIndex {
        index.entries.append(entry)
        return index
    }

    func removeUserEntry(id: UUID) throws -> SongLibraryEntryMutationResult {
        guard let entryIndex = index.entries.firstIndex(where: { $0.id == id }) else {
            return .notFound(index: index)
        }
        let entry = index.entries.remove(at: entryIndex)
        return .applied(index: index, entry: entry)
    }

}

private actor InMemorySongFileStore: SongFileStoreProtocol {
    func scoreFileURL(fileName: String) async throws -> URL {
        FileManager.default.temporaryDirectory.appending(path: fileName)
    }


    func deleteScoreFile(named _: String) async throws {}
}

private actor NoopSongLibraryImportTransactionService: SongLibraryImportTransactionServicing {
    func recoverPendingTransactions() -> SongLibraryTransactionRecoveryResult {
        .recovered
    }

    func stageImports(from selectedURLs: [URL]) -> SongLibraryImportBatchStageResult {
        SongLibraryImportBatchStageResult(
            items: selectedURLs.map {
                .failure(
                    SongLibraryImportItemFailure(
                        fileName: $0.lastPathComponent,
                        message: "测试未配置导入事务"
                    )
                )
            },
            blocked: nil
        )
    }

    func process(operationID: UUID) -> SongLibraryImportProcessResult {
        .blocked(SongLibraryBlockedImport(operationID: operationID, message: "测试未配置导入事务"))
    }

    func confirm(operationID: UUID) -> SongLibraryImportProcessResult {
        .blocked(SongLibraryBlockedImport(operationID: operationID, message: "测试未配置导入事务"))
    }

    func cancel(operationID _: UUID) -> Bool {
        true
    }
}
