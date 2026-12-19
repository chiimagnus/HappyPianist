import Library

extension SongLibraryEntry {
    var resourceTitle: String { displayName.replacing("_", with: " ") }
}

/// Compose the personal score library shared by both hosts. No score is seeded.
@MainActor
struct SongLibraryServices {
    let viewModel: SongLibraryViewModel
    let resolver: any SongLibraryEntryResolving

    static func make(paths: () -> sending SongLibraryPaths = { SongLibraryPaths() }) -> Self {
        let index = SongLibraryIndexStore(paths: paths())
        let files = SongFileStore(paths: paths())
        let transactions = SongLibraryImportTransactionService(indexStore: index, paths: paths())
        let empty = BundledSongLibraryProvider(seedRootURLs: [])
        return Self(viewModel: SongLibraryViewModel(
            indexStore: index, importTransactionService: transactions, fileStore: files,
            bootstrapLoader: LiveSongLibraryBootstrapLoader(transactionRecovery: transactions,
                indexStore: index, bundledProvider: empty)),
            resolver: SongLibraryEntryResolver(indexStore: index, bundledProvider: empty, fileStore: files))
    }
}
