import Foundation
import Practice
import RealityKit
import Testing
@testable import HappyPianistAVP

struct RecitalStageConfigurationTests {
    @Test func selectedConfigurationRejectsBrokenFilesAndRecoversWithoutFallback() async throws {
        let bundled = try #require(RecitalStageResources.bundledConfigurationURL)
        let directory = FileManager.default.temporaryDirectory.appending(path: "recital-config-\(UUID())")
        try FileManager.default.copyItem(at: bundled.deletingLastPathComponent(), to: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "configuration.json")
        let original = try Data(contentsOf: url)
        let initial = try RecitalStageResources.resolve(configurationURL: url, allowResearch: true)
        for violation in ["missing", "hash", "path", "scale", "contract"] {
            var value = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
            var performer = value["performer"] as! [String: Any]
            var model = performer["model"] as! [String: Any]
            switch violation {
            case "missing": model["file"] = "missing.usdz"
            case "hash": model["sha256"] = String(repeating: "0", count: 64)
            case "path": model["file"] = "../outside.usdz"
            case "scale": value["presentation"] = ["scale": 0, "yawRadians": 0]
            default:
                performer["nativeImportContract"] = ["file": "missing-contract.json", "sha256": String(repeating: "a", count: 64)]
            }
            performer["model"] = model
            value["performer"] = performer
            try JSONSerialization.data(withJSONObject: value).write(to: url)
            #expect(throws: (any Error).self) {
                _ = try RecitalStageResources.resolve(configurationURL: url, allowResearch: true)
            }
            try original.write(to: url)
            let recovered = try RecitalStageResources.resolve(configurationURL: url, allowResearch: true)
            #expect(recovered.configuration.physicalIdentity == initial.configuration.physicalIdentity)
        }
        try Data("{".utf8).write(to: url)
        #expect(throws: (any Error).self) {
            _ = try RecitalStageResources.resolve(configurationURL: url, allowResearch: true)
        }
        try FileManager.default.removeItem(at: url)
        #expect(throws: (any Error).self) {
            _ = try RecitalStageResources.resolve(configurationURL: url, allowResearch: true)
        }
    }

    @MainActor @Test func selectedRealSkeletonAndDisplayTransformSurviveNativeAssembly() async throws {
        let original = try await RecitalStageResources.bundled()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original.configuration)) as? [String: Any])
        json["presentation"] = ["scale": 0.5, "yawRadians": 0.7]
        let bytes = try JSONSerialization.data(withJSONObject: json)
        let configuration = try JSONDecoder().decode(RecitalStageConfiguration.self, from: bytes)
        try configuration.validate(allowResearch: true)
        #expect(configuration.physicalIdentity == original.configuration.physicalIdentity)
        let stage = LoadedRecitalStage(configuration: configuration, configurationSHA256: RecitalStageResources.digest(bytes),
            performerURL: original.performerURL, pianoURL: original.pianoURL, geometryURL: original.geometryURL,
            geometry: original.geometry, assets: original.assets, nativeImportContract: original.nativeImportContract,
            researchMotionURLs: original.researchMotionURLs)
        let root = try await RecitalStaticStage.load(stage: stage)
        let content = try #require(root.findEntity(named: "RecitalStageContent"))
        #expect(content.children.count == 2)
        var joints = Set<String>()
        func inspect(_ entity: Entity) {
            if let pose = entity.components[SkeletalPosesComponent.self]?.poses.default {
                joints.formUnion(pose.jointNames)
            }
            for child in entity.children { inspect(child) }
        }
        inspect(content)
        #expect(joints.count == configuration.performer.jointCount)
        let transform = content.transform.matrix
        #expect(content.scale == SIMD3<Float>(repeating: 0.5))
        let container = Entity()
        container.addChild(root)
        let bounds = try RecitalVolumeLayout.measure(root, in: container)
        for lifeSize in [false, true] {
            let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: [2, 2, 2], settings: .init(lifeSize: lifeSize)))
            root.transform = placement.transform()
            #expect(content.transform.matrix == transform)
        }
        root.removeFromParent()
        root.children.removeAll()
    }

    @Test func calibrationChangesCannotReuseCompleteMotionOnOtherwiseIdenticalModels() async throws {
        let stage = try await RecitalStageResources.bundled()
        guard var assets = stage.assets else {
            #expect(stage.configuration.performer.binding == .staticPreview)
            #expect(stage.nativeImportContract == nil)
            return
        }
        assets.motion = .init(file: "motion.json", sha256: String(repeating: "a", count: 64))
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) { try assets.validate(configuration: stage.configuration) }
        assets.stagePhysicalIdentity = stage.configuration.physicalIdentity
        try assets.validate(configuration: stage.configuration)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(stage.configuration)) as? [String: Any])
        var performer = try #require(json["performer"] as? [String: Any])
        var calibration = performer["calibration"] as? [String: Any]
            ?? ["file": "calibration-fixture.json"]
        calibration["sha256"] = String(repeating: "0", count: 64)
        performer["calibration"] = calibration
        json["performer"] = performer
        let changed = try JSONDecoder().decode(RecitalStageConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        try changed.validate(allowResearch: true)
        #expect(changed.physicalIdentity != stage.configuration.physicalIdentity)
        #expect(changed.performer.model == stage.configuration.performer.model)
        #expect(changed.performer.rig == stage.configuration.performer.rig)
        #expect(changed.piano == stage.configuration.piano)
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) { try assets.validate(configuration: changed) }
        assets.motion = nil
        try assets.validate(configuration: changed)
    }

    @Test func cancellationCannotPublishASelectedStage() async throws {
        let url = try #require(RecitalStageResources.bundledConfigurationURL)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try RecitalStageResources.resolve(configurationURL: url, allowResearch: true)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        let recovered = try await RecitalStageResources.bundled()
        #expect(recovered.geometry.keys.count == 88)
    }
}
