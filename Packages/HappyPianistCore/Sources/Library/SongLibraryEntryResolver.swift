import CryptoKit
import Foundation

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
    case scoreFileUnreadable(reason: String)

    public var errorDescription: String? {
        switch self {
        case .scoreFileNotFound: "曲谱已移动或删除，请刷新曲库。"
        case let .scoreFileUnreadable(reason): reason
        }
    }
}

public protocol SongLibraryEntryResolving: Sendable {
    func resolve(songID: UUID) async -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError>
}

/// Hold this value through the complete read. Never retain a global sandbox grant.
public final class LinkedFolderAccess: Sendable {
    private let folder: URL?

    public init(_ folderURL: URL?) throws {
        if let folderURL, !folderURL.startAccessingSecurityScopedResource() {
            throw SongLibraryFolderError.unavailable
        }
        self.folder = folderURL
    }

    deinit { folder?.stopAccessingSecurityScopedResource() }
}

public enum SongLibraryFolderError: LocalizedError, Sendable {
    case unavailable
    case notFolder
    case tooManyItems

    public var errorDescription: String? {
        switch self {
        case .unavailable: "无法读取曲谱文件夹。请连接磁盘、等待文件下载，或重新选择文件夹。"
        case .notFolder: "请选择一个普通的曲谱文件夹。"
        case .tooManyItems: "此文件夹项目过多，请选择专门存放曲谱的文件夹。"
        }
    }
}

public struct SongLibrarySnapshot: Equatable, Sendable {
    private struct FileStamp: Equatable, Sendable {
        let relativePath: String
        let size: Int?
        let modified: Date?
        let fileIdentifier: UInt64?
    }

    private let folder: URL
    private let sources: [UUID: ResolvedSongLibraryEntry]
    private let files: [FileStamp]
    public let entries: [SongLibraryEntry]
    public var folderName: String { folder.lastPathComponent }

    public func resolve(songID: UUID) -> ResolvedSongLibraryEntry? { sources[songID] }

    static func scan(folder: URL, selectedFolder: URL? = nil) throws -> Self {
        let root = folder.standardizedFileURL
        let selected = selectedFolder ?? folder
        let directory = try root.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
        guard directory.isDirectory == true, directory.isPackage != true, directory.isSymbolicLink != true else {
            throw SongLibraryFolderError.notFolder
        }
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey, .isPackageKey, .isAliasFileKey,
            .documentIdentifierKey, .volumeUUIDStringKey, .fileIdentifierKey, .creationDateKey,
            .contentModificationDateKey, .fileSizeKey,
        ]
        var enumerationError: (any Error)?
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, error in
                enumerationError = error
                return false
            }) else { throw SongLibraryFolderError.unavailable }
        let extensions: Set = ["musicxml", "xml", "mxl"]
        let rootComponents = root.pathComponents
        var sources: [UUID: ResolvedSongLibraryEntry] = [:]
        var files: [FileStamp] = []
        var count = 0
        for case let file as URL in enumerator {
            try Task.checkCancellation()
            count += 1
            // Bound work and memory when a repository or an entire disk was selected.
            guard count <= 20_000 else { throw SongLibraryFolderError.tooManyItems }
            let ext = file.pathExtension.lowercased()
            let values = try file.resourceValues(forKeys: keys)
            if values.isHidden == true || values.isSymbolicLink == true || values.isPackage == true {
                if values.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, values.isAliasFile != true,
                  ext == "hpperformance" || extensions.contains(ext) else { continue }
            let components = file.standardizedFileURL.pathComponents
            guard components.starts(with: rootComponents), components.count > rootComponents.count else { continue }
            let relativeComponents = components.dropFirst(rootComponents.count)
            let relative = relativeComponents.joined(separator: "/")
            files.append(FileStamp(relativePath: relative, size: values.fileSize,
                                   modified: values.contentModificationDate, fileIdentifier: values.fileIdentifier))
            guard extensions.contains(ext) else { continue }
            let id = songID(for: values, root: selected.standardizedFileURL, relativePath: relative)
            let actual = relativeComponents.reduce(selected) { $0.appending(path: $1) }
            let entry = SongLibraryEntry(id: id, displayName: file.deletingPathExtension().lastPathComponent)
            // An inode can have multiple hard links. Keep one predictable source.
            if let previous = sources[id], previous.scoreURL.path < actual.path { continue }
            sources[id] = .init(entry: entry, scoreURL: actual, folderURL: selected)
        }
        if let enumerationError { throw enumerationError }
        let entries = sources.values.map(\.entry).sorted {
            let names = $0.displayName.localizedStandardCompare($1.displayName)
            if names != .orderedSame { return names == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
        return Self(folder: selected, sources: sources,
                    files: files.sorted { $0.relativePath < $1.relativePath }, entries: entries)
    }

    private static func songID(for values: URLResourceValues, root: URL, relativePath: String) -> UUID {
        let key: String
        if let volume = values.volumeUUIDString, let document = values.documentIdentifier, document > 0 {
            key = "document:\(volume):\(document)"
        } else if let volume = values.volumeUUIDString, let file = values.fileIdentifier,
                  let created = values.creationDate {
            // Some volumes have no document ID. Include birth time so recycled file IDs don't impersonate a deleted file.
            key = "file:\(volume):\(file):\(created.timeIntervalSinceReferenceDate)"
        } else {
            // For providers with no durable file identity, a rename may require selecting the song again.
            key = "path:\(root.path):\(relativePath)"
        }
        let bytes = Array(SHA256.hash(data: Data(key.utf8)))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// Serialize file provider coordination away from the main actor. The host alone publishes a connection.
public actor SongLibraryFolderReader {
    public struct Connection: Sendable {
        public let bookmark: Data
        public let snapshot: SongLibrarySnapshot
    }

    public init() {}

    public func connect(to folder: URL) throws -> Connection {
        try Task.checkCancellation()
        let access = try LinkedFolderAccess(folder)
        defer { withExtendedLifetime(access) {} }
        let group = try Self.coordinatedScan(folder: folder)
        try Task.checkCancellation()
        let bookmark = try Self.bookmark(for: folder)
        try Task.checkCancellation()
        return .init(bookmark: bookmark, snapshot: group)
    }

    public func restore(bookmark: Data) throws -> Connection {
        try Task.checkCancellation()
        var stale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
        #else
        let options: URL.BookmarkResolutionOptions = [.withoutUI]
        #endif
        let folder = try URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil,
                             bookmarkDataIsStale: &stale)
        let access = try LinkedFolderAccess(folder)
        defer { withExtendedLifetime(access) {} }
        let group = try Self.coordinatedScan(folder: folder)
        try Task.checkCancellation()
        let refreshed = stale ? try Self.bookmark(for: folder) : bookmark
        try Task.checkCancellation()
        return .init(bookmark: refreshed, snapshot: group)
    }

    private static func bookmark(for folder: URL) throws -> Data {
        #if os(macOS)
        let options: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]
        #else
        let options: URL.BookmarkCreationOptions = [.minimalBookmark]
        #endif
        return try folder.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func coordinatedScan(folder: URL) throws -> SongLibrarySnapshot {
        var coordinationError: NSError?
        var result: Result<SongLibrarySnapshot, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: [.withoutChanges], error: &coordinationError) { url in
            // Providers may hand coordination a revised URL; keep the original security-scoped
            // URL as the authority for later reads and translate only paths under that root.
            result = Result { try SongLibrarySnapshot.scan(folder: url, selectedFolder: folder) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw SongLibraryFolderError.unavailable }
        return try result.get()
    }

    public func validate(_ source: ResolvedSongLibraryEntry)
        -> Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError> {
        guard !Task.isCancelled else { return .failure(.scoreFileNotFound) }
        do {
            let access = try LinkedFolderAccess(source.folderURL)
            defer { withExtendedLifetime(access) {} }
            if let folder = source.folderURL {
                let path = source.scoreURL.standardizedFileURL.pathComponents
                let root = folder.standardizedFileURL.pathComponents
                let resolvedRoot = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                let resolvedFile = source.scoreURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                guard path.starts(with: root), path.count > root.count,
                      resolvedFile == resolvedRoot + path.dropFirst(root.count) else {
                    return .failure(.scoreFileNotFound)
                }
            }
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            let info = try source.scoreURL.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink != true else { return .failure(.scoreFileNotFound) }
            return .success(source)
        } catch let error as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
            return .failure(.scoreFileNotFound)
        } catch {
            return .failure(.scoreFileUnreadable(reason: SongLibraryFolderError.unavailable.localizedDescription))
        }
    }
}
