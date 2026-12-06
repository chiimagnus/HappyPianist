import Foundation
import Testing
@testable import HappyPianistAVP

struct RecitalArchiveTests {
    @Test(arguments: ["../secret", "/tmp/secret", "x/../secret", "x//file", "x\\file", "https://example.com", "./file", ""])
    func unsafeReferencesAreRejected(_ path: String) {
        let root = URL(fileURLWithPath: "/tmp/recital-root", isDirectory: true)
        #expect(throws: RecitalArchiveError.unsafePath) {
            try RecitalArchiveLoader.containedURL(path, relativeTo: root, root: root)
        }
    }

    @Test func nestedRelativeReferencesStayInTheirArchive() throws {
        let root = URL(fileURLWithPath: "/tmp/recital-root", isDirectory: true)
        let result = try RecitalArchiveLoader.containedURL("satie/audio.caf", relativeTo: root, root: root)
        #expect(result.lastPathComponent == "audio.caf")
        #expect(result.path.hasPrefix(root.resolvingSymlinksInPath().path + "/"))
    }

    @Test func symlinksCannotEscapeTheArchive() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("recital-path-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("outside"), withDestinationURL: URL(fileURLWithPath: "/private/etc"))
        #expect(throws: RecitalArchiveError.unsafePath) {
            try RecitalArchiveLoader.containedURL("outside/hosts", relativeTo: root, root: root)
        }
    }
}
