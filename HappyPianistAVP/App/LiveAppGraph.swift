import Foundation
import Library
import Observation
import ScorePreparation

@MainActor
@Observable
final class LiveAppGraph {
    struct LibraryRequest: Equatable, Sendable {
        let id = UUID()
        let songID: UUID
        let title: String
    }

    let songLibraryViewModel: SongLibraryViewModel
    let recitalSession: RecitalSession
    private let songLibraryEntryResolver: any SongLibraryEntryResolving
    private(set) var libraryRequest: LibraryRequest?
    private var pendingRecitalActivationID: UUID?
    private(set) var pendingLibraryActivationID: UUID?

    init(songLibraryViewModel: SongLibraryViewModel, recitalSession: RecitalSession,
         songLibraryEntryResolver: any SongLibraryEntryResolving) {
        self.songLibraryViewModel = songLibraryViewModel
        self.recitalSession = recitalSession
        self.songLibraryEntryResolver = songLibraryEntryResolver
    }

    func requestLibrarySong(songID: UUID, title: String, openRecital: (UUID) -> Void = { _ in }) {
        let request = LibraryRequest(songID: songID, title: title)
        pendingLibraryActivationID = nil
        pendingRecitalActivationID = request.id
        libraryRequest = request
        recitalSession.prepareSelection(presentation: request.id)
        openRecital(request.id)
    }

    func loadLibrarySong(_ request: LibraryRequest) async {
        guard !Task.isCancelled, libraryRequest == request else { return }
        await recitalSession.loadSource(presentation: request.id) {
            switch await songLibraryEntryResolver.resolve(songID: request.songID) {
            case let .success(entry):
                return entry.scoreURL
            case .failure:
                throw LibrarySourceError.unreadable
            }
        }
    }

    /// A window command is acknowledged by the destination's own active scene.
    @discardableResult
    func recitalWindowBecameActive(presentationID: UUID?, dismissLibrary: () -> Void) -> Bool {
        guard let identity = presentationID, pendingRecitalActivationID == identity,
              libraryRequest?.id == identity,
              recitalSession.presentationID == identity else { return false }
        pendingRecitalActivationID = nil
        dismissLibrary()
        return true
    }

    /// Claim the return before opening Library; its activation will close the volume.
    @discardableResult
    func returnToLibrary(presentationID: UUID?, recitalIsClosing: Bool = false,
                         openLibrary: () -> Void = {}) -> Bool {
        guard let identity = presentationID, libraryRequest?.id == identity,
              recitalSession.endPresentation(identity) else { return false }
        pendingRecitalActivationID = nil
        pendingLibraryActivationID = recitalIsClosing ? nil : identity
        libraryRequest = nil
        openLibrary()
        return true
    }

    @discardableResult
    func libraryWindowBecameActive(returnID: UUID?, dismissRecital: (UUID) -> Void) -> Bool {
        guard let identity = returnID, pendingLibraryActivationID == identity,
              libraryRequest == nil, recitalSession.presentationID == nil else { return false }
        pendingLibraryActivationID = nil
        dismissRecital(identity)
        return true
    }

    private enum LibrarySourceError: LocalizedError {
        case unreadable

        var errorDescription: String? { "无法读取所选曲谱，请返回曲库重试。" }
    }

    static func make() -> LiveAppGraph {
        let preparation = ScorePreparationService()
        let recitalRoot = Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle")
        let recitalSession = RecitalSession(
            loader: RecitalArchiveLoader(
                rootURL: recitalRoot,
                preparation: preparation,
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
