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
            "HAPPYPIANIST_RAIN_MOTION_MANIFEST", "HAPPYPIANIST_RAIN_MOTION_THROUGH",
            "HAPPYPIANIST_RAIN_MOTION_RESEARCH_ROOT",
            "HAPPYPIANIST_RAIN_MOTION_OUTPUT", "HAPPYPIANIST_RAIN_MOTION_SOURCE_CHECKPOINT",
            "HAPPYPIANIST_RAIN_MOTION_SOURCE_SHA256", "HAPPYPIANIST_RAIN_MOTION_SAMPLE_RECORDS",
            "HAPPYPIANIST_NATIVE_PAD_OUTPUT", "HP_TOUCH_MOTION", "HP_TOUCH_FULL"
        ]
        let switchState = researchSwitches.map {
            "\($0)=\(ProcessInfo.processInfo.environment[$0] == nil ? "unset" : "set")"
        }.joined(separator: ",")
        print("RECITAL_REPLAY_ENV \(switchState)")
        let bundle = try await makeStageTestCatalog()
        defer { try? FileManager.default.removeItem(at: bundle) }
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
        let registry = first.stage?.configuration.researchMotions ?? []
        var programs = [first, second]
        if !registry.isEmpty {
            for entry in entries.dropFirst(2) {
                programs.append(try await loader.load(entry))
            }
        }
        var bound = Set<String>()
        for program in programs {
            let matching = registry.filter {
                program.spatial == nil && $0.matches(score: program.manifest.score.sha256,
                    plan: program.manifest.plan.sha256, performance: program.manifest.performance.sha256)
            }
            let matchingIDs = Set(matching.map(\.id))
            #expect(Set(program.availableResearchMotions.map(\.id)) == matchingIDs)
            for candidate in registry where !matchingIDs.contains(candidate.id) {
                do {
                    _ = try await loader.attachingResearchMotion(to: program, candidateID: candidate.id)
                    Issue.record("Accepted mismatched motion \(candidate.id) for \(program.entry.id)")
                } catch let error as RecitalCompleteMotionError {
                    #expect(error == .identity)
                }
            }
            for candidate in matching {
                let animated = try await loader.attachingResearchMotion(to: program, candidateID: candidate.id)
                let clip = try #require(animated.researchMotion)
                let range = clip.window
                let middle = range.lowerBound + (range.upperBound - range.lowerBound) / 2
                #expect(clip.title == candidate.title)
                let paths = try clip.binding.jointPaths()
                for seconds in [range.lowerBound, middle, range.upperBound] {
                    try stage.bind(animated, id: UUID(), at: seconds)
                    let pose = try #require(try clip.pose(at: seconds))
                    let expected = Dictionary(uniqueKeysWithValues: zip(paths, pose.joints.map { $0.nativeTransform.matrix }))
                    #expect(root.components[RecitalFrameComponent.self] != nil)
                    #expect(root.findEntity(named: RecitalScorePaper.entityName) === paper)
                    try #require(!stage.models.isEmpty)
                    #expect(stage.models.map(ObjectIdentifier.init) == originalModels)
                    for model in stage.models {
                        let transforms = model.jointTransforms
                        try #require(transforms.count == model.jointNames.count)
                        var maximumError: Float = 0
                        for (name, transform) in zip(model.jointNames, transforms) {
                            let target = try #require(expected[name])
                            let actual = transform.matrix
                            for column in 0..<4 {
                                for row in 0..<4 {
                                    maximumError = max(maximumError, abs(actual[column][row] - target[column][row]))
                                }
                            }
                        }
                        #expect(maximumError < 0.00001)
                    }
                }

                let other = program.entry.id == first.entry.id ? second : first
                try stage.bind(other, id: UUID(), at: 0)
                #expect(root.components[RecitalFrameComponent.self] != nil)
                if other.spatial == nil {
                    #expect(stage.models.map { $0.jointTransforms.map(\.matrix) } == neutral)
                }

                let before = try clip.pose(at: range.lowerBound.nextDown)
                let after = try clip.pose(at: range.upperBound.nextUp)
                #expect(before == nil && after == nil)
                try stage.bind(animated, id: UUID(), at: middle)
                #expect(throws: RecitalCompleteMotionError.coverage) {
                    try stage.bind(animated, id: UUID(), at: range.upperBound.nextUp)
                }
                #expect(root.components[RecitalFrameComponent.self] == nil)
                #expect(stage.models.map { $0.jointTransforms.map(\.matrix) } == neutral)
                #expect(abs(firstKey.orientation.angle) < 0.000001)

                let musicOnly = try await loader.attachingResearchMotion(to: animated, candidateID: nil)
                #expect(!musicOnly.hasPerformerMotion)
                try stage.bind(musicOnly, id: UUID(), at: 0)
                #expect(root.components[RecitalFrameComponent.self] != nil)
                #expect(stage.models.map(ObjectIdentifier.init) == originalModels)
                #expect(stage.models.map { $0.jointTransforms.map(\.matrix) } == neutral)

                bound.insert(candidate.id)
                print("RECITAL_HANDOFF_BOUND candidate=\(candidate.id) frames=\(clip.document.frames?.count ?? 0) rotationFrames=\(clip.document.rotationFrames?.count ?? 0) first=\(range.lowerBound) last=\(range.upperBound) models=\(stage.models.count) score=\(program.entry.id)")
            }
        }
        print("RECITAL_HANDOFF_CANDIDATES count=\(bound.count) registered=\(registry.count) scores=\(programs.count)")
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
