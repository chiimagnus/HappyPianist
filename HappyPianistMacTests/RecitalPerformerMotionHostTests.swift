import AppKit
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

    @Test func handsFrontKeepsTheWholeKeyboardAndRestoresTheStageAppearance() async throws {
        let session = RecitalSession()
        let owner = UUID()
        let stage = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let content = try #require(stage.performer?.parent)
        let framing = try #require(stage.handsFraming)
        let lid = try #require(stage.root.findEntity(named: "lid"))
        let desk = try #require(stage.root.findEntity(named: "music_desk"))
        let lowKey = try #require(stage.root.findEntity(named: "key_21"))
        let highKey = try #require(stage.root.findEntity(named: "key_108"))
        let initialLid = lid.components[OpacityComponent.self]
        defer {
            if let initialLid { lid.components.set(initialLid) }
            else { lid.components.remove(OpacityComponent.self) }
        }
        let originalOpacity = OpacityComponent(opacity: 0.8)
        lid.components.set(originalOpacity)

        let rig = RecitalCameraRig()
        rig.connect(head: nil, stage: content, handsFraming: framing, viewpoint: .audience)
        let audience = rig.camera.transform.matrix
        #expect(rig.select(.handsFront))
        let front = rig.camera.transform.matrix
        #expect(rig.camera.position.z < framing.target.z)
        #expect(abs(rig.camera.position.x - framing.target.x) < 0.001)
        let halfHorizontal = tan(rig.camera.camera.fieldOfViewInDegrees * .pi / 360)
        for key in [lowKey, highKey] {
            let bounds = key.visualBounds(relativeTo: nil)
            for x in [bounds.min.x, bounds.max.x] {
                for z in [bounds.min.z, bounds.max.z] {
                    let view = front.inverse * SIMD4(x, bounds.max.y, z, 1)
                    #expect(view.z < 0 && abs(view.x / view.z) < halfHorizontal)
                    // At the minimum window size, reserve the lower quarter for controls.
                    let depth = -view.z
                    let verticalLimit = halfHorizontal * 480 / 720
                    #expect((-0.5 * verticalLimit...verticalLimit).contains(view.y / depth))
                }
            }
        }

        for _ in 1...3 {
            stage.setHandsFront(true)
            stage.setHandsFront(true)
            #expect(abs((lid.components[OpacityComponent.self]?.opacity ?? 0) - 0.096) < 0.0001)
            #expect(desk.components[OpacityComponent.self]?.opacity == 0)
            #expect(lowKey.components[OpacityComponent.self] == nil)
            #expect(highKey.components[OpacityComponent.self] == nil)
            #expect(stage.performer?.components[OpacityComponent.self] == nil)
            stage.setHandsFront(false)
            #expect(lid.components[OpacityComponent.self] == originalOpacity)
            #expect(desk.components[OpacityComponent.self] == nil)
        }
        #expect(rig.select(.audience))
        #expect(rig.camera.transform.matrix == audience)
        #expect(rig.select(.handsFront))
        #expect(rig.camera.transform.matrix == front)
        stage.setHandsFront(true)
        stage.clearProgram()
        #expect(desk.components[OpacityComponent.self]?.opacity == 0)
        stage.detachPresentation()
        #expect(lid.components[OpacityComponent.self] == originalOpacity)
        #expect(desk.components[OpacityComponent.self] == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMER_MOTION_OUTPUT"] != nil))
    func publishesAndPlaysTheOpeningStrokeOnTheNativeStage() async throws {
        typealias Generation = RecitalNativeMotionGeneration
        let environment = ProcessInfo.processInfo.environment
        let output = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_PERFORMER_MOTION_OUTPUT"]))
        let configuration = try #require(environment["HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION"])
        let root = try testResearchArchiveRoot(environment: ProcessInfo.processInfo.environment)
        let loader = RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService(),
            stageConfigurationURL: URL(fileURLWithPath: configuration))
        let entries = try await loader.catalog()
        try #require(entries.count == 1)
        let song = try #require(entries.first)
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

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMANCE_FILE"] != nil))
    func embeddedClipRestoresThePerformerOutsideItsWindowAndKeepsTheFullScore() async throws {
        let env = ProcessInfo.processInfo.environment
        let file = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMANCE_FILE"]))
        let score = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMANCE_SCORE"]))
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let scoreFixture = temporary.appending(path: score.lastPathComponent)
        let performanceFixture = temporary.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: score, to: scoreFixture)
        try FileManager.default.copyItem(at: file, to: performanceFixture)
        let bad = temporary.appending(path: "invalid-envelope.hpperformance")
        try Data("{}".utf8).write(to: bad)
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let choices = try await loader.libraryChoices(for: scoreFixture, songID: UUID(), title: "Reference")
        #expect(choices.count == 2)
        let version = try #require(choices.first(where: { $0.source?.performanceFile == performanceFixture }))
        let suite = "recital-hands-test." + UUID().uuidString
        let settings = try #require(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let session = RecitalSession(loader: loader, initiallyMuted: true, defaults: settings)
        session.setNoteBeamsEnabled(true)
        session.setTouchesEnabled(true)
        await session.select(version)?.value
        let program = try #require(session.program)
        let clip = try #require(program.researchMotion)
        #expect(session.positionSeconds == 0)
        // The rendered audio includes the sampler's natural decay after the score.
        #expect(session.durationSeconds >= program.duration)
        #expect(session.durationSeconds - program.duration <= 30)
        #expect(clip.window.upperBound < program.duration)
        let inside = try #require(program.performance.notes.first {
            clip.window.contains($0.attackStart) && clip.window.contains($0.releaseEnd)
        })
        let after = try #require(program.performance.notes.first { $0.time > clip.window.upperBound })
        let stage = try #require(program.stage)
        let runtime = try await session.acquireStage(owner: UUID())
        let model = try #require(runtime.models.first)
        // A clip may start at time zero with a pose different from the stage rest pose.
        let restPose = model.jointTransforms.map(\.matrix)
        let id = session.spatialProgramID
        try runtime.bind(program, id: id, at: 0)
        session.spatialState = .open
        let spec = try #require(stage.geometry.keys.first { $0.midi == after.midi })
        let key = try #require(runtime.root.findEntity(named: spec.node))
        let restAngle = key.orientation.angle
        func seekAndSample(_ seconds: Double) async throws {
            session.seek(to: seconds)
            let clock = ContinuousClock()
            let end = clock.now + .seconds(5)
            while clock.now < end {
                runtime.requestFrame()
                try await Task.sleep(for: .milliseconds(10))
                if abs(runtime.metrics.lastMusicSeconds - seconds) < 0.001 { return }
            }
            Issue.record("Stage did not reach seek time \(seconds)")
        }
        do {
            try await seekAndSample((inside.time + inside.release) / 2)
            #expect(model.jointTransforms.map(\.matrix) != restPose)
            let original = session.positionSeconds
            session.setPlaybackRate(.half)
            let clock = ContinuousClock()
            let rateDeadline = clock.now + .seconds(3)
            while session.isBusy, clock.now < rateDeadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(!session.isBusy && session.playbackRate == .half)
            let framing = try #require(runtime.handsFraming)
            let content = try #require(runtime.performer?.parent)
            let rig = RecitalCameraRig()
            rig.connect(head: nil, stage: content, handsFraming: framing, viewpoint: .audience)
            for _ in 1...2 {
                #expect(rig.select(.handsFront))
                runtime.setHandsFront(true)
                #expect(session.positionSeconds == original)
                let beams = try #require(runtime.root.findEntity(named: "RecitalNoteBeams"))
                #expect(beams.components[OpacityComponent.self] == nil)
                if clip.touches != nil {
                    let markers = try #require(runtime.root.findEntity(named: "RecitalTouchMarkers"))
                    #expect(markers.components[OpacityComponent.self] == nil)
                }
                #expect(rig.select(.audience))
                runtime.setHandsFront(false)
                #expect(session.positionSeconds == original && session.playbackRate == .half)
            }
            try await seekAndSample((after.time + after.release) / 2)
            #expect(model.jointTransforms.map(\.matrix) == restPose)
            #expect(abs(key.orientation.angle - restAngle - spec.maxAngle) < 0.00001)
            try await seekAndSample(0)
            #expect(abs(key.orientation.angle - restAngle) < 0.00001)
            #expect(session.errorMessage == nil && session.spatialError == nil)
            let input = RecitalCameraInputView(rig: rig, viewpoint: .audience, togglePlayback: {},
                seekPlayback: { session.seek(by: $0) })
            let left = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\u{f702}",
                charactersIgnoringModifiers: "\u{f702}", isARepeat: false, keyCode: 123))
            let right = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\u{f703}",
                charactersIgnoringModifiers: "\u{f703}", isARepeat: false, keyCode: 124))
            func waitForAudio() async throws {
                let deadline = clock.now + .seconds(3)
                while session.isBusy, clock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                try #require(!session.isBusy)
            }

            input.keyDown(with: left)
            try await waitForAudio()
            #expect(session.positionSeconds == 0 && !session.isPlaying)
            input.keyDown(with: right)
            try await waitForAudio()
            #expect(abs(session.positionSeconds - 5) < 1.0 / 44_100 && !session.isPlaying)
            session.togglePlayback()
            try await waitForAudio()
            #expect(session.isPlaying)
            input.keyDown(with: right)
            try await waitForAudio()
            #expect((10...10.8).contains(session.positionSeconds) && session.isPlaying)
            session.togglePlayback()
            try await waitForAudio()
            try await seekAndSample(session.durationSeconds - 1)
            input.keyDown(with: right)
            try await waitForAudio()
            #expect(session.positionSeconds == session.durationSeconds && !session.isPlaying)
        } catch {
            await session.retire()
            throw error
        }
        await session.retire()
    }
}
