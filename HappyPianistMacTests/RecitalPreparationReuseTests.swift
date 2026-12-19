import Foundation
import ScorePerformance
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct RecitalPreparationReuseTests {
    @Test func switchingBackReusesOnlyTheAlreadyVerifiedPlan() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "recital-plan-reuse-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try await makeRecitalArchiveFixture(parent: root)
        let second = try await makeRecitalArchiveFixture(leadInSeconds: 2, parent: root)
        let score = first.directory.appending(path: "score.musicxml")
        let preparation = PreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: preparation, localRootURL: root)
        let songID = UUID()

        func importPlan(_ directory: URL, title: String) async throws -> RecitalCatalog.Entry {
            let data = try Data(contentsOf: directory.appending(path: "plan.json"))
            let url = root.appending(path: title + ".hpperformance")
            try JSONSerialization.data(withJSONObject: [
                "version": 1, "title": title, "planJSON": String(decoding: data, as: UTF8.self)
            ]).write(to: url)
            return try await loader.importVersion(from: url, for: songID, ownerScoreURL: score)
        }

        let a = try await importPlan(first.directory, title: "First")
        let b = try await importPlan(second.directory, title: "Second")
        #expect(await preparation.calls == 2)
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

        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: preparation, localRootURL: root)
        _ = try await reopened.load(a)
        #expect(await preparation.calls == 3)

        let stored = root.appending(path: try #require(a.source?.performanceFile))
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
        let writer = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(), localRootURL: root)
        let originalPlan = try Data(contentsOf: fixture.directory.appending(path: "plan.json"))
        let plan = try #require(JSONSerialization.jsonObject(with: originalPlan) as? [String: Any])
        func envelope(_ plan: [String: Any], motion: [String: Any]? = nil) throws -> Data {
            let encodedPlan = try JSONSerialization.data(withJSONObject: plan)
            var json: [String: Any] = ["version": 1, "title": "Frozen",
                                       "planJSON": String(decoding: encodedPlan, as: UTF8.self)]
            if let motion { json["motion"] = motion }
            return try JSONSerialization.data(withJSONObject: json)
        }

        let valid = root.appending(path: "valid.hpperformance")
        try envelope(plan).write(to: valid)
        let edition = try await writer.importVersion(from: valid, for: songID, ownerScoreURL: score)
        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(), localRootURL: root)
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
        let rejected = root.appending(path: "changed.hpperformance")
        try bytes.write(to: rejected)
        await #expect(throws: (any Error).self) {
            _ = try await writer.importVersion(from: rejected, for: songID, ownerScoreURL: score)
        }
        let digest = RecitalStageResources.digest(bytes)
        let authenticPath = root.appending(path: try #require(edition.source?.performanceFile))
        let stored = authenticPath.deletingLastPathComponent().appending(path: digest + ".hpperformance")
        #expect(!FileManager.default.fileExists(atPath: stored.path))
        try bytes.write(to: stored)
        let candidate = try await reopened.preferredLibraryChoice(for: score, songID: songID, title: "Original",
            previousScoreHash: approved.scoreHash, archiveID: digest)
        let entry = try #require(candidate.preferred)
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
