import Library

extension SongLibraryEntry {
    var resourceTitle: String { displayName.replacing("_", with: " ") }
}

/// Compose the personal score library shared by both hosts. No score is seeded.
@MainActor
struct SongLibraryServices {
    let viewModel: SongLibraryViewModel
    let resolver: any SongLibraryEntryResolving

    static func make() -> Self {
        let index = SongLibraryIndexStore()
        let files = SongFileStore()
        let transactions = SongLibraryImportTransactionService(indexStore: index)
        let empty = BundledSongLibraryProvider(seedRootURLs: [])
        return Self(viewModel: SongLibraryViewModel(
            indexStore: index, importTransactionService: transactions, fileStore: files,
            bootstrapLoader: LiveSongLibraryBootstrapLoader(transactionRecovery: transactions,
                indexStore: index, bundledProvider: empty)),
            resolver: SongLibraryEntryResolver(indexStore: index, bundledProvider: empty, fileStore: files))
    }
}
