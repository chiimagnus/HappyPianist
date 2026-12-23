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
        let suite = "recital-window-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = SongLibraryViewModel(defaults: defaults)
        await library.loadLibrary()
        let session = RecitalSession()
        let host = NSHostingController(rootView: RecitalResourceLibraryView(
            library: library, session: session, selection: .constant(nil)
        ))
        let window = NSWindow(contentViewController: host)
        window.setContentSize(NSSize(width: 760, height: 560))
        host.view.layoutSubtreeIfNeeded()
        let split = try #require(nativeSplit(in: host.view))
        #expect(split.isVertical)
        #expect(split.arrangedSubviews.count == 2)
        #expect(split.arrangedSubviews.allSatisfy { !$0.isHidden && $0.frame.width > 0 })
        #expect(library.entries.isEmpty)
        #expect(session.requestedArchive == nil)
        #expect(!session.isPlaying)
    }

    @MainActor @Test func failedColdRestoreAndReselectionDoNotEraseTheRememberedLink() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "recital.linkedFolderBookmark"
        let unavailableBookmark = Data("invalid bookmark for an isolated test".utf8)
        defaults.set(unavailableBookmark, forKey: key)
        defaults.set(true, forKey: "fixtureUnrelatedPreference")

        let first = SongLibraryViewModel(defaults: defaults)
        await first.loadLibrary()
        #expect(first.hasLinkedFolder && first.entries.isEmpty && first.errorMessage != nil)
        #expect(defaults.data(forKey: key) == unavailableBookmark)

        await first.connect(to: directory.appending(path: "missing"))
        #expect(first.hasLinkedFolder && first.entries.isEmpty && first.errorMessage != nil)
        #expect(defaults.data(forKey: key) == unavailableBookmark)

        let reopened = SongLibraryViewModel(defaults: defaults)
        await reopened.loadLibrary()
        #expect(reopened.hasLinkedFolder && reopened.errorMessage != nil)
        reopened.disconnect()
        #expect(!reopened.hasLinkedFolder && reopened.errorMessage == nil)
        #expect(defaults.data(forKey: key) == nil)
        #expect(defaults.bool(forKey: "fixtureUnrelatedPreference"))
    }

    @MainActor private func nativeSplit(in view: NSView) -> NSSplitView? {
        (view as? NSSplitView) ?? view.subviews.lazy.compactMap { nativeSplit(in: $0) }.first
    }

    @MainActor @Test(arguments: [false, true])
    func linkedScorePlaysMusicAndKeysWithoutWritingACopy(_ compressed: Bool) async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try await makeRecitalArchiveFixture(fermata: true, withPedal: true, parent: directory)
        let source: URL
        if compressed {
            source = fixture.directory.appending(path: "score.mxl")
            let xml = try #require(fixture.prepared.scoreContext.sourceScore.source)
            try MXLWriter().encode(xml).write(to: source)
        } else {
            source = fixture.directory.appending(path: "score.musicxml")
        }

        let sourceBytes = try Data(contentsOf: source)
        let files = try FileManager.default.subpathsOfDirectory(atPath: directory.path).sorted()
        let loader = stageLoader()
        let owner = ResolvedSongLibraryEntry(
            entry: SongLibraryEntry(id: UUID(), displayName: "Linked"), scoreURL: source)
        let choices = try await loader.libraryChoices(for: owner.scoreURL, songID: owner.entry.id, title: "Linked")
        let choice = try #require(choices.first)
        #expect(choices.count == 1)
        #expect(choice.source?.scoreURL == source)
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
        #expect(!program.hasPerformerMotion)
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let presentation = UUID()
        session.present(presentation)
        await session.loadLibrarySource(presentation: presentation) { owner }
        try await waitForPreparation(of: session)
        #expect(session.canPlay && !session.isPlaying && session.positionSeconds == 0)
        await session.retire()

        #expect(try Data(contentsOf: source) == sourceBytes)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: directory.path).sorted() == files)
    }

    @MainActor @Test func arrowsBelongToTheFocusedStageInsteadOfTheWindow() throws {
        let rig = RecitalCameraRig()
        var jumps: [Double] = []
        let input = RecitalCameraInputView(rig: rig, viewpoint: .audience, togglePlayback: {},
                                           seekPlayback: { jumps.append($0) })
        let nativeControl = StageKeyRecorder()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        try #require(window.contentView).addSubview(input)
        try #require(window.contentView).addSubview(nativeControl)
        func key(_ text: String, code: UInt16, type: NSEvent.EventType = .keyDown,
                 flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                isARepeat: repeatKey, keyCode: code))
        }

        try #require(window.makeFirstResponder(input))
        window.sendEvent(try key("\u{f702}", code: 123))
        window.sendEvent(try key("\u{f703}", code: 124))
        #expect(jumps == [-5, 5] && rig.flight.held.isEmpty)
        #expect(!input.handleKey(try key("\u{f700}", code: 126)))
        #expect(!input.handleKey(try key("\u{f701}", code: 125)))
        #expect(!input.handleKey(try key("\u{f703}", code: 124, flags: .command)))
        #expect(!input.handleKey(try key("\u{f703}", code: 124, flags: .shift)))
        window.sendEvent(try key("\u{f703}", code: 124, repeatKey: true))
        #expect(jumps == [-5, 5])

        window.sendEvent(try key("w", code: 13))
        #expect(rig.flight.held[13] == .forward)
        window.sendEvent(try key("w", code: 13, type: .keyUp))
        #expect(rig.flight.held.isEmpty)
        try #require(window.makeFirstResponder(nativeControl))
        window.sendEvent(try key("\u{f703}", code: 124))
        #expect(nativeControl.lastKey == .rightArrow)
        #expect(jumps == [-5, 5])
    }

    @MainActor @Test func recitalSpeedSharesTheSourceClockWithTheKeyboard() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try await makeRecitalArchiveFixture(fermata: true, parent: directory)
        let source = fixture.directory.appending(path: "score.musicxml")
        let loader = stageLoader()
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

    @Test(arguments: ["version", "planJSON"])
    func invalidPerformanceEnvelopeDoesNotBecomeAnEdition(_ field: String) async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try await makeRecitalArchiveFixture(parent: directory)
        let score = fixture.directory.appending(path: "score.musicxml")
        let file = try performanceFile(fixture, title: "An edition", root: fixture.directory)
        var invalid = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        switch field {
        case "version": invalid[field] = 2
        default: invalid[field] = ""
        }
        try JSONSerialization.data(withJSONObject: invalid).write(to: file)
        let choices = try await stageLoader().libraryChoices(for: score, songID: UUID(), title: "Original")
        #expect(choices.count == 1 && choices.first?.source?.performanceFile == nil)
    }

    @MainActor @Test func explicitStageSelectionResolvesTheRequestedOwnerAndVersionOnly() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try await makeRecitalArchiveFixture(parent: directory)
        let alternate = try await makeRecitalArchiveFixture(alternate: true, parent: directory)
        let source = fixture.directory.appending(path: "score.musicxml")
        let owner = ResolvedSongLibraryEntry(
            entry: SongLibraryEntry(id: UUID(), displayName: "The original"), scoreURL: source)
        let loader = stageLoader()
        _ = try performanceFile(fixture, title: "Edition A", root: fixture.directory)
        let b = try performanceFile(fixture, title: "Edition B", root: fixture.directory)
        let choices = try await loader.libraryChoices(for: source, songID: owner.entry.id, title: owner.entry.displayName)
        let editionB = try #require(choices.first(where: { $0.source?.performanceFile == b }))
        let base = try #require(choices.first)
        #expect(base.title == owner.entry.displayName && base.source?.performanceFile == nil)
        let foreignScore = alternate.directory.appending(path: "score.musicxml")
        let wrongOwner = ResolvedSongLibraryEntry(
            entry: SongLibraryEntry(id: UUID(), displayName: "Namesake"), scoreURL: foreignScore)
        let movedOwner = ResolvedSongLibraryEntry(entry: owner.entry, scoreURL: foreignScore)
        try FileManager.default.copyItem(at: b, to: alternate.directory.appending(path: b.lastPathComponent))

        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let presentation = UUID()
        session.present(presentation)
        await session.loadLibrarySource(presentation: presentation, selection: editionB) { owner }
        try await waitForPreparation(of: session)
        #expect(session.program?.entry == editionB && session.canPlay)

        for wrong in [wrongOwner, movedOwner] {
            await session.loadLibrarySource(presentation: presentation, selection: editionB) { wrong }
            try await waitForPreparation(of: session)
            #expect(session.program == nil && !session.canPlay && session.errorMessage != nil)
        }

        // A deleted version cannot silently fall back to a live alternative or to the bare score.
        try FileManager.default.removeItem(at: b)
        await session.loadLibrarySource(presentation: presentation, selection: editionB) { owner }
        try await waitForPreparation(of: session)
        #expect(session.program == nil && !session.canPlay && session.errorMessage != nil)

        await session.loadLibrarySource(presentation: presentation) { owner }
        try await waitForPreparation(of: session)
        #expect(session.program?.entry == base)
        #expect(session.canPlay && !session.isPlaying)
        await session.retire()
    }

    @MainActor @Test func closedLibraryPresentationCannotReviveAfterLateResolution() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try await makeRecitalArchiveFixture(parent: directory)
        let owner = ResolvedSongLibraryEntry(entry: SongLibraryEntry(id: UUID(), displayName: "Linked"),
            scoreURL: fixture.directory.appending(path: "score.musicxml"))
        let session = RecitalSession(loader: stageLoader(), initiallyMuted: true)
        let old = UUID(), replacement = UUID()
        let gate = LibraryResolutionGate()
        session.prepareSelection(presentation: old)
        let stale = Task {
            await session.loadLibrarySource(presentation: old) {
                await gate.hold()
                return owner
            }
        }
        defer { gate.release(); stale.cancel() }

        let deadline = ContinuousClock.now + .seconds(5)
        while !gate.entered, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(gate.entered)
        try #require(await session.close(presentation: old))
        #expect(session.requestedArchive == nil && session.program == nil && !session.isLoading)

        session.prepareSelection(presentation: replacement)
        await session.loadLibrarySource(presentation: replacement) { owner }
        try await waitForPreparation(of: session)
        let live = try #require(session.program?.entry)
        let programID = session.spatialProgramID

        gate.release()
        await stale.value
        #expect(session.presentationID == replacement && session.spatialProgramID == programID)
        #expect(session.program?.entry == live && session.requests(live) && session.canPlay)
        #expect(!session.isPlaying && session.errorMessage == nil)
        await session.retire()
    }

    @MainActor @Test func newSessionRestoresTheLastExactLibraryVersionWithoutPlaying() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = try await makeRecitalArchiveFixture(parent: directory)
        let source = fixture.directory.appending(path: "score.musicxml")
        let owner = ResolvedSongLibraryEntry(
            entry: SongLibraryEntry(id: UUID(), displayName: "The original"), scoreURL: source)
        let ownerID = owner.entry.id
        let file = try performanceFile(fixture, title: "Saved version", root: fixture.directory)
        let choices = try await stageLoader().libraryChoices(for: source, songID: ownerID, title: owner.entry.resourceTitle)
        let edition = try #require(choices.first(where: { $0.source?.performanceFile == file }))
        func newSession() -> RecitalSession {
            RecitalSession(loader: stageLoader(), initiallyMuted: true, defaults: defaults)
        }

        let first = newSession()
        await first.restoreLastLibrarySelection { _ in
            Issue.record("A new installation must not guess a score")
            return owner
        }
        #expect(!first.hasSelection)
        await first.select(edition)?.value
        #expect(first.program?.entry == edition)
        #expect(defaults.data(forKey: "recital.lastLibrarySelection") != nil)
        await first.retire()

        let second = newSession()
        #expect(second.lastLibrarySelection?.matching(in: choices) == edition)
        await second.restoreLastLibrarySelection { _ in owner }
        #expect(second.program?.entry == edition)
        #expect(!second.isPlaying && second.positionSeconds == 0)
        await second.retire()

        let interrupted = newSession()
        let base = try #require(choices.first)
        await interrupted.restoreLastLibrarySelection { _ in
            // The user may explicitly select a different version while the owner is resolving.
            await interrupted.select(base)?.value
            return owner
        }
        #expect(interrupted.program?.entry == base && !interrupted.isPlaying)
        await interrupted.select(edition)?.value
        await interrupted.retire()

        // A changed edition must neither interrupt bare score playback nor select another version.
        let validBytes = try Data(contentsOf: file)
        let changedTitle = try #require(String(data: validBytes, encoding: .utf8))
            .replacingOccurrences(of: "Saved version", with: "Bad version")
        try Data(changedTitle.utf8).write(to: file)
        let invalidArt = newSession()
        await invalidArt.restoreLastLibrarySelection { _ in owner }
        #expect(invalidArt.program?.entry.source?.songID == ownerID)
        #expect(invalidArt.program?.entry.source?.performanceFile == nil)
        #expect(!invalidArt.isPlaying && invalidArt.errorMessage == nil)
        await invalidArt.retire()

        let missing = newSession()
        await missing.restoreLastLibrarySelection { _ in throw SongLibraryEntryResolutionError.scoreFileNotFound }
        #expect(!missing.hasSelection && !missing.isPlaying)
        await missing.retire()
    }

    @MainActor @Test func renamedVersionUsesItsFileNameAndRestoresItsExactBytes() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = try await makeRecitalArchiveFixture(parent: directory)
        let source = fixture.directory.appending(path: "score.musicxml")
        let id = UUID()
        let original = try performanceFile(fixture, title: "包内旧曲名 · 旧版", root: fixture.directory)
        let loader = stageLoader()
        let choices = try await loader.libraryChoices(for: source, songID: id, title: "曲谱")
        let edition = try #require(choices.first { $0.source?.performanceFile == original })
        let session = RecitalSession(loader: loader, initiallyMuted: true, defaults: defaults)
        await session.select(edition)?.value
        try #require(session.program?.entry.id == edition.id)
        await session.retire()

        let filename = "双手_对照 · A.2"
        let renamed = fixture.directory.appending(path: filename + ".hpperformance")
        let renumbered = fixture.directory.appending(path: "曲谱 · 原始版.musicxml")
        try FileManager.default.moveItem(at: original, to: renamed)
        try FileManager.default.moveItem(at: source, to: renumbered)

        // Put a different valid file at the stale hint to test that it never steals the restored choice.
        var decoy = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: renamed)) as? [String: Any])
        decoy["title"] = "其他版本"
        try JSONSerialization.data(withJSONObject: decoy, options: [.sortedKeys]).write(to: original)
        let restarted = RecitalSession(loader: stageLoader(), initiallyMuted: true, defaults: defaults)
        await restarted.restoreLastLibrarySelection { requested in
            #expect(requested == id)
            return ResolvedSongLibraryEntry(
                entry: SongLibraryEntry(id: id, displayName: "曲谱 · 原始版"), scoreURL: renumbered)
        }
        let restored = try #require(restarted.program?.entry)
        #expect(restored.id == edition.id)
        #expect(restored.source?.performanceFile == renamed)
        #expect(restored.title == filename)
        #expect(!restarted.isPlaying)
        await restarted.retire()
    }

    @Test func samePerformanceFileNameUnderDifferentScoresLoadsItsOwnPlan() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let one = try await makeRecitalArchiveFixture(parent: directory)
        let two = try await makeRecitalArchiveFixture(alternate: true, parent: directory)
        let loader = stageLoader()
        var hashes = Set<String>()
        for fixture in [one, two] {
            let score = fixture.directory.appending(path: "score.musicxml")
            let source = try performanceFile(fixture, title: "不应出现在曲库的标题", root: fixture.directory)
            let renamed = fixture.directory.appending(path: "林秋双手 · 对照.hpperformance")
            try FileManager.default.moveItem(at: source, to: renamed)
            // A package's optional display metadata does not participate in identity or presentation.
            var envelope = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: renamed)) as? [String: Any])
            envelope["title"] = hashes.isEmpty ? nil : 42
            try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys]).write(to: renamed)
            let choices = try await loader.libraryChoices(for: score, songID: UUID(), title: "谱")
            let choice = try #require(choices.first { $0.source?.performanceFile != nil })
            #expect(choice.title == "林秋双手 · 对照")
            #expect(choice.source?.performanceFile == renamed)
            let loaded = try await loader.load(choice)
            #expect(loaded.entry.title == choice.title)
            #expect(loaded.scoreHash == RecitalStageResources.digest(try Data(contentsOf: score)))
            hashes.insert(loaded.scoreHash)
        }
        #expect(hashes.count == 2)
    }

    @Test func browsingFiltersTitlesWithoutChangingTheSelectedScoreIdentity() {
        let first = SongLibraryEntry(id: UUID(), displayName: "Petzold_Menuet")
        let namesake = SongLibraryEntry(id: UUID(), displayName: first.displayName)
        let other = SongLibraryEntry(id: UUID(), displayName: "李斯特")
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

    @Test func scoreBytesMatchNamedEditionsButNotAnotherScoresPerformance() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = try await makeRecitalArchiveFixture(parent: directory)
        let variant = try await makeRecitalArchiveFixture(leadInSeconds: 2, parent: directory)
        let other = try await makeRecitalArchiveFixture(alternate: true, parent: directory)
        let score = base.directory.appending(path: "score.musicxml")
        let identicalName = other.directory.appending(path: score.lastPathComponent)
        let firstFile = try performanceFile(base, title: "Original", root: base.directory, fileName: "Original")
        let secondFile = try performanceFile(variant, title: "Prepare one second longer", root: base.directory,
                                             fileName: "Prepare one second longer")
        let unrelated = try performanceFile(other, title: "Wrong score", root: base.directory)
        let sameNameElsewhere = base.directory.appending(path: "similarly-named-score.hpperformance")
        try FileManager.default.copyItem(at: firstFile, to: sameNameElsewhere)
        try FileManager.default.copyItem(at: firstFile, to: other.directory.appending(path: firstFile.lastPathComponent))
        let symlink = base.directory.appending(path: "symlink.hpperformance")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: secondFile)

        let book = UUID()
        let reopened = stageLoader()
        let versions = try await reopened.libraryChoices(for: score, songID: book, title: "Original score")
        let first = try #require(versions.first(where: { $0.title == "Original" }))
        let second = try #require(versions.first(where: { $0.title == "Prepare one second longer" }))
        #expect(versions.count == 3)
        let versionFiles = Set(versions.compactMap { $0.source?.performanceFile })
        #expect(versionFiles.isDisjoint(with: [unrelated, symlink]))
        #expect(try await reopened.libraryChoices(for: identicalName, songID: UUID(), title: "Namesake").count == 1)

        let original = try await reopened.load(first)
        let changed = try await reopened.load(second)
        #expect(original.planHash != changed.planHash)
        #expect(original.scoreHash == changed.scoreHash)
        #expect(original.performance.notes.map(\.midi) == changed.performance.notes.map(\.midi))
        #expect(original.duration + 1 == changed.duration)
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

    @Test func sameScoreVersionsBelongToTheirPhysicalModelsNotTheirNames() async throws {
        let directory = try isolatedDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try await makeRecitalArchiveFixture(parent: directory)
        let score = fixture.directory.appending(path: "score.musicxml")
        let sharedFile = try performanceFile(fixture, title: "Shared timing", root: fixture.directory,
                                             fileName: "Shared timing")
        let header = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: sharedFile)) as? [String: Any])
        let scoreHash = RecitalStageResources.digest(try Data(contentsOf: score))
        let plan = try #require(header["planJSON"] as? String)
        let planHash = RecitalStageResources.digest(Data(plan.utf8))
        let fullBody = "full:rig:bench-v1:0:0"
        let hands = "hands:rig"
        let foreignScore = String(repeating: "a", count: 64)
        for (title, identity, scoreIdentity) in [
            ("Looks like hands", fullBody, scoreHash),
            ("Looks like full body", hands, scoreHash),
            ("Wrong score", hands, foreignScore),
            ("Missing identity", "", scoreHash)
        ] {
            var envelope = header
            envelope["title"] = title
            envelope["motion"] = ["identities": [
                "score": scoreIdentity, "plan": planHash, "physicalConfiguration": identity
            ]]
            try JSONSerialization.data(withJSONObject: envelope).write(to:
                fixture.directory.appending(path: title + ".hpperformance"))
        }
        let loader = stageLoader()
        let song = UUID()
        let versions = try await loader.libraryChoices(for: score, songID: song, title: "Score")
        #expect(versions.count == 4)
        #expect(Set(versions.filter { $0.isAvailable(forModel: fullBody) }.map(\.title))
                == ["Score", "Shared timing", "Looks like hands"])
        #expect(Set(versions.filter { $0.isAvailable(forModel: hands) }.map(\.title))
                == ["Score", "Shared timing", "Looks like full body"])
        #expect(Set(versions.filter { $0.isAvailable(forModel: "changed-rig") }.map(\.title))
                == ["Score", "Shared timing"])
        let fullBodyVersion = try #require(versions.first { $0.source?.motionPhysicalIdentity == fullBody })
        let fullBodyRestore = try await loader.preferredLibraryChoice(for: score, songID: song, title: "Score",
            archiveID: fullBodyVersion.id)
        #expect(fullBodyRestore.preferred == fullBodyVersion)
        #expect(fullBodyRestore.preferred?.isAvailable(forModel: hands) == false)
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

    private func stageLoader() -> RecitalArchiveLoader {
        RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
    }

    @MainActor private func waitForPreparation(of session: RecitalSession) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while session.isLoading || session.isBusy, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(!session.isLoading && !session.isBusy)
    }

    private func performanceFile(_ fixture: RecitalArchiveFixture, title: String, root: URL,
                                 fileName: String? = nil) throws -> URL {
        let bytes = try String(contentsOf: fixture.directory.appending(path: "plan.json"), encoding: .utf8)
        let file = root.appending(path: (fileName ?? UUID().uuidString) + ".hpperformance")
        try JSONSerialization.data(withJSONObject: ["version": 1, "title": title, "planJSON": bytes],
            options: [.sortedKeys]).write(to: file)
        return file
    }

    private func isolatedDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

@MainActor
private final class LibraryResolutionGate {
    private var blocked: CheckedContinuation<Void, Never>?
    private var released = false
    private(set) var entered = false

    func hold() async {
        entered = true
        guard !released else { return }
        await withCheckedContinuation { blocked = $0 }
    }

    func release() {
        released = true
        blocked?.resume()
        blocked = nil
    }
}

@MainActor
private final class StageKeyRecorder: NSView {
    private(set) var lastKey: NSEvent.SpecialKey?
    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        lastKey = event.specialKey
    }
}
