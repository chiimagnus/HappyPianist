import Foundation

public protocol SongLibraryBootstrapLoading: Actor {
    func load() async throws -> SongLibraryIndex
}

public actor LiveSongLibraryBootstrapLoader: SongLibraryBootstrapLoading {
    private let transactionRecovery: any SongLibraryImportTransactionRecovering
    private let indexStore: any SongLibraryIndexStoreProtocol

    public init(
        transactionRecovery: any SongLibraryImportTransactionRecovering,
        indexStore: any SongLibraryIndexStoreProtocol
    ) {
        self.transactionRecovery = transactionRecovery
        self.indexStore = indexStore
    }

    public func load() async throws -> SongLibraryIndex {
        if case let .blocked(blocked) = await transactionRecovery.recoverPendingTransactions() {
            throw blocked
        }
        return try await indexStore.load()
    }
}
