import Foundation
import HappyPianistTestFixtures
@testable import Library
import Testing

@Test(arguments: [false, true])
func importChecksTheActualCopiedArchive(changedDuringCopy: Bool) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appending(path: "score.mxl")
    let fixture = HappyPianistTestFixtures.url(named: "NotationFidelity/ReferenceScores/bach-invention-8.mxl")
    try FileManager.default.copyItem(at: fixture, to: source)
    let documents = root.appending(path: "documents")
    try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
    let store = SongLibraryIndexStore(fileManager: ImportSnapshotFileManager(
        documents: documents, source: source, changedDuringCopy: false
    ))
    let service = SongLibraryImportTransactionService(
        indexStore: store,
        fileManager: ImportSnapshotFileManager(
            documents: documents, source: source, changedDuringCopy: changedDuringCopy
        )
    )

    let batch = await service.stageImports(from: [source])
    try #require(batch.blocked == nil)
    let item = try #require(batch.items.first)
    if changedDuringCopy {
        guard case .failure = item else {
            Issue.record("The copied archive changed during import and must not be staged.")
            return
        }
    } else {
        guard case let .staged(descriptor) = item else {
            Issue.record("The unchanged archive must remain importable.")
            return
        }
        #expect(await service.cancel(operationID: descriptor.id))
    }
    #expect(batch.blocked == nil)
    #expect(try await store.load() == .empty)
    let paths = SongLibraryPaths(fileManager: ImportSnapshotFileManager(
        documents: documents, source: source, changedDuringCopy: false
    ))
    #expect(try FileManager.default.contentsOfDirectory(atPath: paths.transactionsDirectoryURL().path).isEmpty)
}

private final class ImportSnapshotFileManager: FileManager {
    private let documents: URL
    private let source: URL
    private let changedDuringCopy: Bool

    init(documents: URL, source: URL, changedDuringCopy: Bool) {
        self.documents = documents
        self.source = source
        self.changedDuringCopy = changedDuringCopy
        super.init()
    }

    override func urls(for directory: SearchPathDirectory, in domainMask: SearchPathDomainMask) -> [URL] {
        directory == .documentDirectory ? [documents] : super.urls(for: directory, in: domainMask)
    }

    override func copyItem(at srcURL: URL, to dstURL: URL) throws {
        if changedDuringCopy && srcURL == source {
            try Data("incomplete export".utf8).write(to: source)
        }
        try super.copyItem(at: srcURL, to: dstURL)
    }
}
