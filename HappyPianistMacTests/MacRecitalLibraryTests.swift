import Foundation
import Library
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

    @Test func resourceLibraryDoesNotSeedTheWritableIndex() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let index = SongLibraryIndexStore(paths: fixturePaths(paths.directory))
        let transactions = SongLibraryImportTransactionService(indexStore: index, paths: fixturePaths(paths.directory))
        let bootstrap = LiveSongLibraryBootstrapLoader(transactionRecovery: transactions,
            indexStore: index, bundledProvider: BundledSongLibraryProvider(seedRootURLs: []))
        #expect(try await bootstrap.load() == SongLibraryBootstrapSnapshot(index: .empty, bundledEntries: []))
        let loader = try await stageLoader(local: paths.value.rootDirectoryURL())
        #expect(try await loader.catalog().count == 2)
    }

    @Test func importedRealScoreUsesTheSameWrittenNotationPreparationAndIsNotPlayedAutomatically() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let index = SongLibraryIndexStore(paths: fixturePaths(paths.directory))
        let storage = SongFileStore(paths: fixturePaths(paths.directory))
        let transactions = SongLibraryImportTransactionService(indexStore: index, paths: fixturePaths(paths.directory))
        let resolver = SongLibraryEntryResolver(indexStore: index,
            bundledProvider: BundledSongLibraryProvider(seedRootURLs: []), fileStore: storage)
        let loader = try await stageLoader(local: paths.value.rootDirectoryURL())
        let entry = try #require(try await loader.catalog().first)
        let source = try scoreFile(in: await archiveFolder(entry, loader: loader))
        let batch = await transactions.stageImports(from: [source])
        let operation = try #require(batch.items.first)
        guard case let .staged(staged) = operation else { Issue.record("Actual MusicXML was not staged"); return }
        let result = await transactions.process(operationID: staged.id)
        guard case let .committed(snapshot, stored) = result else { Issue.record("Actual MusicXML was not committed: \(result)"); return }
        let resolved = try await resolver.resolve(songID: stored.id).get()
        let score = try await ScorePreparationService().prepareWritten(songID: stored.id, from: resolved.scoreURL)
        #expect(snapshot.entries.map(\.id) == [stored.id])
        #expect(!score.measureSpans.isEmpty)
        #expect(score.sourceScore.notes.count > 0)
        #expect(try await loader.catalog(matching: resolved.scoreURL, songID: stored.id).map(\.id).contains(entry.id))
        let session = await RecitalSession(loader: loader)
        #expect(await session.program == nil)
        let request = UUID()
        await session.prepareSelection(presentation: request)
        await session.loadSource(presentation: request, songID: stored.id, archiveID: "not-the-selected-version") {
            resolved.scoreURL
        }
        #expect(await session.program == nil)
        #expect(await session.errorMessage != nil)
    }

    @Test func versionReceiptsKeepDistinctArchivePlansAndAttachToOneBookRevision() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let loader = try await stageLoader(local: paths.value.rootDirectoryURL())
        let entries = try await loader.catalog()
        let base = try #require(entries.first)
        let other = try #require(entries.first { $0.id != base.id })
        let baseURL = try await archiveFolder(base, loader: loader)
        let otherURL = try await archiveFolder(other, loader: loader)
        let originalScore = try scoreFile(in: baseURL)
        let changedScore = try scoreFile(in: otherURL)
        let book = UUID()

        let sameScore = try prepareArchive(baseURL, id: "resource-proof-same-score", into: paths.directory)
        let differentScore = try prepareArchive(otherURL, id: "resource-proof-different-score", into: paths.directory)
        let first = try await loader.importVersion(from: sameScore, for: book, ownerScoreURL: originalScore, title: "Alternate plan")
        await #expect(throws: (any Error).self) {
            _ = try await loader.importVersion(from: differentScore, for: book, ownerScoreURL: originalScore)
        }
        let baseHash = try await loader.scoreDigest(originalScore)
        let otherHash = try await loader.scoreDigest(changedScore)
        try JSONSerialization.data(withJSONObject: ["ownerScoreSHA256": baseHash, "versionScoreSHA256": otherHash])
            .write(to: differentScore.appending(path: "owner-score.json"))
        await #expect(throws: (any Error).self) {
            _ = try await loader.importVersion(from: differentScore, for: book, ownerScoreURL: originalScore)
        }
        #expect(try await loader.importVersion(from: sameScore, for: book, ownerScoreURL: originalScore).id == first.id)

        let reopened = try await stageLoader(local: paths.value.rootDirectoryURL())
        let versions = try await reopened.catalog(matching: originalScore, songID: book)
        #expect(Set(versions.map(\.id)) == [base.id, first.id])
        #expect(try await reopened.catalog().count == 2)
        #expect(try await reopened.catalog(matching: originalScore, songID: UUID()).map(\.id) == [base.id])
        #expect(try await reopened.catalog(matching: changedScore, songID: book).map(\.id).contains(first.id) == false)
        let prepared = try await reopened.readVersionScore(first, songID: book)
        #expect(prepared.sourceScore.notes.count > 0)
        let stored = try await reopened.load(first)
        #expect(stored.entry == first)
        #expect(!stored.audioSequence.midiData.isEmpty)
        let installed = try await archiveFolder(first, loader: reopened)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: installed.path))
            == ["manifest.json", "version.json", "score.musicxml", "plan.json"])
        let stage = try #require(stored.stage)
        #expect(RecitalStageResources.digest(stage.geometryBytes) == stage.configuration.piano.geometry.sha256)
        #expect(stored.scorePaper != nil)

        let secondFixtureRoot = paths.directory.appending(path: "second-fixture", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: secondFixtureRoot, withIntermediateDirectories: true)
        let sameIDElsewhere = try prepareArchive(otherURL, id: first.id, into: secondFixtureRoot)
        let second = try await reopened.importVersion(from: sameIDElsewhere, for: UUID(),
            ownerScoreURL: changedScore, title: "Different work, same local ID")
        #expect(second.id == first.id)
        #expect(second.manifest != first.manifest)

        let session = await RecitalSession(loader: reopened, initiallyMuted: true)
        await session.select(first)?.value
        #expect(await session.requests(first))
        #expect(await !session.requests(second))
        #expect(await session.program?.entry == first)
        let firstProgramID = await session.spatialProgramID
        await session.select(second)?.value
        #expect(await session.requests(second))
        #expect(await !session.requests(first))
        #expect(await session.program?.entry == second)
        #expect(await session.program?.audioSequence.midiData != stored.audioSequence.midiData)
        #expect(await session.spatialProgramID != firstProgramID)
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
        #expect(archive.planningConfiguration.leadInSeconds == 2)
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
        let library = try paths.value.rootDirectoryURL()
        let loader = try await stageLoader(local: library)
        let base = try #require(try await loader.catalog().first)
        let archive = try await archiveFolder(base, loader: loader)
        let score = try scoreFile(in: archive)
        let song = UUID()
        let scoreHash = try await loader.scoreDigest(score)
        let relative = "RecitalVersions/" + song.uuidString.lowercased() + "/" + scoreHash + "/legacy"
        let saved = library.appending(path: relative)
        try FileManager.default.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: archive, to: saved)
        let manifestURL = saved.appending(path: "manifest.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        json["version"] = 3
        let original = try JSONSerialization.data(withJSONObject: json)
        try original.write(to: manifestURL)
        let receipt = RecitalCatalog.Entry(id: base.id, title: "Old archive", composer: "", manifest: relative + "/manifest.json")
        try JSONEncoder().encode(receipt).write(to: saved.appending(path: "version.json"))
        #expect(try await loader.importedVersions(for: song, scoreHash: scoreHash).isEmpty)
        #expect(try await loader.catalog(matching: score, songID: song) == [base])
        #expect(try Data(contentsOf: manifestURL) == original)
        let written = try await ScorePreparationService().prepareWritten(songID: song, from: score)
        #expect(!written.sourceScore.notes.isEmpty)
    }

    private func scoreFile(in folder: URL) throws -> URL {
        let data = try Data(contentsOf: folder.appending(path: "manifest.json"))
        let manifest = try JSONDecoder().decode(RecitalManifest.self, from: data)
        return folder.appending(path: manifest.score.file)
    }

    private func stageLoader(local: URL) async throws -> RecitalArchiveLoader {
        let root = local.appending(path: "test-archives", directoryHint: .isDirectory)
        try await makeStageTestCatalog(at: root)
        return RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL, localRootURL: local)
    }

    private func archiveFolder(_ entry: RecitalCatalog.Entry, loader: RecitalArchiveLoader) async throws -> URL {
        try await loader.archiveRoot(for: entry).appending(path: entry.manifest).deletingLastPathComponent()
    }

    /// Copy the frozen plan and name its archive entry separately from the musical facts.
    private func prepareArchive(_ source: URL, id: String, into root: URL) throws -> URL {
        let folder = root.appending(path: id, directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: source, to: folder)
        let manifestURL = folder.appending(path: "manifest.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["id"] = id
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)
        return folder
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
