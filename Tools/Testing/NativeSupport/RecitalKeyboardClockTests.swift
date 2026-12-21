import Foundation
import RecitalAssets
import RealityKit
import ScorePreparation
import simd
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

@Suite(.serialized)
struct RecitalKeyboardClockTests {
    @MainActor
    @Test func configuredMusicMovesActualKeysAtTheSampleClockAndReleasesItsStage() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let fixture = try await makeRecitalLibraryFixture(at: directory, using: loader, withPedal: true)
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        session.select(fixture.entry)
        try await waitForRecitalState({ session.canPlay || session.errorMessage != nil }, timeout: .seconds(60))
        try #require(session.errorMessage == nil, "The configured music session must load successfully")
        let program = try #require(session.program)
        try fixture.requireFrozenPlan(in: program)
        let stage = try #require(program.stage)
        let note = try #require(program.performance.notes.first)
        let spec = try #require(stage.geometry.keys.first { $0.midi == note.midi })
        let attackStart = try #require(note.attackStart)
        let releaseEnd = try #require(note.releaseEnd)
        session.spatialState = .open
        var runtime: RecitalSpatialRuntime? = try RecitalSpatialRuntime(program: program, session: session)
        weak var weakRuntime = runtime
        weak var weakRoot = runtime?.root
        try await runtime!.load()
        weak var key = try #require(runtime?.root.findEntity(named: spec.node))
        for seconds in [attackStart, note.time, (note.time + note.release) / 2, releaseEnd] {
            session.seek(to: seconds)
            try await waitForRecitalState { !session.isBusy }
            let previous = runtime!.metrics.frames
            runtime!.requestFrame()
            try await waitForRecitalState { runtime!.metrics.frames > previous }
            let sampled = runtime!.metrics.lastMusicSeconds
            let depth = try RecitalPianoMotion(performance: program.performance).keyDepths(at: sampled)[spec.midi - 21]
            #expect(abs(try #require(key).orientation.angle - spec.maxAngle * depth) < 0.00001)
            #expect(abs(sampled - session.positionSeconds) < 1.0 / 44_100)
            #expect(abs(sampled - seconds) < 1.0 / 44_100)
        }
        weak var pedal = try #require(runtime?.root.findEntity(named: stage.geometry.sustain.node))
        let damperSpec = try #require(stage.geometry.dampers.action.first { $0.midi == 21 })
        weak var silentDamper = try #require(runtime?.root.findEntity(named: damperSpec.node))
        try #require(program.performance.pedals.count == 2)
        for event in program.performance.pedals {
            let time = event.time + 0.0305
            try #require(time <= session.durationSeconds)
            session.seek(to: time)
            try await waitForRecitalState { !session.isBusy }
            let previous = runtime!.metrics.frames
            runtime!.requestFrame()
            try await waitForRecitalState { runtime!.metrics.frames > previous }
            #expect(abs(runtime!.metrics.lastMusicSeconds - time) < 1.0 / 44_100)
            #expect(abs(try #require(pedal).orientation.angle - stage.geometry.sustain.maxAngle * Float(event.value)) < 0.00001)
            #expect(abs(try #require(silentDamper).position.y - damperSpec.restPosition[1]
                - stage.geometry.dampers.lift * Float(event.value)) < 0.00001)
        }
        let frames = runtime!.metrics.frames
        await session.close()
        runtime!.requestFrame()
        await Task.yield()
        #expect(runtime!.metrics.frames == frames)
        runtime!.stop()
        #expect(runtime!.root.children.isEmpty)
        #expect(runtime!.root.components[RecitalFrameComponent.self] == nil)
        runtime = nil
        try await waitForRecitalState { weakRuntime == nil && weakRoot == nil && key == nil && pedal == nil && silentDamper == nil }
        #expect(session.program == nil && !session.isPlaying)
    }
}
