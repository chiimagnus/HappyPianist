import Foundation
import Library
import Observation

@MainActor
@Observable
final class LiveAppGraph {
    struct LibraryRequest: Equatable, Sendable {
        let id = UUID()
        let songID: UUID
        let title: String
        var archiveID: String? = nil
    }

    let songLibraryViewModel: SongLibraryViewModel
    let recitalSession: RecitalSession
    let songLibraryEntryResolver: any SongLibraryEntryResolving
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

    func requestLibrarySong(songID: UUID, title: String, archiveID: String? = nil, openRecital: (UUID) -> Void = { _ in }) {
        let request = LibraryRequest(songID: songID, title: title, archiveID: archiveID)
        pendingLibraryActivationID = nil
        pendingRecitalActivationID = request.id
        libraryRequest = request
        recitalSession.prepareSelection(presentation: request.id)
        openRecital(request.id)
    }

    func loadLibrarySong(_ request: LibraryRequest) async {
        guard !Task.isCancelled, libraryRequest == request else { return }
        await recitalSession.loadLibrarySource(presentation: request.id, archiveID: request.archiveID) {
            try await songLibraryEntryResolver.resolve(songID: request.songID).get()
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
        let library = SongLibraryServices.make()
        return LiveAppGraph(songLibraryViewModel: library.viewModel, songLibraryEntryResolver: library.resolver)
    }
}
