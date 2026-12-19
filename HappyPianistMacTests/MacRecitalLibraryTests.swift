import AppKit
import Foundation
import Library
import MusicXML
import ScorePreparation
import SwiftUI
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

    @MainActor @Test func nativeLibraryWindowHasTwoPanesWithoutStartingARecital() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let library = SongLibraryServices.make { fixturePaths(paths.directory) }
        await library.viewModel.loadLibrary()
        let session = RecitalSession()
        let host = NSHostingController(rootView: RecitalResourceLibraryView(
            library: library.viewModel, resolver: library.resolver, session: session, selection: .constant(nil)
        ))
        let window = NSWindow(contentViewController: host)
        window.setContentSize(NSSize(width: 760, height: 560))
        host.view.layoutSubtreeIfNeeded()
        let split = try #require(nativeSplit(in: host.view))
        #expect(split.isVertical)
        #expect(split.arrangedSubviews.count == 2)
        #expect(split.arrangedSubviews.allSatisfy { !$0.isHidden && $0.frame.width > 0 })
        #expect(library.viewModel.entries.isEmpty)
        #expect(session.requestedArchive == nil)
        #expect(!session.isPlaying)
    }

    @MainActor private func nativeSplit(in view: NSView) -> NSSplitView? {
        (view as? NSSplitView) ?? view.subviews.lazy.compactMap { nativeSplit(in: $0) }.first
    }

    @MainActor @Test(arguments: [false, true])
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
        let library = SongLibraryServices.make { fixturePaths(paths.directory) }
        await library.viewModel.loadLibrary()
        #expect(library.viewModel.bootstrapState == .ready)
        #expect(library.viewModel.entries.isEmpty)
        await library.viewModel.importMusicXML(from: [source])
        #expect(library.viewModel.importState == .idle)
        #expect(library.viewModel.entries.count == 1)
        let stored = try #require(library.viewModel.entries.first)
        let resolved = try await library.resolver.resolve(songID: stored.id).get()
        #expect(resolved.scoreURL != source)
        #expect(try Data(contentsOf: resolved.scoreURL) == Data(contentsOf: source))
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
        #expect(try await RecitalResourceMotion.inspect(choice, using: loader) == .keysOnly)
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        await session.select(choice)?.value
        #expect(session.canPlay)
        #expect(!session.isPlaying)
        #expect(session.positionSeconds == 0)
        await session.retire()
    }

    @MainActor @Test func recitalSpeedSharesTheSourceClockWithTheKeyboard() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let fixture = try await makeRecitalArchiveFixture(fermata: true, parent: paths.directory)
        let source = fixture.directory.appending(path: "score.musicxml")
        let loader = stageLoader(local: try paths.value.rootDirectoryURL())
        let choices = try await loader.libraryChoices(for: source, songID: UUID(), title: "Speed test")
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        await session.select(try #require(choices.first))?.value
        let program = try #require(session.program)
        let note = try #require(program.performance.notes.first)
        let keys = try RecitalPianoMotion(performance: program.performance)
        let duration = session.durationSeconds
        #expect(session.playbackRate == .normal)

        @MainActor func waitUntil(_ satisfied: () -> Bool) async throws {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(4)
            while !satisfied(), clock.now < deadline {
                try await Task.sleep(for: .milliseconds(15))
            }
            try #require(satisfied())
        }

        #expect(RecitalPlaybackRate.allCases.map(\.multiplier) == [0.5, 0.7, 1.0])
        session.setPlaybackRate(.half)
        try await waitUntil { !session.isBusy }
        session.seek(to: max(0, note.time - 0.05))
        try await waitUntil { !session.isBusy }
        let origin = session.positionSeconds
        #expect(!session.isPlaying)
        session.togglePlayback()
        try await waitUntil { session.isPlaying && session.positionSeconds >= note.time + 0.04 }
        #expect(session.playbackRate == .half && session.durationSeconds == duration)
        #expect(keys.keyDepths(at: session.positionSeconds)[note.midi - 21] > 0)
        #expect(session.positionSeconds - origin < 0.20)
        let beforeSwitch = session.positionSeconds
        session.setPlaybackRate(.normal)
        try await waitUntil { !session.isBusy && session.isPlaying && session.positionSeconds >= beforeSwitch }
        #expect(session.playbackRate == .normal)
        session.togglePlayback()
        try await waitUntil { !session.isBusy && !session.isPlaying }
        let pausedAt = session.positionSeconds
        session.setPlaybackRate(.reduced)
        try await waitUntil { !session.isBusy }
        #expect(session.playbackRate == .reduced)
        try await Task.sleep(for: .milliseconds(120))
        #expect(session.positionSeconds == pausedAt)
        session.seek(to: note.release)
        try await waitUntil { !session.isBusy }
        #expect(abs(session.positionSeconds - note.release) <= 1 / 48_000.0)
        #expect(keys.keyDepths(at: session.positionSeconds)[note.midi - 21] < 0.001)
        await session.retire()
    }

    @MainActor @Test(arguments: ["version", "title", "planJSON"])
    func invalidPerformanceEnvelopeDoesNotCreateAnEdition(_ field: String) async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let fixture = try await makeRecitalArchiveFixture(parent: paths.directory)
        let score = fixture.directory.appending(path: "score.musicxml")
        let scoreBefore = try Data(contentsOf: score)
        let owner = UUID()
        let local = try paths.value.rootDirectoryURL()
        let loader = stageLoader(local: local)
        let file = try performanceFile(fixture, title: "An edition", root: paths.directory)
        var invalid = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        switch field {
        case "version": invalid[field] = 2
        case "planJSON": invalid[field] = ""
        default: invalid[field] = " "
        }
        try JSONSerialization.data(withJSONObject: invalid).write(to: file)
        await #expect(throws: RecitalArchiveError.self) {
            _ = try await loader.importVersion(from: file, for: owner, ownerScoreURL: score)
        }
        #expect(!FileManager.default.fileExists(atPath: local.appending(path: "RecitalPerformances").path))
        #expect(try Data(contentsOf: score) == scoreBefore)
    }

    @MainActor @Test func explicitStageSelectionResolvesTheRequestedOwnerAndVersionOnly() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let fixture = try await makeRecitalArchiveFixture(parent: paths.directory)
        let source = fixture.directory.appending(path: "score.musicxml")
        let owner = UUID()
        let loader = stageLoader(local: try paths.value.rootDirectoryURL())
        let a = try performanceFile(fixture, title: "Edition A", root: paths.directory)
        let editionA = try await loader.importVersion(from: a, for: owner, ownerScoreURL: source)
        let b = try performanceFile(fixture, title: "Edition B", root: paths.directory)
        let editionB = try await loader.importVersion(from: b, for: owner, ownerScoreURL: source)
        let base = try #require(try await loader.requestedArchive(for: source, songID: owner, title: "The original", archiveID: nil))
        #expect(base.title == "The original" && base.source?.performanceFile == nil)
        #expect(try await loader.requestedArchive(for: source, songID: owner, title: nil, archiveID: editionB.id) == editionB)
        await #expect(throws: RecitalArchiveError.self) {
            _ = try await loader.requestedArchive(for: source, songID: UUID(), title: nil, archiveID: editionA.id)
        }
        try await loader.deleteVersion(editionB, for: owner, ownerScoreURL: source)
        await #expect(throws: RecitalArchiveError.self) {
            _ = try await loader.requestedArchive(for: source, songID: owner, title: nil, archiveID: editionB.id)
        }
        #expect(try await loader.requestedArchive(for: source, songID: owner, title: "The original", archiveID: base.id) == base)

        // The Mac stage changes song by loading only its playable source.
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let presentation = UUID()
        session.present(presentation)
        await session.loadSource(presentation: presentation, songID: owner, title: "The original") { source }
        let deadline = ContinuousClock.now + .seconds(5)
        while session.isLoading, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(session.program?.entry == base)
        #expect(session.canPlay && !session.isPlaying)
        await session.retire()
    }

    @MainActor @Test func newSessionRestoresTheLastExactLibraryVersionWithoutPlaying() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let suite = paths.directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = try await makeRecitalArchiveFixture(parent: paths.directory)
        let library = SongLibraryServices.make { fixturePaths(paths.directory) }
        await library.viewModel.loadLibrary()
        let source = fixture.directory.appending(path: "score.musicxml")
        await library.viewModel.importMusicXML(from: [source])
        let ownerID = try #require(library.viewModel.entries.first?.id)
        let owner = try await library.resolver.resolve(songID: ownerID).get()
        let root = try paths.value.rootDirectoryURL()
        let loader = stageLoader(local: root)
        let file = try performanceFile(fixture, title: "Saved version", root: paths.directory)
        let edition = try await loader.importVersion(from: file, for: ownerID, ownerScoreURL: owner.scoreURL)
        func newSession() -> RecitalSession {
            RecitalSession(loader: stageLoader(local: root), initiallyMuted: true, defaults: defaults)
        }

        let first = newSession()
        await first.restoreLastLibrarySelection { id in
            Issue.record("A new installation must not guess a score")
            return try await library.resolver.resolve(songID: id).get()
        }
        #expect(!first.hasSelection)
        await first.select(edition)?.value
        #expect(first.program?.entry == edition)
        #expect(defaults.data(forKey: "recital.lastLibrarySelection") != nil)
        await first.retire()

        let second = newSession()
        let choices = try await second.loader.libraryChoices(for: owner.scoreURL, songID: ownerID,
                                                             title: owner.entry.resourceTitle)
        #expect(second.lastLibrarySelection?.matching(in: choices) == edition)
        await second.restoreLastLibrarySelection { try await library.resolver.resolve(songID: $0).get() }
        #expect(second.program?.entry == edition)
        #expect(!second.isPlaying && second.positionSeconds == 0)
        await second.retire()

        let interrupted = newSession()
        let base = try #require(choices.first)
        await interrupted.restoreLastLibrarySelection { id in
            // The user may choose a different version while the saved owner is resolving.
            await interrupted.select(base)?.value
            return try await library.resolver.resolve(songID: id).get()
        }
        #expect(interrupted.program?.entry == base && !interrupted.isPlaying)
        await interrupted.select(edition)?.value
        await interrupted.retire()

        // The same owner can fall back to plain score without a different version or track.
        let versionPath = try #require(edition.source?.performanceFile)
        let versionURL = root.appending(path: versionPath)
        let validBytes = try Data(contentsOf: versionURL)
        let changedTitle = try #require(String(data: validBytes, encoding: .utf8))
            .replacingOccurrences(of: "Saved version", with: "Bad version")
        try Data(changedTitle.utf8).write(to: versionURL)
        let invalidArt = newSession()
        await invalidArt.restoreLastLibrarySelection { try await library.resolver.resolve(songID: $0).get() }
        #expect(invalidArt.program?.entry.source?.songID == ownerID)
        #expect(invalidArt.program?.entry.source?.performanceFile == nil)
        #expect(!invalidArt.isPlaying && invalidArt.errorMessage == nil)
        await invalidArt.retire()

        await library.viewModel.deleteEntry(entryID: ownerID)
        let missing = newSession()
        await missing.restoreLastLibrarySelection { try await library.resolver.resolve(songID: $0).get() }
        #expect(!missing.hasSelection && !missing.isPlaying)
        await missing.retire()
    }

    @MainActor @Test func replacingThenDeletingOneScoreLeavesTheOtherScoreIntactAfterRestart() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let original = try await makeRecitalArchiveFixture(parent: paths.directory)
        let alternate = try await makeRecitalArchiveFixture(alternate: true, parent: paths.directory)
        let firstSource = original.directory.appending(path: "score.musicxml")
        let otherSource = alternate.directory.appending(path: "Other.musicxml")
        try FileManager.default.copyItem(at: firstSource, to: otherSource)
        let replacement = alternate.directory.appending(path: "score.musicxml")
        let library = SongLibraryServices.make { fixturePaths(paths.directory) }
        await library.viewModel.loadLibrary()
        await library.viewModel.importMusicXML(from: [firstSource, otherSource])
        let first = try #require(library.viewModel.entries.first { $0.displayName == "score" })
        let other = try #require(library.viewModel.entries.first { $0.displayName == "Other" })
        let storedOriginal = try await library.resolver.resolve(songID: first.id).get()

        await library.viewModel.importMusicXML(from: [replacement])
        guard case let .awaitingConfirmation(pending, _, _) = library.viewModel.importState else {
            Issue.record("Same-name import must await confirmation")
            return
        }
        await library.viewModel.cancelPendingImport(operationID: pending.id)
        #expect(library.viewModel.entries.contains(first))
        #expect(try Data(contentsOf: storedOriginal.scoreURL) == Data(contentsOf: firstSource))

        await library.viewModel.importMusicXML(from: [replacement])
        guard case let .awaitingConfirmation(confirmed, _, _) = library.viewModel.importState else {
            Issue.record("Same-name import must still await confirmation after cancelling")
            return
        }
        await library.viewModel.confirmPendingImport(operationID: confirmed.id)
        let updated = try #require(library.viewModel.entries.first { $0.id == first.id })
        #expect(updated.scoreFileVersionID != first.scoreFileVersionID)
        #expect(updated.displayName == first.displayName)
        #expect(try Data(contentsOf: storedOriginal.scoreURL) == Data(contentsOf: replacement))

        await library.viewModel.deleteEntry(entryID: first.id)
        #expect(library.viewModel.errorMessage == nil)
        #expect(!FileManager.default.fileExists(atPath: storedOriginal.scoreURL.path))
        let reopened = SongLibraryServices.make { fixturePaths(paths.directory) }
        await reopened.viewModel.loadLibrary()
        #expect(reopened.viewModel.entries.map(\.id) == [other.id])
        #expect(reopened.viewModel.entries.first?.scoreFileVersionID == other.scoreFileVersionID)
        let survivingFile = try await reopened.resolver.resolve(songID: other.id).get().scoreURL
        #expect(try Data(contentsOf: survivingFile) == Data(contentsOf: otherSource))
        #expect(FileManager.default.fileExists(atPath: replacement.path))
    }

    @Test func browsingFiltersTitlesWithoutChangingTheSelectedScoreIdentity() {
        let first = SongLibraryEntry(id: UUID(), displayName: "Petzold_Menuet", musicXMLFileName: "first.musicxml",
            scoreFileVersionID: UUID(), importedAt: .distantPast)
        let namesake = SongLibraryEntry(id: UUID(), displayName: first.displayName, musicXMLFileName: "second.musicxml",
            scoreFileVersionID: UUID(), importedAt: .distantPast)
        let other = SongLibraryEntry(id: UUID(), displayName: "李斯特", musicXMLFileName: "third.mxl",
            scoreFileVersionID: UUID(), importedAt: .distantPast)
        let entries = [first, namesake, other]

        let match = SongLibraryBrowseState(entries: entries, search: " \n PETZOLD Menuet \t", selection: namesake.id)
        #expect(match.visibleEntries == [first, namesake])
        #expect(match.selectedEntry == namesake)
        let hidden = SongLibraryBrowseState(entries: entries, search: "李斯", selection: namesake.id)
        #expect(hidden.visibleEntries == [other])
        #expect(hidden.selection == namesake.id)
        #expect(hidden.selectedEntry == nil)
        let absent = SongLibraryBrowseState(entries: entries, search: "No match", selection: namesake.id)
        #expect(absent.visibleEntries.isEmpty)
        #expect(absent.selectedEntry == nil)
        let cleared = SongLibraryBrowseState(entries: entries, search: " \n", selection: hidden.selection)
        #expect(cleared.visibleEntries == entries)
        #expect(cleared.selectedEntry == namesake)
        let deleted = SongLibraryBrowseState(entries: [first, other], search: "", selection: namesake.id)
        #expect(deleted.selection == nil)
        #expect(deleted.selectedEntry == nil)
        let empty = SongLibraryBrowseState(entries: [], search: "", selection: nil)
        #expect(empty.visibleEntries.isEmpty)
        #expect(empty.selection == nil)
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

    @Test func deletingOneVersionPreservesTheScoreOtherVersionsAndAnotherSongsCopy() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let local = try paths.value.rootDirectoryURL()
        let loader = stageLoader(local: local)
        let archive = try await makeRecitalArchiveFixture(parent: paths.directory)
        let score = archive.directory.appending(path: "score.musicxml")
        let originalScore = try Data(contentsOf: score)
        let source = try performanceFile(archive, title: "One", root: paths.directory)
        let remainingSource = try performanceFile(archive, title: "Two", root: paths.directory)
        let songID = UUID()
        let otherSongID = UUID()
        let removed = try await loader.importVersion(from: source, for: songID, ownerScoreURL: score)
        let remaining = try await loader.importVersion(from: remainingSource, for: songID, ownerScoreURL: score)
        let otherCopy = try await loader.importVersion(from: source, for: otherSongID, ownerScoreURL: score)
        #expect(otherCopy.id == removed.id)

        let choices = try await loader.libraryChoices(for: score, songID: songID, title: "Score")
        let base = try #require(choices.first)
        await #expect(throws: RecitalArchiveError.invalidCatalog) {
            try await loader.deleteVersion(base, for: songID, ownerScoreURL: score)
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            try await loader.deleteVersion(removed, for: otherSongID, ownerScoreURL: score)
        }

        let relative = try #require(removed.source?.performanceFile)
        try await loader.deleteVersion(removed, for: songID, ownerScoreURL: score)
        #expect(!FileManager.default.fileExists(atPath: local.appending(path: relative).path))
        #expect(try Data(contentsOf: score) == originalScore)
        #expect(FileManager.default.fileExists(atPath: source.path))

        let reopened = stageLoader(local: local)
        #expect(try await reopened.libraryChoices(for: score, songID: songID, title: "Score") == [base, remaining])
        #expect(try await reopened.libraryChoices(for: score, songID: otherSongID, title: "Other copy").last == otherCopy)
        #expect(try await reopened.load(base).planHash == nil)
        #expect(try await reopened.load(remaining).planHash != nil)
        #expect(try await reopened.load(otherCopy).planHash != nil)
    }

    @Test func versionDeletionRejectsAChangedScoreAnAliasedVersionAndADirectory() async throws {
        let paths = try isolatedPaths()
        defer { try? FileManager.default.removeItem(at: paths.directory) }
        let local = try paths.value.rootDirectoryURL()
        let loader = stageLoader(local: local)
        let archive = try await makeRecitalArchiveFixture(parent: paths.directory)
        let score = archive.directory.appending(path: "score.musicxml")
        let original = try Data(contentsOf: score)
        let source = try performanceFile(archive, title: "Version", root: paths.directory)
        let songID = UUID()
        let version = try await loader.importVersion(from: source, for: songID, ownerScoreURL: score)
        let relative = try #require(version.source?.performanceFile)
        let stored = local.appending(path: relative)
        try (original + Data("\n".utf8)).write(to: score)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            try await loader.deleteVersion(version, for: songID, ownerScoreURL: score)
        }
        #expect(try Data(contentsOf: stored) == Data(contentsOf: source))

        try original.write(to: score)
        let otherVersion = try await loader.importVersion(from: source, for: UUID(), ownerScoreURL: score)
        let otherRelative = try #require(otherVersion.source?.performanceFile)
        let other = local.appending(path: otherRelative)
        let files = FileManager.default
        try files.removeItem(at: stored)
        try files.createSymbolicLink(at: stored, withDestinationURL: other)
        await #expect(throws: RecitalArchiveError.unsafePath) {
            try await loader.deleteVersion(version, for: songID, ownerScoreURL: score)
        }
        #expect(try Data(contentsOf: other) == Data(contentsOf: source))

        try files.removeItem(at: stored)
        try files.createDirectory(at: stored, withIntermediateDirectories: false)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            try await loader.deleteVersion(version, for: songID, ownerScoreURL: score)
        }
        #expect(try files.attributesOfItem(atPath: stored.path)[.type] as? FileAttributeType == .typeDirectory)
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

    private func fixturePaths(_ directory: URL) -> sending SongLibraryPaths {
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
