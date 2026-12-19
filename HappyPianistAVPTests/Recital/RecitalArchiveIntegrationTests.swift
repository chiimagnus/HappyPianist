import AVFAudio
import CryptoKit
import MusicCore
import ScorePerformance
import Foundation
import Library
import MusicXML
@testable import PianoNotation
import PianoPerformance
import ScorePreparation
import Testing
@testable import HappyPianistAVP

struct RecitalArchiveIntegrationTests {
    @Test func archiveWithoutSpatialManifestLeavesMusicPlanUnchanged() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let program = try await fixture.loader.load(fixture.entry)
        #expect(program.spatial == nil)
        #expect(program.scorePaper == nil)
        #expect(!program.audioSequence.midiData.isEmpty)
        #expect(program.duration == program.performance.duration)
        #expect(!program.notationIntervals.isEmpty)
    }

    @Test func undeclaredHistoricalMotionCannotEnableSpatialPlayback() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        try Data("{}".utf8).write(to: fixture.directory.appendingPathComponent("R1ResearchMotion.json"))

        let program = try await fixture.loader.load(fixture.entry)
        #expect(program.spatial == nil)
        #expect(!program.audioSequence.midiData.isEmpty)
    }

    @MainActor @Test func sessionCloseReleasesPlayingAndPendingSelections() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(
            loader: fixture.loader, initiallyMuted: true
        )
        session.select(fixture.entry)
        let clock = ContinuousClock()
        let loadDeadline = clock.now.advanced(by: .seconds(5))
        while session.isBusy, clock.now < loadDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(session.canPlay, Comment(rawValue: session.errorMessage ?? "Archive load did not finish"))
        #expect(!session.isPlaying)
        #expect(session.positionSeconds == 0)
        #expect(session.durationSeconds > 4)
        session.togglePlayback()
        let playDeadline = clock.now.advanced(by: .seconds(5))
        while session.isBusy, clock.now < playDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(session.isPlaying)
        async let firstClose: Void = session.close()
        async let secondClose: Void = session.close()
        _ = await (firstClose, secondClose)
        #expect(session.program == nil)
        #expect(!session.isPlaying)
        #expect(!session.isBusy)
        #expect(session.positionSeconds == 0)
        session.select(fixture.entry)
        await session.close()
        #expect(session.program == nil)
        #expect(session.requestedArchive == nil)
        #expect(!session.isLoading)
        #expect(!session.isPlaying)
        #expect(!session.isBusy)
    }

    @MainActor @Test func interruptedSessionCanResumeWithoutReloadingItsProgram() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader, initiallyMuted: true)
        do {
            session.present(UUID())
            session.select(fixture.entry)
            try await waitForRecitalState { session.canPlay }
            session.spatialState = .open
            let programID = session.spatialProgramID
            session.seek(to: 1)
            try await waitForRecitalState { !session.isBusy && session.positionSeconds >= 1 }
            session.togglePlayback()
            try await waitForRecitalState { session.isPlaying && session.positionSeconds > 1.1 }
            // The SDK observer path is real; this notification does not simulate
            // a physical route change or prove that the system delivers it.
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
                userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
            try await waitForRecitalState { !session.isPlaying && session.errorMessage != nil }
            let pausedPosition = session.positionSeconds
            #expect(pausedPosition > 1)
            #expect(session.canPlay && !session.requiresReloadAfterError)
            #expect(session.spatialProgramID == programID)
            session.togglePlayback()
            try await waitForRecitalState { session.isPlaying && session.positionSeconds > pausedPosition }
            #expect(session.errorMessage == nil && !session.requiresReloadAfterError)
            #expect(session.spatialProgramID == programID)
            await session.close()
        } catch {
            await session.close()
            throw error
        }
    }

    @Test func libraryRecitalMatchesActualScoreBytesNotFilename() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let score = fixture.directory.appendingPathComponent("score.musicxml")
        let renamed = fixture.directory.appendingPathComponent("renamed.musicxml")
        let bytes = try Data(contentsOf: score)
        try bytes.write(to: renamed)
        #expect(try await fixture.loader.catalog(matching: renamed) == [fixture.entry])
        try (bytes + Data(" ".utf8)).write(to: renamed)
        #expect(try await fixture.loader.catalog(matching: renamed).isEmpty)
    }

    @MainActor @Test func replacingLibraryRequestClearsPreviousProgramAndIgnoresStaleClose() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader)
        let graph = makeRecitalGraph(session: session)
        graph.requestLibrarySong(songID: UUID(), title: "First")
        let first = try #require(graph.libraryRequest)
        session.select(fixture.entry)
        let deadline = ContinuousClock().now.advanced(by: .seconds(5))
        while session.isBusy, ContinuousClock().now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(session.program != nil)
        graph.requestLibrarySong(songID: UUID(), title: "Second")
        let second = try #require(graph.libraryRequest)
        #expect(first.id != second.id)
        #expect(session.program == nil)
        #expect(session.requestedArchive == nil)
        #expect(!session.canPlay)
        #expect(session.isLoading && session.presentationID == second.id)
        #expect(!graph.returnToLibrary(presentationID: first.id))
        #expect(graph.libraryRequest == second)
        #expect(graph.returnToLibrary(presentationID: second.id))
        #expect(graph.libraryRequest == nil)
        #expect(session.presentationID == nil)
        #expect(!graph.returnToLibrary(presentationID: second.id))
        try await waitForRecitalState { !session.isBusy }
        #expect(!session.isBusy)
    }

    @MainActor @Test func volumeReturnCommandsRequireCurrentWindowOwnership() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader)
        let graph = makeRecitalGraph(session: session)
        var commands: [String] = []
        var openedValues: [UUID] = []
        var dismissedValues: [UUID] = []
        let openRecital = { (identity: UUID) in openedValues.append(identity) }
        let openLibrary = { commands.append("library") }
        let dismissLibrary = { commands.append("dismiss-library") }
        let dismissRecital = { (identity: UUID) in
            dismissedValues.append(identity)
            commands.append("recital")
        }

        graph.requestLibrarySong(songID: UUID(), title: "Earlier", openRecital: openRecital)
        let earlier = try #require(graph.libraryRequest)
        graph.requestLibrarySong(songID: UUID(), title: "First", openRecital: openRecital)
        let first = try #require(graph.libraryRequest)
        graph.requestLibrarySong(songID: UUID(), title: "Second", openRecital: openRecital)
        let second = try #require(graph.libraryRequest)
        #expect(openedValues == [earlier.id, first.id, second.id])
        #expect(Set(openedValues).count == 3)
        #expect(!graph.recitalWindowBecameActive(presentationID: earlier.id, dismissLibrary: dismissLibrary))
        #expect(!graph.returnToLibrary(presentationID: earlier.id, recitalIsClosing: true, openLibrary: openLibrary))
        #expect(!graph.recitalWindowBecameActive(presentationID: nil, dismissLibrary: dismissLibrary))
        #expect(!graph.recitalWindowBecameActive(presentationID: first.id, dismissLibrary: dismissLibrary))
        graph.returnToLibrary(presentationID: nil, openLibrary: openLibrary)
        graph.returnToLibrary(presentationID: first.id, openLibrary: openLibrary)
        #expect(commands.isEmpty)
        #expect(graph.libraryRequest == second)
        #expect(session.presentationID == second.id)
        #expect(graph.recitalWindowBecameActive(presentationID: second.id, dismissLibrary: dismissLibrary))
        #expect(!graph.recitalWindowBecameActive(presentationID: second.id, dismissLibrary: dismissLibrary))
        #expect(commands == ["dismiss-library"])

        graph.returnToLibrary(presentationID: second.id, openLibrary: openLibrary)
        #expect(commands == ["dismiss-library", "library"])
        #expect(graph.libraryRequest == nil && session.presentationID == nil)
        #expect(graph.pendingLibraryActivationID == second.id)
        graph.returnToLibrary(presentationID: second.id, openLibrary: openLibrary)
        #expect(commands == ["dismiss-library", "library"])
        #expect(!graph.libraryWindowBecameActive(returnID: nil, dismissRecital: dismissRecital))
        #expect(!graph.libraryWindowBecameActive(returnID: first.id, dismissRecital: dismissRecital))
        #expect(commands == ["dismiss-library", "library"])
        #expect(graph.libraryWindowBecameActive(returnID: second.id, dismissRecital: dismissRecital))
        #expect(graph.pendingLibraryActivationID == nil)
        #expect(!graph.libraryWindowBecameActive(returnID: second.id, dismissRecital: dismissRecital))
        #expect(commands == ["dismiss-library", "library", "recital"])
        #expect(dismissedValues == [second.id])

        graph.requestLibrarySong(songID: UUID(), title: "Third")
        let third = try #require(graph.libraryRequest)
        #expect(!graph.returnToLibrary(presentationID: second.id, recitalIsClosing: true, openLibrary: openLibrary))
        #expect(graph.libraryRequest == third && session.presentationID == third.id)
        // The system has already closed the volume; only open Library once.
        graph.returnToLibrary(presentationID: third.id, recitalIsClosing: true, openLibrary: openLibrary)
        graph.returnToLibrary(presentationID: third.id, recitalIsClosing: true, openLibrary: openLibrary)
        #expect(commands == ["dismiss-library", "library", "recital", "library"])
        #expect(graph.libraryRequest == nil && session.presentationID == nil)
        #expect(graph.pendingLibraryActivationID == nil)
        #expect(!graph.recitalWindowBecameActive(presentationID: third.id, dismissLibrary: dismissLibrary))
        #expect(!graph.libraryWindowBecameActive(returnID: third.id, dismissRecital: dismissRecital))
        #expect(commands == ["dismiss-library", "library", "recital", "library"])
        #expect(dismissedValues == [second.id])
        await session.close()
    }

    @Test func sameSourceArchiveLoadsWithNotationAndCompletePlan() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let loaded = try await fixture.loader.load(fixture.entry)
        #expect(loaded.prepared.performancePlan == fixture.prepared.performancePlan)
        #expect(loaded.duration == loaded.performance.duration)
        #expect(loaded.audioSequence.durationSeconds <= loaded.duration)
        #expect(loaded.notationOverlay(at: 0.9).activeEventIDs.isEmpty)
        #expect(loaded.notationOverlay(at: 1.1).activeEventIDs.count == 1)
        #expect(loaded.notationOverlay(at: 1.6).activeEventIDs.count == 1)
        #expect(loaded.notationOverlay(at: 8).activeEventIDs.isEmpty)
        #expect(try await fixture.loader.catalog() == [fixture.entry])
        let context = try #require(loaded.notationContext(at: 1.1))
        #expect(context.clefs == [
            1: .init(signToken: "G", line: 2, octaveChange: nil, numberToken: "1"),
            2: .init(signToken: "F", line: 4, octaveChange: nil, numberToken: "2"),
        ])
        #expect(context.keySignatures == [1: .init(fifths: 2), 2: .init(fifths: 2)])
        #expect(context.meters == [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)])
    }

    @Test func archivedPlanRepreparesTypedAppearanceAndMeasuredNotation() async throws {
        let fixture = try await makeRecitalArchiveFixture(writtenAppearance: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let planBytes = try Data(contentsOf: fixture.directory.appendingPathComponent("plan.json"))
        let decoded = try JSONDecoder().decode(ScorePerformancePlan.self, from: planBytes)
        let loaded = try await fixture.loader.load(fixture.entry)
        #expect(decoded == fixture.prepared.performancePlan)
        #expect(loaded.prepared.performancePlan == decoded)
        #expect(loaded.prepared.notationProjection == fixture.prepared.notationProjection)

        let keyboardBytes = try Data(contentsOf: fixture.directory.appendingPathComponent("piano-geometry.json"))
        let regenerated = try await prepareTestScorePerformance(
            songID: decoded.sourceScoreIdentity.songID,
            from: fixture.directory.appendingPathComponent("score.musicxml"),
            options: loaded.preparationOptions,
            planning: .init(configuration: loaded.performance.source.jointPlanning,
                keyboardLayout: try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardBytes)))
        #expect(regenerated.performancePlan == decoded)
        #expect(regenerated.notationProjection == loaded.prepared.notationProjection)
        let first = try #require(regenerated.notationProjection.sourceNotes.first)
        #expect(first.appearance.noteheadStyle.color == 0xff123456)
        #expect(first.writtenPitch?.step == "C")
        #expect(first.writtenPitch?.octave == 4)
        #expect(first.writtenPitch?.alter == 0)
        #expect(first.appearance.accidental == .symbol(.standard(.natural)))
        #expect(first.appearance.accidentalStyle.color == 0xff2468ac)
        #expect(first.fingerings.map(\.fingering.text) == ["2"])
        #expect(first.fingerings.map(\.appearance.style.color) == [0xff654321])
        #expect(first.fingerings.map(\.appearance.resolvedPlacement) == [.below])

        let service = GrandStaffNotationLayoutService()
        let originalLayout = service.makeLayout(
            projection: fixture.prepared.writtenNotationProjection,
            measureSpans: fixture.prepared.writtenMeasureSpans,
            viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        let restoredLayout = service.makeLayout(
            projection: regenerated.writtenNotationProjection,
            measureSpans: regenerated.writtenMeasureSpans,
            viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        #expect(restoredLayout == originalLayout)
        #expect(restoredLayout.items.contains { $0.noteheadARGB == 0xff123456 })
        #expect(restoredLayout.marks.contains { $0.kind == .fingering && $0.text == "2" && $0.placement == .below })
        let accidentalItem = try #require(restoredLayout.items.first { $0.noteheadARGB == 0xff123456 })
        let accidental = try #require(accidentalItem.displayedAccidental)
        #expect(accidental.written == .standard(.natural))
        #expect(accidental.alter == 0)
        #expect(accidental.argb == 0xff2468ac)
        #expect(accidental.ink.glyphName == GrandStaffGlyphToken.accidentalNatural.rawValue)
        #expect(accidental.ink.glyph == GrandStaffGlyphToken.accidentalNatural.glyph)
        #expect(accidental.ink.bounds.width > 0 && accidental.ink.bounds.height > 0)
        let accidentalPlacement = try #require(accidentalItem.accidentalLayout)
        #expect(accidentalPlacement.scale.isFinite && accidentalPlacement.scale > 0)
        #expect(accidentalPlacement.bounds.width.isFinite && accidentalPlacement.bounds.width > 0)
        #expect(accidentalPlacement.bounds.height.isFinite && accidentalPlacement.bounds.height > 0)
    }

    @Test(arguments: [false, true])
    func fermataPauseRemainsInTheFinalRestAndArchiveValidation(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture(fermata: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        let loaded = try await fixture.loader.load(fixture.entry, reusing: previous)
        #expect(loaded.performance.notes[0].release == 1.75)
        #expect(loaded.performance.measures[0].end == 3.25)
        #expect(loaded.notationOverlay(at: 1.6).activeEventIDs.count == 1)
        try fixture.rewriteJSON("performance.json", reference: "performance") { object in
            var measures = object["measures"] as! [[String: Any]]
            measures[0]["end"] = 3.0
            object["measures"] = measures
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: ["timing", "meter", "duration"], [false, true])
    func rehashedButInconsistentMusicCannotLoad(_ mutation: String, _ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("performance.json", reference: "performance") { object in
            switch mutation {
            case "timing":
                var notes = object["notes"] as! [[String: Any]]
                notes[0]["time"] = (notes[0]["time"] as! Double) + 0.01
                object["notes"] = notes
            case "meter":
                var measures = object["measures"] as! [[String: Any]]
                measures[0]["beats"] = 17
                object["measures"] = measures
            default:
                let notes = object["notes"] as! [[String: Any]]
                object["duration"] = notes.map { $0["release"] as! Double }.max()! + 0.1
            }
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }


    @Test func sharedUnisonArchiveKeepsBothNotationOwnersAndOnePhysicalContact() async throws {
        let fixture = try await makeRecitalArchiveFixture(sharedUnison: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let loaded = try await fixture.loader.load(fixture.entry)
        #expect(loaded.prepared.performancePlan.noteEvents.count == 3)
        #expect(loaded.performance.notes.count == 2 && loaded.contactTimeline.contacts.count == 2)
        let shared = try #require(loaded.performance.notes.first)
        #expect(shared.attackEventIDs.count == 2 && shared.attackEventIDs.contains(shared.attackEventID))
        #expect(shared.owners.count == 2 && Set(shared.owners.map(\.endTick)).count == 2)
        #expect(loaded.notationOverlay(at: 1.1).activeEventIDs.count == 2)
        #expect(loaded.notationOverlay(at: 1.4).activeEventIDs.count == 1)
        #expect(loaded.notationOverlay(at: 1.6).activeEventIDs.count == 1)
        #expect(loaded.timeline.events.filter {
            if case .noteOn(midi: 60, velocity: _) = $0.kind { return true }
            return false
        }.count == 1)
        let physical = try #require(loaded.prepared.performancePlan.physicalKeyPlan?.strokes.first)
        #expect(shared.velocity == Double(physical.velocity) / 127)
    }

    @Test(arguments: ["missing-group", "empty-group", "duplicate-group", "foreign-group", "wrong-attack", "schema"], [false, true])
    func rehashedSharedAttackForgeryCannotLoad(_ mutation: String, _ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture(sharedUnison: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("performance.json", reference: "performance") { object in
            var notes = object["notes"] as! [[String: Any]]
            let ids = notes[0]["attackEventIDs"] as! [String]
            switch mutation {
            case "missing-group": notes[0].removeValue(forKey: "attackEventIDs")
            case "empty-group": notes[0]["attackEventIDs"] = [] as [String]
            case "duplicate-group": notes[0]["attackEventIDs"] = [ids[0], ids[0]]
            case "foreign-group": notes[0]["attackEventIDs"] = [ids[0], notes[1]["id"] as! String]
            case "wrong-attack": notes[0]["attackEventID"] = notes[1]["id"]
            default:
                var source = object["source"] as! [String: Any]
                source["physicalKeyPlanSchemaVersion"] = 1
                object["source"] = source
            }
            object["notes"] = notes
        }
        if mutation == "missing-group" {
            await #expect(throws: DecodingError.self) { _ = try await fixture.loader.load(fixture.entry, reusing: previous) }
        } else {
            await #expect(throws: RecitalArchiveError.inconsistentPerformance) { _ = try await fixture.loader.load(fixture.entry, reusing: previous) }
        }
    }

    @Test(arguments: ["finger", "source-hand", "performed-hand", "attack", "release", "lead", "algorithm",
                      "keyboard", "candidate", "old-profile", "old-physical-schema"], [false, true])
    func rehashedJointPlanningFactsCannotReplaceTheCoreDecision(_ mutation: String, _ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("performance.json", reference: "performance") { object in
            var notes = object["notes"] as! [[String: Any]]
            var source = object["source"] as! [String: Any]
            var configuration = source["jointPlanning"] as! [String: Any]
            switch mutation {
            case "finger": notes[0]["finger"] = (notes[0]["finger"] as! Int) % 5 + 1
            case "source-hand": notes[0]["sourceHandAssignment"] = ["hand": "left", "provenance": "heuristic"]
            case "performed-hand": notes[0]["performanceHandAssignment"] = ["hand": "left", "provenance": "heuristic"]
            case "attack": notes[0]["attackStart"] = (notes[0]["attackStart"] as! Double) - 0.001
            case "release": notes[0]["releaseEnd"] = (notes[0]["releaseEnd"] as! Double) + 0.001
            case "lead": configuration["leadInSeconds"] = 2
            case "algorithm": configuration["algorithmID"] = "unknown"
            case "keyboard": configuration["keyboardSHA256"] = String(repeating: "0", count: 64)
            case "candidate": configuration["candidateIndex"] = 1
            case "old-profile": source["interpretationProfile"] = "r1-piano-physical-ownership-v5"
            default: source["physicalKeyPlanSchemaVersion"] = 2
            }
            source["jointPlanning"] = configuration
            object["notes"] = notes
            object["source"] = source
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func rehashedPlanFingerCannotMasqueradeAsASourceFingering(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var physical = object["physicalKeyPlan"] as! [String: Any]
            var strokes = physical["strokes"] as! [[String: Any]]
            var performance = strokes[0]["performance"] as! [String: Any]
            performance["finger"] = (performance["finger"] as! Int) % 5 + 1
            strokes[0]["performance"] = performance
            physical["strokes"] = strokes
            object["physicalKeyPlan"] = physical
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func rehashedKeyboardCannotReuseAnotherGeometrysPlanningInput(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("piano-geometry.json", reference: "keyboard") { object in
            var keys = object["keys"] as! [[String: Any]]
            let changedX = (keys[39]["x"] as! Double) + 0.001
            keys[39]["x"] = changedX
            var pivot = keys[39]["pivot"] as! [Double]
            pivot[0] = changedX
            keys[39]["pivot"] = pivot
            object["keys"] = keys
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func missingKeyboardOrPlanningCannotEnterCurrentArchive(_ reuse: Bool) async throws {
        for missing in ["keyboard", "jointPlanning"] {
            let fixture = try await makeRecitalArchiveFixture()
            defer { try? FileManager.default.removeItem(at: fixture.directory) }
            let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
            if missing == "keyboard" {
                let url = fixture.directory.appendingPathComponent("manifest.json")
                var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
                manifest.removeValue(forKey: "keyboard")
                try JSONSerialization.data(withJSONObject: manifest).write(to: url)
            } else {
                try fixture.rewriteJSON("performance.json", reference: "performance") { object in
                    var source = object["source"] as! [String: Any]
                    source.removeValue(forKey: "jointPlanning")
                    object["source"] = source
                }
            }
            await #expect(throws: DecodingError.self) { _ = try await fixture.loader.load(fixture.entry, reusing: previous) }
        }
    }

    @Test(arguments: [false, true])
    func retiredAudioArchiveVersionCannotLoad(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        let url = fixture.directory.appendingPathComponent("manifest.json")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        manifest["version"] = 2
        try JSONSerialization.data(withJSONObject: manifest).write(to: url)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func rehashedPlanFromAnotherScoreCannotLoad(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var identity = object["sourceScoreIdentity"] as! [String: Any]
            identity["scoreRevision"] = String(repeating: "0", count: 64)
            object["sourceScoreIdentity"] = identity
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func nonRegularResourceCannotEnterHashing(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        let path = fixture.directory.appendingPathComponent("performance.json")
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func oversizedScoreIsRejectedBeforeParsing(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        let handle = try FileHandle(forWritingTo: fixture.directory.appendingPathComponent("score.musicxml"))
        try handle.truncate(atOffset: 64 * 1_048_576 + 1)
        try handle.close()
        await #expect(throws: RecitalArchiveError.fileTooLarge) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }
    @Test(arguments: [false, true], [false, true])
    func matchingPreparationKeepsNotationAndAvoidsRegeneration(_ fermata: Bool, _ shared: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture(fermata: fermata, sharedUnison: shared)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalPreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let first = try await loader.load(fixture.entry)
        let second = try await loader.load(fixture.entry,
            reusing: (prepared: first.prepared, options: first.preparationOptions))
        #expect(await preparation.calls == 1)
        #expect(second.prepared.identity == first.prepared.identity)
        #expect(second.preparationOptions == first.preparationOptions)
        #expect(second.prepared.performancePlan == first.prepared.performancePlan)
        #expect(second.prepared.scoreContext == first.prepared.scoreContext)
        #expect(second.schedule.notationAnchors == first.schedule.notationAnchors)
        #expect(second.prepared.measureSpans == first.prepared.measureSpans)
        #expect(second.notationOverlay(at: 1.1).activeEventIDs == first.notationOverlay(at: 1.1).activeEventIDs)
        #expect(second.notationContext(at: 1.1) == first.notationContext(at: 1.1))
        #expect(second.duration == second.performance.duration)
        #expect(second.audioSequence.midiData == first.audioSequence.midiData)
    }

    @Test(arguments: ["song", "revision", "order", "profile", "configuration", "geometry"])
    func everyPreparationInputMustMatchBeforeReuse(_ difference: String) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalPreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let first = try await loader.load(fixture.entry)
        var value = first.prepared
        var options = first.preparationOptions
        switch difference {
        case "song":
            value = replacingRecitalPreparation(value,
                identity: .init(songID: UUID(), scoreRevision: value.identity.scoreRevision))
        case "revision":
            value = replacingRecitalPreparation(value,
                identity: .init(songID: value.identity.songID, scoreRevision: String(repeating: "0", count: 64)))
        case "order":
            options = .init(scoreOrder: .written, interpretationProfile: options.interpretationProfile)
        case "profile":
            options = .init(scoreOrder: options.scoreOrder, interpretationProfile: .generic)
        default:
            var plan = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value.performancePlan)) as! [String: Any]
            var physical = plan["physicalKeyPlan"] as! [String: Any]
            var planning = physical["planning"] as! [String: Any]
            var configuration = planning["configuration"] as! [String: Any]
            if difference == "configuration" {
                configuration["candidateIndex"] = 1
            } else {
                configuration["keyboardSHA256"] = String(repeating: "0", count: 64)
            }
            planning["configuration"] = configuration
            physical["planning"] = planning
            plan["physicalKeyPlan"] = physical
            let changedPlan = try JSONDecoder().decode(ScorePerformancePlan.self,
                from: JSONSerialization.data(withJSONObject: plan))
            let changed = try #require(changedPlan.physicalKeyPlan?.planning?.configuration)
            #expect(changed.candidateIndex == (difference == "configuration" ? 1 : 0))
            #expect(changed.keyboardSHA256 == (difference == "geometry"
                ? String(repeating: "0", count: 64) : first.performance.source.jointPlanning.keyboardSHA256))
            value = replacingRecitalPreparation(value, performancePlan: changedPlan)
        }
        let result = try await loader.load(fixture.entry, reusing: (prepared: value, options: options))
        #expect(await preparation.calls == 2)
        #expect(result.prepared.identity == first.prepared.identity)
        #expect(result.preparationOptions == first.preparationOptions)
        #expect(result.prepared.performancePlan == first.prepared.performancePlan)
    }

    @Test func renamedArchiveScoreReusesTheSameSourceIdentity() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalPreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let first = try await loader.load(fixture.entry)
        let originalURL = fixture.directory.appendingPathComponent("score.musicxml")
        let renamedURL = fixture.directory.appendingPathComponent("same-source-renamed.musicxml")
        try FileManager.default.moveItem(at: originalURL, to: renamedURL)
        let manifestURL = fixture.directory.appendingPathComponent("manifest.json")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [String: Any]
        var score = manifest["score"] as! [String: Any]
        score["file"] = renamedURL.lastPathComponent
        manifest["score"] = score
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)

        let result = try await loader.load(fixture.entry,
            reusing: (prepared: first.prepared, options: first.preparationOptions))
        #expect(await preparation.calls == 1)
        #expect(result.prepared.identity == first.prepared.identity)
        #expect(result.prepared.performancePlan == first.prepared.performancePlan)
        #expect(result.prepared.notationProjection == first.prepared.notationProjection)
        #expect(result.prepared.writtenNotationProjection == first.prepared.writtenNotationProjection)
        #expect(result.audioSequence.midiData == first.audioSequence.midiData)
    }

    @Test(arguments: ["metadata", "clef"])
    func changedNotationAtTheSameURLRequiresNewPreparation(_ change: String) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalPreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let first = try await loader.load(fixture.entry)
        let scoreURL = fixture.directory.appendingPathComponent("score.musicxml")
        let source = try String(contentsOf: scoreURL, encoding: .utf8)
        let changed: String
        if change == "metadata" {
            changed = source.replacingOccurrences(of: "<score-partwise version=\"4.0\">",
                with: "<score-partwise version=\"4.0\"><work><work-title>Changed notation title</work-title></work>")
        } else {
            changed = source.replacingOccurrences(of: "<clef number=\"1\"><sign>G</sign><line>2</line></clef>",
                with: "<clef number=\"1\"><sign>F</sign><line>4</line></clef>")
        }
        try #require(changed != source)
        let changedBytes = Data(changed.utf8)
        try changedBytes.write(to: scoreURL)
        let keyboardBytes = try Data(contentsOf: fixture.directory.appendingPathComponent("piano-geometry.json"))
        let regenerated = try await prepareTestScorePerformance(
            songID: first.prepared.identity.songID, from: scoreURL,
            options: first.preparationOptions,
            planning: .init(configuration: first.performance.source.jointPlanning,
                keyboardLayout: try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardBytes)))
        let planObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(regenerated.performancePlan)) as! [String: Any]
        try fixture.rewriteJSON("plan.json", reference: "plan") { $0 = planObject }
        try fixture.rewriteJSON("performance.json", reference: "performance") { object in
            var source = object["source"] as! [String: Any]
            source["sha256"] = regenerated.identity.scoreRevision
            source["nativePlanID"] = regenerated.performancePlan.id.rawValue
            object["source"] = source
        }
        let manifestURL = fixture.directory.appendingPathComponent("manifest.json")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [String: Any]
        var score = manifest["score"] as! [String: Any]
        score["sha256"] = recitalTestHash(changedBytes)
        manifest["score"] = score
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)
        let result = try await loader.load(fixture.entry,
            reusing: (prepared: first.prepared, options: first.preparationOptions))
        #expect(await preparation.calls == 2)
        #expect(result.prepared.identity.scoreRevision != first.prepared.identity.scoreRevision)
        #expect(result.prepared.performancePlan == regenerated.performancePlan)
        #expect(result.prepared.scoreContext == regenerated.scoreContext)
        #expect(result.performance.notes.map(\.midi) == first.performance.notes.map(\.midi))
    }

    @Test func cancelledReuseCannotBypassCancellationOrPoisonRecovery() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalPreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let first = try await loader.load(fixture.entry)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await loader.load(fixture.entry,
                reusing: (prepared: first.prepared, options: first.preparationOptions))
        }
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        let recovered = try await loader.load(fixture.entry,
            reusing: (prepared: first.prepared, options: first.preparationOptions))
        #expect(await preparation.calls == 1)
        #expect(recovered.prepared.performancePlan == first.prepared.performancePlan)
    }

    @MainActor @Test func retryReloadsOnlyTheRequestedLibraryArchive() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let other = try await makeRecitalArchiveFixture(fermata: true, id: "alternate")
        defer { try? FileManager.default.removeItem(at: other.directory) }
        let alternateDirectory = fixture.directory.appendingPathComponent("alternate", isDirectory: true)
        try FileManager.default.copyItem(at: other.directory, to: alternateDirectory)
        let alternate = RecitalCatalog.Entry(id: other.entry.id, title: other.entry.title,
            composer: other.entry.composer, manifest: "alternate/\(other.entry.manifest)")
        try JSONEncoder().encode(RecitalCatalog(version: 1, pieces: [alternate, fixture.entry]))
            .write(to: fixture.directory.appendingPathComponent("catalog.json"))

        let seedDirectory = fixture.directory.appendingPathComponent("SeedScores", isDirectory: true)
        try FileManager.default.createDirectory(at: seedDirectory, withIntermediateDirectories: false)
        let scoreBytes = try Data(contentsOf: fixture.directory.appendingPathComponent("score.musicxml"))
        try scoreBytes.write(to: seedDirectory.appendingPathComponent("Selected.musicxml"))
        try (scoreBytes + Data(" ".utf8)).write(to: seedDirectory.appendingPathComponent("Unarchived.musicxml"))
        let bundledProvider = BundledSongLibraryProvider(seedRootURLs: [seedDirectory])
        let resolver = SongLibraryEntryResolver(indexStore: SongLibraryIndexStore(),
            bundledProvider: bundledProvider, fileStore: SongFileStore())
        let selected = try #require(bundledProvider.bundledEntries().first { $0.displayName == "Selected" })
        let unarchived = try #require(bundledProvider.bundledEntries().first { $0.displayName == "Unarchived" })

        let session = RecitalSession(
            loader: fixture.loader, initiallyMuted: true
        )
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(songID: selected.id, title: selected.displayName)
        let request = try #require(graph.libraryRequest)
        let catalogURL = fixture.directory.appendingPathComponent("catalog.json")
        let catalogBytes = try Data(contentsOf: catalogURL)
        try JSONEncoder().encode(RecitalCatalog(version: 0, pieces: [alternate, fixture.entry])).write(to: catalogURL)
        await graph.loadLibrarySong(request)
        #expect(session.errorMessage == RecitalArchiveError.invalidCatalog.localizedDescription)
        #expect(session.requiresReloadAfterError)
        #expect(session.requestedArchive == nil && session.program == nil && !session.isLoading && !session.isBusy)
        #expect(graph.libraryRequest == request && session.presentationID == request.id)
        try catalogBytes.write(to: catalogURL)

        let performanceURL = fixture.directory.appendingPathComponent("performance.json")
        let performanceBytes = try Data(contentsOf: performanceURL)
        try Data("invalid".utf8).write(to: performanceURL)
        await graph.loadLibrarySong(request)
        try await waitForRecitalState { !session.isBusy && session.errorMessage != nil }
        #expect(session.requests(fixture.entry))
        #expect(session.program == nil && !session.canPlay)
        #expect(session.errorMessage == RecitalArchiveError.hashMismatch("performance.json").localizedDescription)
        #expect(session.requiresReloadAfterError)

        try performanceBytes.write(to: performanceURL)
        // The window's Retry repeats this same request rather than selecting an archive by default.
        await graph.loadLibrarySong(request)
        try await waitForRecitalState { session.canPlay }
        #expect(graph.libraryRequest == request)
        #expect(session.program?.entry == fixture.entry)
        #expect(session.errorMessage == nil)
        let programID = session.spatialProgramID
        let cancelledRetry = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await graph.loadLibrarySong(request)
        }
        await cancelledRetry.value
        #expect(session.spatialProgramID == programID && session.program?.entry == fixture.entry)
        #expect(session.canPlay && !session.isLoading && session.errorMessage == nil)

        graph.requestLibrarySong(songID: unarchived.id, title: unarchived.displayName)
        let unmatchedRequest = try #require(graph.libraryRequest)
        await graph.loadLibrarySong(unmatchedRequest)
        #expect(graph.libraryRequest == unmatchedRequest)
        #expect(session.requestedArchive == nil && session.program == nil)
        #expect(!session.isLoading && !session.isBusy && !session.canPlay)
        #expect(session.errorMessage == nil)
        await session.close()
    }

    @MainActor @Test(arguments: [false, true])
    func lateResolutionCannotOverwriteAnotherAttemptForTheSameRequest(_ cancelOldAttempt: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(
            loader: fixture.loader, initiallyMuted: true
        )
        let entry = SongLibraryEntry(id: UUID(), displayName: "Recital", musicXMLFileName: "score.musicxml",
            scoreFileVersionID: UUID(), importedAt: .now)
        let resolver = RecitalGatedLibraryResolver(results: [
            .success(ResolvedSongLibraryEntry(entry: entry,
                scoreURL: fixture.directory.appendingPathComponent(entry.musicXMLFileName))),
            .failure(.scoreFileNotFound)
        ])
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(songID: entry.id, title: entry.displayName)
        let request = try #require(graph.libraryRequest)

        let first = Task { await graph.loadLibrarySong(request) }
        await TestAsyncWait.until("original recital attempt to enter its resolver") { @Sendable in
            await resolver.enteredCount == 1
        }
        guard await resolver.enteredCount == 1 else {
            first.cancel()
            await resolver.finishAll()
            await first.value
            await session.close()
            return
        }

        if cancelOldAttempt { first.cancel() }
        let second = Task { await graph.loadLibrarySong(request) }
        await TestAsyncWait.until("recital retry to enter its resolver") { @Sendable in
            await resolver.enteredCount == 2
        }
        guard await resolver.enteredCount == 2 else {
            first.cancel()
            second.cancel()
            await resolver.finishAll()
            await first.value
            await second.value
            await session.close()
            return
        }

        await resolver.finish(0)
        await first.value
        #expect(session.isLoading && session.requestedArchive == nil && session.program == nil)
        #expect(session.errorMessage == nil)

        await resolver.finish(1)
        await second.value
        #expect(graph.libraryRequest == request && !session.isLoading && !session.isBusy)
        #expect(session.requestedArchive == nil && session.program == nil && session.errorMessage != nil)
        #expect(session.errorMessage == "无法读取所选曲谱，请返回曲库重试。")
        #expect(await resolver.requestedSongIDs == [entry.id, entry.id])
        await session.close()
    }

    @MainActor @Test(arguments: [false, true], [false, true])
    func lateLibraryRequestCannotChangeNewRequest(_ oldSucceeds: Bool, _ completeNewRequest: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let other = try await makeRecitalArchiveFixture(fermata: true, id: "alternate")
        defer { try? FileManager.default.removeItem(at: other.directory) }
        let alternateDirectory = fixture.directory.appendingPathComponent("alternate", isDirectory: true)
        try FileManager.default.copyItem(at: other.directory, to: alternateDirectory)
        let alternate = RecitalCatalog.Entry(id: other.entry.id, title: other.entry.title,
            composer: other.entry.composer, manifest: "alternate/\(other.entry.manifest)")
        try JSONEncoder().encode(RecitalCatalog(version: 1, pieces: [fixture.entry, alternate]))
            .write(to: fixture.directory.appendingPathComponent("catalog.json"))
        let firstSong = SongLibraryEntry(id: UUID(), displayName: "First", musicXMLFileName: "score.musicxml",
            scoreFileVersionID: UUID(), importedAt: .now)
        let secondSong = SongLibraryEntry(id: UUID(), displayName: "Second", musicXMLFileName: "score.musicxml",
            scoreFileVersionID: UUID(), importedAt: .now)
        let resolver = RecitalGatedLibraryResolver(results: [
            oldSucceeds ? .success(ResolvedSongLibraryEntry(entry: firstSong,
                scoreURL: fixture.directory.appendingPathComponent(firstSong.musicXMLFileName)))
                : .failure(.scoreFileNotFound),
            .success(ResolvedSongLibraryEntry(entry: secondSong,
                scoreURL: alternateDirectory.appendingPathComponent(secondSong.musicXMLFileName)))
        ])
        let session = RecitalSession(loader: fixture.loader, initiallyMuted: true)
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(songID: firstSong.id, title: firstSong.displayName)
        let firstRequest = try #require(graph.libraryRequest)
        let first = Task { await graph.loadLibrarySong(firstRequest) }
        var second: Task<Void, Never>?
        do {
            await TestAsyncWait.until("first library request to enter its resolver") { @Sendable in
                await resolver.enteredCount == 1
            }
            try #require(await resolver.enteredCount == 1)
            graph.requestLibrarySong(songID: secondSong.id, title: secondSong.displayName)
            let secondRequest = try #require(graph.libraryRequest)
            second = Task { await graph.loadLibrarySong(secondRequest) }
            await TestAsyncWait.until("replacement library request to enter its resolver") { @Sendable in
                await resolver.enteredCount == 2
            }
            try #require(await resolver.enteredCount == 2)
            if completeNewRequest {
                await resolver.finish(1)
                await second?.value
                try await waitForRecitalState { session.canPlay }
                #expect(session.program?.entry == alternate)
            }
            let currentProgramID = session.spatialProgramID
            await resolver.finish(0)
            await first.value
            #expect(graph.libraryRequest == secondRequest && session.presentationID == secondRequest.id)
            #expect(session.spatialProgramID == currentProgramID && session.errorMessage == nil)
            if completeNewRequest {
                #expect(session.program?.entry == alternate && session.requests(alternate))
                #expect(!session.isLoading && session.canPlay)
            } else {
                #expect(session.isLoading && session.requestedArchive == nil && session.program == nil)
                await resolver.finish(1)
                await second?.value
                try await waitForRecitalState { session.canPlay }
            }
            #expect(session.program?.entry == alternate && !session.isLoading)
            #expect(await resolver.requestedSongIDs == [firstSong.id, secondSong.id])
            #expect(graph.returnToLibrary(presentationID: secondRequest.id))
        } catch {
            first.cancel()
            second?.cancel()
            await resolver.finishAll()
            await first.value
            await second?.value
            await session.close()
            throw error
        }
        await session.close()
    }

    @MainActor @Test(arguments: [false, true])
    func closedRequestCannotOverwriteReopenedRecital(_ oldSucceeds: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let song = SongLibraryEntry(id: UUID(), displayName: "Recital", musicXMLFileName: "score.musicxml",
            scoreFileVersionID: UUID(), importedAt: .now)
        let resolved = ResolvedSongLibraryEntry(entry: song,
            scoreURL: fixture.directory.appendingPathComponent(song.musicXMLFileName))
        let resolver = RecitalGatedLibraryResolver(results: [
            oldSucceeds ? .success(resolved) : .failure(.scoreFileNotFound),
            .success(resolved)
        ])
        let session = RecitalSession(loader: fixture.loader, initiallyMuted: true)
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(songID: song.id, title: song.displayName)
        let firstRequest = try #require(graph.libraryRequest)
        let first = Task { await graph.loadLibrarySong(firstRequest) }
        var second: Task<Void, Never>?
        var commands: [String] = []
        do {
            await TestAsyncWait.until("closing library request to enter its resolver") { @Sendable in
                await resolver.enteredCount == 1
            }
            try #require(await resolver.enteredCount == 1)
            #expect(graph.returnToLibrary(presentationID: firstRequest.id,
                openLibrary: { commands.append("library") }))
            #expect(graph.libraryRequest == nil && session.presentationID == nil)
            #expect(session.program == nil && !session.isLoading)
            #expect(graph.pendingLibraryActivationID == firstRequest.id)
            graph.requestLibrarySong(songID: song.id, title: song.displayName)
            let reopened = try #require(graph.libraryRequest)
            #expect(reopened.id != firstRequest.id)
            #expect(graph.pendingLibraryActivationID == nil)
            #expect(!graph.libraryWindowBecameActive(returnID: firstRequest.id,
                dismissRecital: { _ in commands.append("stale-recital") }))
            second = Task { await graph.loadLibrarySong(reopened) }
            await TestAsyncWait.until("reopened recital to enter its resolver") { @Sendable in
                await resolver.enteredCount == 2
            }
            try #require(await resolver.enteredCount == 2)
            #expect(!graph.returnToLibrary(presentationID: firstRequest.id,
                openLibrary: { commands.append("stale-library") }))
            #expect(commands == ["library"])
            await resolver.finish(1)
            await second?.value
            try await waitForRecitalState { session.canPlay }
            let reopenedProgramID = session.spatialProgramID
            await resolver.finish(0)
            await first.value
            #expect(graph.libraryRequest == reopened && session.presentationID == reopened.id)
            #expect(session.spatialProgramID == reopenedProgramID)
            #expect(session.program?.entry == fixture.entry && !session.isLoading && session.errorMessage == nil)
            #expect(!graph.returnToLibrary(presentationID: firstRequest.id,
                openLibrary: { commands.append("stale-library") }))
            #expect(commands == ["library"])
            #expect(graph.returnToLibrary(presentationID: reopened.id))
        } catch {
            first.cancel()
            second?.cancel()
            await resolver.finishAll()
            await first.value
            await second?.value
            await session.close()
            throw error
        }
        await session.close()
    }

    @MainActor @Test func returnCommandPreservesRequestCreatedByItsCallback() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader)
        let graph = makeRecitalGraph(session: session)
        graph.requestLibrarySong(songID: UUID(), title: "First")
        let first = try #require(graph.libraryRequest)
        var commands: [String] = []
        // Opening the destination may reenter before its activation is observed.
        let returned = graph.returnToLibrary(presentationID: first.id, openLibrary: {
            #expect(graph.libraryRequest == nil && session.presentationID == nil)
            #expect(graph.pendingLibraryActivationID == first.id)
            commands.append("library")
            graph.requestLibrarySong(songID: UUID(), title: "Reopened") { identity in
                #expect(identity == graph.libraryRequest?.id)
                commands.append("new-recital")
            }
        })
        #expect(returned)
        let reopened = try #require(graph.libraryRequest)
        #expect(reopened.id != first.id && session.presentationID == reopened.id)
        #expect(session.isLoading && session.program == nil)
        #expect(commands == ["library", "new-recital"])
        #expect(graph.pendingLibraryActivationID == nil)
        #expect(!graph.libraryWindowBecameActive(returnID: first.id, dismissRecital: { _ in
            commands.append("old-recital")
        }))
        #expect(!graph.returnToLibrary(presentationID: first.id, openLibrary: {
            commands.append("stale-library")
        }))
        #expect(commands == ["library", "new-recital"])

        #expect(graph.returnToLibrary(presentationID: reopened.id))
        // Claim the activation before the native close command can reenter.
        let completed = graph.libraryWindowBecameActive(returnID: reopened.id, dismissRecital: { identity in
            #expect(identity == reopened.id)
            #expect(graph.pendingLibraryActivationID == nil)
            commands.append("old-recital")
            graph.requestLibrarySong(songID: UUID(), title: "Newest") { identity in
                #expect(identity == graph.libraryRequest?.id)
                commands.append("newest-recital")
            }
        })
        #expect(completed)
        let newest = try #require(graph.libraryRequest)
        #expect(newest.id != reopened.id && session.presentationID == newest.id)
        #expect(session.isLoading && session.program == nil)
        #expect(!graph.libraryWindowBecameActive(returnID: reopened.id, dismissRecital: { _ in
            commands.append("stale-recital")
        }))
        #expect(commands == ["library", "new-recital", "old-recital", "newest-recital"])
        #expect(graph.returnToLibrary(presentationID: newest.id))
        await session.close()
    }

    @MainActor @Test(arguments: ["replace", "close", "close-reopen"])
    func inFlightPreparationRespectsReplacementAndClose(_ transition: String) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalGatedPreparation()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let first = UUID(), replacement = UUID()
        session.prepareSelection(presentation: first)
        await session.loadSource(presentation: first) {
            fixture.directory.appendingPathComponent("score.musicxml")
        }
        var closing: Task<Bool, Never>?
        do {
            await TestAsyncWait.until("selection to enter real score preparation") { @Sendable in
                await preparation.enteredCount == 1
            }
            try #require(await preparation.enteredCount == 1)
            #expect(session.isLoading && session.program == nil && session.requests(fixture.entry))
            if transition != "replace" {
                closing = Task { await session.close(presentation: first) }
                await TestAsyncWait.until("close to claim the presentation before cleanup") {
                    session.presentationID == nil
                }
                try #require(session.presentationID == nil)
                #expect(session.program == nil && session.requestedArchive == nil && !session.isLoading)
            }
            if transition != "close" {
                session.prepareSelection(presentation: replacement)
                session.select(fixture.entry)
                #expect(!session.endPresentation(first))
                #expect(session.presentationID == replacement && session.isLoading)
            }
            await preparation.finish(0)
            if let closing { #expect(await closing.value) }
            if transition == "close" {
                #expect(await preparation.cancelledCalls == [0])
                #expect(session.presentationID == nil && session.program == nil && session.requestedArchive == nil)
                #expect(!session.isLoading && !session.isPlaying && !session.isBusy)
            } else {
                await TestAsyncWait.until("replacement to enter real score preparation") { @Sendable in
                    await preparation.enteredCount == 2
                }
                try #require(await preparation.enteredCount == 2)
                #expect(await preparation.cancelledCalls == [0])
                #expect(session.presentationID == replacement && session.isLoading && session.program == nil)
                #expect(session.errorMessage == nil)
                await preparation.finish(1)
                try await waitForRecitalState { session.canPlay }
                #expect(session.program?.entry == fixture.entry)
                #expect(session.presentationID == replacement && !session.isLoading && session.errorMessage == nil)
                #expect(await session.close(presentation: replacement))
            }
            await preparation.finishAll()
            session.prepareSelection(presentation: replacement)
            session.select(fixture.entry)
            try await waitForRecitalState { session.canPlay }
            #expect(session.program?.entry == fixture.entry && !session.isLoading && session.errorMessage == nil)
            #expect(await session.close(presentation: replacement))
        } catch {
            await preparation.finishAll()
            _ = await closing?.value
            await session.close()
            throw error
        }
        #expect(session.presentationID == nil && session.program == nil && !session.isBusy)
    }

    @MainActor @Test func reusedSelectionRevalidatesErrorsAndCloseDropsTheProgram() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let preparation = RecitalPreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: fixture.directory, preparation: preparation)
        let session = RecitalSession(
            loader: loader, initiallyMuted: true
        )
        session.select(fixture.entry)
        try await waitForRecitalState { session.canPlay }
        #expect(await preparation.calls == 1)
        let firstID = session.spatialProgramID
        session.select(fixture.entry)
        #expect(session.spatialProgramID != firstID)
        try await waitForRecitalState { session.canPlay }
        #expect(await preparation.calls == 1)
        #expect(session.positionSeconds == 0)
        let scoreURL = fixture.directory.appendingPathComponent("score.musicxml")
        let original = try Data(contentsOf: scoreURL)
        try (original + Data([0])).write(to: scoreURL)
        session.select(fixture.entry)
        try await waitForRecitalState { !session.isBusy && session.errorMessage != nil }
        #expect(session.program == nil && !session.isPlaying)
        #expect(await preparation.calls == 1)
        try original.write(to: scoreURL)
        session.select(fixture.entry)
        try await waitForRecitalState { session.canPlay }
        #expect(await preparation.calls == 2)
        session.togglePlayback()
        try await waitForRecitalState { session.isPlaying }
        session.select(fixture.entry)
        await session.close()
        #expect(session.program == nil && session.requestedArchive == nil)
        #expect(!session.isPlaying && !session.isLoading && !session.isBusy)
        session.select(fixture.entry)
        try await waitForRecitalState { session.canPlay }
        #expect(await preparation.calls == 3)
        await session.close()
    }

}

struct RecitalArchiveFixture {
    let directory: URL
    let entry: RecitalCatalog.Entry
    let loader: RecitalArchiveLoader
    let prepared: PreparedScorePerformance

    func rewriteJSON(_ file: String, reference: String, mutation: (inout [String: Any]) -> Void) throws {
        let url = directory.appendingPathComponent(file)
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        mutation(&object)
        let bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try bytes.write(to: url)
        let manifestURL = directory.appendingPathComponent("manifest.json")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [String: Any]
        var resource = manifest[reference] as! [String: Any]
        resource["sha256"] = recitalTestHash(bytes)
        manifest[reference] = resource
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)
    }
}

func makeRecitalArchiveFixture(fermata: Bool = false, sharedUnison: Bool = false,
                               writtenAppearance: Bool = false, id: String = "fixture") async throws -> RecitalArchiveFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recital-archive-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    do {
        let scoreURL = directory.appendingPathComponent("score.musicxml")
        let score = """
        <score-partwise version="4.0">
          <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>\(sharedUnison ? 2 : 1)</divisions><key><fifths>2</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time>
              <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
            </attributes>
            <direction><sound tempo="120"/></direction>
            <note\(sharedUnison ? " dynamics=\"40\"" : "")><pitch><step>C</step><octave>4</octave></pitch><duration>\(sharedUnison ? 2 : 1)</duration><type>quarter</type><staff>1</staff>\(fermata ? "<notations><fermata/></notations>" : "")</note>
            \(sharedUnison ? "<note dynamics=\"80\"><chord/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>eighth</type><staff>2</staff></note>" : "")
            <note><pitch><step>D</step><octave>4</octave></pitch><duration>\(sharedUnison ? 2 : 1)</duration><type>quarter</type><staff>1</staff></note>
            <note><rest/><duration>\(sharedUnison ? 4 : 2)</duration><type>half</type><staff>1</staff></note>
          </measure></part>
        </score-partwise>
        """
        let writtenScore = writtenAppearance
            ? score.replacingOccurrences(of: "<type>quarter</type><staff>1</staff>",
                with: "<type>quarter</type><accidental color=\"#2468AC\">natural</accidental><notehead color=\"#123456\">diamond</notehead><staff>1</staff><notations><technical><fingering placement=\"below\" color=\"#654321\">2</fingering></technical></notations>",
                range: score.range(of: "<type>quarter</type><staff>1</staff>"))
            : score
        try Data(writtenScore.utf8).write(to: scoreURL)
        let encoder = JSONEncoder()
        let keyboardBytes = try Data(contentsOf: testFixtureURL("R1PianoGeometry.json"))
        try keyboardBytes.write(to: directory.appendingPathComponent("piano-geometry.json"))
        let configuration = PianoPerformancePlanningConfiguration(keyboardSHA256: recitalTestHash(keyboardBytes))
        let keyboardLayout = try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardBytes)
        let preparation = ScorePreparationService()
        let prepared = try await prepareTestScorePerformance(songID: UUID(), from: scoreURL,
            options: .r1ReferencePlayback,
            planning: .init(configuration: configuration, keyboardLayout: keyboardLayout),
            preparation: preparation)
        let plan = prepared.performancePlan
        let physical = try #require(plan.physicalKeyPlan)
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0, leadInSeconds: 1)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        let notes: [[String: Any]] = try physical.strokes.map { stroke in
            let contact = try #require(contacts.contact(forOccurrenceID: stroke.id.description))
            let onset = try #require(contact.onsetSeconds), release = try #require(contact.releaseSeconds)
            let decision = try #require(stroke.performance)
            return ["id": stroke.id.description, "attackEventID": stroke.id.description,
                    "attackEventIDs": stroke.attackEventIDs.map(\.description), "midi": stroke.midiNote,
                    "time": onset, "nativeTime": onset - 1, "release": release, "nativeRelease": release - 1,
                    "velocity": Double(contact.velocity) / 127, "hand": contact.hand.rawValue,
                    "sourceHandAssignment": try JSONSerialization.jsonObject(with: encoder.encode(stroke.sourceHandAssignment)),
                    "performanceHandAssignment": try JSONSerialization.jsonObject(with: encoder.encode(stroke.handAssignment)),
                    "handAssignmentReason": "native-joint-hand-fingering",
                    "finger": decision.finger, "fingeringSource": decision.fingeringSource.rawValue,
                    "attackStart": decision.mechanicalGate.attackStart, "releaseEnd": decision.mechanicalGate.releaseEnd,
                    "tick": stroke.onTick, "offTick": stroke.physicalReleaseTick,
                    "owners": stroke.owners.map { ["noteEventID": $0.noteEventID.description,
                                                   "startTick": $0.startTick, "endTick": $0.endTick] as [String: Any] }]
        }
        let performance: [String: Any] = [
            "performanceSchemaVersion": 2, "id": id, "leadInSeconds": 1, "duration": 4,
            "source": ["sha256": prepared.identity.scoreRevision, "nativePlanID": plan.id.rawValue,
                       "interpretationProfile": MusicXMLInterpretationProfile.r1PianoReference.id,
                       "physicalKeyPlanSchemaVersion": physical.schemaVersion,
                       "handAllocation": ["keyboardSHA256": configuration.keyboardSHA256],
                       "jointPlanning": try JSONSerialization.jsonObject(with: encoder.encode(configuration))],
            "notes": notes, "pedals": [] as [Int],
            "measures": [["number": 1, "index": 0, "occurrence": 0, "time": 1, "end": fermata ? 3.25 : 3, "beats": 4, "beatType": 4]],
        ]
        let performanceData = try JSONSerialization.data(withJSONObject: performance, options: [.sortedKeys])
        try performanceData.write(to: directory.appendingPathComponent("performance.json"))
        let planData = try encoder.encode(plan)
        try planData.write(to: directory.appendingPathComponent("plan.json"))
        let manifest = RecitalManifest(version: 3, id: id, leadInSeconds: 1,
            performance: .init(file: "performance.json", sha256: recitalTestHash(performanceData)),
            score: .init(file: "score.musicxml", sha256: prepared.identity.scoreRevision),
            plan: .init(file: "plan.json", sha256: recitalTestHash(planData)),
            keyboard: .init(file: "piano-geometry.json", sha256: configuration.keyboardSHA256))
        try encoder.encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
        let entry = RecitalCatalog.Entry(id: id, title: "Archive fixture", composer: "Test", manifest: "manifest.json")
        try encoder.encode(RecitalCatalog(version: 1, pieces: [entry])).write(to: directory.appendingPathComponent("catalog.json"))
        return RecitalArchiveFixture(directory: directory, entry: entry,
            loader: RecitalArchiveLoader(rootURL: directory, preparation: preparation), prepared: prepared)
    } catch {
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
}

func recitalTestHash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}


@MainActor
private func makeRecitalGraph(session: RecitalSession,
                              resolver: any SongLibraryEntryResolving = RecitalGatedLibraryResolver(
                                results: [.failure(.scoreFileNotFound)])) -> LiveAppGraph {
    LiveAppGraph(songLibraryViewModel: SongLibraryViewModelTestHarness.make(),
                 recitalSession: session, songLibraryEntryResolver: resolver)
}

private actor RecitalGatedLibraryResolver: SongLibraryEntryResolving {
    typealias Resolution = Result<ResolvedSongLibraryEntry, SongLibraryEntryResolutionError>
    private let results: [Resolution]
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var finished: Set<Int> = []
    private(set) var requestedSongIDs: [UUID] = []
    var enteredCount: Int { requestedSongIDs.count }

    init(results: [Resolution]) { self.results = results }

    func resolve(songID: UUID) async -> Resolution {
        let attempt = requestedSongIDs.count
        requestedSongIDs.append(songID)
        guard results.indices.contains(attempt) else {
            Issue.record("Unexpected library resolver call \(attempt).")
            return .failure(.scoreFileNotFound)
        }
        if !finished.contains(attempt) {
            await withCheckedContinuation { waiting[attempt] = $0 }
        }
        return results[attempt]
    }

    func finish(_ attempt: Int) {
        finished.insert(attempt)
        waiting.removeValue(forKey: attempt)?.resume()
    }

    func finishAll() {
        for attempt in results.indices { finish(attempt) }
    }
}

private actor RecitalGatedPreparation: ScorePreparationServiceProtocol {
    private let base = ScorePreparationService()
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var finished: Set<Int> = []
    private var releasesAll = false
    private(set) var enteredCount = 0
    private(set) var cancelledCalls: [Int] = []

    func preparePerformanceSource(songID: UUID, from scoreURL: URL,
                                  options: ScorePreparationOptions) async throws -> ScorePreparationInput {
        let attempt = enteredCount
        enteredCount += 1
        if !releasesAll, !finished.contains(attempt) {
            await withCheckedContinuation { waiting[attempt] = $0 }
        }
        if Task.isCancelled { cancelledCalls.append(attempt) }
        return try await base.preparePerformanceSource(songID: songID, from: scoreURL, options: options)
    }

    func finish(_ attempt: Int) {
        finished.insert(attempt)
        waiting.removeValue(forKey: attempt)?.resume()
    }

    func finishAll() {
        releasesAll = true
        for attempt in Array(waiting.keys) { finish(attempt) }
    }
}

private actor RecitalPreparationCounter: ScorePreparationServiceProtocol {
    private let base = ScorePreparationService()
    private(set) var calls = 0

    func preparePerformanceSource(songID: UUID, from scoreURL: URL,
                                  options: ScorePreparationOptions) async throws -> ScorePreparationInput {
        calls += 1
        return try await base.preparePerformanceSource(songID: songID, from: scoreURL, options: options)
    }
}

private func replacingRecitalPreparation(_ value: PreparedScorePerformance,
                                        identity: ScorePreparationIdentity? = nil,
                                        performancePlan: ScorePerformancePlan? = nil) -> PreparedScorePerformance {
    PreparedScorePerformance(identity: identity ?? value.identity, performancePlan: performancePlan ?? value.performancePlan,
        notationProjection: value.notationProjection, writtenNotationProjection: value.writtenNotationProjection,
        attributeTimeline: value.attributeTimeline,
        measureSpans: value.measureSpans, unsupportedNoteCount: value.unsupportedNoteCount,
        scoreContext: value.scoreContext)
}

private func recitalPreparationForReuse(_ fixture: RecitalArchiveFixture, enabled: Bool) async throws
    -> (prepared: PreparedScorePerformance, options: ScorePreparationOptions)? {
    guard enabled else { return nil }
    let loaded = try await fixture.loader.load(fixture.entry)
    return (prepared: loaded.prepared, options: loaded.preparationOptions)
}
