import Foundation
import Library
import Observation

@MainActor
@Observable
final class SongLibraryViewModel: SongLibraryEntryResolving {
    private static let folderBookmarkKey = "recital.linkedFolderBookmark"

    private(set) var entries: [SongLibraryEntry] = []
    private(set) var folderName: String?
    private(set) var hasLinkedFolder: Bool
    private(set) var isLoading = false
    private(set) var revision = 0
    var errorMessage: String?

    @ObservationIgnored private let reader = SongLibraryFolderReader()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var snapshot: SongLibrarySnapshot?
    @ObservationIgnored private var activeScan: Task<Void, Never>?
    @ObservationIgnored private var generation: UInt64 = 0

    init(defaults: UserDefaults) {
        self.defaults = defaults
        hasLinkedFolder = defaults.data(forKey: Self.folderBookmarkKey) != nil
    }

    func loadLibrary() async {
        if let activeScan { await activeScan.value; return }
        guard let bookmark = defaults.data(forKey: Self.folderBookmarkKey) else { return }
        let current = nextScan()
        let task = Task { [weak self, reader] in
            do {
                let connection = try await reader.restore(bookmark: bookmark)
                self?.apply(connection, generation: current)
            } catch is CancellationError {
                return
            } catch {
                self?.fail(error, generation: current, invalidate: true)
            }
        }
        activeScan = task
        await task.value
    }

    func refreshLibrary() async {
        let previous = revision
        await loadLibrary()
        if !Task.isCancelled, revision == previous, snapshot != nil { revision &+= 1 }
    }

    func connect(to folder: URL) async {
        let current = nextScan()
        let task = Task { [weak self, reader] in
            do {
                let connection = try await reader.connect(to: folder)
                self?.apply(connection, generation: current)
            } catch is CancellationError {
                return
            } catch {
                self?.fail(error, generation: current, invalidate: false)
            }
        }
        activeScan = task
        await task.value
    }

    func disconnect() {
        generation &+= 1
        activeScan?.cancel()
        activeScan = nil
        defaults.removeObject(forKey: Self.folderBookmarkKey)
        folderName = nil
        hasLinkedFolder = false
        isLoading = false
        errorMessage = nil
        show(nil)
    }

    func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError> {
        guard let source = snapshot?.resolve(songID: songID) else { return .failure(.scoreFileNotFound) }
        let result = await reader.validate(source)
        guard !Task.isCancelled, snapshot?.resolve(songID: songID) == source else {
            return .failure(.scoreFileNotFound)
        }
        return result
    }

    private func nextScan() -> UInt64 {
        generation &+= 1
        activeScan?.cancel()
        isLoading = true
        errorMessage = nil
        return generation
    }

    private func apply(_ connection: SongLibraryFolderReader.Connection, generation current: UInt64) {
        guard generation == current, !Task.isCancelled else { return }
        if defaults.data(forKey: Self.folderBookmarkKey) != connection.bookmark {
            defaults.set(connection.bookmark, forKey: Self.folderBookmarkKey)
        }
        hasLinkedFolder = true
        folderName = connection.snapshot.folderName
        show(connection.snapshot)
        activeScan = nil
        isLoading = false
    }

    private func fail(_ error: any Error, generation current: UInt64, invalidate: Bool) {
        guard generation == current, !Task.isCancelled else { return }
        if invalidate { show(nil) }
        errorMessage = (error as? SongLibraryFolderError ?? .unavailable).localizedDescription
        activeScan = nil
        isLoading = false
    }

    private func show(_ value: SongLibrarySnapshot?) {
        guard snapshot != value else { return }
        snapshot = value
        entries = value?.entries ?? []
        revision &+= 1
    }
}
