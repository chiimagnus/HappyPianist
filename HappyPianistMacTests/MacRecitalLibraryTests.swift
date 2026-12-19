import Foundation
import Library
import MusicXML
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct MacRecitalLibraryTests {
    @MainActor @Test func personalLibraryStartsWithAStageWithoutABundledPiece() async throws {
        let session = RecitalSession()
        #expect(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle") == nil)
        #expect(Bundle.main.url(forResource: "RecitalTestCorpus", withExtension: "bundle") == nil)
        #expect(try await session.loader.catalog().isEmpty)
        let owner = UUID()
        session.present(owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let stage = try await session.acquireStage(owner: owner)
        #expect(stage.performer != nil)
        #expect(session.requestedArchive == nil)
        #expect(!session.hasSelection)
        #expect(!session.canPlay)
    }

    @Test(arguments: [false, true])
    func scoreImportCanPlayWithoutStoringAnExtraVersion(_ compressed: Bool) async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let fixture = try await makeRecitalArchiveFixture(fermata: true, withPedal: true, parent: paths.directory)
        let source: URL
        if compressed {
            source = fixture.directory.appending(path: "score.mxl")
            let xml = try #require(fixture.prepared.scoreContext.sourceScore.source)
            try MXLWriter().encode(xml).write(to: source)
        } else {
            source = fixture.directory.appending(path: "score.musicxml")
        }
        let index = SongLibraryIndexStore(paths: fixturePaths(paths.directory))
        let storage = SongFileStore(paths: fixturePaths(paths.directory))
        let transactions = SongLibraryImportTransactionService(indexStore: index, paths: fixturePaths(paths.directory))
        let empty = BundledSongLibraryProvider(seedRootURLs: [])
        let bootstrap = LiveSongLibraryBootstrapLoader(transactionRecovery: transactions,
            indexStore: index, bundledProvider: empty)
        #expect(try await bootstrap.load() == SongLibraryBootstrapSnapshot(index: .empty, bundledEntries: []))
        let batch = await transactions.stageImports(from: [source])
        let operation = try #require(batch.items.first)
        guard case let .staged(staged) = operation else { Issue.record("MusicXML was not staged"); return }
        let result = await transactions.process(operationID: staged.id)
        guard case let .committed(snapshot, stored) = result else { Issue.record("MusicXML was not committed"); return }
        #expect(snapshot.entries.map(\.id) == [stored.id])
        let resolver = SongLibraryEntryResolver(indexStore: index, bundledProvider: empty, fileStore: storage)
        let resolved = try await resolver.resolve(songID: stored.id).get()
        let local = try paths.value.rootDirectoryURL()
        let loader = stageLoader(local: local)
        let versions = try await loader.libraryChoices(for: resolved.scoreURL, songID: stored.id, title: "Imported")
        let choice = try #require(versions.first)
        #expect(versions.count == 1)
        let program = try await loader.load(choice)
        #expect(program.planHash == nil && program.researchMotion == nil)
        #expect(program.performance.notes.allSatisfy { $0.finger == nil })
        #expect(program.performance.notes.count == 2)
        #expect(program.performance.pedals.map(\.value) == [1, 0])
        #expect(program.performance.measures.count == 1)
        #expect(!program.audioSequence.midiData.isEmpty)
        let note = try #require(program.performance.notes.first)
        let keys = try RecitalPianoMotion(performance: program.performance)
        #expect(keys.keyDepths(at: note.time)[note.midi - 21] == 1)
        #expect(keys.keyDepths(at: note.release)[note.midi - 21] == 0)
        #expect(!FileManager.default.fileExists(atPath: local.appending(path: "RecitalPerformances").path))
        let session = await RecitalSession(loader: loader, initiallyMuted: true)
        await session.select(choice)?.value
        #expect(await session.canPlay)
        #expect(await !session.isPlaying)
        #expect(await session.positionSeconds == 0)
        await session.retire()
    }

    @Test func twoFilesKeepMultipleRealPlansAndRejectADifferentScore() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let local = try paths.value.rootDirectoryURL()
        let loader = stageLoader(local: local)
        let base = try await makeRecitalArchiveFixture(parent: paths.directory)
        let variant = try await makeRecitalArchiveFixture(leadInSeconds: 2, parent: paths.directory)
        let other = try await makeRecitalArchiveFixture(alternate: true, parent: paths.directory)
        let score = base.directory.appending(path: "score.musicxml")
        let foreign = other.directory.appending(path: "score.musicxml")
        let book = UUID()
        let firstFile = try performanceFile(base, title: "Original", root: paths.directory)
        let secondFile = try performanceFile(variant, title: "Prepare one second longer", root: paths.directory)
        let first = try await loader.importVersion(from: firstFile, for: book, ownerScoreURL: score)
        let second = try await loader.importVersion(from: secondFile, for: book, ownerScoreURL: score)
        #expect(try await loader.importVersion(from: firstFile, for: book, ownerScoreURL: score) == first)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await loader.importVersion(from: firstFile, for: book, ownerScoreURL: foreign)
        }
        let reopened = stageLoader(local: local)
        let versions = try await reopened.libraryChoices(for: score, songID: book, title: "Original score")
        #expect(Set(versions.dropFirst().map(\.id)) == [first.id, second.id])
        #expect(try await reopened.libraryChoices(for: score, songID: UUID(), title: "Another copy").count == 1)
        let original = try await reopened.load(first), changed = try await reopened.load(second)
        #expect(original.planHash != changed.planHash)
        #expect(original.scoreHash == changed.scoreHash)
        #expect(original.performance.notes.map(\.midi) == changed.performance.notes.map(\.midi))
        #expect(original.duration + 1 == changed.duration)
        let stem = try #require(first.source?.performanceFile)
        let stored = local.appending(path: stem)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: stored.deletingLastPathComponent().path)) ==
            [first.id + ".hpperformance", second.id + ".hpperformance"])
        #expect(try Data(contentsOf: stored) == Data(contentsOf: firstFile))
        let session = await RecitalSession(loader: reopened, initiallyMuted: true)
        await session.select(first)?.value
        #expect(await session.requests(first))
        let identity = await session.spatialProgramID
        await session.select(second)?.value
        #expect(await !session.requests(first))
        #expect(await session.requests(second))
        #expect(await session.program?.entry == second)
        #expect(await session.spatialProgramID != identity)
        #expect(await session.positionSeconds == 0)
        await session.retire()
    }

    @Test func anArchiveCannotOverrideTheStageKeyboard() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let program = try await fixture.loader.load(fixture.entry)
        let alternate = Data("outside the stage".utf8)
        let digest = RecitalStageResources.digest(alternate)
        try alternate.write(to: fixture.directory.appending(path: "keyboard.json"))
        let manifestURL = fixture.directory.appending(path: "manifest.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["keyboard"] = ["file": "keyboard.json", "sha256": digest]
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        let reopened = try await fixture.loader.load(fixture.entry)
        #expect(reopened.audioSequence.midiData == program.audioSequence.midiData)

        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var physical = object["physicalKeyPlan"] as! [String: Any]
            var planning = physical["planning"] as! [String: Any]
            var configuration = planning["configuration"] as! [String: Any]
            configuration["keyboardSHA256"] = digest
            planning["configuration"] = configuration
            physical["planning"] = planning
            object["physicalKeyPlan"] = physical
        }
        await #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            _ = try await fixture.loader.load(fixture.entry,
                reusing: (prepared: program.prepared, options: program.preparationOptions))
        }
    }

    @Test func clockIsDerivedFromThePlanIncludingFermataPedalAndFinalRest() async throws {
        let fixture = try await makeRecitalArchiveFixture(fermata: true, withPedal: true, leadInSeconds: 2)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let archive = try await fixture.loader.load(fixture.entry)
        #expect(archive.leadInSeconds == 2)
        let notes = archive.performance.notes
        try #require(notes.count == 2)
        #expect(notes[0].time == 2 && notes[0].release == 2.75)
        #expect(archive.activeKeys(at: 2.75.nextDown) == [60])
        #expect(!archive.activeKeys(at: 2.75).contains(60))
        #expect(archive.notationOverlay(at: 2.6).activeEventIDs.count == 1)
        #expect(archive.performance.pedals.map(\.value) == [1, 0])
        #expect(archive.performance.pedals.map(\.time) == [2, 3.25])
        #expect(archive.performance.measures.last?.end == 4.25)
        #expect(archive.duration == 5.25)
        #expect(archive.audioSequence.durationSeconds <= archive.duration)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)) ==
            ["catalog.json", "manifest.json", "score.musicxml", "plan.json"])
    }

    @Test func anOldVersionIsLeftOnDiskWithoutBecomingAPlayableEntry() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let local = try paths.value.rootDirectoryURL()
        let fixture = try await makeRecitalArchiveFixture(parent: paths.directory)
        let score = fixture.directory.appending(path: "score.musicxml")
        let loader = stageLoader(local: local)
        let song = UUID()
        let scoreHash = try await loader.scoreDigest(score)
        let old = local.appending(path: "RecitalVersions/" + song.uuidString.lowercased() + "/" + scoreHash + "/legacy")
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture.directory, to: old)
        let manifest = old.appending(path: "manifest.json")
        let original = try Data(contentsOf: manifest)
        let choices = try await loader.libraryChoices(for: score, songID: song, title: "Has old files")
        #expect(choices.count == 1)
        let readable = try await loader.load(try #require(choices.first))
        #expect(!readable.audioSequence.midiData.isEmpty && readable.planHash == nil)
        #expect(try Data(contentsOf: manifest) == original)
    }

    private func stageLoader(local: URL) -> RecitalArchiveLoader {
        RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL, localRootURL: local)
    }

    private func performanceFile(_ fixture: RecitalArchiveFixture, title: String, root: URL) throws -> URL {
        let bytes = try String(contentsOf: fixture.directory.appending(path: "plan.json"), encoding: .utf8)
        let file = root.appending(path: UUID().uuidString + ".hpperformance")
        try JSONSerialization.data(withJSONObject: ["version": 1, "title": title, "planJSON": bytes],
            options: [.sortedKeys]).write(to: file)
        return file
    }

    private func fixturePaths(_ directory: URL) -> SongLibraryPaths {
        SongLibraryPaths(fileManager: LibraryFixtureFileManager(root: directory))
    }

    private func isolatedPaths() throws -> (directory: URL, value: SongLibraryPaths) {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory, SongLibraryPaths(fileManager: LibraryFixtureFileManager(root: directory)))
    }
}

private final class LibraryFixtureFileManager: FileManager, @unchecked Sendable {
    private let root: URL
    init(root: URL) { self.root = root; super.init() }
    override func urls(for directory: FileManager.SearchPathDirectory, in domainMask: FileManager.SearchPathDomainMask) -> [URL] {
        directory == .documentDirectory ? [root] : super.urls(for: directory, in: domainMask)
    }
}
