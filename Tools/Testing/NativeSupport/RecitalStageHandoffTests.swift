import Foundation
import ScorePreparation
import RealityKit
import simd
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

@Suite(.serialized)
@MainActor
struct RecitalStageHandoffTests {
    @Test func theStageSurvivesSwitchingScoresAndWindows() async throws {
        let rootDirectory = FileManager.default.temporaryDirectory.appending(path: "recital-handoff-\(UUID())")
        defer { try? FileManager.default.removeItem(at: rootDirectory) }
        let loader = RecitalArchiveLoader(rootURL: nil,
            preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let (opening, alternate) = try await makeRecitalHandoffFixtures(at: rootDirectory, using: loader)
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
        let first = try await loader.load(opening.entry)
        let second = try await loader.load(alternate.entry)
        try opening.requireFrozenPlan(in: first)
        try alternate.requireFrozenPlan(in: second)
        #expect(first.scoreHash != second.scoreHash)
        #expect(!first.hasPerformerMotion && !second.hasPerformerMotion)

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
