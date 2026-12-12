#if DEBUG
import Diagnostics
import Foundation
import Practice
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

/// Explicit, local-only export. Replays the installed clip; never invokes motion generation.
struct RecitalTouchExportTests {
    typealias Track = RecitalTouchTrack

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HP_TOUCH_MOTION"] != nil))
    func exportInstalledMotion() async throws {
        let env = ProcessInfo.processInfo.environment
        let id = try #require(env["HP_TOUCH_MOTION"])
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let catalog = try await loader.catalog()
        for entry in catalog {
            let program = try await loader.load(entry)
            guard let candidate = program.availableResearchMotions.first(where: { $0.id == id }) else { continue }
            let loaded = try await loader.attachingResearchMotion(to: program, candidateID: id)
            let stage = try #require(loaded.stage)
            let clip = try #require(loaded.researchMotion)
            let piano = try RecitalPianoMotion(performance: loaded.performance)
            let fixture = try await Fixture(stage: stage, clip: clip)
            let sampler = try Sampler(rig: fixture.rig, keyboard: fixture.keyboard)
            let times = clip.document.rotationFrames?.map(\.time) ?? clip.document.frames?.map(\.time) ?? []
            let boundaries = piano.strokes.flatMap { [$0.start, $0.strike, $0.release, $0.end] }
            // The same instant can round to adjacent Doubles in a 30 Hz clip
            // and a score. Keep the physical event, not a fictitious pre-strike.
            let events = Set(boundaries.filter(clip.window.contains))
            let sampleTimes = events.union(times.filter {
                !events.contains($0.nextUp) && !events.contains($0.nextDown)
            })
            let ranges = env["HP_TOUCH_FULL"] == "1" ? [clip.window] : [0.965...3.441, 64.66...66.31, 96.7...99.69]
            var windows: [[Track.Frame]] = []
            let clock = ContinuousClock()
            for range in ranges {
                let start = clock.now
                var frames: [Track.Frame] = []
                let covered = Set(sampleTimes.filter(range.contains) +
                    [range.lowerBound, range.upperBound].filter(clip.window.contains)).sorted()
                try await withThrowingTaskGroup(of: Track.Frame.self) { group in
                    for (index, time) in covered.enumerated() {
                        try Task.checkCancellation()
                        if index >= 3, let frame = try await group.next() {
                            frames.append(frame)
                            if frames.count.isMultiple(of: 120) {
                                print("TOUCH_PROGRESS", time, frames.count, start.duration(to: clock.now))
                            }
                        }
                        // Snapshot only on the main actor. Three independent immutable
                        // surfaces at most keep long exports bounded.
                        let pose = try #require(try clip.pose(at: time))
                        let skin = try await fixture.publish(pose)
                        group.addTask {
                            try sampler.measure(skin, time: time, depths: piano.keyDepths(at: time))
                        }
                    }
                    for try await frame in group { frames.append(frame) }
                }
                frames.sort { $0.time < $1.time }
                try #require(!frames.isEmpty)
                print("TOUCH_WINDOW", range, frames.count, frames.flatMap(\.points).count, start.duration(to: clock.now))
                windows.append(frames)
            }
            let track = Track(version: 1, motionSHA256: candidate.motion.sha256,
                              identities: candidate.identities, windows: windows)
            let url = URL.documentsDirectory.appending(path: id + "-touches.json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(track)
            try data.write(to: url, options: .atomic)
            print("TOUCH_OUTPUT", url.lastPathComponent, data.count, RecitalStageResources.digest(data))
            return
        }
        Issue.record("No installed research motion matching \(id)")
    }

    @MainActor private final class Fixture {
        let rig: RecitalNativeHandRig
        let keyboard: RecitalPianoContactSurface
        private let root = Entity()
        private let model: ModelEntity
        private let piano: Entity
        private let publisher: RecitalPerformerPose

        init(stage: LoadedRecitalStage, clip: RecitalResearchMotion) async throws {
            let input = try #require(stage.rigURL)
            let semantics = try await Task.detached {
                try JSONDecoder().decode(RecitalNativeHandRig.Semantics.self, from: Data(contentsOf: input))
            }.value
            let assets = try #require(stage.assets)
            let contract = try #require(stage.nativeImportContract)
            let performer = try await Entity(contentsOf: stage.performerURL)
            let instrument = try await Entity(contentsOf: stage.pianoURL)
            root.addChild(performer)
            root.addChild(instrument)
            let imported = try contract.prepare(performer, assets: assets)
            try #require(imported.models.count == 1)
            let target = try #require(imported.models.first)
            publisher = try RecitalPerformerPose(imported: imported, assets: assets, binding: clip.binding)
            model = target.entity
            piano = instrument
            rig = try RecitalNativeHandRig.capture(model: target.entity, relativeTo: instrument, semantics: semantics,
                modelSHA256: stage.configuration.performer.model.sha256,
                expectedNativeModel: target.contract, expectedBinding: clip.binding)
            keyboard = try await RecitalPianoContactSurface(piano: instrument, geometry: stage.geometry)
        }

        func publish(_ pose: RecitalCompleteMotionDocument.Pose) throws -> RecitalSkinSurface.Pose {
            try publisher.apply(pose)
            return try .init(model: model, relativeTo: piano)
        }
    }

    private struct Sampler: Sendable {
        let rig: RecitalNativeHandRig
        let pads: [RecitalNativeHandRig.FingerPad]
        let keyboard: RecitalPianoContactSurface
        let raised: [RecitalPianoContactSurface.PosedKey]
        let held: [RecitalPianoContactSurface.PosedKey]
        let reviewers: [PianoSurfaceContactReview]

        init(rig: RecitalNativeHandRig, keyboard: RecitalPianoContactSurface) throws {
            self.rig = rig
            self.keyboard = keyboard
            pads = try rig.fingerPads()
            raised = try keyboard.keys.map { try keyboard.posedKey(midi: $0.midi, depth: 0) }
            held = try keyboard.keys.map { try keyboard.posedKey(midi: $0.midi, depth: 1) }
            reviewers = try keyboard.keys.map { try PianoSurfaceContactReview(keyTriangles: $0.triangles) }
        }

        func measure(_ pose: RecitalSkinSurface.Pose, time: Double, depths: [Float]) throws -> Track.Frame {
            let surfaces = try rig.skin.deform(pose)
            let keys = try depths.enumerated().map { index, depth in
                if depth == 0 { return raised[index] }
                if depth == 1 { return held[index] }
                return try keyboard.posedKey(midi: index + 21, depth: depth)
            }
            let tolerance = PianoHandContactSolver.contactDistanceScaleMeters
            var points: [Track.Point] = []
            for pad in pads {
                let vertices = pad.vertices.map { SIMD3<Double>(surfaces[$0.part].positions[$0.index]) }
                let low = vertices.reduce(SIMD3<Double>(repeating: .infinity), simd_min) - tolerance
                let high = vertices.reduce(SIMD3<Double>(repeating: -.infinity), simd_max) + tolerance
                // Cull by the whole solid, not by selected notes or the nearest key centre.
                for (index, key) in keys.enumerated() {
                    guard simd_reduce_max(low - key.surface.maximum) <= 0,
                          simd_reduce_max(key.surface.minimum - high) <= 0 else { continue }
                    let source = keyboard.keys[index]
                    let rotation = simd_float4x4(simd_quatf(angle: source.maxAngle * key.depth, axis: [1, 0, 0]))
                    func precise(_ matrix: simd_float4x4) -> simd_double4x4 {
                        .init(SIMD4(matrix[0]), SIMD4(matrix[1]), SIMD4(matrix[2]), SIMD4(matrix[3]))
                    }
                    let inverse = simd_inverse(precise(source.restTransform) * precise(rotation))
                    func local(_ p: SIMD3<Double>) -> SIMD3<Double> {
                        let v = inverse * SIMD4(p, 1)
                        return [v.x, v.y, v.z]
                    }
                    let localSkin = vertices.map(local)
                    let faces = pad.triangles.map { PianoContactGeometry.Triangle(
                        localSkin[$0.x], localSkin[$0.y], localSkin[$0.z]) }
                    let review = reviewers[index].review(skinTriangles: faces, maximumStoredResults: 1)
                    let evidence: Track.Evidence
                    let point: SIMD3<Double>
                    if let witness = review.witnesses.first {
                        // Report the actual intrusion projected onto the finite cap,
                        // not an arbitrary first zero-distance triangle pair.
                        let f = pad.triangles[witness.skinTriangleIndex], b = witness.barycentric
                        let hit = vertices[f.x] * b.x + vertices[f.y] * b.y + vertices[f.z] * b.z
                        point = try key.cap.closestContact(to: hit).point
                        evidence = .penetration
                    } else {
                        if review.status == .clear && (simd_reduce_max(low - key.cap.maximum) > 0 ||
                            simd_reduce_max(key.cap.minimum - high) > 0) { continue }
                        let sample = try pad.measure(surfaces: surfaces, cap: key.cap)
                        let contact = sample.capContact
                        guard review.status == .unresolved || contact.distanceMeters <= tolerance else { continue }
                        point = contact.point
                        evidence = review.status == .clear && sample.projectionInside &&
                            simd_dot(sample.normal, contact.geometricNormal) <= PianoHandContactSolver.maximumNormalDot
                            ? .contact : .uncertain
                    }
                    points.append(.init(midi: key.midi, hand: pad.hand, finger: pad.finger,
                                        position: SIMD3<Float>(local(point)), evidence: evidence))
                }
            }
            return .init(time: time, points: points)
        }
    }
}
#endif
