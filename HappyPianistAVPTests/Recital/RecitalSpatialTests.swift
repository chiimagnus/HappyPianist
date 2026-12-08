import Diagnostics
import Foundation
import MusicXML
import Practice
import Testing
import RealityKit
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalSpatialTests {

    @MainActor @Test(arguments: ["audience", "keyboard", "side"])
    func roomViewpointsPreserveRealHeightAndKeepTheObserverInside(_ name: String) throws {
        let viewpoint: RecitalSession.SpatialViewpoint
        let eye: SIMD3<Float>, target: SIMD3<Float>
        switch name {
        case "audience": viewpoint = .audience; eye = [3.8, 0, 2.9]; target = [0, 0, -0.64]
        case "keyboard": viewpoint = .keyboard; eye = [2.4, 0, 1.8375]; target = [0, 0, 0.075]
        default: viewpoint = .side; eye = [1.7, 0, -0.24]; target = [0, 0, 0.55]
        }
        let transform = RecitalSpatialRuntime.viewpointTransform(viewpoint)
        let placedEye = transform.matrix * SIMD4(eye, 1)
        #expect(simd_length(SIMD3(placedEye.x, placedEye.y, placedEye.z)) < 0.000001)
        #expect(transform.scale == .one && transform.translation.y == 0)
        #expect(simd_distance(transform.rotation.act([0, 1, 0]), [0, 1, 0]) < 0.000001)
        let viewedTarget = transform.matrix * SIMD4(target, 1)
        #expect(abs(viewedTarget.x) < 0.000001 && viewedTarget.z < 0)
        for height: Float in [0.9, 1.2, 1.6, 2.0] {
            let sourceEye = transform.matrix.inverse * SIMD4<Float>(0, height, 0, 1)
            #expect(abs(sourceEye.y - height) < 0.000001)
            #expect(sourceEye.x > -4.45 && sourceEye.x < 4.45)
            #expect(sourceEye.z > -5.1 && sourceEye.z < 3.7)
        }
    }

    @Test(arguments: ["emptyRoom", "invalidProbeHash", "sourceHash", "emptyMesh", "triangles",
                      "imageWidth", "imageLimit", "coincidentLight", "color", "intensity", "cone", "radius"])
    func roomContractRejectsInvalidGeometryImageAndPhotometricValues(_ mutation: String) throws {
        var value: [String: Any] = [
            "room": ["file": "room.usdz", "sha256": hash],
            "radiance": ["file": "room.exr", "sha256": hash],
            "sourceSha256": hash, "meshCount": 79, "triangleCount": 21_624,
            "radianceWidth": 1_024, "radianceHeight": 512,
            "sun": ["color": [1, 0.9, 0.8], "position": [-4, 4, 0], "target": [0, 0, 0], "intensity": 2.6],
            "accent": ["light": ["color": [1, 0.9, 0.8], "position": [2, 4, -2], "target": [0, 0, 0], "intensity": 100],
                       "innerAngleDegrees": 5, "outerAngleDegrees": 35, "attenuationRadius": 12]
        ]
        var sun = try #require(value["sun"] as? [String: Any])
        var accent = try #require(value["accent"] as? [String: Any])
        switch mutation {
        case "emptyRoom": value["room"] = ["file": "", "sha256": hash]
        case "invalidProbeHash": value["radiance"] = ["file": "room.exr", "sha256": "unknown"]
        case "sourceHash": value["sourceSha256"] = "wrong"
        case "emptyMesh": value["meshCount"] = 0
        case "triangles": value["triangleCount"] = 2_000_001
        case "imageWidth": value["radianceWidth"] = 1_023
        case "imageLimit": value["radianceWidth"] = 4_096; value["radianceHeight"] = 2_048
        case "coincidentLight": sun["position"] = [0, 0, 0]
        case "color": sun["color"] = [1, -0.1, 0.8]
        case "intensity": sun["intensity"] = -1
        case "cone": accent["innerAngleDegrees"] = 45
        default: accent["attenuationRadius"] = 0
        }
        value["sun"] = sun; value["accent"] = accent
        let environment = try JSONDecoder().decode(RecitalSpatialAssets.Environment.self,
            from: JSONSerialization.data(withJSONObject: value))
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) { try environment.validate() }
    }


    @Test func exactMechanicalWindowsDriveKeysThroughAttackHoldAndRelease() throws {
        let motion = try RecitalPianoMotion(performance: performance([note()]))
        for (time, expected) in [(0.0, 0.0), (0.965, 0), (0.9825, 0.5), (1, 1), (1.2, 1),
                                 (1.4, 1), (1.4225, 0.5), (1.445, 0), (2, 0)] {
            #expect(abs(Double(motion.keyDepths(at: time)[39]) - expected) < 0.00001)
        }
        #expect(motion.keyDepths(at: .nan).allSatisfy { $0 == 0 })
        #expect(motion.keyDepths(at: .infinity).allSatisfy { $0 == 0 })
    }


    @Test func compressedRepeatedKeyWindowsReturnFullyBeforeNextAttack() throws {
        let contacts = PianoKeyContactTimeline(contacts: [
            .init(occurrenceID: "first", midiNote: 60, staff: 1,
                  handAssignment: .init(hand: .right, provenance: .heuristic), fingerings: [],
                  velocity: 64, guideID: nil, stepIndex: nil, carriedIn: false,
                  timing: .scheduled(onsetSeconds: 0, releaseSeconds: 1)),
            .init(occurrenceID: "second", midiNote: 60, staff: 1,
                  handAssignment: .init(hand: .right, provenance: .heuristic), fingerings: [],
                  velocity: 64, guideID: nil, stepIndex: nil, carriedIn: false,
                  timing: .scheduled(onsetSeconds: 1 + 8e-8, releaseSeconds: 2))
        ])
        let mechanical = try PianoMechanicalContactTimeline(nativeContacts: contacts, leadInSeconds: 1)
        let first = try #require(mechanical.gates.first { $0.occurrenceID == "first" })
        let second = try #require(mechanical.gates.first { $0.occurrenceID == "second" })
        try #require(first.releaseEnd == second.attackStart)
        try #require(first.releaseEnd > first.noteOff && first.releaseEnd - first.noteOff < 1e-7)
        try #require(second.noteOn > second.attackStart && second.noteOn - second.attackStart < 1e-7)
        let motion = try RecitalPianoMotion(performance: performance(mechanical.gates.map {
            note(time: $0.noteOn, release: $0.noteOff, attack: $0.attackStart, end: $0.releaseEnd)
        }))
        let boundary = first.releaseEnd
        #expect(motion.keyDepths(at: first.noteOff)[39] == 1)
        #expect(motion.keyDepths(at: second.noteOn)[39] == 1)
        #expect(motion.keyDepths(at: boundary)[39].bitPattern == Float(0).bitPattern)
        for time in [boundary.nextDown, boundary.nextUp] {
            #expect(abs(motion.keyDepths(at: time)[39]) < 0.000001)
        }
    }

    @Test(arguments: [Double.leastNonzeroMagnitude, Double.leastNormalMagnitude, 5e-8,
                      Double(1e-7).nextDown, 1e-7, Double(1e-7).nextUp, 0.035, 0.045,
                      Double.greatestFiniteMagnitude / 4])
    func positiveMechanicalIntervalsUseTheirEntireDeclaredRange(_ duration: Double) throws {
        let strike = duration, release = 2 * duration, end = 3 * duration
        let motion = try RecitalPianoMotion(performance: performance([
            note(time: strike, release: release, attack: 0, end: end)
        ]))
        let boundaries: [(Double, Float)] = [(0, 0), (strike, 1), (release, 1), (end, 0), (end.nextUp, 0)]
        for (time, expected) in boundaries {
            let depths = motion.keyDepths(at: time)
            #expect(depths[39].bitPattern == expected.bitPattern)
            #expect(depths.enumerated().allSatisfy { $0.offset == 39 || $0.element == 0 })
            #expect(depths.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
        }
        let attackMidpoint = strike / 2
        if attackMidpoint > 0 && attackMidpoint < strike {
            #expect(abs(motion.keyDepths(at: attackMidpoint)[39] - 0.5) < 0.000001)
        }
        let releaseMidpoint = release + (end - release) / 2
        if releaseMidpoint > release && releaseMidpoint < end {
            #expect(abs(motion.keyDepths(at: releaseMidpoint)[39] - 0.5) < 0.000001)
        }
    }

    @Test func adjacentRepresentableTimesKeepMechanicalEndpoints() throws {
        for start in [0.0, 1.0] {
            let strike = start.nextUp, release = strike.nextUp, end = release.nextUp
            let motion = try RecitalPianoMotion(performance: performance([
                note(time: strike, release: release, attack: start, end: end)
            ]))
            let boundaries: [(Double, Float)] = [
                (start.nextDown, 0), (start, 0), (strike, 1), (release, 1), (end, 0), (end.nextUp, 0)
            ]
            for (time, expected) in boundaries {
                #expect(motion.keyDepths(at: time)[39].bitPattern == expected.bitPattern)
            }
        }
    }

    @Test func ordinaryMechanicalWindowsPreserveExactDyadicPhaseSamples() throws {
        let samples: [(Double, Float)] = [(0, 0), (0.25, 53.0 / 512.0), (0.5, 0.5),
                                         (0.75, 459.0 / 512.0), (1, 1)]
        for duration in [0.000001, 0.035, 0.045] {
            let release = 2 * duration, end = 3 * duration
            let motion = try RecitalPianoMotion(performance: performance([
                note(time: duration, release: release, attack: 0, end: end)
            ]))
            for (phase, expected) in samples {
                #expect(motion.keyDepths(at: duration * phase)[39].bitPattern == expected.bitPattern)
                let time = release + (end - release) * phase
                #expect(motion.keyDepths(at: time)[39].bitPattern == (1 - expected).bitPattern)
            }
        }
    }

    @Test func allEightyEightKeyIndicesRemainIndependent() throws {
        let motion = try RecitalPianoMotion(performance: performance((21...108).map { note(midi: $0) }))
        #expect(motion.keyDepths(at: 1.1) == Array(repeating: Float(1), count: 88))
        #expect(motion.keyDepths(at: 0) == Array(repeating: Float(0), count: 88))
    }

    @Test(arguments: ["attack", "end", "early", "negative", "release", "infinite", "outside", "zeroAttack", "zeroRelease", "earlyRelease",
                      "nanAttack", "nanStrike", "nanRelease", "nanEnd"])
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
        case "nanAttack": source = note(attack: .nan)
        case "nanStrike": source = note(time: .nan)
        case "nanRelease": source = note(release: .nan)
        case "nanEnd": source = note(end: .nan)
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
