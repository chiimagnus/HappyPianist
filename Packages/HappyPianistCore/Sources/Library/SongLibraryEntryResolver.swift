import Foundation

public struct ResolvedSongLibraryEntry: Equatable, Sendable {
    public let entry: SongLibraryEntry
    public let scoreURL: URL

    public init(
        entry: SongLibraryEntry,
        scoreURL: URL
    ) {
        self.entry = entry
        self.scoreURL = scoreURL
    }
}

public enum SongLibraryEntryResolutionError: Error, Equatable, Sendable {
    case scoreFileNotFound
    case scoreFileUnreadable(reason: String)
}

public protocol SongLibraryEntryResolving: Sendable {
    func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError>
}

public actor SongLibraryEntryResolver: SongLibraryEntryResolving {
    private let indexStore: any SongLibraryIndexStoreProtocol
    private let fileStore: any SongFileStoreProtocol

    public init(
        indexStore: any SongLibraryIndexStoreProtocol,
        fileStore: any SongFileStoreProtocol
    ) {
        self.indexStore = indexStore
        self.fileStore = fileStore
    }

    public func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError> {
        let index: SongLibraryIndex
        do {
            index = try await indexStore.load()
        } catch {
            return .failure(.scoreFileUnreadable(reason: safeErrorSummary(error)))
        }
        guard let entry = index.entries.first(where: { $0.id == songID }) else {
            return .failure(.scoreFileNotFound)
        }

        do {
            let scoreURL = try await fileStore.scoreFileURL(fileName: entry.musicXMLFileName)
            return .success(ResolvedSongLibraryEntry(
                entry: entry,
                scoreURL: scoreURL
            ))
        } catch {
            return .failure(mapFileAccessError(error))
        }
    }

    private func mapFileAccessError(_ error: Error) -> SongLibraryEntryResolutionError {
        let cocoaError = error as? CocoaError
        if cocoaError?.code == .fileNoSuchFile || cocoaError?.code == .fileReadNoSuchFile {
            return .scoreFileNotFound
        }
        return .scoreFileUnreadable(reason: safeErrorSummary(error))
    }

    private func safeErrorSummary(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(String(reflecting: type(of: error))) [\(nsError.domain):\(nsError.code)]"
    }
}
