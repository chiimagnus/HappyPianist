import Library

extension SongLibraryEntry {
    var resourceTitle: String { displayName.replacing("_", with: " ") }
}

/// Compose the only writable score library in both hosts. Shipped reference
/// scores remain available to the stage and are not added automatically.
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
