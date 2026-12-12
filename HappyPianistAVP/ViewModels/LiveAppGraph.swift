import Foundation
import Diagnostics
import Library
import MusicXML
import Practice

@MainActor
struct LiveAppGraph {
    let songLibraryViewModel: SongLibraryViewModel
    let diagnosticsViewModel: DiagnosticsViewModel
    let recitalSession: RecitalSession
    let songLibraryEntryResolver: any SongLibraryEntryResolving

    static func make() -> LiveAppGraph {
        let diagnosticsStore: any DiagnosticsStoreProtocol = FileDiagnosticsStore()
        let diagnosticsReporter: any DiagnosticsReporting = AppDiagnosticsReporter(
            exportStore: diagnosticsStore
        )
        let parser: MusicXMLParserProtocol = MusicXMLParser()
        let stepBuilder: PracticeStepBuilderProtocol = PracticeStepBuilder()
        let practicePreparationService: PracticePreparationServiceProtocol =
            PracticePreparationService(
                diagnosticsReporter: diagnosticsReporter,
                parser: parser,
                stepBuilder: stepBuilder
            )
        let recitalRoot = Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle")
        let recitalSession = RecitalSession(
            loader: RecitalArchiveLoader(
                rootURL: recitalRoot,
                preparation: practicePreparationService,
                stageConfigurationURL: RecitalStageResources.bundledConfigurationURL
            ),
            diagnostics: diagnosticsReporter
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
        let diagnosticsExporter: any DiagnosticsArchiveExporting = DiagnosticsArchiveExporter(
            store: diagnosticsStore
        )
        let diagnosticsViewModel = DiagnosticsViewModel(
            store: diagnosticsStore,
            exporter: diagnosticsExporter
        )
        let importTransactionService = SongLibraryImportTransactionService(
            indexStore: songLibraryIndexStore,
            diagnostics: diagnosticsReporter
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

        Task {
            do {
                try await diagnosticsStore.cleanupExpiredLogs(referenceDate: .now)
            } catch {
                _ = await diagnosticsReporter.record(
                    DiagnosticEvent(
                        severity: .warning,
                        code: .diagnosticsRetentionCleanupFailed,
                        category: .diagnostics,
                        stage: "startupRetentionCleanup",
                        summary: "无法清理过期诊断日志",
                        reason: String(describing: error),
                        persistence: .systemOnly
                    )
                )
            }
        }

        return LiveAppGraph(
            songLibraryViewModel: songLibraryViewModel,
            diagnosticsViewModel: diagnosticsViewModel,
            recitalSession: recitalSession,
            songLibraryEntryResolver: songLibraryEntryResolver
        )
    }
}
