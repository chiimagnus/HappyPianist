#if DEBUG
import Foundation
import ScorePreparation
import RecitalAssets
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalTouchTrackTests {
    typealias Track = RecitalTouchTrack

    @Test func contactEvidenceIsComparedPerKeyNotPerFinger() {
        func point(_ midi: Int, _ evidence: Track.Evidence, _ finger: Int = 1) -> Track.Point {
            .init(midi: midi, hand: .left, finger: finger, position: .zero, evidence: evidence)
        }
        let frame = Track.Frame(time: 1, points: [
            point(48, .contact), point(48, .contact, 2), point(49, .contact, 3),
            point(54, .penetration, 4), point(57, .uncertain, 5)
        ])
        let summary = frame.comparison(planned: [48, 54, 57, 62])
        #expect(summary.matching == [48])
        #expect(summary.extra == [49])
        #expect(summary.penetrating == [54])
        #expect(summary.uncertain == [57])
        #expect(summary.absent == [62])
    }

    @Test func measuredSilenceIsDistinctFromUnobservedIntervals() throws {
        let identities = try JSONDecoder().decode(RecitalStageConfiguration.ResearchMotion.Identities.self, from: Data(
            #"{"score":"a","plan":"b","performance":"c","physicalConfiguration":"d"}"#.utf8))
        let track = Track(version: 1, motionSHA256: "x", identities: identities, windows: [
            [.init(time: 2, points: []), .init(time: 2.02, points: [])],
            [.init(time: 8, points: [])]
        ])
        #expect(track.frame(at: 8)?.time == 8)
        #expect(track.frame(at: 2.02)?.time == 2.02)
        #expect(track.frame(at: 2.01)?.comparison(planned: [43]).absent == [43])
        for time in [Double.nan, -1, 1.999, 2.021, 7.999, 8.001] {
            #expect(track.frame(at: time) == nil)
        }
    }

    @MainActor @Test func measuredKeysUseTheInstalledPoseWithoutDrivingIt() async throws {
        let suite = "RecitalTouchTrackTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = ProcessInfo.processInfo.environment
        let bundle = try environment["HAPPYPIANIST_TEST_RECITAL_ROOT"].map { _ in try testResearchArchiveRoot(environment: environment) }

        let loader = RecitalArchiveLoader(rootURL: bundle,
            preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        func newSession() -> RecitalSession {
            RecitalSession(loader: loader, initiallyMuted: true, defaults: defaults)
        }
        let session = newSession()
        #expect(!session.touchesEnabled)
        session.setTouchesEnabled(true)
        #expect(newSession().touchesEnabled)
        #expect(!newSession().noteBeamsEnabled)
        let config = try await loader.loadStage()
        print("RECITAL_TOUCH_CANDIDATES count=\(config.configuration.researchMotions?.filter { $0.touches != nil }.count ?? 0)")
        guard let candidate = config.configuration.researchMotions?.first(where: { $0.touches != nil }) else {
            return // The distribution profile has no local observations.
        }
        let owner = UUID()
        let stage = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        for entry in try await loader.catalog() {
            let base = try await loader.load(entry)
            guard base.availableResearchMotions.contains(candidate) else { continue }
            let loaded = try await loader.attachingResearchMotion(to: base, candidateID: candidate.id)
            let clip = try #require(loaded.researchMotion)
            let track = try #require(clip.touches)
            let frame = try #require(track.windows.joined().max { $0.points.count < $1.points.count })
            let keys = config.geometry.keys
            let stale = Track(version: 1, motionSHA256: "other", identities: candidate.identities, windows: [[frame]])
            #expect(throws: RecitalCompleteMotionError.identity) {
                try stale.validate(candidate: candidate, clip: clip, keys: keys)
            }
            let duplicated = Track(version: 1, motionSHA256: candidate.motion.sha256,
                                   identities: candidate.identities, windows: [[frame, frame]])
            #expect(throws: RecitalCompleteMotionError.coverage) {
                try duplicated.validate(candidate: candidate, clip: clip, keys: keys)
            }
            try stage.bind(loaded, id: UUID(), at: frame.time)
            func markers() -> Entity? { stage.root.findEntity(named: "RecitalTouchMarkers") }
            let root = try #require(markers())
            let observedFrames = track.windows.joined()
            print("RECITAL_TOUCH_BOUND candidate=\(candidate.id) frames=\(clip.document.frames?.count ?? 0) rotationFrames=\(clip.document.rotationFrames?.count ?? 0) touchFrames=\(observedFrames.count) nonemptyFrames=\(observedFrames.filter { !$0.points.isEmpty }.count) points=\(observedFrames.reduce(0) { $0 + $1.points.count }) selectedTime=\(frame.time) selectedPoints=\(frame.points.count) enabledMarkers=\(root.children.filter(\.isEnabled).count)")
            #expect(root.children.filter(\.isEnabled).count == frame.points.count)
            for (marker, point) in zip(root.children, frame.points) {
                let key = try #require(stage.root.findEntity(named: keys[point.midi - 21].node))
                let position = marker.position(relativeTo: key)
                #expect(simd_distance(position, point.position + [0, 0.001, 0]) < 0.00001)
                let transform = key.transform.matrix
                stage.updateTouches(at: -1)
                #expect(root.children.allSatisfy { !$0.isEnabled })
                stage.updateTouches(at: frame.time)
                #expect(key.transform.matrix == transform)
            }
            session.setNoteBeamsEnabled(true)
            #expect(markers() === root)
            session.setTouchesEnabled(false)
            #expect(root.parent == nil)
            #expect(!newSession().touchesEnabled)
            #expect(stage.root.findEntity(named: "RecitalNoteBeams") != nil)
            session.setTouchesEnabled(true)
            try stage.bind(base, id: UUID(), at: frame.time)
            #expect(markers() == nil)
            return
        }
        Issue.record("No matching music for installed touch data")
    }
}
#endif
