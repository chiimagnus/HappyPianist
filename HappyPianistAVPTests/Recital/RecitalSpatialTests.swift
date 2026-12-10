import Diagnostics
import MusicCore
import Foundation
import MusicXML
import Practice
import Testing
import RealityKit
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
        let session = RecitalSession(
            loader: fixture.loader, diagnostics: InMemoryDiagnosticsReporter(), initiallyMuted: true
        )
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

    #if DEBUG && targetEnvironment(simulator)
    @Test func shortResearchExcerptSamplesClosedEndpointsButNeverClampsASeek() throws {
        let end = 6.67
        let preview = try RecitalResearchMotion(input: researchExcerpt(end: end, times: [0, end]),
                                               assets: assets(rootName: "pelvis"), duration: 12)
        #expect(preview.window == 0...end)
        let first = try #require(preview.pose(at: 0))
        let final = try #require(preview.pose(at: end))
        #expect(first.joints[0].position == [0, 1, 0])
        #expect(final.joints[0].position == [0.25, 1, 0])
        #expect(preview.pose(at: end.nextUp) == nil)
        #expect(preview.pose(at: 12) == nil)
        #expect(preview.pose(at: .nan) == nil)
        #expect(preview.pose(at: .infinity) == nil)
        #expect(preview.pose(at: Double(0).nextDown) == nil)
        let backInside = try #require(preview.pose(at: end / 2))
        #expect(backInside.joints[0].position == [0.125, 1, 0])
    }

    @Test func researchExcerptMustMatchItsExplicitWindowAndFitTheFullClock() throws {
        let assets = assets(rootName: "pelvis")
        #expect(throws: RecitalCompleteMotionError.shape) {
            _ = try RecitalResearchMotion(input: researchExcerpt(end: 6.67, times: [0, 7]),
                                         assets: assets, duration: 12)
        }
        #expect(throws: RecitalCompleteMotionError.shape) {
            _ = try RecitalResearchMotion(input: researchExcerpt(end: 6.67, times: [0, 6.67]),
                                         assets: assets, duration: 6)
        }
    }

    private func researchExcerpt(end: Double, times: [Double]) -> RecitalResearchMotion.Input {
        .init(version: 1, previewWindow: .init(startSeconds: 0, endSeconds: end),
              performanceSHA256: hash, planSHA256: hash, geometrySHA256: hash,
              performerSHA256: hash, pianoSHA256: hash, jointNames: ["pelvis"],
              times: times, pelvis: [0, 1, 0, 0.25, 1, 0], rotations: [0, 0, 0, 1, 0, 0, 0, 1])
    }
    #endif

    private let hash = String(repeating: "a", count: 64)

    private func assets(rootName: String = "root") -> RecitalSpatialAssets {
        RecitalSpatialAssets(version: 2, units: "metres", upAxis: "Y", pianistDirection: "+Z",
            performer: .init(file: "performer.usdz", sha256: hash),
            piano: .init(file: "piano.usdz", sha256: hash),
            geometry: .init(file: "piano-geometry.json", sha256: hash),
            performerSourceSha256: hash, rigSourceSha256: hash,
            meshes: [.init(name: "skin", nativeID: "skin", source: .init(nodeIndex: 1, meshIndex: 0, primitiveIndex: 0), vertices: 4, triangles: 2, morphChannels: [])],
            pianoSourceSha256: hash,
            joints: [.init(name: rootName, parent: nil, translation: [0, 0, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1])])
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
