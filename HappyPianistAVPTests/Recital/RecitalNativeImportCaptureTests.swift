import Foundation
import RealityKit
import Testing
import simd
@testable import HappyPianistAVP

/// Captures a new authored asset for independent source comparison. This does not
/// pin a trusted import contract or authorize the candidate for recital playback.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["R1_NATIVE_IMPORT_CAPTURE"] == "1"))
struct RecitalNativeImportCaptureTests {
    private struct BufferPart: Encodable, Sendable {
        let modelID: String
        let partID: String
        let positionsFloat32LE: Data
        let normalsFloat32LE: Data
        let triangleIndicesUInt32LE: Data
        let morphOffsetsFloat32LE: [String: Data]
        let hand: String?
        let influencesPerVertex: Int?
        let influenceJointsUInt32LE: Data?
        let influenceWeightsFloat32LE: Data?
        let morphGroupID: String?
        let materialVertexIDs: [Int]?
    }

    private struct Joint: Encodable, Sendable {
        let name: String
        let parent: Int?
        let inverseBindFloat32LE: Data
    }

    private struct Instance: Encodable, Sendable {
        let model: String
        let transformColumnMajorFloat32LE: Data
    }

    private struct Snapshot: Encodable, Sendable {
        let schema = "r1-unreviewed-native-import/v1"
        let scope = "Actual visionOS 27.2 imported buffers; requires independent source comparison and separately pinned geometry evidence before solver use."
        let trustedForPlayback = false
        let spatialAssetsSHA256: String
        let unreviewedMetadata: RecitalNativeImportContract
        let nativeJointPaths: [String]
        /// Ten Float32 values per joint: translation xyz, quaternion xyzw, scale xyz.
        let nativeJointTRSFloat32LE: Data
        let modelToPerformerColumnMajorFloat32LE: Data
        let skeleton: [Joint]
        let instances: [Instance]
        let parts: [BufferPart]
    }

    private static func packed(_ words: [UInt32]) -> Data {
        let littleEndian = words.map(\.littleEndian)
        return littleEndian.withUnsafeBytes { Data($0) }
    }

    private static func floats(_ values: [Float]) -> Data {
        packed(values.map(\.bitPattern))
    }

    private static func vectors(_ values: [SIMD3<Float>]) -> Data {
        floats(values.flatMap { [$0.x, $0.y, $0.z] })
    }

    private static func matrix(_ value: simd_float4x4) -> [Float] {
        (0..<4).flatMap { column in (0..<4).map { value[column][$0] } }
    }

    @MainActor @Test
    func candidateImportRetainsEveryRawHandMaterialAndNativePart() async throws {
        let resources = try #require(Bundle.main.resourceURL)
            .appendingPathComponent("R1NativeImportCandidate.bundle")
        let input = try await Task.detached(priority: .userInitiated) {
            let descriptor = try Data(contentsOf: resources.appendingPathComponent("spatial-assets.json"))
            let performer = try Data(contentsOf: resources.appendingPathComponent("performer.usdz"))
            return (try JSONDecoder().decode(RecitalSpatialAssets.self, from: descriptor),
                    recitalTestHash(descriptor), recitalTestHash(performer))
        }.value
        let (assets, descriptorSHA, performerSHA) = input
        try #require(descriptorSHA == "89815907ca3f7deefdd49039e6297e3f5e0a1021cfd71473cab834a470a117d2")
        try #require(performerSHA == "1f0afa2ea8180801606c56e2fefbcabab90fbd9772c2f7b541fce31eb772d978")
        try #require(performerSHA == assets.performer.sha256)
        try #require(assets.performerSourceSha256 == "a7894a0dd3005e755dd2c0fef29c7640272dfee48a3ee41ece3affdf2d3e0b2a")
        try assets.validate(keyboardHash: assets.geometry.sha256)
        let performer = try await Entity(contentsOf: resources.appendingPathComponent("performer.usdz"))
        performer.stopAllAnimations(recursive: true)
        var queue = [performer], models: [ModelEntity] = []
        while let entity = queue.popLast() {
            if let model = entity as? ModelEntity { models.append(model) }
            queue.append(contentsOf: entity.children)
        }
        try #require(models.count == 1)
        let model = try #require(models.first)
        let component = try #require(model.model)
        let raw = try RecitalSkinSurface.capture(model: model)
        let nativePaths = model.jointNames
        let nativeTRS = model.jointTransforms.flatMap { value in
            [value.translation.x, value.translation.y, value.translation.z,
             value.rotation.vector.x, value.rotation.vector.y, value.rotation.vector.z, value.rotation.vector.w,
             value.scale.x, value.scale.y, value.scale.z]
        }
        let modelToPerformer = Self.matrix(model.transformMatrix(relativeTo: performer))
        let instances = component.mesh.contents.instances.map {
            Instance(model: $0.model, transformColumnMajorFloat32LE: Self.floats(Self.matrix($0.transform)))
        }
        let mapping = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: component.mesh))
        let groups = mapping.weightSet.map {
            RecitalNativeImportContract.Group(id: $0.id, names: $0.weightNames, weights: Array($0.weights))
        }
        let metadataParts = try raw.geometry.map { part -> RecitalNativeImportContract.Part in
            let skeletonID = try #require(part.skeletonID)
            return .init(modelID: part.modelID, partID: part.partID,
                vertices: part.positions.count, triangles: part.triangleIndices.count / 3,
                materialIndex: part.materialIndex, skeletonID: skeletonID,
                blendShapeNames: part.morphs.keys.sorted(),
                blendShapeOffsetCounts: part.morphs.mapValues(\.count),
                positionBufferSHA256: nil, normalBufferSHA256: nil,
                triangleIndexBufferSHA256: nil, blendShapePositionBufferSHA256: nil)
        }
        let metadata = RecitalNativeImportContract(version: 2,
            performerSHA256: performerSHA, performerSourceSha256: assets.performerSourceSha256,
            rigSourceSha256: assets.rigSourceSha256, pianoSHA256: assets.piano.sha256,
            pianoSourceSha256: assets.pianoSourceSha256, geometrySHA256: assets.geometry.sha256,
            units: assets.units, upAxis: assets.upAxis, pianistDirection: assets.pianistDirection,
            sourceMeshes: assets.meshes, sourceJoints: assets.joints,
            models: [.init(entityName: model.name, materialCount: component.materials.count,
                expectedMaterialCount: component.mesh.expectedMaterialCount, parts: metadataParts,
                groups: Array(groups), jointPaths: nativePaths)])
        try metadata.validate(assets: assets)
        try #require(raw.geometry.count == 22 && raw.joints.count == 61 && raw.parts.count == 4)
        try #require(raw.parts.reduce(0) { $0 + $1.positions.count } == 64_278)
        try #require(raw.parts.reduce(0) { $0 + $1.triangles.count / 3 } == 119_856)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1-native-import-" + UUID().uuidString + ".json")
        let work = Task.detached(priority: .userInitiated) {
            let skin = try RecitalSkinSurface(joints: raw.joints, parts: raw.parts)
            let handIndices = Dictionary(uniqueKeysWithValues: raw.parts.enumerated().map { ($0.element.id, $0.offset) })
            var parts: [BufferPart] = []
            for part in raw.geometry {
                try Task.checkCancellation()
                let handIndex = handIndices[part.modelID + "/" + part.partID]
                let hand = handIndex.map { raw.parts[$0] }
                parts.append(.init(modelID: part.modelID, partID: part.partID,
                    positionsFloat32LE: Self.vectors(part.positions),
                    normalsFloat32LE: Self.vectors(part.normals),
                    triangleIndicesUInt32LE: Self.packed(part.triangleIndices),
                    morphOffsetsFloat32LE: part.morphs.mapValues(Self.vectors),
                    hand: hand?.hand.rawValue, influencesPerVertex: hand?.influencesPerVertex,
                    influenceJointsUInt32LE: hand.map { Self.packed($0.influences.map { UInt32($0.joint) }) },
                    influenceWeightsFloat32LE: hand.map { Self.floats($0.influences.map(\.weight)) },
                    morphGroupID: hand?.morphGroupID,
                    materialVertexIDs: handIndex.map { skin.materialVertexIDs[$0] }))
            }
            let snapshot = Snapshot(spatialAssetsSHA256: descriptorSHA, unreviewedMetadata: metadata,
                nativeJointPaths: nativePaths, nativeJointTRSFloat32LE: Self.floats(nativeTRS),
                modelToPerformerColumnMajorFloat32LE: Self.floats(modelToPerformer),
                skeleton: raw.joints.map { .init(name: $0.name, parent: $0.parent,
                    inverseBindFloat32LE: Self.floats(Self.matrix($0.inverseBind))) },
                instances: Array(instances), parts: parts)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(snapshot)
            try Task.checkCancellation()
            try data.write(to: destination, options: .atomic)
            return (data.count, recitalTestHash(data))
        }
        let output = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: { work.cancel() }
        print("R1_NATIVE_IMPORT_CAPTURE path=\(destination.path) bytes=\(output.0) sha256=\(output.1)")
    }
}
