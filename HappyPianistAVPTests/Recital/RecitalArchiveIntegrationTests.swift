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
        #expect(program.scorePaper != nil)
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
        #expect(session.durationSeconds == 4)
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
        let score = fixture.directory.appending(path: "score.musicxml")
        let renamed = fixture.directory.appending(path: "renamed.musicxml")
        let bytes = try Data(contentsOf: score)
        try bytes.write(to: renamed)
        let version = try writeLinkedTestPerformance(fixture, titled: "Edition")
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let songID = UUID()
        let versions = try await loader.libraryChoices(for: renamed, songID: songID, title: "Renamed")
        let matchingFile = versions.last?.source?.performanceFile
        #expect(versions.count == 2 && matchingFile == version)

        try (bytes + Data(" ".utf8)).write(to: renamed)
        let afterEdit = try await loader.libraryChoices(for: renamed, songID: songID, title: "Renamed")
        #expect(afterEdit.count == 1 && afterEdit.last?.source?.performanceFile == nil)
    }

    @MainActor @Test func replacingLibraryRequestClearsPreviousProgramAndIgnoresStaleClose() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader)
        let graph = makeRecitalGraph(session: session)
        graph.requestLibrarySong(testWindowChoice("First"))
        let first = try #require(graph.libraryRequest)
        session.select(fixture.entry)
        let deadline = ContinuousClock().now.advanced(by: .seconds(5))
        while session.isBusy, ContinuousClock().now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(session.program != nil)
        graph.requestLibrarySong(testWindowChoice("Second"))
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

        graph.requestLibrarySong(testWindowChoice("Earlier"), openRecital: openRecital)
        let earlier = try #require(graph.libraryRequest)
        graph.requestLibrarySong(testWindowChoice("First"), openRecital: openRecital)
        let first = try #require(graph.libraryRequest)
        graph.requestLibrarySong(testWindowChoice("Second"), openRecital: openRecital)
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

        graph.requestLibrarySong(testWindowChoice("Third"))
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

        let keyboardBytes = try await fixture.loader.loadStage().geometryBytes
        let regenerated = try await prepareTestScorePerformance(
            songID: decoded.sourceScoreIdentity.songID,
            from: fixture.directory.appendingPathComponent("score.musicxml"),
            options: loaded.preparationOptions,
            planning: .init(configuration: try #require(loaded.planningConfiguration),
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
        #expect(loaded.duration == 4.25)
        // An old archive's detached timings cannot replace the clock derived from the native score.
        let obsolete = fixture.directory.appending(path: "performance.json")
        try Data(#"{"duration":1,"notes":[],"pedals":[],"measures":[]}"#.utf8).write(to: obsolete)
        let unchanged = try await fixture.loader.load(fixture.entry, reusing: previous)
        #expect(unchanged.duration == loaded.duration)
        #expect(unchanged.audioSequence.midiData == loaded.audioSequence.midiData)
    }

    @Test func sharedUnisonArchiveKeepsBothNotationOwnersAndOnePhysicalContact() async throws {
        let fixture = try await makeRecitalArchiveFixture(sharedUnison: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let loaded = try await fixture.loader.load(fixture.entry)
        #expect(loaded.prepared.performancePlan.noteEvents.count == 3)
        #expect(loaded.performance.notes.count == 2 && loaded.contactTimeline.contacts.count == 2)
        let shared = try #require(loaded.performance.notes.first)
        #expect(shared.attackEventIDs.count == 2 && shared.attackEventIDs.contains(shared.id))
        #expect(loaded.notationOverlay(at: 1.1).activeEventIDs.count == 2)
        #expect(loaded.notationOverlay(at: 1.4).activeEventIDs.count == 1)
        #expect(loaded.notationOverlay(at: 1.6).activeEventIDs.count == 1)
        #expect(loaded.timeline.events.filter {
            if case .noteOn(midi: 60, velocity: _) = $0.kind { return true }
            return false
        }.count == 1)
        let physical = try #require(loaded.prepared.performancePlan.physicalKeyPlan?.strokes.first)
        #expect(shared.velocity == physical.velocity)
        #expect(physical.owners.count == 2 && Set(physical.owners.map(\.endTick)).count == 2)
    }

    @Test(arguments: ["missing-group", "empty-group", "duplicate-group", "foreign-group", "wrong-attack", "schema"], [false, true])
    func rehashedSharedAttackForgeryCannotLoad(_ mutation: String, _ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture(sharedUnison: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var physical = object["physicalKeyPlan"] as! [String: Any]
            var strokes = physical["strokes"] as! [[String: Any]]
            let ids = strokes[0]["attackEventIDs"] as! [[String: Any]]
            switch mutation {
            case "missing-group": strokes[0].removeValue(forKey: "attackEventIDs")
            case "empty-group": strokes[0]["attackEventIDs"] = [] as [[String: Any]]
            case "duplicate-group": strokes[0]["attackEventIDs"] = [ids[0], ids[0]]
            case "foreign-group": strokes[0]["attackEventIDs"] = [ids[0], strokes[1]["id"] as! [String: Any]]
            case "wrong-attack": strokes[0]["id"] = strokes[1]["id"]
            default: physical["schemaVersion"] = 1
            }
            physical["strokes"] = strokes
            object["physicalKeyPlan"] = physical
        }
        await #expect(throws: (any Error).self) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: ["source-hand", "performed-hand", "attack", "release", "missing-attack", "missing-end", "lead", "algorithm",
                      "candidate", "tempo", "pedal", "old-profile", "old-physical-schema"], [false, true])
    func rehashedPlanCannotReplaceTheCoreDecision(_ mutation: String, _ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture(withPedal: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var physical = object["physicalKeyPlan"] as! [String: Any]
            var strokes = physical["strokes"] as! [[String: Any]]
            var decision = strokes[0]["performance"] as! [String: Any]
            var gate = decision["mechanicalGate"] as! [String: Any]
            var planning = physical["planning"] as! [String: Any]
            var configuration = planning["configuration"] as! [String: Any]
            switch mutation {
            case "source-hand", "performed-hand":
                let field = mutation == "source-hand" ? "sourceHandAssignment" : "handAssignment"
                var assignment = strokes[0][field] as! [String: Any]
                assignment["hand"] = assignment["hand"] as! String == "left" ? "right" : "left"
                strokes[0][field] = assignment
            case "attack": gate["attackStart"] = (gate["attackStart"] as! Double) - 0.001
            case "release": gate["releaseEnd"] = (gate["releaseEnd"] as! Double) + 0.001
            case "missing-attack": gate.removeValue(forKey: "attackStart")
            case "missing-end": gate.removeValue(forKey: "releaseEnd")
            case "lead": configuration["leadInSeconds"] = 2
            case "algorithm": configuration["algorithmID"] = "unknown"
            case "candidate": configuration["candidateIndex"] = 1
            case "tempo":
                var tempos = object["tempoEvents"] as! [[String: Any]]
                tempos[0]["quarterBPM"] = 95
                object["tempoEvents"] = tempos
            case "pedal":
                var controllers = object["controllerEvents"] as! [[String: Any]]
                controllers[0]["value"] = 42
                object["controllerEvents"] = controllers
            case "old-profile": physical["interpretationProfileID"] = "r1-piano-physical-ownership-v5"
            default: physical["schemaVersion"] = 2
            }
            decision["mechanicalGate"] = gate
            strokes[0]["performance"] = decision
            physical["strokes"] = strokes
            planning["configuration"] = configuration
            physical["planning"] = planning
            object["physicalKeyPlan"] = physical
        }
        await #expect(throws: (any Error).self) {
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
        let alternateKeyboard = String(repeating: "a", count: 64)
        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var physical = object["physicalKeyPlan"] as! [String: Any]
            var planning = physical["planning"] as! [String: Any]
            var configuration = planning["configuration"] as! [String: Any]
            configuration["keyboardSHA256"] = alternateKeyboard
            planning["configuration"] = configuration
            physical["planning"] = planning
            object["physicalKeyPlan"] = physical
        }
        await #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
        }
    }

    @Test(arguments: [false, true])
    func missingPlanningCannotEnterCurrentArchive(_ reuse: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let previous = try await recitalPreparationForReuse(fixture, enabled: reuse)
        try fixture.rewriteJSON("plan.json", reference: "plan") { object in
            var physical = object["physicalKeyPlan"] as! [String: Any]
            physical.removeValue(forKey: "planning")
            object["physicalKeyPlan"] = physical
        }
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await fixture.loader.load(fixture.entry, reusing: previous)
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
        let path = fixture.directory.appendingPathComponent("plan.json")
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
                ? String(repeating: "0", count: 64) : first.planningConfiguration?.keyboardSHA256))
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
        let keyboardBytes = try await fixture.loader.loadStage().geometryBytes
        let regenerated = try await prepareTestScorePerformance(
            songID: first.prepared.identity.songID, from: scoreURL,
            options: first.preparationOptions,
            planning: .init(configuration: try #require(first.planningConfiguration),
                keyboardLayout: try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardBytes)))
        let planObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(regenerated.performancePlan)) as! [String: Any]
        try fixture.rewriteJSON("plan.json", reference: "plan") { $0 = planObject }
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

    @MainActor @Test func retryReloadsOnlyTheRequestedLibraryVersion() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let score = fixture.directory.appending(path: "score.musicxml")
        let selected = SongLibraryEntry(id: UUID(), displayName: "Selected")
        let owner = ResolvedSongLibraryEntry(entry: selected, scoreURL: score)
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let performance = try writeLinkedTestPerformance(fixture, titled: "Selected version")
        _ = try writeLinkedTestPerformance(fixture, titled: "Other version")
        let choices = try await loader.libraryChoices(for: score, songID: selected.id, title: selected.displayName)
        let chosen = try #require(choices.first(where: { $0.source?.performanceFile == performance }))
        let resolver = RecitalGatedLibraryResolver(results: [
            .failure(.scoreFileNotFound), .success(owner), .success(owner)
        ])
        await resolver.finishAll()
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(chosen)
        let request = try #require(graph.libraryRequest)

        await graph.loadLibrarySong(request)
        #expect(session.errorMessage != nil && session.requiresReloadAfterError)
        #expect(session.requestedArchive == nil && session.program == nil && !session.isLoading && !session.isBusy)
        #expect(graph.libraryRequest == request && session.presentationID == request.id)

        let original = try Data(contentsOf: performance)
        try (original + Data(" ".utf8)).write(to: performance)
        await graph.loadLibrarySong(request)
        try await waitForRecitalState { !session.isBusy && session.errorMessage != nil }
        #expect(session.requests(chosen))
        #expect(session.program == nil && !session.canPlay)
        #expect(session.errorMessage == RecitalArchiveError.hashMismatch(performance.lastPathComponent).localizedDescription)
        #expect(session.requiresReloadAfterError)

        try original.write(to: performance)
        await graph.loadLibrarySong(request)
        try await waitForRecitalState { session.canPlay }
        #expect(graph.libraryRequest == request && session.program?.entry == chosen)
        #expect(session.errorMessage == nil)
        let programID = session.spatialProgramID
        let cancelledRetry = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await graph.loadLibrarySong(request)
        }
        await cancelledRetry.value
        #expect(session.spatialProgramID == programID && session.program?.entry == chosen)
        #expect(session.canPlay && !session.isLoading && session.errorMessage == nil)
        await session.close()
    }

    @MainActor @Test(arguments: [false, true])
    func lateResolutionCannotOverwriteAnotherAttemptForTheSameRequest(_ cancelOldAttempt: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(
            loader: fixture.loader, initiallyMuted: true
        )
        let entry = SongLibraryEntry(id: UUID(), displayName: "Recital")
        let resolver = RecitalGatedLibraryResolver(results: [
            .success(ResolvedSongLibraryEntry(entry: entry,
                scoreURL: fixture.directory.appendingPathComponent("score.musicxml"))),
            .failure(.scoreFileNotFound)
        ])
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        let scoreURL = fixture.directory.appendingPathComponent("score.musicxml")
        let choices = try await session.loader.libraryChoices(for: scoreURL, songID: entry.id, title: entry.displayName)
        graph.requestLibrarySong(try #require(choices.first))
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
        #expect(session.errorMessage == SongLibraryEntryResolutionError.scoreFileNotFound.localizedDescription)
        #expect(await resolver.requestedSongIDs == [entry.id, entry.id])
        await session.close()
    }

    @MainActor @Test(arguments: [false, true], [false, true])
    func lateLibraryRequestCannotChangeNewRequest(_ oldSucceeds: Bool, _ completeNewRequest: Bool) async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let other = try await makeRecitalArchiveFixture(fermata: true, id: "alternate")
        defer { try? FileManager.default.removeItem(at: other.directory) }
        let firstSong = SongLibraryEntry(id: UUID(), displayName: "First")
        let secondSong = SongLibraryEntry(id: UUID(), displayName: "Second")
        let firstScore = fixture.directory.appendingPathComponent("score.musicxml")
        let secondScore = other.directory.appendingPathComponent("score.musicxml")
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let firstChoices = try await loader.libraryChoices(for: firstScore, songID: firstSong.id, title: firstSong.displayName)
        let secondChoices = try await loader.libraryChoices(for: secondScore, songID: secondSong.id, title: secondSong.displayName)
        let initial = try #require(firstChoices.first)
        let alternate = try #require(secondChoices.first)
        let resolver = RecitalGatedLibraryResolver(results: [
            oldSucceeds ? .success(ResolvedSongLibraryEntry(entry: firstSong,
                scoreURL: firstScore))
                : .failure(.scoreFileNotFound),
            .success(ResolvedSongLibraryEntry(entry: secondSong, scoreURL: secondScore))
        ])
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(initial)
        let firstRequest = try #require(graph.libraryRequest)
        let first = Task { await graph.loadLibrarySong(firstRequest) }
        var second: Task<Void, Never>?
        do {
            await TestAsyncWait.until("first library request to enter its resolver") { @Sendable in
                await resolver.enteredCount == 1
            }
            try #require(await resolver.enteredCount == 1)
            graph.requestLibrarySong(alternate)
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
        let song = SongLibraryEntry(id: UUID(), displayName: "Recital")
        let resolved = ResolvedSongLibraryEntry(entry: song,
            scoreURL: fixture.directory.appendingPathComponent("score.musicxml"))
        let resolver = RecitalGatedLibraryResolver(results: [
            oldSucceeds ? .success(resolved) : .failure(.scoreFileNotFound),
            .success(resolved)
        ])
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let choices = try await loader.libraryChoices(for: resolved.scoreURL, songID: song.id, title: song.displayName)
        let choice = try #require(choices.first)
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let graph = makeRecitalGraph(session: session, resolver: resolver)
        graph.requestLibrarySong(choice)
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
            graph.requestLibrarySong(choice)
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
            #expect(session.program?.entry == choice && !session.isLoading && session.errorMessage == nil)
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
        graph.requestLibrarySong(testWindowChoice("First"))
        let first = try #require(graph.libraryRequest)
        var commands: [String] = []
        // Opening the destination may reenter before its activation is observed.
        let returned = graph.returnToLibrary(presentationID: first.id, openLibrary: {
            #expect(graph.libraryRequest == nil && session.presentationID == nil)
            #expect(graph.pendingLibraryActivationID == first.id)
            commands.append("library")
            graph.requestLibrarySong(testWindowChoice("Reopened")) { identity in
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
            graph.requestLibrarySong(testWindowChoice("Newest")) { identity in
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
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: preparation)
        let work = SongLibraryEntry(id: UUID(), displayName: "Linked")
        let owner = ResolvedSongLibraryEntry(entry: work, scoreURL: fixture.directory.appendingPathComponent("score.musicxml"))
        let performance = try writeLinkedTestPerformance(fixture, titled: "Replacement")
        let choices = try await loader.libraryChoices(for: owner.scoreURL, songID: work.id, title: work.displayName)
        let bare = try #require(choices.first)
        let edition = try #require(choices.first(where: { $0.source?.performanceFile == performance }))
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let first = UUID(), replacement = UUID()
        session.prepareSelection(presentation: first)
        await session.loadLibrarySource(presentation: first, selection: bare) { owner }
        var closing: Task<Bool, Never>?
        var newSelection: Task<Void, Never>?
        do {
            await TestAsyncWait.until("selection to enter real score preparation") { @Sendable in
                await preparation.enteredCount == 1
            }
            try #require(await preparation.enteredCount == 1)
            #expect(session.isLoading && session.program == nil && session.requests(bare))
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
                newSelection = Task {
                    await session.loadLibrarySource(presentation: replacement, selection: edition) { owner }
                }
                #expect(!session.endPresentation(first))
                #expect(session.presentationID == replacement && session.isLoading)
            }
            await preparation.finish(0)
            if let closing { #expect(await closing.value) }
            await newSelection?.value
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
                #expect(session.program?.entry == edition)
                #expect(session.presentationID == replacement && !session.isLoading && session.errorMessage == nil)
                #expect(await session.close(presentation: replacement))
            }
            await preparation.finishAll()
            session.prepareSelection(presentation: replacement)
            await session.loadLibrarySource(presentation: replacement, selection: edition) { owner }
            try await waitForRecitalState { session.canPlay }
            #expect(session.program?.entry == edition && !session.isLoading && session.errorMessage == nil)
            #expect(await session.close(presentation: replacement))
        } catch {
            newSelection?.cancel()
            await preparation.finishAll()
            _ = await closing?.value
            await newSelection?.value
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

@MainActor
private func makeRecitalGraph(session: RecitalSession,
                              resolver: any SongLibraryEntryResolving = RecitalGatedLibraryResolver(
                                results: [.failure(.scoreFileNotFound)])) -> LiveAppGraph {
    let defaults = UserDefaults(suiteName: "fixture-" + UUID().uuidString)!
    return LiveAppGraph(songLibraryViewModel: SongLibraryViewModel(defaults: defaults),
                 recitalSession: session, songLibraryEntryResolver: resolver)
}

private func testWindowChoice(_ title: String) -> RecitalCatalog.Entry {
    // One fake leaf only for window lifecycle tests that never invoke the reader.
    .init(id: title, title: title, composer: "", manifest: "",
          source: .init(songID: UUID(), scoreURL: URL(fileURLWithPath: "/unopened-fixture.musicxml"),
                        scoreHash: String(repeating: "0", count: 64), performanceFile: nil, folderURL: nil))
}

private func writeLinkedTestPerformance(_ fixture: RecitalArchiveFixture, titled title: String) throws -> URL {
    let plan = try String(contentsOf: fixture.directory.appending(path: "plan.json"), encoding: .utf8)
    let file = fixture.directory.appending(path: title + ".hpperformance")
    try JSONSerialization.data(withJSONObject: ["version": 1, "title": title, "planJSON": plan],
        options: [.sortedKeys]).write(to: file)
    return file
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
