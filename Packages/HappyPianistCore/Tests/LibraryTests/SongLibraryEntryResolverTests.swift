import Foundation
@testable import Library
import Testing

@Test
func entryResolverReadsLatestUserEntryWithoutCaching() async throws {
    let documentsURL = try resolverTemporaryDirectory(prefix: "resolver-latest")
    defer { try? FileManager.default.removeItem(at: documentsURL) }
    let fileManager: FileManager = ResolverDocumentsFileManager(documentsURL: documentsURL)
    let paths = SongLibraryPaths(fileManager: fileManager)
    try paths.ensureDirectoriesExist()
    let firstFileName = "first.musicxml"
    let secondFileName = "second.musicxml"
    try Data("first".utf8).write(to: paths.scoresDirectoryURL().appending(path: firstFileName))
    try Data("second".utf8).write(to: paths.scoresDirectoryURL().appending(path: secondFileName))
    let songID = UUID()
    let firstEntry = SongLibraryEntry(
        id: songID,
        displayName: "Same Song",
        musicXMLFileName: firstFileName,
        scoreFileVersionID: UUID(),
        importedAt: .now,
        audioFileName: nil
    )
    let secondEntry = SongLibraryEntry(
        id: songID,
        displayName: "Same Song Replaced",
        musicXMLFileName: secondFileName,
        scoreFileVersionID: UUID(),
        importedAt: .now,
        audioFileName: nil
    )
    let indexStore = ResolverIndexStore(index: SongLibraryIndex(entries: [firstEntry]))
    let resolver = SongLibraryEntryResolver(
        indexStore: indexStore,
        fileStore: SongFileStore(fileManager: fileManager, paths: paths)
    )

    let first = try (await resolver.resolve(songID: songID)).get()
    await indexStore.replace(entries: [secondEntry])
    let second = try (await resolver.resolve(songID: songID)).get()

    #expect(first.entry == firstEntry)
    #expect(second.entry == secondEntry)
    #expect(second.scoreURL.lastPathComponent == secondFileName)
}

@Test
func entryResolverMapsMissingEntryAndFile() async {
    let missingID = UUID()
    let indexStore = ResolverIndexStore(index: .empty)
    let emptyResolver = SongLibraryEntryResolver(
        indexStore: indexStore,
        fileStore: ResolverFileStore(result: .missing)
    )
    let missingEntryError = resolutionError(await emptyResolver.resolve(songID: missingID))
    #expect(missingEntryError == .scoreFileNotFound)

    let user = resolverEntry(name: "Missing User", fileName: "missing-user.musicxml")
    await indexStore.replace(entries: [user])
    let userResolver = SongLibraryEntryResolver(
        indexStore: indexStore,
        fileStore: ResolverFileStore(result: .missing)
    )
    let missingUserFileError = resolutionError(await userResolver.resolve(songID: user.id))
    #expect(missingUserFileError == .scoreFileNotFound)
}

@Test
func entryResolverRejectsUnsafeUserFileNameWithoutLeakingPath() async {
    let entry = resolverEntry(name: "Unsafe", fileName: "../private.musicxml")
    let resolver = SongLibraryEntryResolver(
        indexStore: ResolverIndexStore(index: SongLibraryIndex(entries: [entry])),
        fileStore: ResolverFileStore(result: .error(.invalidFileName("../private.musicxml")))
    )

    let error = resolutionError(await resolver.resolve(songID: entry.id))

    guard case .scoreFileUnreadable = error else {
        Issue.record("Expected unreadable score error")
        return
    }
    #expect(String(describing: error).contains("../private.musicxml") == false)
}

@Test(arguments: [CocoaError.Code.fileNoSuchFile, .fileReadNoSuchFile, .fileReadNoPermission, .fileReadCorruptFile])
func entryResolverPreservesFileErrorClassificationAndSafeReason(_ code: CocoaError.Code) async {
    let entry = resolverEntry(name: "Error", fileName: "error.musicxml")
    let resolver = SongLibraryEntryResolver(
        indexStore: ResolverIndexStore(index: SongLibraryIndex(entries: [entry])),
        fileStore: ResolverFileStore(result: .cocoa(code))
    )
    let error = resolutionError(await resolver.resolve(songID: entry.id))
    if code == .fileNoSuchFile || code == .fileReadNoSuchFile {
        #expect(error == .scoreFileNotFound)
    } else {
        let original = CocoaError(code) as NSError
        let nsError = original
        #expect(error == .scoreFileUnreadable(reason:
            "\(String(reflecting: type(of: original))) [\(nsError.domain):\(nsError.code)]"))
    }
}

@Test
func entryResolverKeepsCorruptIndexUnreadableAndPreservesItsBytes() async throws {
    let documentsURL = try resolverTemporaryDirectory(prefix: "resolver-corrupt-index")
    defer { try? FileManager.default.removeItem(at: documentsURL) }
    let fileManager = ResolverDocumentsFileManager(documentsURL: documentsURL)
    let paths = SongLibraryPaths(fileManager: fileManager)
    try paths.ensureDirectoriesExist()
    let bytes = Data("corrupt-index".utf8)
    let indexURL = try paths.indexFileURL()
    try bytes.write(to: indexURL)
    let resolver = SongLibraryEntryResolver(
        indexStore: SongLibraryIndexStore(fileManager: fileManager, paths: paths),
        fileStore: ResolverFileStore(result: .missing)
    )
    let error = resolutionError(await resolver.resolve(songID: UUID()))
    guard case let .scoreFileUnreadable(reason) = error else {
        Issue.record("A corrupt index must fail before a missing entry/file")
        return
    }
    #expect(reason.contains(documentsURL.path) == false)
    #expect(reason.contains("corrupt-index") == false)
    #expect(try Data(contentsOf: indexURL) == bytes)
}

@Test
func songFileStoreRejectsSymbolicLinkScore() async throws {
    let documentsURL = try resolverTemporaryDirectory(prefix: "resolver-symlink-docs")
    let outsideURL = try resolverTemporaryDirectory(prefix: "resolver-symlink-outside")
    defer {
        try? FileManager.default.removeItem(at: documentsURL)
        try? FileManager.default.removeItem(at: outsideURL)
    }
    let fileManager: FileManager = ResolverDocumentsFileManager(documentsURL: documentsURL)
    let paths = SongLibraryPaths(fileManager: fileManager)
    try paths.ensureDirectoriesExist()
    let targetURL = outsideURL.appending(path: "target.musicxml")
    try Data("score".utf8).write(to: targetURL)
    let linkURL = try paths.scoresDirectoryURL().appending(path: "link.musicxml")
    try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)
    let entry = resolverEntry(name: "Link", fileName: linkURL.lastPathComponent)
    let resolver = SongLibraryEntryResolver(
        indexStore: ResolverIndexStore(index: SongLibraryIndex(entries: [entry])),
        fileStore: SongFileStore(fileManager: fileManager, paths: paths)
    )

    let error = resolutionError(await resolver.resolve(songID: entry.id))

    guard case .scoreFileUnreadable = error else {
        Issue.record("Expected symbolic link to be rejected")
        return
    }
}

private func resolutionError(
    _ result: Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError>
) -> SongLibraryEntryResolutionError? {
    guard case let .failure(error) = result else {
        Issue.record("Expected entry resolution to fail")
        return nil
    }
    return error
}

private func resolverEntry(
    name: String,
    fileName: String
) -> SongLibraryEntry {
    SongLibraryEntry(
        id: UUID(),
        displayName: name,
        musicXMLFileName: fileName,
        scoreFileVersionID: UUID(),
        importedAt: .now,
        audioFileName: nil
    )
}

private actor ResolverIndexStore: SongLibraryIndexStoreProtocol {
    private var index: SongLibraryIndex

    init(index: SongLibraryIndex) {
        self.index = index
    }

    func replace(entries: [SongLibraryEntry]) {
        index.entries = entries
    }

    func load() throws -> SongLibraryIndex {
        index
    }

    func appendUserEntry(_ entry: SongLibraryEntry) throws -> SongLibraryIndex {
        index.entries.append(entry)
        return index
    }

    func removeUserEntry(id: UUID) throws -> SongLibraryEntryMutationResult {
        guard let entryIndex = index.entries.firstIndex(where: { $0.id == id }) else {
            return .notFound(index: index)
        }
        return .applied(index: index, entry: index.entries.remove(at: entryIndex))
    }

}

private actor ResolverFileStore: SongFileStoreProtocol {
    let result: ResolverFileStoreResult

    init(result: ResolverFileStoreResult) {
        self.result = result
    }

    func scoreFileURL(fileName _: String) async throws -> URL {
        switch result {
        case let .url(url): url
        case .missing: throw CocoaError(.fileNoSuchFile)
        case let .cocoa(code): throw CocoaError(code)
        case let .error(error): throw error
        }
    }


    func deleteScoreFile(named _: String) async throws {}
}

private enum ResolverFileStoreResult {
    case url(URL)
    case missing
    case cocoa(CocoaError.Code)
    case error(SongFileStoreError)
}


private func resolverTemporaryDirectory(prefix: String) throws -> URL {
    let directoryURL = FileManager.default.temporaryDirectory.appending(
        path: "\(prefix)-\(UUID().uuidString)",
        directoryHint: .isDirectory
    )
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    return directoryURL
}

private final class ResolverDocumentsFileManager: FileManager {
    private let documentsURL: URL

    init(documentsURL: URL) {
        self.documentsURL = documentsURL
        super.init()
    }

    override func urls(
        for directory: SearchPathDirectory,
        in domainMask: SearchPathDomainMask
    ) -> [URL] {
        directory == .documentDirectory ? [documentsURL] : super.urls(for: directory, in: domainMask)
    }
}
