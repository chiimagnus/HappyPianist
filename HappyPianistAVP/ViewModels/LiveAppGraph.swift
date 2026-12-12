import Foundation
import Library
import MusicCore
import MusicXML
import Practice

@MainActor
struct LiveAppGraph {
    let songLibraryViewModel: SongLibraryViewModel
    let recitalSession: RecitalSession
    let songLibraryEntryResolver: any SongLibraryEntryResolving

    static func make() -> LiveAppGraph {
        let parser: MusicXMLParserProtocol = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
        let stepBuilder: PracticeStepBuilderProtocol = PracticeStepBuilder()
        let practicePreparationService: PracticePreparationServiceProtocol =
            PracticePreparationService(
                parser: parser,
                stepBuilder: stepBuilder
            )
        let recitalRoot = Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle")
        let recitalSession = RecitalSession(
            loader: RecitalArchiveLoader(
                rootURL: recitalRoot,
                preparation: practicePreparationService,
                stageConfigurationURL: RecitalStageResources.bundledConfigurationURL
            )
        )
        let songLibraryIndexStore = SongLibraryIndexStore()
        let songFileStore: SongFileStoreProtocol = SongFileStore()
        let seedRoots = [
            recitalRoot?.appending(path: "SeedScores", directoryHint: .isDirectory),
            Bundle.main.resourceURL?.appending(path: "SeedScores", directoryHint: .isDirectory)
        ].compactMap { $0 }
        let bundledSongLibraryProvider: BundledSongLibraryProviderProtocol =
            BundledSongLibraryProvider(seedRootURLs: seedRoots)
        let songLibraryEntryResolver: any SongLibraryEntryResolving = SongLibraryEntryResolver(
            indexStore: songLibraryIndexStore,
            bundledProvider: bundledSongLibraryProvider,
            fileStore: songFileStore
        )
        let importTransactionService = SongLibraryImportTransactionService(
            indexStore: songLibraryIndexStore
        )

        let songLibraryViewModel = SongLibraryViewModel(
            indexStore: songLibraryIndexStore,
            importTransactionService: importTransactionService,
            fileStore: songFileStore,
            bootstrapLoader: LiveSongLibraryBootstrapLoader(
                transactionRecovery: importTransactionService,
                indexStore: songLibraryIndexStore,
                bundledProvider: bundledSongLibraryProvider
            )
        )

        return LiveAppGraph(
            songLibraryViewModel: songLibraryViewModel,
            recitalSession: recitalSession,
            songLibraryEntryResolver: songLibraryEntryResolver
        )
    }
}
