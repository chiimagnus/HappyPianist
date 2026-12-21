import Foundation
import RealityKit
import RecitalAssets
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerHostTests {
    @Test func demoMovesBothDisplaysFromOnePlaybackClock() async throws {
        let suite = "recital-demo-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = RecitalSession(defaults: defaults)
        let owner = UUID()
        session.present(owner)
        let stage = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let performer = try #require(stage.performer)
        let content = try #require(performer.parent)
        try await stage.loadPerformerDisplay()
        let hands = try #require(content.findEntity(named: "LinQiuHands"))
        let source = try #require(stage.models.first)
        let handModel = try #require(hands.findEntity(named: source.name) as? ModelEntity)
        let skeleton = try #require(content.findEntity(named: "RecitalSkeleton"))
        let link = try #require(skeleton.findEntity(named: "index_03_r"))
        let joints = handModel.jointNames
        let startingJoints = handModel.jointTransforms
        #expect(handModel.transformMatrix(relativeTo: content) == source.transformMatrix(relativeTo: content))
        let entry = try await MacRecitalDemo.entry(loader: session.loader)
        await session.select(entry, remember: false)?.value
        let program = try #require(session.program)
        #expect(session.lastLibrarySelection == nil)
        #expect(try #require(program.researchMotion).window == 0...program.duration)
        let id = session.spatialProgramID
        try stage.bind(program, id: id, at: 0)
        let first = try #require(program.performance.notes.min { $0.time < $1.time })
        let key = try #require(content.findEntity(named: "key_\(first.midi)"))
        let restingKey = key.transform
        session.spatialState = .open
        stage.selectPerformer(.hands)
        #expect(hands.isEnabled && !performer.isEnabled && !skeleton.isEnabled)
        session.togglePlayback()
        try await waitForRecitalState {
            stage.requestFrame()
            return session.isPlaying && stage.metrics.lastMusicSeconds >= first.time && key.transform != restingKey
        }
        let byName = Dictionary(uniqueKeysWithValues: zip(source.jointNames, source.jointTransforms))
        #expect(handModel.jointTransforms == joints.compactMap { byName[$0] })
        for suffix in ["_l", "_r"] {
            #expect(joints.indices.contains { joints[$0].hasSuffix(suffix)
                && handModel.jointTransforms[$0] != startingJoints[$0] })
        }
        stage.selectPerformer(.skeleton)
        let startingLink = link.transform
        let seconds = stage.metrics.lastMusicSeconds
        try await waitForRecitalState {
            stage.requestFrame()
            return stage.metrics.lastMusicSeconds > seconds && link.transform != startingLink
        }
        #expect(skeleton.isEnabled && !hands.isEnabled && !performer.isEnabled)
        #expect(session.isPlaying && session.spatialProgramID == id)
        session.togglePlayback()
        try await waitForRecitalState { !session.isPlaying && !session.isBusy }
        let later = min(program.duration - 1, seconds + 5)
        let beforeSeek = link.transform
        session.seek(to: later)
        try await waitForRecitalState {
            stage.requestFrame()
            return !session.isBusy && abs(stage.metrics.lastMusicSeconds - later) < 0.002
        }
        #expect(link.transform != beforeSeek)
        stage.selectPerformer(.linQiu)
        #expect(performer.isEnabled && !skeleton.isEnabled && !hands.isEnabled)
        await session.retire()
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
