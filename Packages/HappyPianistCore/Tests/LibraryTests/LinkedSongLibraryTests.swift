import Foundation
import Testing
@testable import Library

struct LinkedSongLibraryTests {
    @Test func discoversOriginalFilesWithoutFollowingHiddenFoldersOrLinks() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try folder("Piano", in: root)
        let a = try folder("A", in: library)
        let b = try folder("B", in: library)
        let hidden = try folder(".Hidden", in: library)
        let outside = try folder("Outside", in: root)

        let first = try write("同名.musicxml", in: a, text: "first")
        let second = try write("同名.musicxml", in: b, text: "second")
        let compressed = try write("Compressed.MXL", in: b, text: "archive")
        _ = try write("Notes.txt", in: a, text: "notes")
        _ = try write("Local.hpperformance", in: a, text: "performance")
        _ = try write("Hidden.xml", in: hidden, text: "hidden")
        let outsideScore = try write("Outside.musicxml", in: outside, text: "outside")
        try FileManager.default.createSymbolicLink(at: library.appending(path: "Alias.musicxml"),
            withDestinationURL: outsideScore)
        try FileManager.default.createSymbolicLink(at: library.appending(path: "Linked Folder"),
            withDestinationURL: outside)

        let initialFiles = try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted()
        let snapshot = try SongLibrarySnapshot.scan(folder: library)
        #expect(snapshot.folderName == "Piano")
        #expect(snapshot.entries.count == 3)
        #expect(Set(snapshot.entries.map(\.id)).count == 3)
        #expect(snapshot.entries.filter { $0.displayName == "同名" }.count == 2)

        let originals = try snapshot.entries.map { entry in
            try #require(snapshot.resolve(songID: entry.id))
        }
        #expect(Set(originals.map { $0.scoreURL.resolvingSymlinksInPath().path }) ==
            Set([first, second, compressed].map { $0.resolvingSymlinksInPath().path }))
        #expect(try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted() == initialFiles)
        #expect(try String(contentsOf: first, encoding: .utf8) == "first")
        #expect(try String(contentsOf: second, encoding: .utf8) == "second")
    }

    @Test func refreshingDetectsNewRemovedRenamedAndChangedFiles() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try folder("Piano", in: root)
        let first = try write("Initial.xml", in: library, text: "original score")
        let initial = try SongLibrarySnapshot.scan(folder: library)
        let owner = try #require(initial.entries.first)
        #expect(try SongLibrarySnapshot.scan(folder: library) == initial)

        let performance = try write("Edition.hpperformance", in: library, text: "first edition")
        let withPerformance = try SongLibrarySnapshot.scan(folder: library)
        #expect(withPerformance != initial)
        #expect(withPerformance.entries == initial.entries)
        try Data("a different edition".utf8).write(to: performance, options: .atomic)
        let editedPerformance = try SongLibrarySnapshot.scan(folder: library)
        #expect(editedPerformance != withPerformance)
        #expect(editedPerformance.entries == withPerformance.entries)

        let renamed = library.appending(path: "Renamed.xml")
        try FileManager.default.moveItem(at: first, to: renamed)
        let afterRename = try SongLibrarySnapshot.scan(folder: library)
        #expect(afterRename != editedPerformance)
        let renamedEntry = try #require(afterRename.entries.first)
        #expect(renamedEntry.displayName == "Renamed")
        #expect(afterRename.resolve(songID: renamedEntry.id)?.scoreURL.lastPathComponent == "Renamed.xml")
        if let beforeID = try? renamed.resourceValues(forKeys: [.documentIdentifierKey]).documentIdentifier, beforeID != 0 {
            #expect(renamedEntry.id == owner.id)
        }

        _ = try write("Added.musicxml", in: library, text: "new score")
        #expect(try SongLibrarySnapshot.scan(folder: library).entries.count == 2)
        try FileManager.default.removeItem(at: renamed)
        let afterRemoval = try SongLibrarySnapshot.scan(folder: library)
        #expect(afterRemoval.resolve(songID: renamedEntry.id) == nil)
        #expect(afterRemoval.entries.map(\.displayName) == ["Added"])

        try FileManager.default.moveItem(at: library, to: root.appending(path: "Unavailable"))
        #expect(throws: (any Error).self) { _ = try SongLibrarySnapshot.scan(folder: library) }
    }

    private func temporaryFolder() throws -> URL {
        try folder(UUID().uuidString, in: FileManager.default.temporaryDirectory)
    }

    private func folder(_ name: String, in parent: URL) throws -> URL {
        let url = parent.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private func write(_ name: String, in directory: URL, text: String) throws -> URL {
        let url = directory.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
    }
}
