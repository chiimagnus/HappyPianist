import Foundation
import Library
import Observation

@MainActor
@Observable
final class LiveAppGraph {
    struct LibraryRequest: Equatable, Sendable {
        let id = UUID()
        let choice: RecitalCatalog.Entry
    }

    let songLibraryViewModel: SongLibraryViewModel
    let recitalSession: RecitalSession
    private let songLibraryEntryResolver: any SongLibraryEntryResolving
    var librarySelection: UUID?
    private(set) var libraryRequest: LibraryRequest?
    private var pendingRecitalActivationID: UUID?
    private(set) var pendingLibraryActivationID: UUID?

    init(songLibraryViewModel: SongLibraryViewModel,
         recitalSession: RecitalSession = RecitalSession(),
         songLibraryEntryResolver: any SongLibraryEntryResolving) {
        self.songLibraryViewModel = songLibraryViewModel
        self.recitalSession = recitalSession
        self.songLibraryEntryResolver = songLibraryEntryResolver
    }

    func requestLibrarySong(_ choice: RecitalCatalog.Entry, openRecital: (UUID) -> Void = { _ in }) {
        let request = LibraryRequest(choice: choice)
        pendingLibraryActivationID = nil
        pendingRecitalActivationID = request.id
        libraryRequest = request
        recitalSession.prepareSelection(presentation: request.id)
        openRecital(request.id)
    }

    func loadLibrarySong(_ request: LibraryRequest) async {
        guard !Task.isCancelled, libraryRequest == request else { return }
        await recitalSession.loadLibrarySource(presentation: request.id, selection: request.choice) {
            guard let songID = request.choice.source?.songID else { throw RecitalArchiveError.inconsistentPerformance }
            return try await songLibraryEntryResolver.resolve(songID: songID).get()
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

    static func make() -> LiveAppGraph {
        let library = SongLibraryViewModel()
        return LiveAppGraph(songLibraryViewModel: library, songLibraryEntryResolver: library)
    }
}
