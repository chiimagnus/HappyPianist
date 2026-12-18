#if DEBUG
import Foundation
import RealityKit
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerMotionHostTests {
    @Test func padVertexMovesWithEveryWeightedFingerJoint() {
        let pad = RecitalEventMotion.PadVertex(a: [2, 0, 0], b: [0, 3, 0], wa: 0.25, wb: 0.25,
            proximal: [0, 0, 4], proximalWeight: 0.5)
        let rotate = simd_double3x3(columns: ([0, 1, 0], [-1, 0, 0], [0, 0, 1]))
        let position = pad.point([4, 0, 0], [0, 8, 0], [0, 0, 12],
            rotate, rotate, matrix_identity_double3x3)
        #expect(position == [2, 7, 7])
        #expect(pad.middleLever(at: position, root: [4, 0, 0], mid: [0, 8, 0], baseRotation: rotate) == [0, 3, 3])
    }

    @Test func heldSupportUsesTheExistingClockAndNeverBridgesAChangingKey() throws {
        let held = try RecitalNativeMotionGeneration.Event(id: "held", attackEventIDs: ["held"],
            midi: 43, hand: .left, finger: 4, start: 0.4, strike: 0.5, release: 1.5, end: 1.6)
        let arrival = try RecitalNativeMotionGeneration.Event(id: "arriving", attackEventIDs: ["arriving"],
            midi: 59, hand: .right, finger: 1, start: 0.9, strike: 1, release: 1.5, end: 1.6)
        let frames: [RecitalEventMotion.Sample] = [
            .init(time: 0.5, values: Array(repeating: 0, count: 54)),
            .init(time: 0.75, values: Array(repeating: 91, count: 54)),
            .init(time: 1.5, values: Array(repeating: 1, count: 54)),
        ]
        let bridge = try #require(RecitalEventMotion.heldSupport(frames[...], events: [held]))
        #expect(bridge.map(\.time) == [0.75])
        #expect(bridge.first?.values == Array(repeating: 0.25, count: 54))
        #expect(RecitalEventMotion.heldSupport(frames[...], events: []) == nil)
        #expect(RecitalEventMotion.heldSupport(frames[...], events: [held, arrival]) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMER_MOTION_OUTPUT"] != nil))
    func publishesAndPlaysTheOpeningStrokeOnTheNativeStage() async throws {
        typealias Generation = RecitalNativeMotionGeneration
        let environment = ProcessInfo.processInfo.environment
        let output = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_PERFORMER_MOTION_OUTPUT"]))
        let configuration = try #require(environment["HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION"])
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService(),
            stageConfigurationURL: URL(fileURLWithPath: configuration))
        let song = try #require(await loader.catalog().first(where: { $0.manifest == "SeedScores/R1Reference/manifest.json" }))
        var program = try await loader.load(song)
        let stage = try #require(program.stage)
        let opening = try #require(program.performance.notes.min(by: { $0.time < $1.time }))
        let requested = try Generation.Request(program: program,
            throughOccurrenceID: environment["HAPPYPIANIST_PERFORMER_MOTION_THROUGH"] ?? opening.id)
        let startID = environment["HAPPYPIANIST_PERFORMER_MOTION_FROM"] ?? opening.id
        let first = try #require(requested.events.first(where: { $0.id == startID }))
        try #require(first.end <= requested.window.upperBound, "The requested start must include a full stroke")
        let request = startID == opening.id ? requested : try Generation.Request(
            restricting: requested, to: first.start...requested.window.upperBound)
        let engine = try await Generation.Engine.capture(stage: stage)
        let worker = Task.detached { try await engine.generate(request: request, stage: stage, budget: .init()) }
        let report = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        let written = try Generation.WrittenReport(report, to: output.appendingPathComponent("report.json"))
        let publication = try engine.publication(source: written, stage: stage, title: stage.configuration.performer.title)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(publication.rejectedFrames).write(to: output.appendingPathComponent("publication-rejections.json"))

        let take = try #require(publication.clips.first(where: { clip in
            guard let start = clip.frames.first?.time, let end = clip.frames.last?.time else { return false }
            return start <= first.start && end >= request.window.upperBound
        }), "No verified clip spans the requested attack through the final release")
        let bytes = try encoder.encode(take)
        let document = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: bytes)
        let clip = try RecitalResearchMotion(document: document, stage: stage, program: program)
        program.researchMotion = clip

        let session = RecitalSession(loader: loader)
        let runtime = try RecitalSpatialRuntime(program: program, session: session)
        try await runtime.load()
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        let keySpec = try #require(stage.geometry.keys.first { $0.midi == first.midi })
        let key = try #require(runtime.root.findEntity(named: keySpec.node))
        let start = try #require(take.frames.first?.time)
        try runtime.bind(program, id: UUID(), at: start)
        let restPosition = key.transform
        let openingPose = model.jointTransforms
        try runtime.bind(program, id: UUID(), at: first.strike)
        try #require(key.transform.matrix != restPosition.matrix)
        try #require(model.jointTransforms.map(\.matrix) != openingPose.map(\.matrix))
        let depressed = key.transform
        try runtime.bind(program, id: UUID(), at: (first.strike + first.release) / 2)
        try #require(key.transform.matrix == depressed.matrix)
        try runtime.bind(program, id: UUID(), at: first.end)
        try #require(key.transform.matrix == restPosition.matrix)
        try bytes.write(to: output.appendingPathComponent("motion.json"), options: .withoutOverwriting)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMER_PLAYBACK_CONFIGURATION"] != nil))
    func playsRegisteredMotionOnTheSessionAudioClock() async throws {
        let environment = ProcessInfo.processInfo.environment
        let configuration = try #require(environment["HAPPYPIANIST_PERFORMER_PLAYBACK_CONFIGURATION"])
        let candidate = try #require(environment["HAPPYPIANIST_PERFORMER_PLAYBACK_CANDIDATE"])
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService(),
            stageConfigurationURL: URL(fileURLWithPath: configuration))
        let song = try #require(await loader.catalog().first(where: { $0.manifest == "SeedScores/R1Reference/manifest.json" }))
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        do {
            await session.select(song, initialMotion: .specified(candidate))?.value
            try #require(session.errorMessage == nil)
            let program = try #require(session.program)
            try #require(program.researchMotionID == candidate)
            let clip = try #require(program.researchMotion)
            let note = try #require(program.performance.notes.first {
                guard let start = $0.attackStart, let end = $0.releaseEnd else { return false }
                return clip.window.contains(start) && clip.window.contains(end)
            })
            let stage = try #require(program.stage)
            let spec = try #require(stage.geometry.keys.first { $0.midi == note.midi })
            let runtime = try await session.acquireStage(owner: UUID())
            try runtime.bind(program, id: session.spatialProgramID, at: session.positionSeconds)
            session.spatialState = .open
            let model = try #require(runtime.models.first)
            let key = try #require(runtime.root.findEntity(named: spec.node))
            let prepared = model.jointTransforms.map(\.matrix)
            let rest = key.orientation.angle
            let mechanics = try RecitalPianoMotion(performance: program.performance)
            var heldFrames = 0
            var sampledFrames = 0
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(clip.window.upperBound - clip.window.lowerBound + 10)
            session.replay()
            while clock.now < deadline {
                runtime.requestFrame()
                try await Task.sleep(for: .milliseconds(10))
                if runtime.metrics.frames > sampledFrames {
                    sampledFrames = runtime.metrics.frames
                    let time = runtime.metrics.lastMusicSeconds
                    try #require(clip.window.contains(time))
                    let depth = mechanics.keyDepths(at: time)[spec.midi - 21]
                    #expect(abs(key.orientation.angle - rest - spec.maxAngle * depth) < 0.00001)
                    if session.isPlaying, note.time <= time, time <= note.release {
                        heldFrames += 1
                        #expect(model.jointTransforms.map(\.matrix) != prepared)
                    }
                    if !session.isPlaying, abs(time - session.durationSeconds) <= 1.0 / 44_100 { break }
                }
            }
            #expect(heldFrames > 1)
            #expect(!session.isPlaying)
            #expect(session.errorMessage == nil && session.spatialError == nil)
            #expect(abs(runtime.metrics.lastMusicSeconds - clip.window.upperBound) <= 1.0 / 44_100)
            #expect(abs(key.orientation.angle - rest) < 0.00001)
        } catch {
            await session.retire()
            throw error
        }
        await session.retire()
    }
}
#endif
