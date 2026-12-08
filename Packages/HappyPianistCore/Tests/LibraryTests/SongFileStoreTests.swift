import Foundation
@testable import Library
import Testing

@Test
func songFileStoreDeleteRemovesOnlyScoreFiles() async throws {
    let documentsURL = try makeTemporaryDirectory(prefix: "SongFileStoreTests-delete")
    defer { try? FileManager.default.removeItem(at: documentsURL) }

    let fileManager: FileManager = TestDocumentsFileManager(documentsURL: documentsURL)
    let paths = SongLibraryPaths(fileManager: fileManager)
    try paths.ensureDirectoriesExist()

    let scoreFileName = "to-delete.musicxml"
    let audioFileName = "to-delete.m4a"

    let scoreURL = try paths.scoresDirectoryURL().appending(path: scoreFileName)
    let audioDirectory = try paths.rootDirectoryURL().appending(path: "audio")
    #expect(!FileManager.default.fileExists(atPath: audioDirectory.path))
    try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
    let audioURL = audioDirectory.appending(path: audioFileName)

    try Data("score".utf8).write(to: scoreURL)
    try Data("audio".utf8).write(to: audioURL)

    let fileStore = SongFileStore(fileManager: fileManager, paths: paths)

    try await fileStore.deleteScoreFile(named: scoreFileName)

    #expect(FileManager.default.fileExists(atPath: scoreURL.path(percentEncoded: false)) == false)
    #expect(try Data(contentsOf: audioURL) == Data("audio".utf8))
}

@Test(arguments: ["", ".", "..", "../outside.musicxml", "folder/score.musicxml", "folder\\score.musicxml"])
func songFileStoreRejectsUnsafeIndexFileNames(fileName: String) async throws {
    let documentsURL = try makeTemporaryDirectory(prefix: "SongFileStoreTests-invalid")
    defer { try? FileManager.default.removeItem(at: documentsURL) }
    let fileManager: FileManager = TestDocumentsFileManager(documentsURL: documentsURL)
    let fileStore = SongFileStore(
        fileManager: fileManager,
        paths: SongLibraryPaths(fileManager: fileManager)
    )

    await #expect(throws: SongFileStoreError.invalidFileName(fileName)) {
        _ = try await fileStore.scoreFileURL(fileName: fileName)
    }
}

private func makeTemporaryDirectory(prefix: String) throws -> URL {
    let directoryURL = FileManager.default.temporaryDirectory
        .appending(path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    return directoryURL
}

private final class TestDocumentsFileManager: FileManager {
    private let documentsURL: URL

    init(documentsURL: URL) {
        self.documentsURL = documentsURL
        super.init()
    }

    override func urls(for directory: SearchPathDirectory, in domainMask: SearchPathDomainMask) -> [URL] {
        if directory == .documentDirectory {
            return [documentsURL]
        }
        return super.urls(for: directory, in: domainMask)
    }
}
