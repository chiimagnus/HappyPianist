import RecitalAssets
import Foundation
import ScorePreparation
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
@MainActor
struct RecitalStageHandoffTests {
    @Test func stageSurvivesSongAndMotionBindingAndWindowHandoff() async throws {
        let researchSwitches = [
            "HAPPYPIANIST_RAIN_MOTION_MODE", "HAPPYPIANIST_RAIN_MOTION_ITERATIONS",
            "HAPPYPIANIST_RAIN_MOTION_OUTPUT", "HAPPYPIANIST_RAIN_MOTION_SOURCE_CHECKPOINT",
            "HAPPYPIANIST_RAIN_MOTION_SOURCE_SHA256", "HAPPYPIANIST_RAIN_MOTION_SAMPLE_RECORDS",
            "HAPPYPIANIST_NATIVE_PAD_OUTPUT", "HP_TOUCH_MOTION", "HP_TOUCH_FULL"
        ]
        let switchState = researchSwitches.map {
            "\($0)=\(ProcessInfo.processInfo.environment[$0] == nil ? "unset" : "set")"
        }.joined(separator: ",")
        print("RECITAL_REPLAY_ENV \(switchState)")
        let bundle = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: bundle,
            preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let library = UUID(), volume = UUID(), returnedLibrary = UUID()
        let libraryContainer = Entity(), volumeContainer = Entity(), returnContainer = Entity()

        let stage = try await session.acquireStage(owner: library)
        let root = stage.root
        let originalLoad = stage.metrics.loadSeconds
        libraryContainer.addChild(root)
        let firstKey = try #require(root.findEntity(named: "key_60"))
        func performerModels(in entity: Entity) -> [Entity] {
            let own = entity.components[SkeletalPosesComponent.self] == nil ? [] : [entity]
            return own + entity.children.flatMap { performerModels(in: $0) }
        }
        let configuredPerformer = performerModels(in: root)
        try #require(!configuredPerformer.isEmpty)
        let configuredIdentities = configuredPerformer.map(ObjectIdentifier.init)
        if stage.performerTitle == "Rain" {
            let paths = Set(configuredPerformer.flatMap {
                $0.components[SkeletalPosesComponent.self]?.poses.default?.jointNames ?? []
            })
            #expect(paths.count == 393)
        }
        let originalModels = stage.models.map(ObjectIdentifier.init)
        let neutral = stage.models.map { $0.jointTransforms.map(\.matrix) }
        let entries = try await loader.catalog()
        try #require(entries.count >= 2)
        let first = try await loader.load(entries[0])
        let second = try await loader.load(entries[1])

        // Claim before the old view disappears: it may no longer release or mutate the root.
        let active = try await session.acquireStage(owner: volume)
        #expect(active === stage)
        volumeContainer.addChild(root)
        session.releaseStage(owner: library, transferring: false)
        #expect(root.parent === volumeContainer)
        #expect(session.ownsStage(volume))

        let paper = Entity()
        paper.name = RecitalScorePaper.entityName
        root.addChild(paper)
        try stage.bind(first, id: UUID(), at: first.performance.notes.first?.time ?? 0)
        #expect(root.components[RecitalFrameComponent.self] != nil)
        #if DEBUG
        print("RECITAL_HANDOFF_CANDIDATES count=\(first.availableResearchMotions.count)")
        for candidate in first.availableResearchMotions {
            let animated = try await loader.attachingResearchMotion(to: first, candidateID: candidate.id)
            try stage.bind(animated, id: UUID(), at: animated.researchPlaybackRange?.lowerBound ?? 0)
            if let clip = animated.researchMotion {
                print("RECITAL_HANDOFF_BOUND candidate=\(candidate.id) frames=\(clip.document.frames?.count ?? 0) rotationFrames=\(clip.document.rotationFrames?.count ?? 0) first=\(clip.window.lowerBound) last=\(clip.window.upperBound) models=\(stage.models.count)")
            }
            #expect(root.findEntity(named: RecitalScorePaper.entityName) === paper)
            #expect(stage.models.map(ObjectIdentifier.init) == originalModels)
            try stage.bind(first, id: UUID(), at: 0)
            #expect(stage.models.map { $0.jointTransforms.map(\.matrix) } == neutral)
        }
        #endif
        try stage.bind(second, id: UUID(), at: second.performance.notes.first?.time ?? 0)
        #expect(stage.root === root)
        #expect(performerModels(in: root).map(ObjectIdentifier.init) == configuredIdentities)
        #expect(root.findEntity(named: "key_60") === firstKey)
        #expect(stage.models.map(ObjectIdentifier.init) == originalModels)
        #expect(stage.metrics.loadSeconds == originalLoad)

        // Return to library, release only playback state. Then reenter on the same stage.
        session.releaseStage(owner: volume, transferring: true)
        #expect(root.parent == nil)
        #expect(root.components[RecitalFrameComponent.self] == nil)
        #expect(root.findEntity(named: RecitalScorePaper.entityName) == nil)
        #expect(stage.models.map { $0.jointTransforms.map(\.matrix) } == neutral)
        #expect(abs(firstKey.orientation.angle) < 0.000001)
        let returned = try await session.acquireStage(owner: returnedLibrary)
        #expect(returned === stage)
        #expect(performerModels(in: root).map(ObjectIdentifier.init) == configuredIdentities)
        returnContainer.addChild(root)
        #expect(stage.metrics.loadSeconds == originalLoad)
        session.releaseStage(owner: returnedLibrary, transferring: false)
        #expect(root.children.isEmpty)
        #expect(root.parent == nil)
        #expect(stage.models.isEmpty)
    }
}
