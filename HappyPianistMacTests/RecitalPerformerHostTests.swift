import Foundation
import RealityKit
import RecitalAssets
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerHostTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_VISUAL_RAIN_SHA256"] != nil))
    func bundledVisualRainLoadsThroughTheDefaultStageWithForwardEyes() async throws {
        // Use the same Bundle.main entry as the App, with embedded research motion disabled.
        let session = RecitalSession()
        let bundledURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let stage = try await session.loader.loadStage()
        #expect(stage.configuration.scope == .localResearch)
        #expect(stage.configuration.performer.title == "Rain")
        #expect(stage.configuration.performer.model.sha256 ==
            ProcessInfo.processInfo.environment["HAPPYPIANIST_VISUAL_RAIN_SHA256"])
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
            let skinFinish: SkinFinish?
        }
        let verified = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: receiptURL))
        #expect(verified.modelSHA256 == stage.configuration.performer.model.sha256)
        #expect(verified.staticFit.gaze.mode == "forwardNeutral")
        let runtime = try await session.acquireStage(owner: UUID())
        defer { runtime.stop() }
        let performer = try #require(runtime.performer)
        let stageRoot = try #require(performer.parent)
        let model = try #require(runtime.models.first)
        if let skin = verified.skinFinish {
            let component = try #require(model.model)
            for meshID in ["GEO_rain_head_001", "GEO_rain_body_001"] {
                let mesh = try #require(component.mesh.contents.models.first { $0.id == meshID })
                let part = try #require(mesh.parts.first)
                let material = try #require(component.materials[part.materialIndex] as? PhysicallyBasedMaterial)
                #expect(material.baseColor.texture != nil)
                #expect(material.roughness.texture != nil)
                print("BUNDLED_VISUAL_RAIN_SKIN", skin.profile, meshID)
            }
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

    @Test func installedStageIgnoresAnOldPerformerChoiceAndPreservesExistingFiles() async throws {
        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }

        let product = RecitalSession()
        let bundled = try await product.loader.loadStage()
        let libraryRoot = directory.appending(path: "Performers")
        let library = RecitalPerformerLibrary(directory: libraryRoot)
        let source = try makeSeatedFixture(in: directory, stage: bundled, title: "Peppermint")
        let previousRole = try await library.prepareImport(from: source)
        try await library.commit(previousRole)
        let modelURL = previousRole.directory.appending(path: previousRole.modelName)
        let receiptURL = previousRole.directory.appending(path: "role.json")
        let motions = directory.appending(path: "motion.json")
        let oldMotion = Data("unchanged previous motion".utf8)
        try oldMotion.write(to: motions)
        let oldModel = try Data(contentsOf: modelURL)
        let oldReceipt = try Data(contentsOf: receiptURL)
        let selectionKey = "recital.performerID"
        defaults.set(previousRole.id.uuidString, forKey: selectionKey)

        let reopened = RecitalSession(defaults: defaults)
        let owner = UUID()
        let staged = try await reopened.loader.loadStage()
        let runtime = try await reopened.acquireStage(owner: owner)
        #expect(staged.configuration.performer.id == "rain-v4")
        #expect(runtime.performerTitle == "Rain")
        #expect(defaults.string(forKey: selectionKey) == previousRole.id.uuidString)
        #expect(try Data(contentsOf: modelURL) == oldModel)
        #expect(try Data(contentsOf: receiptURL) == oldReceipt)
        #expect(try Data(contentsOf: motions) == oldMotion)
        await reopened.retire()
    }

    @Test func anExplicitInternalOverridePreservesThePianoAndInvalidatesOldMotion() async throws {
        let directory = try scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let product = RecitalSession()
        let stage = try await product.loader.loadStage()
        let owner = UUID()
        let runtime = try await product.acquireStage(owner: owner)
        let keyPositionsBefore = try keyPositions(in: runtime.root, geometry: stage.geometry)
        let source = try makeSeatedFixture(in: directory, stage: stage)
        let store = RecitalPerformerLibrary(directory: directory.appending(path: "Library"))
        let role = try await store.prepareImport(from: source)
        let internalSession = developerSession(role.performer)
        let internalOwner = UUID()
        let staged = try await internalSession.loader.loadStage()
        let smaller = try await internalSession.acquireStage(owner: internalOwner)
        #expect(smaller.performerTitle == "Seat fixture")
        #expect(smaller.seatWarning == nil)
        #expect(staged.configuration.piano == stage.configuration.piano)
        #expect(staged.configuration.researchMotions == nil)
        #expect(staged.configuration.performer.binding == .staticPreview)
        #expect(try keyPositions(in: smaller.root, geometry: staged.geometry) == keyPositionsBefore)
        #expect(staged.configurationSHA256 != stage.configurationSHA256)
        let bench = try #require(smaller.root.findEntity(named: "bench"))
        #expect(abs(bench.visualBounds(relativeTo: smaller.root).max.y - 0.44) < 0.001)
        try await store.commit(role)
        #expect(try await store.load().roles.map(\.id) == [role.id])
        #expect(runtime.performerTitle == "Rain")
        await internalSession.retire()
        await product.retire()
    }

    @Test func rejectsAnInvalidInternalModelWithoutChangingBundledRain() async throws {
        let directory = try scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let product = RecitalSession()
        let stage = try await product.loader.loadStage()
        let store = RecitalPerformerLibrary(directory: directory.appending(path: "Library"))
        let badSeat = try makeSource(in: directory, stage: stage, title: "Bad seat",
                                    jointCount: stage.configuration.performer.jointCount, height: 601)
        let invalidModel = directory.appending(path: "Broken.usda")
        try Data("not a USD scene".utf8).write(to: invalidModel)
        for url in [badSeat, invalidModel] {
            await #expect(throws: (any Error).self) { _ = try await store.prepareImport(from: url) }
        }
        #expect(try await store.load().roles.isEmpty)
        #expect(try await product.loader.loadStage().configuration.performer.title == "Rain")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_EXTERNAL_PERFORMER_USDZ"] != nil))
    func anAuthorizedExternalModelCanBeProbedWithoutAssumingItsPosture() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_EXTERNAL_PERFORMER_USDZ"])
        let model = try await Entity(contentsOf: URL(fileURLWithPath: path))
        let contents = RecitalStaticStage.inspectPerformer(model)
        #expect(contents.modelCount > 0)
        let directory = try scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecitalPerformerLibrary(directory: directory.appending(path: "Library"))
        let effectiveSource = ProcessInfo.processInfo.environment["HAPPYPIANIST_SEATED_PERFORMER_DIRECTORY"] ?? path
        let role = try await store.prepareImport(from: URL(fileURLWithPath: effectiveSource))
        let session = developerSession(role.performer)
        let runtime = try await session.acquireStage(owner: UUID())
        let performer = try #require(runtime.performer)
        #expect(RecitalStaticStage.inspectPerformer(performer).jointCount == role.jointCount)
        #expect(performer.parent?.name == "RecitalStageContent")
        if effectiveSource == path { #expect(runtime.seatWarning == .unprepared) }
        await session.retire()
    }

    private func developerSession(_ performer: StaticRecitalPerformer) -> RecitalSession {
        RecitalSession(loader: RecitalArchiveLoader(
            rootURL: Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"),
            preparation: ScorePreparationService(), stageConfigurationURL: RecitalStageResources.bundledConfigurationURL,
            performerOverride: performer), initiallyMuted: true)
    }

    private func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PerformerHost-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func makeSeatedFixture(in directory: URL, stage: LoadedRecitalStage, title: String = "Seat fixture",
                                   contactHeight: Double = 0.442, contactDepth: Double = 0.52,
                                   modelHash: String? = nil, pianoHash: String? = nil) throws -> URL {
        let source = directory.appending(path: title)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        let modelURL = source.appending(path: "performer.usda")
        try Data("""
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
        """.utf8).write(to: modelURL)
        let modelDigest = try modelHash ?? RecitalStageResources.fileDigest(modelURL, limit: 256 << 20)
        try JSONSerialization.data(withJSONObject: [
            "version": 1, "title": title, "jointCount": 0, "license": "Synthetic test fixture",
            "seating": ["depthOffsetMM": -170, "seatHeightMM": 440],
            "seatFit": [
                "performerSHA256": modelDigest,
                "pianoModelSHA256": pianoHash ?? stage.configuration.piano.model.sha256,
                "pianoGeometrySHA256": stage.configuration.piano.geometry.sha256,
                "leftSupport": [-0.1, contactHeight, contactDepth],
                "rightSupport": [0.1, contactHeight, contactDepth]
            ]
        ]).write(to: source.appending(path: "performer.json"))
        return source
    }

    private func makeSource(in directory: URL, stage: LoadedRecitalStage, title: String,
                            jointCount: Int, height: Int = 440) throws -> URL {
        try makeSource(in: directory, modelURL: stage.performerURL, license: stage.configuration.performer.license,
                       title: title, jointCount: jointCount, height: height)
    }

    private func makeSource(in directory: URL, modelURL: URL, license: String, title: String,
                            jointCount: Int, height: Int = 440) throws -> URL {
        let source = directory.appending(path: title)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        try FileManager.default.copyItem(at: modelURL, to: source.appending(path: "performer.usdz"))
        try JSONSerialization.data(withJSONObject: [
            "version": 1, "title": title, "jointCount": jointCount,
            "license": license,
            "seating": ["depthOffsetMM": -170, "seatHeightMM": height]
        ]).write(to: source.appending(path: "performer.json"))
        return source
    }

    private func keyPositions(in root: Entity, geometry: PianoGeometry) throws -> [SIMD3<Float>] {
        try geometry.keys.map { key in
            let entity = try #require(root.findEntity(named: key.node))
            return entity.position(relativeTo: root)
        }
    }
}
