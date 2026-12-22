import Foundation
import RealityKit
import RecitalAssets
import ScorePreparation
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalLinQiuWholePreviewStudyTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LINQIU_WHOLE_PREVIEW_DESTINATION"] != nil))
    func exportThenColdReadTheWholeCharacterPreview() async throws {
        typealias Motion = RecitalNativeMotionGeneration
        let env = ProcessInfo.processInfo.environment
        let original = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMER_MOTION_SCORE"]))
        let plan = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMER_MOTION_PLAN"]))
        let out = URL(fileURLWithPath: try #require(env["LINQIU_WHOLE_PREVIEW_DESTINATION"]))
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let songID = UUID()
        let scoreName = original.deletingPathExtension().lastPathComponent
        let choices = try await loader.libraryChoices(for: original, songID: songID, title: scoreName)
        let candidate = try #require(choices.first { $0.source?.performanceFile == plan })
        let source = try await loader.load(candidate)
        let stage = try #require(source.stage)
        let request = try Motion.Request(program: source)
        let input = try JSONDecoder().decode(RecitalPerformanceFile.self, from: Data(contentsOf: plan))
        let start = ContinuousClock.now
        let engine = try await Motion.Engine.capture(stage: stage)
        let worker = Task.detached {
            func check() throws {
                try Task.checkCancellation()
                if start.duration(to: .now) > .seconds(1200) { throw Motion.Failure.budgetExceeded }
            }
            return try RecitalWholeMotionPreview.author(engine: engine, stage: stage, request: request,
                scoreTitle: scoreName, checkBudget: check)
        }
        let take = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let performanceURL = out.appending(path: "\(take.title).hpperformance")
        let sourceURL = out.appending(path: original.lastPathComponent)
        try FileManager.default.copyItem(at: original, to: sourceURL)
        struct Header: Encodable { let version = 1; let title, planJSON: String }
        let header = try JSONEncoder().encode(Header(title: take.title, planJSON: input.planJSON))
        var data = Data(header.dropLast())
        data.append(Data(",\"motion\":".utf8))
        data.append(try take.playbackData())
        data.append(125)
        try data.write(to: performanceURL, options: .withoutOverwriting)
        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let library = try await reopened.libraryChoices(for: sourceURL, songID: songID, title: scoreName)
        let selected = try #require(library.first { $0.source?.performanceFile == performanceURL })
        let playable = try await reopened.load(selected)
        let decoded = try #require(playable.researchMotion)
        #expect(decoded.window == 0...request.duration)
        #expect(decoded.binding.joints.count == stage.configuration.performer.jointCount)
        #expect(playable.planHash == source.planHash)
        #expect(playable.audioSequence.midiData == source.audioSequence.midiData)
        let reopenedRequest = try Motion.Request(program: playable)
        #expect(reopenedRequest.events == request.events)
        #expect(playable.performance.pedals.map { [$0.time, $0.value] } == source.performance.pedals.map { [$0.time, $0.value] })
        let session = RecitalSession(loader: reopened, initiallyMuted: true)
        await session.select(selected)?.value
        try #require(session.canPlay)
        session.spatialState = .open
        let runtime = try RecitalSpatialRuntime(program: playable, session: session)
        try await runtime.load()
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        var positions: [[simd_float4x4]] = []
        for fraction in [0.0, 0.025, 0.25, 0.50, 0.75, 1.0] {
            let t = request.duration * fraction
            try runtime.bind(playable, id: UUID(), at: t)
            positions.append(model.jointTransforms.map(\.matrix))
        }
        #expect(Set(positions.map { String(describing: $0) }).count >= 4)
        try runtime.bind(playable, id: session.spatialProgramID, at: 0)
        session.togglePlayback()
        try await waitForRecitalState {
            runtime.requestFrame()
            return session.isPlaying && runtime.metrics.lastMusicSeconds > 1
        }
        #expect(model.jointTransforms.map(\.matrix) != positions[0])
        await session.close()
        print("LINQIU_PREVIEW_DELIVERY", performanceURL.path, take.frames.count, request.duration,
            "actions",request.events.count,"pedals",playable.performance.pedals.count,
            "elapsed",start.duration(to: .now))
    }
}
