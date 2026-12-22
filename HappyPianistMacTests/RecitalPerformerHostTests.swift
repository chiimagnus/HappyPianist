import Foundation
import RealityKit
import RecitalAssets
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerHostTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_SKELETON_ACTION"] != nil))
    func configuredSkeletonUsesAnatomicalLinksAndKeepsThePlayingTrack() async throws {
        let environment = ProcessInfo.processInfo.environment
        let score = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_SKELETON_SCORE"]))
        let action = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_SKELETON_ACTION"]))
        let primaryURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let configured = try await MacRecitalModel.bundled()
        let appearance = try #require(configured.first {
            $0.configurationURL.deletingLastPathComponent().lastPathComponent == "linqiu-skeleton"
        })

        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let owner = UUID()
        session.present(owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let original = try await session.acquireStage(owner: owner)
        let originalModel = try #require(original.models.first)
        let performer = try #require(original.performer)
        #expect(RecitalSkeletonDisplay(performer: performer, source: originalModel,
                                       visibleJoints: ["hand_l", "missing_joint"]) == nil)
        #expect(RecitalSkeletonDisplay(performer: performer, source: originalModel,
                                       visibleJoints: ["head", "ball_r"]) == nil)
        #expect(performer.isEnabled && !original.hasSkeletonAppearance)
        let choices = try await loader.libraryChoices(for: score, songID: UUID(), title: "骨架验收")
        let selected = try #require(choices.first {
            $0.source?.performanceFile?.standardizedFileURL.path == action.standardizedFileURL.path
        })
        #expect(selected.isAvailable(forModel: appearance.physicalIdentity))
        await session.select(selected)?.value
        let originalProgram = try #require(session.program)
        let originalMotion = try #require(originalProgram.researchMotion)
        let originalStage = try #require(originalProgram.stage)
        let rigURL = try #require(originalStage.rigURL)
        let rig = try JSONDecoder().decode(RecitalHandRigSemantics.self, from: Data(contentsOf: rigURL))
        try original.bind(originalProgram, id: session.spatialProgramID, at: 0)
        session.spatialState = .open
        session.seek(to: originalProgram.performance.notes.first?.time ?? 0)
        try await waitForRecitalState { !session.isBusy }
        session.togglePlayback()
        try await waitForRecitalState { session.isPlaying }
        let before = session.positionSeconds

        let runtime = try await session.switchModel(to: appearance.configurationURL, owner: owner)
        let skeleton = try #require(runtime.root.findEntity(named: "RecitalSkeleton"))
        let projected = try #require(session.programForStage)
        let projectionStage = try #require(projected.stage)
        let configuredJoints = try #require(projectionStage.configuration.presentation.skeletonJoints)
        let projectedModel = try #require(runtime.models.first)
        #expect(runtime.hasSkeletonAppearance && skeleton.isEnabled && runtime.performer?.isEnabled == false)
        #expect(projectionStage.configuration.physicalIdentity == originalStage.configuration.physicalIdentity)
        #expect(projectionStage.configurationSHA256 != originalStage.configurationSHA256)
        #expect(projectedModel.jointNames == originalModel.jointNames && projectedModel.jointNames.count == 342)
        #expect(projected.researchMotion?.window == originalMotion.window && session.requests(selected))
        #expect(projected.audioSequence.midiData == originalProgram.audioSequence.midiData)
        #expect(session.isPlaying && session.positionSeconds >= before)
        #expect(skeleton.children.count == configuredJoints.count - 1)
        for hand in [rig.left, rig.right] {
            let wrist = try #require(hand.arm.last)
            let fingers = skeleton.children.filter { $0.name.hasPrefix(wrist + "/") }
            #expect(Set(fingers.map(\.name)) == Set(hand.digits.flatMap { $0 }))
            #expect(fingers.allSatisfy { $0.scale.x > 0 && $0.scale.x <= 0.0038 })
        }
        #expect(!skeleton.children.contains { $0.name.hasSuffix("/index_02_bulge_l") })
        let indexTip = try #require(skeleton.children.first { $0.name.hasSuffix("/index_03_l") })
        #expect(indexTip.scale.x < 0.0025)
        let beforeMovement = skeleton.children.map(\.transform)
        let previousTime = session.positionSeconds
        try await waitForRecitalState {
            runtime.requestFrame()
            return runtime.metrics.lastMusicSeconds > previousTime
                && skeleton.children.map(\.transform) != beforeMovement
        }

        let restored = try await session.switchModel(to: primaryURL, owner: owner)
        #expect(!restored.hasSkeletonAppearance && restored.performer?.isEnabled == true)
        #expect(restored.root.findEntity(named: "RecitalSkeleton") == nil)
        #expect(session.isPlaying && session.requests(selected))
        #expect(runtime.root.children.isEmpty)
        await session.retire()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_SWITCH_MODEL_SCORE"] != nil))
    func changingTheModelPreservesThePlayingVersionAndKeepsMotionOnItsOwnRig() async throws {
        let environment = ProcessInfo.processInfo.environment
        let score = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_SWITCH_MODEL_SCORE"]))
        let action = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_SWITCH_MODEL_ACTION"]))
        let originalURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let configured = try await MacRecitalModel.bundled()
        let fullModel = try #require(configured.first { $0.configurationURL == originalURL })
        let handsModel = try #require(configured.first {
            $0.configurationURL.deletingLastPathComponent().lastPathComponent == "linqiu-hands"
        })
        let handsURL = handsModel.configurationURL
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let session = RecitalSession(loader: loader, initiallyMuted: true)
        let owner = UUID()
        session.present(owner)
        let original = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let choices = try await loader.libraryChoices(for: score, songID: UUID(), title: "Model switch")
        let selected = try #require(choices.first {
            $0.source?.performanceFile?.standardizedFileURL.path == action.standardizedFileURL.path
        })
        #expect(selected.isAvailable(forModel: fullModel.physicalIdentity))
        #expect(!selected.isAvailable(forModel: handsModel.physicalIdentity))
        let loading = try #require(session.select(selected))
        #expect(session.isLoading)
        await #expect(throws: CancellationError.self) {
            _ = try await session.switchModel(to: handsURL, owner: owner)
        }
        await loading.value
        let program = try #require(session.program)
        let originalStage = try #require(program.stage)
        let originalMotion = try #require(program.researchMotion)
        let originalModel = try #require(original.models.first)
        #expect(originalModel.jointNames.count == 342)
        try original.bind(program, id: session.spatialProgramID, at: 0)
        session.spatialState = .open
        session.togglePlayback()
        try await waitForRecitalState { session.isPlaying && session.positionSeconds > 0.10 }
        let before = session.positionSeconds
        let hands = try await session.switchModel(to: handsURL, owner: owner)
        let nativeHands = try #require(hands.models.first)
        let projected = try #require(session.programForStage)
        let handsStage = try #require(projected.stage)
        #expect(nativeHands.jointNames.count == 263)
        #expect(!nativeHands.jointNames.contains { $0.contains("/foot_") })
        #expect(handsStage.sustainFoot == nil)
        #expect(handsStage.configuration.physicalIdentity != originalStage.configuration.physicalIdentity)
        #expect(projected.researchMotion == nil)
        #expect(projected.audioSequence.midiData == program.audioSequence.midiData)
        #expect(projected.planHash == program.planHash)
        #expect(session.program?.entry == selected)
        #expect(session.isPlaying && session.positionSeconds >= before)
        #expect(original.root.children.isEmpty)

        try await waitForRecitalState {
            hands.requestFrame()
            return hands.metrics.lastMusicSeconds > before && session.isPlaying
        }
        let pedalOn = try #require(program.performance.pedals.first { $0.value > 0 })
        let pedalOff = try #require(program.performance.pedals.first { $0.time > pedalOn.time && $0.value == 0 })
        let pedal = try #require(hands.root.findEntity(named: handsStage.geometry.sustain.node))
        let pedalSampling = try RecitalPianoMotion(performance: projected.performance)
        for time in [pedalOn.time + 0.04, pedalOff.time + 0.04] {
            try hands.bind(projected, id: UUID(), at: time)
            let depth = pedalSampling.pedalDepth(at: time)
            let expected = simd_quatf(angle: handsStage.geometry.sustain.maxAngle * depth, axis: [1, 0, 0])
            #expect(abs(simd_dot(pedal.orientation.vector, expected.vector)) > 0.99999)
        }
        try hands.bind(projected, id: session.spatialProgramID, at: session.positionSeconds)
        let invalid = handsURL.deletingLastPathComponent().appending(path: "missing.json")
        await #expect(throws: (any Error).self) {
            _ = try await session.switchModel(to: invalid, owner: owner)
        }
        #expect(try await session.acquireStage(owner: owner) === hands)

        let unmutatedPlan = try RecitalNativeMotionGeneration.Request(program: projected)
        let fullCapture = try await RecitalNativeMotionGeneration.Engine.capture(stage: originalStage)
        #expect(throws: RecitalNativeMotionGeneration.Failure.missingBinding) {
            _ = try fullCapture.gestureReview(request: unmutatedPlan, stage: handsStage)
        }
        #expect(throws: RecitalNativeMotionGeneration.Failure.missingBinding) {
            _ = try fullCapture.probe(request: unmutatedPlan, budget: .init())
        }

        let restored = try await session.switchModel(to: originalURL, owner: owner)
        #expect(try #require(session.programForStage?.researchMotion).window == originalMotion.window)
        #expect(session.program?.entry == selected && session.isPlaying)
        #expect(restored.models.first?.jointNames.count == 342)
        #expect(hands.root.children.isEmpty)

        let alternate = try await session.switchModel(to: handsURL, owner: owner)
        await session.select(selected)?.value
        let deferred = try #require(session.program)
        #expect(deferred.planHash == program.planHash && deferred.audioSequence.midiData == program.audioSequence.midiData)
        #expect(deferred.researchMotion == nil && deferred.unboundResearchMotion != nil)
        try alternate.bind(session.programForStage, id: session.spatialProgramID, at: 0)
        session.spatialState = .open
        session.togglePlayback()
        try await waitForRecitalState { session.isPlaying && session.positionSeconds > 0.10 }
        let moved = try await session.switchModel(to: originalURL, owner: owner)
        #expect(try #require(session.programForStage?.researchMotion).window == originalMotion.window)
        #expect(session.program?.unboundResearchMotion == nil && session.isPlaying)
        #expect(moved.models.first?.jointNames.count == 342)
        await session.retire()

        session.selectModelWhileClosed(handsURL)
        #expect(session.modelConfigurationURL == handsURL)
        #expect(!session.hasLoadedModel && session.presentationID == nil && !session.hasSelection && !session.isPlaying)
        if let alternatePath = environment["HAPPYPIANIST_SWITCH_MODEL_ALTERNATE_ACTION"] {
            let alternateURL = URL(fileURLWithPath: alternatePath).standardizedFileURL
            let handsEdition = try #require(choices.first {
                $0.source?.performanceFile?.standardizedFileURL.path == alternateURL.path
            })
            #expect(handsEdition.isAvailable(forModel: handsModel.physicalIdentity))
            #expect(!handsEdition.isAvailable(forModel: fullModel.physicalIdentity))
            session.present(owner)
            await session.select(handsEdition)?.value
            let reopened = try await session.acquireStage(owner: owner)
            let handsProgram = try #require(session.programForStage)
            let motion = try #require(handsProgram.researchMotion)
            #expect(motion.document.identities.physicalConfiguration == handsModel.physicalIdentity)
            #expect(reopened.models.first?.jointNames.count == 263)
            try reopened.bind(handsProgram, id: session.spatialProgramID, at: 0)
            session.spatialState = .open
            session.togglePlayback()
            try await waitForRecitalState {
                reopened.requestFrame()
                return reopened.metrics.lastMusicSeconds > 0.10 && session.isPlaying
            }
            await session.retire()
        }
    }

    @Test func bundledLinQiuLoadsThroughTheDefaultStageWithMaterialsAndBones() async throws {
        let session = RecitalSession()
        let stage = try await session.loader.loadStage()
        #expect(stage.configuration.performer.id == "linqiu")
        #expect(stage.configuration.performer.title == "林秋")
        #expect(stage.configuration.performer.binding == .verifiedNativeBinding)
        #expect(stage.configuration.researchMotions == nil)
        let runtime = try await session.acquireStage(owner: UUID())
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        #expect(model.jointNames.count == 342)
        #expect(model.jointNames.contains { $0.hasSuffix("/head") })
        #expect(model.jointNames.contains { $0.hasSuffix("/index_metacarpal_r") })
        #expect(model.jointNames.contains { $0.hasSuffix("/pinky_03_l") })
        let component = try #require(model.model)
        for meshID in ["Mesh_5_001", "Mesh_16_001", "Mesh_23_001"] {
            let mesh = try #require(component.mesh.contents.models.first { $0.id == meshID })
            let part = try #require(mesh.parts.first)
            let material = try #require(component.materials[part.materialIndex] as? PhysicallyBasedMaterial)
            #expect(material.baseColor.texture != nil)
        }
    }

    @Test func nativeContractStillRequiresTheMatchingKeyboardAndActualEntity() async throws {
        let stage = try await RecitalStageResources.bundled()
        let contract = try #require(stage.nativeImportContract)
        let assets = try #require(stage.assets)
        let (binding, paths) = try contract.validate(assets: assets, keyboardHash: stage.configuration.piano.geometry.sha256)
        #expect(paths == (try binding.jointPaths()))
        #expect(paths.contains { $0.contains("/") })
        #expect(Set(paths) == Set(contract.models.flatMap(\.jointPaths)))
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            try contract.validate(assets: assets, keyboardHash: String(repeating: "0", count: 64))
        }
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            try contract.prepare(Entity(), assets: assets)
        }
    }

    @Test func configuredInternalStageReplacesOnlyTheAuthoredPerformerAndBench() async throws {
        let directory = try scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let product = RecitalSession()
        let stage = try await product.loader.loadStage()
        let runtime = try await product.acquireStage(owner: UUID())
        let keyPositionsBefore = try keyPositions(in: runtime.root, geometry: stage.geometry)
        let configuration = try makeStage(in: directory, replacing: stage)
        let internalSession = developerSession(configuration)
        let staged = try await internalSession.loader.loadStage()
        let preview = try await internalSession.acquireStage(owner: UUID())
        #expect(preview.performerTitle == "Seat fixture")
        #expect(staged.configuration.piano == stage.configuration.piano)
        #expect(staged.configuration.researchMotions == nil)
        #expect(staged.configuration.performer.binding == .staticPreview)
        #expect(staged.configuration.physicalIdentity != stage.configuration.physicalIdentity)
        #expect(try keyPositions(in: preview.root, geometry: staged.geometry) == keyPositionsBefore)
        let bench = try #require(preview.root.findEntity(named: "bench"))
        #expect(abs(bench.visualBounds(relativeTo: preview.root).max.y - 0.44) < 0.001)
        #expect(runtime.performerTitle == stage.configuration.performer.title)
        await internalSession.retire()
        await product.retire()
    }

    @Test func stageConfigurationRejectsStaleBytesInvalidSeatingAndUnreadableModels() async throws {
        let directory = try scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let product = RecitalSession()
        let stage = try await product.loader.loadStage()
        let configuration = try makeStage(in: directory, replacing: stage)
        let model = directory.appending(path: "performer.usda")
        let invalid = Data("not a USD scene".utf8)
        try invalid.write(to: model)

        let stale = developerSession(configuration)
        await #expect(throws: RecitalArchiveError.hashMismatch("performer.usda")) {
            _ = try await stale.loader.loadStage()
        }

        let original = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: configuration)) as? [String: Any])
        var performer = try #require(original["performer"] as? [String: Any])
        let sha = RecitalStageResources.digest(invalid)
        performer["model"] = ["file": "performer.usda", "sha256": sha]
        performer["sourceSHA256"] = sha
        var changed = original
        changed["performer"] = performer
        try JSONSerialization.data(withJSONObject: changed).write(to: configuration)
        let broken = developerSession(configuration)
        _ = try await broken.loader.loadStage()
        await #expect(throws: (any Error).self) { _ = try await broken.acquireStage(owner: UUID()) }

        performer["seating"] = ["depthOffsetMM": -170, "seatHeightMM": 601]
        changed["performer"] = performer
        try JSONSerialization.data(withJSONObject: changed).write(to: configuration)
        let badSeat = developerSession(configuration)
        await #expect(throws: RecitalStageConfiguration.Failure.self) { _ = try await badSeat.loader.loadStage() }
        #expect(try await product.loader.loadStage().configuration.performer.title == stage.configuration.performer.title)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION"] != nil))
    func independentlyConfiguredStageLoadsTheDeclaredModel() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION"])
        let session = developerSession(URL(fileURLWithPath: path))
        let stage = try await session.loader.loadStage()
        let runtime = try await session.acquireStage(owner: UUID())
        let performer = try #require(runtime.performer)
        #expect(RecitalStaticStage.inspectPerformer(performer).jointCount == stage.configuration.performer.jointCount)
        #expect(performer.parent?.name == "RecitalStageContent")
        await session.retire()
    }

    private func developerSession(_ configuration: URL) -> RecitalSession {
        RecitalSession(loader: RecitalArchiveLoader(
            rootURL: nil, preparation: ScorePreparationService(), stageConfigurationURL: configuration),
            initiallyMuted: true)
    }

    private func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PerformerHost-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func makeStage(in directory: URL, replacing stage: LoadedRecitalStage) throws -> URL {
        for (reference, source) in [(stage.configuration.piano.model, stage.pianoURL),
                                    (stage.configuration.piano.geometry, stage.geometryURL)] {
            let target = try reference.resolvedURL(relativeTo: directory)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: target)
        }
        let modelURL = directory.appending(path: "performer.usda")
        let model = Data("""
        #usda 1.0
        (
            defaultPrim = "Fixture"
            metersPerUnit = 1
            upAxis = "Y"
        )
        def Xform "Fixture" {
            def Mesh "Contacts" {
                int[] faceVertexCounts = [3]
                int[] faceVertexIndices = [0, 1, 2]
                point3f[] points = [(-0.1, 0.442, 0.52), (0.1, 0.442, 0.52), (0, 0.6, 0.58)]
                uniform token subdivisionScheme = "none"
            }
        }
        """.utf8)
        try model.write(to: modelURL)
        let hash = RecitalStageResources.digest(model)
        var configuration = try #require(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(stage.configuration)) as? [String: Any])
        configuration["id"] = "seat-fixture"
        configuration["performer"] = [
            "id": "seat-fixture", "title": "Seat fixture", "jointCount": 0,
            "sourceSHA256": hash, "license": "Synthetic test fixture", "binding": "staticPreview",
            "model": ["file": "performer.usda", "sha256": hash],
            "seating": ["depthOffsetMM": -80, "seatHeightMM": 440]
        ]
        configuration["researchMotions"] = nil
        let url = directory.appending(path: "configuration.json")
        try JSONSerialization.data(withJSONObject: configuration).write(to: url)
        return url
    }

    private func keyPositions(in root: Entity, geometry: PianoGeometry) throws -> [SIMD3<Float>] {
        try geometry.keys.map { key in
            let entity = try #require(root.findEntity(named: key.node))
            return entity.position(relativeTo: root)
        }
    }
}
