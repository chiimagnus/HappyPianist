#if DEBUG
import Foundation
import RecitalAssets
import PianoPerformance
import ScorePreparation
import RealityKit
import simd
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

/// Explicit, local-only export. Replays an external clip; never invokes motion generation.
struct RecitalTouchExportTests {
    private enum TouchEvidence: String, Codable, Sendable {
        case contact, penetration, uncertain
    }

    private struct PenetrationWitness: Codable, Sendable {
        let sourcePart: RecitalNativePartID
        let sourceTriangle: Int
        let barycentric: SIMD3<Double>
        let pointInKey: SIMD3<Double>
        let depthLowerBoundMeters: Double
        let depthUpperBoundMeters: Double

        init(_ witness: PianoSurfaceContactReview.Witness, sourceFaces: [RecitalNativeHandRig.FingerPad.Face]) {
            let face = sourceFaces[witness.skinTriangleIndex]
            sourcePart = face.part
            sourceTriangle = face.triangle
            barycentric = witness.barycentric
            pointInKey = witness.pointInKey
            depthLowerBoundMeters = witness.depthLowerBoundMeters
            depthUpperBoundMeters = witness.depthUpperBoundMeters
        }
    }

    private struct TouchPoint: Codable, Sendable {
        let midi: Int
        let hand: RecitalSkinSurface.Hand
        let finger: Int
        /// Unscaled key-local metres, before the key's current rotation.
        let position: SIMD3<Float>
        let evidence: TouchEvidence
        let penetration: PenetrationWitness?
    }

    /// An empty sample records no touch; an unsampled time has no frame.
    private struct TouchFrame: Encodable, Sendable {
        let time: Double
        let points: [TouchPoint]
    }

    private struct InputIdentity: Encodable {
        let performanceFileSHA256: String
        let motion: RecitalStageConfiguration.ResearchMotion.Identities
    }

    private struct TouchReport: Encodable {
        let version = 2
        let kind = "offline-touch-audit"
        let input: InputIdentity
        let requested: ClosedRange<Double>
        let frames: [TouchFrame]
        let notes: [NoteAudit]
    }

    private struct NoteAudit: Encodable {
        struct ObservedKey: Encodable {
            let midi: Int
            let evidence: TouchEvidence
        }

        struct Sample: Encodable {
            let target: TouchEvidence?
            let otherKeys: [ObservedKey]
        }

        struct Hold: Encodable {
            let sampled: Int
            let targetContacts: Int
            let firstUnconfirmedAfterContact: Double?
        }

        let note: RecitalPerformance.Note
        let pressStart: Sample?
        let strike: Sample?
        let releaseStart: Sample?
        let releaseEnd: Sample?
        let hold: Hold?
    }

    private static func audit(_ notes: [RecitalPerformance.Note], frames: [TouchFrame],
                              range: ClosedRange<Double>) -> [NoteAudit] {
        let indices = Dictionary(uniqueKeysWithValues: frames.enumerated().map { ($0.element.time, $0.offset) })
        return notes.compactMap { note in
            guard note.attackStart <= range.upperBound, range.lowerBound <= note.releaseEnd else { return nil }
            guard let finger = note.finger, let hand = RecitalSkinSurface.Hand(rawValue: note.hand.rawValue) else {
                return .init(note: note, pressStart: nil, strike: nil, releaseStart: nil, releaseEnd: nil, hold: nil)
            }
            func observe(_ frame: TouchFrame) -> NoteAudit.Sample {
                let points = frame.points.filter { $0.hand == hand && $0.finger == finger }
                return .init(target: points.first { $0.midi == note.midi }?.evidence,
                    otherKeys: points.filter { $0.midi != note.midi }.map { .init(midi: $0.midi, evidence: $0.evidence) })
            }
            func sample(_ time: Double) -> NoteAudit.Sample? {
                indices[time].map { observe(frames[$0]) }
            }
            let hold: NoteAudit.Hold?
            if let first = indices[max(note.time, range.lowerBound)],
               let last = indices[min(note.release, range.upperBound)], first <= last {
                var sampled = 0
                var contacts = 0
                var firstUnconfirmed: Double?
                for index in first...last where frames[index].time < note.release {
                    let frame = frames[index]
                    sampled += 1
                    if frame.points.contains(where: {
                        $0.hand == hand && $0.finger == finger && $0.midi == note.midi && $0.evidence == .contact
                    }) {
                        contacts += 1
                    } else if contacts > 0, firstUnconfirmed == nil {
                        firstUnconfirmed = frame.time
                    }
                }
                hold = sampled > 0 ? .init(sampled: sampled, targetContacts: contacts,
                    firstUnconfirmedAfterContact: firstUnconfirmed) : nil
            } else {
                hold = nil
            }
            return .init(note: note, pressStart: sample(note.attackStart), strike: sample(note.time),
                releaseStart: sample(note.release), releaseEnd: sample(note.releaseEnd), hold: hold)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HP_TOUCH_PERFORMANCE"] != nil))
    func exportLinkedMotion() async throws {
        let env = ProcessInfo.processInfo.environment
        let file = URL(fileURLWithPath: try #require(env["HP_TOUCH_PERFORMANCE"]))
        let score = URL(fileURLWithPath: try #require(env["HP_TOUCH_SCORE"]))
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let choices = try await loader.libraryChoices(for: score, songID: UUID(), title: score.deletingPathExtension().lastPathComponent)
        let entry = try #require(choices.first { $0.source?.performanceFile?.standardizedFileURL == file.standardizedFileURL })
        let loaded = try await loader.load(entry)
        let stage = try #require(loaded.stage)
        let clip = try #require(loaded.researchMotion)
        let identity = InputIdentity(performanceFileSHA256: entry.id, motion: clip.document.identities)
        let range: ClosedRange<Double>
        switch (env["HP_TOUCH_FROM"], env["HP_TOUCH_THROUGH"]) {
        case (nil, nil): range = clip.window
        default:
            let lower = try #require(env["HP_TOUCH_FROM"].flatMap(Double.init))
            let upper = try #require(env["HP_TOUCH_THROUGH"].flatMap(Double.init))
            try #require(lower < upper && clip.window.contains(lower) && clip.window.contains(upper))
            range = lower...upper
        }

        let piano = try RecitalKeyMotion(notes: loaded.performance.notes)
        let fixture = try await Fixture(stage: stage, clip: clip)
        let sampler = try Sampler(rig: fixture.rig, keyboard: fixture.keyboard)
        let times = clip.document.rotationFrames?.map(\.time) ?? clip.document.frames?.map(\.time) ?? []
        let boundaries = piano.strokes.flatMap { [$0.start, $0.strike, $0.release, $0.end] }
        let samples = Self.withMidpoints(Self.sampleTimes(poses: times, events: boundaries, in: range))
        try #require(samples.count > 1)

        let clock = ContinuousClock(), start = clock.now
        var frames: [TouchFrame] = []
        try await withThrowingTaskGroup(of: TouchFrame.self) { group in
            for (index, time) in samples.enumerated() {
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
        try #require(frames.map(\.time) == samples)
        print("TOUCH_WINDOW", range, frames.count, frames.flatMap(\.points).count, start.duration(to: clock.now))

        let output = FileManager.default.temporaryDirectory.appending(path: "recital-touch-\(UUID())")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func write(_ value: some Encodable, to name: String, log: String) throws {
            let url = output.appending(path: name)
            let data = try encoder.encode(value)
            try data.write(to: url, options: .atomic)
            print(log, url.path, data.count, RecitalStageResources.digest(data))
        }
        let audit = Self.audit(loaded.performance.notes, frames: frames, range: range)
        try write(TouchReport(input: identity, requested: range, frames: frames, notes: audit),
                  to: "touches.json", log: "TOUCH_OUTPUT")
        if env["HP_TOUCH_STRIKES"] == "1" {
            let report = StrikeReport(input: identity,
                pads: sampler.pads.map { .init(hand: $0.hand, finger: $0.finger) },
                windows: try await observeStrikes(clip, times: times, ranges: [range], fixture: fixture, sampler: sampler))
            try write(report, to: "strikes.json", log: "STRIKE_OUTPUT")
        }
    }

    private static func sampleTimes(poses: [Double], events: [Double], in range: ClosedRange<Double>) -> [Double] {
        // Adjacent Double values may represent the same authoring instant.
        // Keep the physical event even if the adjacent value is a window endpoint.
        let real = Set(events.filter(range.contains))
        let ordinary = (poses + [range.lowerBound, range.upperBound]).filter {
            range.contains($0) && !real.contains($0.nextUp) && !real.contains($0.nextDown)
        }
        return real.union(ordinary).sorted()
    }

    private static func withMidpoints(_ times: [Double]) -> [Double] {
        var samples: [Double] = []
        for (lower, upper) in zip(times, times.dropFirst()) {
            samples.append(lower)
            let middle = lower + (upper - lower) / 2
            if lower < middle, middle < upper { samples.append(middle) }
        }
        if let last = times.last { samples.append(last) }
        return samples
    }

    @Test func measuresDecodedInteriorsWithoutDuplicatingRepresentableEndpoints() {
        let boundary = 1.0
        #expect(Self.withMidpoints([boundary, boundary.nextUp, 2, 4]) == [boundary, boundary.nextUp, 1.5, 2, 3, 4])
        #expect(Self.withMidpoints([]).isEmpty)
    }

    @Test func keepsTheRealRepetitionButDropsAdjacentFloatingPointSamples() {
        let release = 22.929207589285717, nextAttack = 22.929285714285715
        let requested = release.nextDown...nextAttack.nextUp
        #expect(Self.sampleTimes(poses: [release.nextUp, nextAttack.nextDown],
                                 events: [release, nextAttack], in: requested) == [release, nextAttack])
        #expect(Self.sampleTimes(poses: [], events: [release, nextAttack],
                                 in: release.nextUp...nextAttack) == [release.nextUp, nextAttack])
    }

    @Test(arguments: [false, true])
    func exportsOnlyProvedKeyLocalDepthWithTheOriginalMaterialFace(_ reversed: Bool) throws {
        typealias Triangle = PianoSurfaceContactReview.Triangle
        let near = SIMD3<Double>(-0.01, 0, -0.01), far = SIMD3<Double>(-0.01, 0, 0.01)
        let side = SIMD3<Double>(0.01, 0, -0.01), foot = SIMD3<Double>(-0.005, -0.01, -0.005)
        let review = try PianoSurfaceContactReview(keyTriangles: [
            .init(near, far, side), .init(foot, far, near), .init(foot, side, far), .init(foot, near, side)
        ])
        func patch(height: Double) -> Triangle {
            .init([-0.004, height, -0.003], [-0.003, height, -0.003], [-0.004, height, -0.002])
        }
        let embedded = patch(height: -0.002)
        let separated = patch(height: 0.001)
        let original = RecitalNativeHandRig.FingerPad.Face(part: .init(modelID: "hand", partID: "skin"), triangle: 91)
        let other = RecitalNativeHandRig.FingerPad.Face(part: .init(modelID: "another", partID: "pad"), triangle: 14)
        let report = review.review(skinTriangles: reversed ? [embedded, separated] : [separated, embedded],
                                   maximumStoredResults: 1)
        let witness = try #require(report.witnesses.first)
        #expect(report.status == .violation)
        #expect(witness.skinTriangleIndex == (reversed ? 0 : 1))
        let intrusion = PenetrationWitness(witness, sourceFaces: reversed ? [original, other] : [other, original])
        let point = intrusion.barycentric
        #expect(intrusion.pointInKey == embedded.a * point.x + embedded.b * point.y + embedded.c * point.z)
        #expect(intrusion.depthLowerBoundMeters <= 0.002 && intrusion.depthUpperBoundMeters >= 0.002)
        #expect(intrusion.depthUpperBoundMeters - intrusion.depthLowerBoundMeters < 1e-12)

        let samples: [TouchPoint] = [
            .init(midi: 69, hand: .right, finger: 2, position: .zero, evidence: .penetration, penetration: intrusion),
            .init(midi: 70, hand: .right, finger: 2, position: .zero, evidence: .contact, penetration: nil),
            .init(midi: 71, hand: .right, finger: 2, position: .zero, evidence: .uncertain, penetration: nil)
        ]
        let data = try JSONEncoder().encode(samples)
        let decoded = try JSONDecoder().decode([TouchPoint].self, from: data)
        let stored = try #require(decoded.first?.penetration)
        #expect(stored.sourcePart == original.part)
        #expect(stored.sourceTriangle == original.triangle)
        #expect(stored.barycentric == point)
        #expect(stored.pointInKey == intrusion.pointInKey)
        #expect(stored.depthLowerBoundMeters == witness.depthLowerBoundMeters)
        #expect(stored.depthUpperBoundMeters == witness.depthUpperBoundMeters)
        #expect(decoded.map(\.evidence) == [.penetration, .contact, .uncertain])
        #expect(decoded.dropFirst().allSatisfy { $0.penetration == nil })
    }

    @Test func noteAuditSeparatesWrongKeyMissingEvidenceAndClippedBoundaries() throws {
        let played = RecitalPerformance.Note(id: "played", attackEventIDs: ["played"], midi: 61,
            time: 1, release: 2, velocity: 80, hand: .left, finger: 2, attackStart: 0.9, releaseEnd: 2.1)
        let repeated = RecitalPerformance.Note(id: "repeated", attackEventIDs: ["repeated"], midi: 61,
            time: 2.2, release: 3, velocity: 80, hand: .left, finger: 2, attackStart: 2.1, releaseEnd: 3.1)
        let unassigned = RecitalPerformance.Note(id: "unassigned", attackEventIDs: ["unassigned"], midi: 62,
            time: 1, release: 2, velocity: 80, hand: .unknown, finger: nil, attackStart: 1, releaseEnd: 2)
        let target = TouchPoint(midi: 61, hand: .left, finger: 2, position: .zero, evidence: .contact, penetration: nil)
        let neighbor = TouchPoint(midi: 60, hand: .left, finger: 2, position: .zero, evidence: .penetration, penetration: nil)
        let otherHand = TouchPoint(midi: 61, hand: .right, finger: 2, position: .zero, evidence: .contact, penetration: nil)
        let otherFinger = TouchPoint(midi: 61, hand: .left, finger: 3, position: .zero, evidence: .contact, penetration: nil)
        let frames: [TouchFrame] = [
            .init(time: 1, points: [neighbor, otherHand, otherFinger]),
            .init(time: 1.2, points: [target]),
            .init(time: 1.8, points: []),
            .init(time: 2, points: []),
            .init(time: 2.1, points: [target]),
            .init(time: 2.2, points: [target])
        ]
        let result = Self.audit([played, repeated, unassigned], frames: frames, range: 1...2.2)
        try #require(result.count == 3)
        #expect(result[0].pressStart == nil)
        #expect(try #require(result[0].strike).target == nil)
        #expect(result[0].strike?.otherKeys.map(\.midi) == [60])
        #expect(result[0].hold?.sampled == 3)
        #expect(result[0].hold?.targetContacts == 1)
        #expect(result[0].hold?.firstUnconfirmedAfterContact == 1.8)
        #expect(result[0].releaseEnd?.target == .contact)
        #expect(result[1].strike?.target == .contact)
        #expect(result[1].hold?.sampled == 1)
        #expect(result[1].releaseEnd == nil)
        #expect(result[2].strike == nil)
        #expect(result[2].hold == nil)
    }

    private struct StrikeReport: Encodable {
        struct Pad: Encodable {
            let hand: RecitalSkinSurface.Hand
            let finger: Int
        }
        struct Window: Encodable {
            let lowerBound: Double
            let upperBound: Double
            let samples: Int
            let splitBefore: [Double]
            let episodes: [RecitalStrikeProbe.Episode]
        }
        let version = 1
        let input: InputIdentity
        let pads: [Pad]
        let windows: [Window]
        let limitation = "Discrete CPU-skinned samples, linearized un-driven key travel. Local geometry only; no score association, full-path collision, peak speed, force or accuracy conclusion."
    }

    /// Use only decoder times and segment midpoints, never the planned key depth
    /// or the cadence of score events. A rate bound violation opens a new episode.
    private func observeStrikes(_ clip: RecitalResearchMotion, times: [Double], ranges: [ClosedRange<Double>],
                                fixture: Fixture, sampler: Sampler) async throws -> [StrikeReport.Window] {
        let rate = try RecitalStrikeRate(rig: sampler.rig, binding: clip.binding)
        var result: [StrikeReport.Window] = []
        for range in ranges {
            let lower = max(range.lowerBound, clip.window.lowerBound)
            let upper = min(range.upperBound, clip.window.upperBound)
            guard lower <= upper else { continue }
            let covered = lower ... upper
            let ends = Set([lower, upper] + times.filter(covered.contains)).sorted()
            var probe = RecitalStrikeProbe(pads: sampler.pads, raised: sampler.raised, held: sampler.held)
            var previous: (time: Double, rate: RecitalStrikeRate.Sample)?
            var samples = 0
            for time in ends {
                try Task.checkCancellation()
                let pose = try #require(try clip.pose(at: time))
                let native = try await fixture.publish(pose)
                let current = try rate.measure(native)
                var split = false
                if let previous {
                    let duration = time - previous.time
                    split = !rate.canConnect(previous.rate, current, elapsed: duration)
                    let middle = previous.time + duration / 2
                    if !split && previous.time < middle && middle < time {
                        let middlePose = try #require(try clip.pose(at: middle))
                        let snapshot = try await fixture.publish(middlePose)
                        let middleRate = try rate.measure(snapshot)
                        split = !rate.canConnect(previous.rate, middleRate, elapsed: middle - previous.time) ||
                            !rate.canConnect(middleRate, current, elapsed: time - middle)
                        if !split {
                            try probe.observe(try sampler.rig.skin.deform(snapshot), at: middle, breakBefore: false)
                            samples += 1
                        }
                    }
                }
                try probe.observe(try sampler.rig.skin.deform(native), at: time, breakBefore: split)
                previous = (time, current)
                samples += 1
            }
            let episodes = probe.finish()
            result.append(.init(lowerBound: lower, upperBound: upper, samples: samples,
                                splitBefore: probe.splitBefore, episodes: episodes))
        }
        return result
    }

    @Test func repeatedPressNeedsAnIndependentReleaseAndDownwardMotion() throws {
        typealias O = RecitalStrikeObservation
        let stroke: [O.Measure] = [.free, .swept(0.4), .bottomed, .swept(0.2), .free]
        func observe(_ values: [O.Measure]) -> [O.Stroke] {
            O.infer(values.enumerated().map { .init(t: Double($0.offset), value: $0.element, y: height($0.element)) })
        }
        let repeated = observe(stroke + stroke)
        #expect(repeated.count == 2 && repeated.allSatisfy { $0.attackWitness && $0.releaseWitness })
        let held = observe([.free, .swept(0.4), .bottomed, .bottomed, .swept(0.2), .free])
        #expect(held.count == 1)
        let slide = try #require(observe([.outside, .bottomed, .outside]).first)
        #expect(!slide.attackWitness && slide.end == .slidOff)
        let gap = observe([.free, .swept(0.4), .ambiguous, .bottomed, .swept(0.2), .free])
        #expect(gap.count == 2 && gap.first?.end == .uncertain && gap.last?.attackWitness == false)
        #expect(observe([.free, .free]).isEmpty)

        let overSlopedKey = O.infer(stroke.enumerated().map {
            .init(t: Double($0.offset), value: $0.element, y: 0.5)
        })
        let horizontal = try #require(overSlopedKey.first)
        #expect(!horizontal.attackWitness && !horizontal.releaseWitness && horizontal.end == .uncertain)
    }

    private func height(_ value: RecitalStrikeObservation.Measure) -> Double? {
        switch value {
        case .free: 0.1
        case .swept(let depth): -depth
        case .bottomed: -1
        case .outside, .ambiguous: nil
        }
    }

    @Test func decoderCutAndSaturatedPenetrationAreNotPressOrReleaseEvidence() throws {
        typealias O = RecitalStrikeObservation
        #expect(O.Measure.fromGaps(raised: -2, full: -1) == .bottomed)
        #expect(O.Measure.fromGaps(raised: -2, full: 2, supportsTop: false) == .ambiguous)
        let samples: [O.Measure] = [.bottomed, .bottomed, .swept(0.2)]
        let clipped = try #require(O.infer(samples.enumerated().map {
            .init(t: Double($0.offset), value: $0.element, y: height($0.element))
        }).first)
        #expect(!clipped.attackWitness && !clipped.releaseWitness && clipped.end == .cutOff)

        var observed = O()
        let free = observed.consume(.init(t: 0, value: .free, y: 0.1))
        let loaded = observed.consume(.init(t: 1, value: .swept(0.4), y: -0.4))
        let rebounding = observed.consume(.init(t: 2, value: .swept(0.2), y: -0.2))
        #expect(free == nil && loaded == nil && rebounding == nil)
        let interrupted = observed.interrupt()
        let broken = try #require(interrupted)
        #expect(broken.end == .uncertain && !broken.releaseWitness && broken.endTime == 2)
        let afterGap = observed.consume(.init(t: 4, value: .free, y: 0.1))
        #expect(afterGap == nil)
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

        func measure(_ pose: RecitalSkinSurface.Pose, time: Double, depths: [Float]) throws -> TouchFrame {
            let surfaces = try rig.skin.deform(pose)
            let keys = try depths.enumerated().map { index, depth in
                if depth == 0 { return raised[index] }
                if depth == 1 { return held[index] }
                return try keyboard.posedKey(midi: index + 21, depth: depth)
            }
            let tolerance = PianoHandContactSolver.contactDistanceScaleMeters
            var points: [TouchPoint] = []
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
                    let evidence: TouchEvidence
                    let point: SIMD3<Double>
                    let penetration: PenetrationWitness?
                    if let witness = review.witnesses.first {
                        // Report the actual intrusion projected onto the finite cap,
                        // not an arbitrary first zero-distance triangle pair.
                        let f = pad.triangles[witness.skinTriangleIndex], b = witness.barycentric
                        let hit = vertices[f.x] * b.x + vertices[f.y] * b.y + vertices[f.z] * b.z
                        point = try key.cap.closestContact(to: hit).point
                        evidence = .penetration
                        penetration = .init(witness, sourceFaces: pad.sourceFaces)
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
                        penetration = nil
                    }
                    points.append(.init(midi: key.midi, hand: pad.hand, finger: pad.finger,
                                        position: SIMD3<Float>(local(point)), evidence: evidence,
                                        penetration: penetration))
                }
            }
            return .init(time: time, points: points)
        }
    }
}
#endif
