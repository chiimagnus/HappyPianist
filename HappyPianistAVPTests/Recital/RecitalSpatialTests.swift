import Diagnostics
import Foundation
import MusicXML
import Practice
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalSpatialTests {
    @Test func exactMechanicalWindowsDriveKeysThroughAttackHoldAndRelease() throws {
        let motion = try RecitalPianoMotion(performance: performance([note()]))
        for (time, expected) in [(0.0, 0.0), (0.965, 0), (0.9825, 0.5), (1, 1), (1.2, 1),
                                 (1.4, 1), (1.4225, 0.5), (1.445, 0), (2, 0)] {
            #expect(abs(Double(motion.keyDepths(at: time)[39]) - expected) < 0.00001)
        }
        #expect(motion.keyDepths(at: .nan).allSatisfy { $0 == 0 })
        #expect(motion.keyDepths(at: .infinity).allSatisfy { $0 == 0 })
    }

    @Test func allEightyEightKeyIndicesRemainIndependent() throws {
        let motion = try RecitalPianoMotion(performance: performance((21...108).map { note(midi: $0) }))
        #expect(motion.keyDepths(at: 1.1) == Array(repeating: Float(1), count: 88))
        #expect(motion.keyDepths(at: 0) == Array(repeating: Float(0), count: 88))
    }

    @Test(arguments: ["attack", "end", "early", "negative", "release", "infinite", "outside", "zeroAttack", "zeroRelease", "earlyRelease"])
    func invalidOrMissingMechanicalWindowsCannotEnterSpatialPlayback(_ mutation: String) {
        let source: RecitalPerformance.Note
        switch mutation {
        case "attack": source = note(attack: nil)
        case "end": source = note(end: nil)
        case "early": source = note(attack: 1.1)
        case "negative": source = note(attack: -0.1)
        case "release": source = note(end: 1.3)
        case "infinite": source = note(attack: .infinity)
        case "zeroAttack": source = note(attack: 1)
        case "zeroRelease": source = note(end: 1.4)
        case "earlyRelease": source = note(release: 0.9)
        default: source = note(midi: 109)
        }
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            _ = try RecitalPianoMotion(performance: performance([source]))
        }
    }

    @Test func repeatedKeyRequiresTheDeclaredReleaseAndRearmGap() throws {
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            _ = try RecitalPianoMotion(performance: performance([
                note(), note(time: 1.5, release: 1.8, attack: 1.44, end: 1.845)
            ]))
        }
        let motion = try RecitalPianoMotion(performance: performance([
            note(), note(time: 1.5, release: 1.8, attack: 1.445, end: 1.845)
        ]))
        #expect(motion.keyDepths(at: 1.445)[39] == 0)
        #expect(motion.keyDepths(at: 1.6)[39] == 1)
    }

    @Test func rapidRepedalUsesContinuousSharedControllerIntervals() throws {
        let motion = try RecitalPianoMotion(performance: performance([], pedals: [
            .init(time: 1, value: 1), .init(time: 1.01, value: 0), .init(time: 1.02, value: 1)
        ]))
        for boundary in [0.96, 1.005, 1.015, 1.05] {
            #expect(abs(motion.pedalDepth(at: boundary - 1e-8) - motion.pedalDepth(at: boundary + 1e-8)) < 0.00001)
        }
        #expect(motion.pedalDepth(at: 0) == 0)
        #expect(motion.pedalDepth(at: 2) == 1)
        #expect(motion.pedalDepth(at: .nan) == 0)
    }

    @Test func completeSourceIdentityAcceptsOnlyItsOwnKeyboard() throws {
        let assets = assets()
        try assets.validate(keyboardHash: hash)
        for wrong in [nil, "", String(repeating: "b", count: 64)] {
            #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
                try assets.validate(keyboardHash: wrong)
            }
        }
    }

    @Test(arguments: ["emptyFile", "invalidDigest"])
    func motionRequiresAnActualHashedFile(_ mutation: String) {
        var assets = assets()
        assets.motion = .init(file: mutation == "emptyFile" ? "" : "complete-motion.json",
                              sha256: mutation == "invalidDigest" ? "unknown" : hash)
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            try assets.validate(keyboardHash: hash)
        }
    }

    @Test func obsoleteSpatialSchemaCannotDiscardItsBakedMotion() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(assets())) as? [String: Any])
        json["version"] = 1
        let old = try JSONDecoder().decode(RecitalSpatialAssets.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) { try old.validate(keyboardHash: hash) }
    }

    @Test @MainActor func spatialClockRejectsClosedBusyAndReplacedProgramIdentities() async throws {
        let fixture = try await makeRecitalArchiveFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader, diagnostics: InMemoryDiagnosticsReporter())
        session.setMuted(true)
        session.select(fixture.entry)
        let identity = session.spatialProgramID
        #expect(await session.spatialSnapshot(programID: identity) == nil)
        try await waitForRecitalState { session.canPlay }
        #expect(await session.spatialSnapshot(programID: identity) == nil)
        session.spatialState = .open
        let snapshot = try #require(await session.spatialSnapshot(programID: identity))
        #expect(snapshot.seconds == 0)
        #expect(await session.spatialSnapshot(programID: UUID()) == nil)
        session.seek(to: 3)
        #expect(await session.spatialSnapshot(programID: identity) == nil)
        try await waitForRecitalState { !session.isBusy }
        let seek = try #require(await session.spatialSnapshot(programID: identity))
        #expect(seek.seconds == 3)
        session.select(fixture.entry)
        #expect(await session.spatialSnapshot(programID: identity) == nil)
        await session.close()
        #expect(await session.spatialSnapshot(programID: session.spatialProgramID) == nil)
    }

    private let hash = String(repeating: "a", count: 64)

    private func assets() -> RecitalSpatialAssets {
        RecitalSpatialAssets(version: 2, units: "metres", upAxis: "Y", pianistDirection: "+Z",
            performer: .init(file: "performer.usdz", sha256: hash),
            piano: .init(file: "piano.usdz", sha256: hash),
            geometry: .init(file: "piano-geometry.json", sha256: hash),
            performerSourceSha256: hash, rigSourceSha256: hash,
            meshes: [.init(name: "skin", nativeID: "skin", source: .init(nodeIndex: 1, meshIndex: 0, primitiveIndex: 0), vertices: 4, triangles: 2, morphChannels: [])],
            pianoSourceSha256: hash,
            joints: [.init(name: "root", parent: nil, translation: [0, 0, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1])])
    }

    private func note(midi: Int = 60, time: Double = 1, release: Double = 1.4,
                      attack: Double? = 0.965, end: Double? = 1.445) -> RecitalPerformance.Note {
        .init(id: "\(midi)-\(time)", attackEventID: "\(midi)-\(time)",
              attackEventIDs: ["\(midi)-\(time)"], midi: midi, time: time, nativeTime: time - 1,
              release: release, nativeRelease: release - 1, velocity: 0.5, hand: "right",
              sourceHandAssignment: .init(hand: .right, provenance: .heuristic),
              performanceHandAssignment: .init(hand: .right, provenance: .heuristic),
              handAssignmentReason: "native-joint-hand-fingering", finger: 3, fingeringSource: .planned,
              tick: 0, offTick: 480, owners: [], attackStart: attack, releaseEnd: end)
    }

    private func performance(_ notes: [RecitalPerformance.Note], pedals: [RecitalPerformance.Pedal] = []) -> RecitalPerformance {
        .init(performanceSchemaVersion: 2, id: "motion-test", leadInSeconds: 1, duration: 4,
              source: .init(handAllocation: nil, sha256: hash, nativePlanID: "test", interpretationProfile: "test",
                            physicalKeyPlanSchemaVersion: 3, jointPlanning: .init(keyboardSHA256: hash)),
              notes: notes, pedals: pedals, measures: [])
    }
}

@MainActor
func waitForRecitalState(_ condition: @MainActor () -> Bool, timeout: Duration = .seconds(8)) async throws {
    let clock = ContinuousClock(), deadline = clock.now.advanced(by: timeout)
    while !condition(), clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "Native state did not reach its required condition")
}
