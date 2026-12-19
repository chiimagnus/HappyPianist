import Foundation
import RealityKit
import RecitalAssets
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerHostTests {
    @Test func bundledVisualRainLoadsThroughTheDefaultStageWithForwardEyes() async throws {
        // Use the same Bundle.main entry as the App, with embedded research motion disabled.
        let session = RecitalSession()
        let bundledURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let stage = try await session.loader.loadStage()
        #expect(stage.configuration.scope == .distribution)
        #expect(stage.configuration.performer.title == "Rain")
        #expect(stage.configuration.researchMotions == nil)
        let receipt = try #require(stage.configuration.performer.calibration)
        let receiptURL = try receipt.resolvedURL(relativeTo: bundledURL.deletingLastPathComponent())
        struct Receipt: Decodable {
            struct Fit: Decodable {
                struct Gaze: Decodable { let mode: String; let focusM: [Double] }
                let gaze: Gaze
            }
            let modelSHA256: String
            let staticFit: Fit
            struct SkinFinish: Decodable { let profile: String }
            let skinFinish: SkinFinish
        }
        let verified = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: receiptURL))
        #expect(verified.modelSHA256 == stage.configuration.performer.model.sha256)
        #expect(verified.staticFit.gaze.mode == "forwardNeutral")
        #expect(verified.skinFinish.profile == "reference-soft")
        let runtime = try await session.acquireStage(owner: UUID())
        defer { runtime.stop() }
        let performer = try #require(runtime.performer)
        let stageRoot = try #require(performer.parent)
        let model = try #require(runtime.models.first)
        let component = try #require(model.model)
        for meshID in ["GEO_rain_head_001", "GEO_rain_body_001"] {
            let mesh = try #require(component.mesh.contents.models.first { $0.id == meshID })
            let part = try #require(mesh.parts.first)
            let material = try #require(component.materials[part.materialIndex] as? PhysicallyBasedMaterial)
            #expect(material.baseColor.texture != nil)
            #expect(material.roughness.texture != nil)
            print("BUNDLED_VISUAL_RAIN_SKIN", verified.skinFinish.profile, meshID)
        }
        let locals = Dictionary(uniqueKeysWithValues: zip(model.jointNames, model.jointTransforms.map(\.matrix)))
        func world(_ name: String) throws -> simd_float4x4 {
            let local = try #require(locals[name])
            guard let split = name.lastIndex(of: "/") else { return local }
            let parent = String(name[..<split])
            return try world(parent) * local
        }
        let focus = SIMD3<Float>(verified.staticFit.gaze.focusM.map(Float.init))
        for side in ["L", "R"] {
            let name = try #require(model.jointNames.first { $0.hasSuffix("/DEF_Eye_" + side) })
            let pose = try model.transformMatrix(relativeTo: stageRoot) * world(name)
            let origin = SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z)
            let axis = simd_normalize(SIMD3(pose.columns.1.x, pose.columns.1.y, pose.columns.1.z))
            let pitch = asin(axis.y) * 180 / .pi
            #expect((-3..<0).contains(pitch))
            #expect(simd_dot(axis, simd_normalize(focus - origin)) > 0.9999)
            print("BUNDLED_VISUAL_RAIN_GAZE", side, pitch, axis)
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

    @Test func installedStageIgnoresAnOldPerformerChoiceAndPreservesExistingFiles() async throws {
        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }

        let previousID = UUID().uuidString
        let library = directory.appending(path: "Performers/\(previousID)")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let modelURL = library.appending(path: "performer.usdz")
        let receiptURL = library.appending(path: "role.json")
        let motions = directory.appending(path: "motion.json")
        let oldModel = Data("unchanged previous model".utf8)
        let oldReceipt = Data(#"{"title":"Peppermint"}"#.utf8)
        let oldMotion = Data("unchanged previous motion".utf8)
        try oldModel.write(to: modelURL)
        try oldReceipt.write(to: receiptURL)
        try oldMotion.write(to: motions)
        let selectionKey = "recital.performerID"
        defaults.set(previousID, forKey: selectionKey)

        let reopened = RecitalSession(defaults: defaults)
        let owner = UUID()
        let staged = try await reopened.loader.loadStage()
        let runtime = try await reopened.acquireStage(owner: owner)
        #expect(staged.configuration.performer.id == "rain-v4")
        #expect(runtime.performerTitle == "Rain")
        #expect(defaults.string(forKey: selectionKey) == previousID)
        #expect(try Data(contentsOf: modelURL) == oldModel)
        #expect(try Data(contentsOf: receiptURL) == oldReceipt)
        #expect(try Data(contentsOf: motions) == oldMotion)
        await reopened.retire()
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
        #expect(runtime.performerTitle == "Rain")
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
        #expect(try await product.loader.loadStage().configuration.performer.title == "Rain")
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
