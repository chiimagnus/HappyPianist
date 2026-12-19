import Foundation

public struct SongLibraryEntry: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let displayName: String
    public var resourceTitle: String { displayName.replacing("_", with: " ") }

    public init(id: UUID, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

public struct ResolvedSongLibraryEntry: Equatable, Sendable {
    public let entry: SongLibraryEntry
    public let scoreURL: URL
    public let folderURL: URL?

    public init(entry: SongLibraryEntry, scoreURL: URL, folderURL: URL? = nil) {
        self.entry = entry
        self.scoreURL = scoreURL
        self.folderURL = folderURL
    }
}

public enum SongLibraryEntryResolutionError: LocalizedError, Equatable, Sendable {
    case scoreFileNotFound

    public var errorDescription: String? {
        "曲谱已移动、删除，或不在当前连接的文件夹。请刷新曲库。"
    }
}

public protocol SongLibraryEntryResolving: Sendable {
    func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError>
}
