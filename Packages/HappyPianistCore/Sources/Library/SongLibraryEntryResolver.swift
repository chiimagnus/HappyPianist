import Foundation
import Practice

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

public struct SongLibraryEntryResolutionError: Error, Equatable, Sendable {
    public let preparationError: PracticePreparationError

    public init(
        preparationError: PracticePreparationError
    ) {
        self.preparationError = preparationError
    }
}

public protocol SongLibraryEntryResolving: Sendable {
    func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError>
}

public actor SongLibraryEntryResolver: SongLibraryEntryResolving {
    private let indexStore: any SongLibraryIndexStoreProtocol
    private let bundledProvider: any BundledSongLibraryProviderProtocol
    private let fileStore: any SongFileStoreProtocol
    private let fileManager: FileManager

    public init(
        indexStore: any SongLibraryIndexStoreProtocol,
        bundledProvider: any BundledSongLibraryProviderProtocol,
        fileStore: any SongFileStoreProtocol,
        fileManager: FileManager = .default
    ) {
        self.indexStore = indexStore
        self.bundledProvider = bundledProvider
        self.fileStore = fileStore
        self.fileManager = fileManager
    }

    public func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError> {
        if let entry = bundledProvider.bundledEntries().first(where: { $0.id == songID }) {
            guard let scoreURL = bundledProvider.musicXMLURL(fileName: entry.musicXMLFileName) else {
                return .failure(SongLibraryEntryResolutionError(
                    preparationError: .scoreFileNotFound
                ))
            }
            do {
                try validateBundledScore(at: scoreURL)
            } catch {
                return .failure(SongLibraryEntryResolutionError(
                    preparationError: (error as? PracticePreparationError) ?? mapFileAccessError(error)
                ))
            }
            return .success(ResolvedSongLibraryEntry(
                entry: entry,
                scoreURL: scoreURL
            ))
        }

        let index: SongLibraryIndex
        do {
            index = try await indexStore.load()
        } catch {
            return .failure(SongLibraryEntryResolutionError(
                preparationError: .scoreFileUnreadable(
                    reason: PracticePreparationErrorDetails.safeErrorSummary(error)
                )
            ))
        }
        guard let entry = index.entries.first(where: { $0.id == songID }) else {
            return .failure(SongLibraryEntryResolutionError(
                preparationError: .scoreFileNotFound
            ))
        }

        do {
            let scoreURL = try await fileStore.scoreFileURL(fileName: entry.musicXMLFileName)
            return .success(ResolvedSongLibraryEntry(
                entry: entry,
                scoreURL: scoreURL
            ))
        } catch {
            return .failure(SongLibraryEntryResolutionError(
                preparationError: mapFileAccessError(error)
            ))
        }
    }

    private func validateBundledScore(at scoreURL: URL) throws {
        do {
            let attributes = try fileManager.attributesOfItem(atPath: scoreURL.path(percentEncoded: false))
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  fileManager.isReadableFile(atPath: scoreURL.path(percentEncoded: false))
            else {
                throw SongFileStoreError.unreadableScoreFile
            }
        } catch {
            throw mapFileAccessError(error)
        }
    }

    private func mapFileAccessError(_ error: Error) -> PracticePreparationError {
        let cocoaError = error as? CocoaError
        if cocoaError?.code == .fileNoSuchFile || cocoaError?.code == .fileReadNoSuchFile {
            return .scoreFileNotFound
        }
        return .scoreFileUnreadable(
            reason: PracticePreparationErrorDetails.safeErrorSummary(error)
        )
    }

}
