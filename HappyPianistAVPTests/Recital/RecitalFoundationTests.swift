import Diagnostics
import Foundation
import Practice
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalFoundationTests {
    @Test func staticStageDoesNotPublishUnverifiedResearchMotion() async throws {
        let stage = try await RecitalStageResources.bundled()
        #expect(stage.configuration.performer.binding == .staticPreview)
        #expect(stage.assets == nil)
        #expect(stage.nativeImportContract == nil)
        #expect(stage.researchMotionURLs.isEmpty)
    }

    @MainActor
    @Test func configuredScaleAndYawKeepActualPreviewAndLifeSizeMeasurementsHonest() async throws {
        let stage = try await RecitalStageResources.bundled()
        let root = try await RecitalStaticStage.load(stage: stage)
        let content = try #require(root.findEntity(named: "RecitalStageContent"))
        let container = Entity()
        container.addChild(root)
        for yaw: Float in [0, 0.6] {
            var sourceBounds: RecitalVolumeLayout.Bounds?
            for configuredScale: Float in [1, 0.5] {
                content.transform = Transform(scale: SIMD3(repeating: configuredScale),
                    rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]), translation: .zero)
                let authored = content.transform
                let bounds = try RecitalVolumeLayout.measure(root, in: container, presentationScale: configuredScale)
                if let sourceBounds {
                    #expect(simd_distance(bounds.min, sourceBounds.min) < 0.0001)
                    #expect(simd_distance(bounds.max, sourceBounds.max) < 0.0001)
                } else { sourceBounds = bounds }
                #expect(RecitalVolumeLayout.requestedSize(bounds: bounds, lifeSize: true)
                    == bounds.extents + SIMD3<Float>(repeating: 0.06))
                let preview = try #require(RecitalVolumeLayout.placement(bounds: bounds,
                    available: SIMD3(repeating: 10), settings: .init(), presentationScale: configuredScale))
                #expect(abs(preview.scale - 0.86 * configuredScale) < 0.00001)
                root.transform = preview.transform()
                #expect(simd_distance(root.visualBounds(relativeTo: container).extents,
                    bounds.extents * preview.scale) < 0.001)
                for effectiveScale: Float in [1, 0.45] {
                    let available = bounds.extents * effectiveScale + SIMD3<Float>(repeating: 0.06)
                    let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: available,
                        settings: .init(lifeSize: true), presentationScale: configuredScale))
                    #expect(abs(placement.scale - effectiveScale) < 0.00001)
                    root.transform = placement.transform()
                    let actual = root.visualBounds(relativeTo: container)
                    #expect(simd_distance(actual.extents, bounds.extents * placement.scale) < 0.001)
                    #expect(abs(actual.center.x) < 0.001 && abs(actual.center.z) < 0.001)
                    #expect(abs(actual.min.y + available.y / 2) < 0.001)
                    #expect(content.transform.matrix == authored.matrix)
                }
            }
        }
    }

    @MainActor
    @Test func configuredMusicMovesActualKeysAtTheSampleClockAndReleasesItsStage() async throws {
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let entry = try #require(try await loader.catalog().first)
        let session = RecitalSession(loader: loader, diagnostics: InMemoryDiagnosticsReporter(), initiallyMuted: true)
        session.select(entry)
        try await waitForRecitalState({ session.canPlay || session.errorMessage != nil }, timeout: .seconds(60))
        try #require(session.errorMessage == nil, "The configured music session must load successfully")
        let program = try #require(session.program)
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
            runtime!.requestFrame(deltaTime: 1 / 60)
            try await waitForRecitalState { runtime!.metrics.frames > previous }
            let sampled = runtime!.metrics.lastMusicSeconds
            let depth = try RecitalPianoMotion(performance: program.performance).keyDepths(at: sampled)[spec.midi - 21]
            #expect(abs(try #require(key).orientation.angle - spec.maxAngle * depth) < 0.00001)
            #expect(abs(sampled - session.positionSeconds) < 1.0 / 44_100)
        }
        weak var pedal = try #require(runtime?.root.findEntity(named: stage.geometry.sustain.node))
        let damperSpec = try #require(stage.geometry.dampers.action.first { $0.midi == 21 })
        weak var silentDamper = try #require(runtime?.root.findEntity(named: damperSpec.node))
        for event in program.performance.pedals.prefix(3) where event.time + 0.0305 <= session.durationSeconds {
            session.seek(to: event.time + 0.0305)
            try await waitForRecitalState { !session.isBusy }
            let previous = runtime!.metrics.frames
            runtime!.requestFrame(deltaTime: 1 / 60)
            try await waitForRecitalState { runtime!.metrics.frames > previous }
            #expect(abs(try #require(pedal).orientation.angle - stage.geometry.sustain.maxAngle * Float(event.value)) < 0.00001)
            #expect(abs(try #require(silentDamper).position.y - damperSpec.restPosition[1]
                - stage.geometry.dampers.lift * Float(event.value)) < 0.00001)
        }
        let frames = runtime!.metrics.frames
        await session.close()
        runtime!.requestFrame(deltaTime: 1 / 60)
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
