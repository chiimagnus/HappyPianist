import Foundation
import ScorePerformance
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct RecitalPreparationReuseTests {
    @Test func wrongScoreStopsBeforeAnEightyMiBMotionTail() throws {
        let associated = String(repeating: "a", count: 64)
        let selected = String(repeating: "b", count: 64)
        let header = try motionPrefix(title: "Other score", revision: associated)
        let tailSize = 80 * 1_048_576
        var provided = 0
        let version = try RecitalPerformanceFile.matchingVersion(scoreHash: selected) { requested in
            // Model a large payload without allocating it. This is the same read boundary the file opener uses.
            let remaining = header.count + tailSize - provided
            guard remaining > 0 else { return Data() }
            let count = min(requested, remaining)
            let beforeTail = max(0, min(count, header.count - provided))
            let slice = beforeTail == 0 ? Data() : Data(header[provided..<(provided + beforeTail)])
            provided += count
            return slice + Data(repeating: 120, count: count - beforeTail)
        }
        #expect(version == nil)
        #expect(provided <= 64 * 1_024)
        #expect(provided < tailSize)
    }

    @Test(arguments: [false, true])
    func streamedVersionUsesExactBytesForCanonicalAndReorderedFields(_ motionFirst: Bool) throws {
        let associated = String(repeating: "a", count: 64)
        let title = "曲谱 / \"Quotes\""
        let identity = "model:rig:calibration"
        let bytes: Data
        if motionFirst {
            let plan = "{\"sourceScoreIdentity\":{\"scoreRevision\":\"\(associated)\"}}"
            let motion = ["identities": ["score": associated, "plan": associated, "physicalConfiguration": identity]]
            bytes = try JSONSerialization.data(withJSONObject: ["motion": motion, "planJSON": plan,
                "title": title, "version": 1], options: [.prettyPrinted, .sortedKeys])
        } else {
            bytes = try motionPrefix(title: title, revision: associated)
                + Data(repeating: 32, count: 256 * 1_024)
                + Data("""
                    0],"identities":{"score":"\(associated)","plan":"\(associated)","physicalConfiguration":"\(identity)"} } }
                    """.utf8)
        }
        var offset = 0
        let candidate = try RecitalPerformanceFile.matchingVersion(scoreHash: associated) { requested in
            // Short reads split escape sequences and the motion marker across chunk boundaries.
            let end = min(bytes.count, offset + min(requested, 11))
            defer { offset = end }
            return Data(bytes[offset..<end])
        }
        let version = try #require(candidate)
        #expect(version.id == RecitalStageResources.digest(bytes))
        #expect(version.title == title)
        #expect(version.motionPhysicalIdentity == identity)
        #expect(offset == bytes.count)
    }

    private func motionPrefix(title: String, revision: String) throws -> Data {
        let plan = "{\"sourceScoreIdentity\":{\"scoreRevision\":\"\(revision)\"}}"
        let escapedTitle = String(decoding: try JSONEncoder().encode(title), as: UTF8.self)
        let escapedPlan = String(decoding: try JSONEncoder().encode(plan), as: UTF8.self)
        return Data("{\"version\":1,\"title\":\(escapedTitle),\"planJSON\":\(escapedPlan),\"motion\":{\"frames\":[".utf8)
    }

    @Test func switchingBackReusesOnlyTheAlreadyVerifiedPlan() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "recital-plan-reuse-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try await makeRecitalArchiveFixture(parent: root)
        let second = try await makeRecitalArchiveFixture(leadInSeconds: 2, parent: root)
        let score = first.directory.appending(path: "score.musicxml")
        let preparation = PreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: preparation)
        let songID = UUID()

        func writePlan(_ directory: URL, title: String) throws {
            let data = try Data(contentsOf: directory.appending(path: "plan.json"))
            let url = first.directory.appending(path: title + ".hpperformance")
            try JSONSerialization.data(withJSONObject: [
                "version": 1, "title": title, "planJSON": String(decoding: data, as: UTF8.self)
            ]).write(to: url)
        }

        try writePlan(first.directory, title: "First")
        try writePlan(second.directory, title: "Second")
        let choices = try await loader.libraryChoices(for: score, songID: songID, title: "Original")
        let a = try #require(choices.first(where: { $0.title == "First" }))
        let b = try #require(choices.first(where: { $0.title == "Second" }))
        #expect(await preparation.calls == 0)
        let scoreHash = try #require(a.source?.scoreHash)
        let preferred = try await loader.preferredLibraryChoice(for: score, songID: songID, title: "Original",
            previousScoreHash: scoreHash, archiveID: b.id)
        #expect(preferred.preferred == b)
        #expect(preferred.base.source?.performanceFile == nil)
        let changedScore = try await loader.preferredLibraryChoice(for: score, songID: songID, title: "Original",
            previousScoreHash: String(repeating: "0", count: 64), archiveID: b.id)
        #expect(changedScore.preferred == nil)
        #expect(changedScore.base == preferred.base)
        let one = try await loader.load(a)
        let two = try await loader.load(b)
        let again = try await loader.load(a)
        #expect(await preparation.calls == 2)
        #expect(one.planHash != two.planHash)
        #expect(one.planHash == again.planHash)
        #expect(one.audioSequence.midiData == again.audioSequence.midiData)
        #expect(again.duration + 1 == two.duration)

        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: preparation)
        _ = try await reopened.load(a)
        #expect(await preparation.calls == 3)

        let stored = try #require(a.source?.performanceFile)
        let original = try Data(contentsOf: stored)
        try (original + Data([32])).write(to: stored)
        await #expect(throws: RecitalArchiveError.hashMismatch(stored.lastPathComponent)) {
            _ = try await loader.load(a)
        }
        try original.write(to: stored)
        let originalScore = try Data(contentsOf: score)
        try (originalScore + Data([32])).write(to: score)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await loader.load(a)
        }
        #expect(await preparation.calls == 3)
    }

    @Test(arguments: ["note", "gate", "keyboard", "finger", "motion", "ranking", "inferredChoice"])
    func coldPlaybackChecksFrozenFactsWithoutReplayingTheSearchRanking(_ change: String) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "recital-frozen-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeRecitalArchiveFixture(parent: root)
        let score = fixture.directory.appending(path: "score.musicxml")
        let songID = UUID()
        let originalPlan = try Data(contentsOf: fixture.directory.appending(path: "plan.json"))
        let plan = try #require(JSONSerialization.jsonObject(with: originalPlan) as? [String: Any])
        func envelope(_ plan: [String: Any], motion: [String: Any]? = nil) throws -> Data {
            let encodedPlan = try JSONSerialization.data(withJSONObject: plan)
            var json: [String: Any] = ["version": 1, "title": "Frozen",
                                       "planJSON": String(decoding: encodedPlan, as: UTF8.self)]
            if let motion { json["motion"] = motion }
            return try JSONSerialization.data(withJSONObject: json)
        }

        let valid = fixture.directory.appending(path: "valid.hpperformance")
        try envelope(plan).write(to: valid)
        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let choices = try await reopened.libraryChoices(for: score, songID: songID, title: "Original")
        let edition = try #require(choices.first(where: {
            $0.source?.performanceFile?.resolvingSymlinksInPath().standardizedFileURL.path
                == valid.resolvingSymlinksInPath().standardizedFileURL.path
        }))
        let approved = try await reopened.load(edition)
        #expect(approved.prepared.performancePlan == (try JSONDecoder().decode(ScorePerformancePlan.self, from: originalPlan)))

        var changed = plan
        var physical = try #require(plan["physicalKeyPlan"] as? [String: Any])
        var planning = try #require(physical["planning"] as? [String: Any])
        var strokes = try #require(physical["strokes"] as? [[String: Any]])
        var motion: [String: Any]?
        switch change {
        case "note":
            var notes = try #require(plan["noteEvents"] as? [[String: Any]])
            var velocityResolution = try #require(notes[0]["velocityResolution"] as? [String: Any])
            let velocity = try #require(velocityResolution["velocity"] as? Int) - 1
            velocityResolution["velocity"] = velocity
            notes[0]["velocityResolution"] = velocityResolution
            strokes[0]["velocity"] = velocity
            changed["noteEvents"] = notes
        case "gate":
            var performance = try #require(strokes[0]["performance"] as? [String: Any])
            var gate = try #require(performance["mechanicalGate"] as? [String: Any])
            gate["attackStart"] = try #require(gate["attackStart"] as? Double) + 0.001
            performance["mechanicalGate"] = gate
            strokes[0]["performance"] = performance
        case "keyboard":
            var configuration = try #require(planning["configuration"] as? [String: Any])
            configuration["keyboardSHA256"] = String(repeating: "0", count: 64)
            planning["configuration"] = configuration
        case "finger":
            let earlier = try #require(strokes[0]["performance"] as? [String: Any])
            var later = try #require(strokes[1]["performance"] as? [String: Any])
            let oldGate = try #require(earlier["mechanicalGate"] as? [String: Any])
            let newGate = try #require(later["mechanicalGate"] as? [String: Any])
            #expect(try #require(oldGate["releaseEnd"] as? Double) > #require(newGate["attackStart"] as? Double))
            later["finger"] = earlier["finger"]
            strokes[1]["handAssignment"] = strokes[0]["handAssignment"]
            strokes[1]["performance"] = later
        case "motion":
            let stage = try #require(approved.stage)
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: #require(stage.assets))
            let frames = [0, 0.01].map { time in
                RecitalCompleteMotionDocument.Pose(time: time, joints: binding.joints.map(\.rest),
                    morphs: binding.morphs.map { [Double](repeating: 0, count: $0.names.count) })
            }
            motion = [
                "version": 2, "kind": "research-local-trs/v2", "interpolation": RecitalPoseSampling.interpolation,
                "title": "Clip with a mismatched plan", "maximumFrameInterval": 0.04,
                "identities": ["score": approved.scoreHash, "plan": String(repeating: "0", count: 64),
                               "physicalConfiguration": stage.configuration.physicalIdentity],
                "provenance": ["sourceMotionSHA256": String(repeating: "2", count: 64),
                               "method": "test", "morphs": "rest", "limitations": ["test only"]],
                "binding": try JSONSerialization.jsonObject(with: JSONEncoder().encode(binding)),
                "frames": try JSONSerialization.jsonObject(with: JSONEncoder().encode(frames))
            ]
        case "inferredChoice":
            let earlier = try #require(strokes[0]["performance"] as? [String: Any])
            var later = try #require(strokes[1]["performance"] as? [String: Any])
            let used = [earlier["finger"] as? Int, later["finger"] as? Int].compactMap { $0 }
            later["finger"] = try #require((1...5).first { !used.contains($0) })
            strokes[1]["performance"] = later
        case "ranking":
            planning["examinedTransitions"] = try #require(planning["examinedTransitions"] as? Int) + 1
        default: Issue.record("Unrecognized test input")
        }
        physical["planning"] = planning
        physical["strokes"] = strokes
        changed["physicalKeyPlan"] = physical

        // A recomputed outer digest does not prove the stored music, clock, fingers or motion.
        let bytes = try envelope(changed, motion: motion)
        if ["note", "gate", "finger"].contains(change) {
            let archived = try JSONDecoder().decode(RecitalPerformanceFile.self, from: bytes)
            let check = try JSONDecoder().decode(ScorePerformancePlan.self, from: Data(archived.planJSON.utf8))
            #expect(check.physicalKeyValidationIssues.isEmpty)
        }
        let changedFile = fixture.directory.appending(path: "changed.hpperformance")
        try bytes.write(to: changedFile)
        let updated = try await reopened.libraryChoices(for: score, songID: songID, title: "Original")
        let entry = try #require(updated.first(where: {
            $0.source?.performanceFile?.resolvingSymlinksInPath().standardizedFileURL.path
                == changedFile.resolvingSymlinksInPath().standardizedFileURL.path
        }))
        if change == "ranking" || change == "inferredChoice" {
            let result = try await reopened.load(entry)
            #expect(result.duration == approved.duration)
            #expect(result.audioSequence.midiData == approved.audioSequence.midiData)
            let originalStrokes = approved.prepared.performancePlan.physicalKeyPlan?.strokes
            let newStrokes = result.prepared.performancePlan.physicalKeyPlan?.strokes
            if change == "ranking" {
                #expect(newStrokes == originalStrokes)
            } else {
                #expect(newStrokes?[1].performance?.finger != originalStrokes?[1].performance?.finger)
            }
        } else if change == "motion" {
            await #expect(throws: RecitalCompleteMotionError.identity) { _ = try await reopened.load(entry) }
        } else {
            await #expect(throws: RecitalArchiveError.self) { _ = try await reopened.load(entry) }
        }
    }

}

private actor PreparationCounter: ScorePreparationServiceProtocol {
    private(set) var calls = 0

    func preparePerformanceSource(songID: UUID, from scoreURL: URL,
                                  options: ScorePreparationOptions) async throws -> ScorePreparationInput {
        calls += 1
        return try await ScorePreparationService().preparePerformanceSource(songID: songID, from: scoreURL, options: options)
    }
}
