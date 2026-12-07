import CryptoKit
import Foundation
import RealityKit
import simd

/// Immutable values produced by a reviewed exact native import. The expected digest
/// must come from the app's independent resource identity, never the recital archive.
struct RecitalNativeImportContract: Codable, Sendable {
    /// Application-supplied identity, kept outside the recital archive's trust boundary.
    struct Source: Sendable {
        let performerSHA256: String
        let url: URL
        let sha256: String
    }

    static func bundledSources() -> [Source] {
        guard let root = Bundle.main.resourceURL else { return [] }
        return [
            .init(performerSHA256: "4b9a6ada82165c6db6ba7554d20f4b221ffd0ba409b0cd690485e0c3bfcb60cb",
                  url: root.appendingPathComponent("R1NativeImportContracts.bundle/J8-warm-native-import-contract.json"),
                  sha256: "a9d38cc9abc25ddb774f2a9232d92ec918fa2a3dd9e5dcb817ba5221b3d5cb72"),
            .init(performerSHA256: "6d63490161065c08c7112490fa8e6a1c162f686039ae55304dafa6e1cbffb164",
                  url: root.appendingPathComponent("R1NativeImportContracts.bundle/J8-night-native-import-contract.json"),
                  sha256: "95239ed2ac6227167576cb15871b6b774e6d6b94a94c01489951ef0e5038ee8f")
        ]
    }

    struct Part: Codable, Sendable {
        let modelID: String
        let partID: String
        let vertices: Int
        let triangles: Int
        let materialIndex: Int
        let skeletonID: String
        let blendShapeNames: [String]
        let blendShapeOffsetCounts: [String: Int]

        // Some pinned imports contain metadata only. Absence is unverified geometry,
        // never permission for the solver to bind a raw surface.
        let positionBufferSHA256: String?
        let normalBufferSHA256: String?
        let triangleIndexBufferSHA256: String?
        let blendShapePositionBufferSHA256: [String: String]?

        fileprivate var hasGeometryEvidence: Bool {
            positionBufferSHA256 != nil || normalBufferSHA256 != nil
                || triangleIndexBufferSHA256 != nil || blendShapePositionBufferSHA256 != nil
        }

        fileprivate func requireGeometryIdentity() throws {
            let id = modelID + "/" + partID
            guard hasGeometryEvidence else { throw GeometryFailure.missingEvidence(id) }
            guard let positions = positionBufferSHA256, let normals = normalBufferSHA256,
                  let triangles = triangleIndexBufferSHA256, let morphs = blendShapePositionBufferSHA256,
                  [positions, normals, triangles].allSatisfy(RecitalSpatialAssets.isDigest),
                  Set(blendShapeNames).count == blendShapeNames.count,
                  Set(morphs.keys) == Set(blendShapeNames),
                  morphs.values.allSatisfy(RecitalSpatialAssets.isDigest) else {
                throw GeometryFailure.invalidEvidence(id)
            }
        }

        fileprivate func validateGeometry(_ actual: PartGeometry) throws {
            try requireGeometryIdentity()
            let id = modelID + "/" + partID
            guard actual.modelID == modelID, actual.partID == partID,
                  actual.materialIndex == materialIndex, actual.skeletonID == skeletonID,
                  actual.positions.count == vertices, actual.normals.count == vertices,
                  actual.triangleIndices.count % 3 == 0,
                  actual.triangleIndices.count / 3 == triangles,
                  Set(actual.morphs.keys) == Set(blendShapeNames),
                  actual.morphs.allSatisfy({ blendShapeOffsetCounts[$0.key] == $0.value.count }) else {
                throw GeometryFailure.mismatch(id)
            }
            guard try Self.vectorsSHA256(actual.positions) == positionBufferSHA256 else {
                throw GeometryFailure.mismatch(id + "/POSITION")
            }
            guard try Self.vectorsSHA256(actual.normals) == normalBufferSHA256 else {
                throw GeometryFailure.mismatch(id + "/NORMAL")
            }
            guard try Self.indicesSHA256(actual.triangleIndices) == triangleIndexBufferSHA256 else {
                throw GeometryFailure.mismatch(id + "/indices")
            }
            for name in blendShapeNames {
                try Task.checkCancellation()
                guard let offsets = actual.morphs[name],
                      try Self.vectorsSHA256(offsets) == blendShapePositionBufferSHA256?[name] else {
                    throw GeometryFailure.mismatch(id + "/POSITION/" + name)
                }
            }
        }

        private static func vectorsSHA256(_ values: [SIMD3<Float>]) throws -> String {
            // The reviewed v2 capture packs xyz Float32 bits, not SIMD3's padded memory.
            // Keep little-endian bit patterns, including signed zero, exactly as captured.
            var digest = SHA256()
            var words: [UInt32] = []
            words.reserveCapacity(3 * 1_024)
            for start in stride(from: 0, to: values.count, by: 1_024) {
                try Task.checkCancellation()
                words.removeAll(keepingCapacity: true)
                for value in values[start..<min(start + 1_024, values.count)] {
                    words.append(value.x.bitPattern.littleEndian)
                    words.append(value.y.bitPattern.littleEndian)
                    words.append(value.z.bitPattern.littleEndian)
                }
                words.withUnsafeBytes { digest.update(bufferPointer: $0) }
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined()
        }

        private static func indicesSHA256(_ values: [UInt32]) throws -> String {
            var digest = SHA256()
            var words: [UInt32] = []
            words.reserveCapacity(1_024)
            for start in stride(from: 0, to: values.count, by: 1_024) {
                try Task.checkCancellation()
                words.removeAll(keepingCapacity: true)
                for value in values[start..<min(start + 1_024, values.count)] {
                    words.append(value.littleEndian)
                }
                words.withUnsafeBytes { digest.update(bufferPointer: $0) }
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    enum GeometryFailure: Error, Equatable {
        case missingEvidence(String)
        case invalidEvidence(String)
        case mismatch(String)
    }

    /// Owned values from the same native Contents read as the solver's hand surface.
    /// This is a transient snapshot, not another asset or persisted contract format.
    struct PartGeometry: Sendable {
        let modelID: String
        let partID: String
        let materialIndex: Int
        let skeletonID: String?
        let positions: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        let triangleIndices: [UInt32]
        let morphs: [String: [SIMD3<Float>]]
    }

    struct Group: Codable, Sendable {
        let id: String
        let names: [String]
        let weights: [Float]
    }

    struct Model: Codable, Sendable {
        let entityName: String
        let materialCount: Int
        let expectedMaterialCount: Int
        let parts: [Part]
        let groups: [Group]
        let jointPaths: [String]

        func requireGeometryIdentity() throws {
            guard !parts.isEmpty, Set(parts.map(\.modelID)).count == parts.count else {
                throw GeometryFailure.invalidEvidence(entityName)
            }
            for part in parts { try part.requireGeometryIdentity() }
        }

        func validateGeometry(_ actual: [PartGeometry]) throws {
            try requireGeometryIdentity()
            guard actual.count == parts.count, Set(actual.map(\.modelID)).count == actual.count,
                  Set(actual.map(\.modelID)) == Set(parts.map(\.modelID)) else {
                throw GeometryFailure.mismatch(entityName)
            }
            let byModel = Dictionary(uniqueKeysWithValues: actual.map { ($0.modelID, $0) })
            for part in parts {
                try Task.checkCancellation()
                guard let imported = byModel[part.modelID] else {
                    throw GeometryFailure.mismatch(part.modelID)
                }
                try part.validateGeometry(imported)
            }
        }
    }

    let version: Int
    let performerSHA256: String
    let performerSourceSha256: String
    let rigSourceSha256: String
    let pianoSHA256: String
    let pianoSourceSha256: String
    let geometrySHA256: String
    let units: String
    let upAxis: String
    let pianistDirection: String
    let sourceMeshes: [RecitalSpatialAssets.Mesh]
    let sourceJoints: [RecitalSpatialAssets.Joint]
    let models: [Model]

    static func verified(data: Data, expectedSHA256: String) throws -> Self {
        guard data.count <= 1_048_576, RecitalSpatialAssets.isDigest(expectedSHA256) else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == expectedSHA256 else { throw RecitalArchiveError.hashMismatch("native-import-contract.json") }
        let contract = try JSONDecoder().decode(Self.self, from: data)
        try contract.validateGeometryEvidence()
        return contract
    }

    /// Entirely absent evidence is metadata-only. Partial or malformed evidence is invalid.
    func validateGeometryEvidence() throws {
        guard models.contains(where: { $0.parts.contains(where: \.hasGeometryEvidence) }) else { return }
        for model in models { try model.requireGeometryIdentity() }
    }

    func validate(assets: RecitalSpatialAssets) throws {
        try assets.validate(keyboardHash: assets.geometry.sha256)
        try validateGeometryEvidence()
        guard version == 2, performerSHA256 == assets.performer.sha256,
              performerSourceSha256 == assets.performerSourceSha256, rigSourceSha256 == assets.rigSourceSha256,
              pianoSHA256 == assets.piano.sha256, pianoSourceSha256 == assets.pianoSourceSha256,
              geometrySHA256 == assets.geometry.sha256,
              units == assets.units, upAxis == assets.upAxis, pianistDirection == assets.pianistDirection,
              sourceMeshes == assets.meshes, sourceJoints == assets.joints,
              !models.isEmpty, Set(models.map(\.entityName)).count == models.count else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let specs = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.nativeID, $0) })
        let binding = try skeletonBinding()
        let paths = try binding.jointPaths()
        var seen = Set<String>()
        for model in models {
            guard !model.entityName.isEmpty, model.materialCount > 0,
                  model.expectedMaterialCount == model.materialCount,
                  model.jointPaths.count == paths.count, Set(model.jointPaths) == Set(paths),
                  !model.parts.isEmpty, Set(model.groups.map(\.id)).count == model.groups.count else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            var usedGroups = Set<String>()
            for part in model.parts {
                guard let spec = specs[part.modelID], seen.insert(part.modelID).inserted,
                      !part.partID.isEmpty, !part.skeletonID.isEmpty,
                      part.vertices == spec.vertices, part.triangles == spec.triangles,
                      (0..<model.materialCount).contains(part.materialIndex) else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                let channels = spec.morphChannels.map(\.nativeName)
                guard part.blendShapeNames.count == channels.count,
                      Set(part.blendShapeNames) == Set(channels),
                      part.blendShapeOffsetCounts == Dictionary(uniqueKeysWithValues: channels.map { ($0, spec.vertices) }) else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                guard !channels.isEmpty else { continue }
                let groups = model.groups.filter {
                    $0.id.hasPrefix(part.modelID + "/") && $0.names.count == channels.count
                        && Set($0.names) == Set(channels) && $0.weights.count == channels.count
                        && $0.weights.allSatisfy(\.isFinite)
                }
                guard groups.count == 1, let group = groups.first, usedGroups.insert(group.id).inserted else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
            }
            guard usedGroups == Set(model.groups.map(\.id)) else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
        guard seen == Set(specs.keys) else { throw RecitalArchiveError.inconsistentSpatialAssets }
    }

    private func skeletonBinding() throws -> RecitalCompleteMotionDocument.Binding {
        .init(joints: sourceJoints.map {
            .init(name: $0.name, parent: $0.parent,
                  rest: .init(position: $0.translation.map(Double.init), rotation: $0.rotation.map(Double.init),
                              scale: $0.scale.map(Double.init)))
        }, morphs: [])
    }

    @MainActor
    struct PreparedModel {
        let entity: ModelEntity
        let contract: Model
        let component: BlendShapeWeightsComponent
    }

    @MainActor
    struct Prepared {
        let models: [PreparedModel]
        let partCount: Int
        let morphGroupCount: Int
        let maximumRestWorldCoefficientError: Double
    }

    /// Checks metadata through public identity/mapping APIs, without reading MeshResource.contents.
    /// Only skinBinding verifies actual geometry against complete independently pinned evidence.
    @MainActor
    func prepare(_ performer: Entity, assets: RecitalSpatialAssets) throws -> Prepared {
        try validate(assets: assets)
        var queue = [performer], imported: [ModelEntity] = []
        while let entity = queue.popLast() {
            if let model = entity as? ModelEntity { imported.append(model) }
            queue.append(contentsOf: entity.children)
        }
        guard imported.count == models.count, Set(imported.map(\.name)).count == imported.count,
              Set(imported.map(\.name)) == Set(models.map(\.entityName)) else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let binding = try skeletonBinding()
        let paths = try binding.jointPaths()
        let sourceIndexes = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($0.element, $0.offset) })
        let restWorlds = binding.worldMatrices(binding.joints.map(\.rest))
        var maximumError = 0.0
        var prepared: [PreparedModel] = []
        var partCount = 0, groupCount = 0
        for model in imported {
            guard let expected = models.first(where: { $0.entityName == model.name }),
                  let component = model.model,
                  component.materials.count == expected.materialCount,
                  component.mesh.expectedMaterialCount == expected.expectedMaterialCount,
                  model.jointNames.count == paths.count, model.jointTransforms.count == paths.count,
                  Set(model.jointNames) == Set(expected.jointPaths) else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            var partIndices = Set<Int>()
            for part in expected.parts {
                guard let index = component.mesh.meshPartIndex(modelID: part.modelID, partID: part.partID),
                      index >= 0, partIndices.insert(index).inserted else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
            }
            var actualRest = binding.joints.map(\.rest)
            for (name, transform) in zip(model.jointNames, model.jointTransforms) {
                guard let index = sourceIndexes[name] else { throw RecitalArchiveError.inconsistentSpatialAssets }
                let q = transform.rotation.vector
                actualRest[index] = .init(position: [Double(transform.translation.x), Double(transform.translation.y), Double(transform.translation.z)],
                    rotation: [Double(q.x), Double(q.y), Double(q.z), Double(q.w)],
                    scale: [Double(transform.scale.x), Double(transform.scale.y), Double(transform.scale.z)])
                guard actualRest[index].isValid else { throw RecitalArchiveError.inconsistentSpatialAssets }
                maximumError = max(maximumError, RecitalCompleteMotionDocument.maximumDifference(
                    binding.joints[index].rest.matrix, actualRest[index].matrix))
            }
            for (source, actual) in zip(restWorlds, binding.worldMatrices(actualRest)) {
                maximumError = max(maximumError, RecitalCompleteMotionDocument.maximumDifference(source, actual))
            }
            guard maximumError <= 0.0001 else { throw RecitalArchiveError.inconsistentSpatialAssets }
            let weights = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: component.mesh))
            let groups = Array(weights.weightSet)
            guard groups.count == expected.groups.count, Set(groups.map(\.id)) == Set(expected.groups.map(\.id)) else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            for group in groups {
                guard let reference = expected.groups.first(where: { $0.id == group.id }),
                      group.weightNames.count == reference.names.count,
                      Set(group.weightNames) == Set(reference.names),
                      group.weights.count == reference.names.count else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                let defaults = Dictionary(uniqueKeysWithValues: zip(reference.names, reference.weights))
                guard zip(group.weightNames, group.weights).allSatisfy({ name, value in
                    value.isFinite && defaults[name] == value
                }) else { throw RecitalArchiveError.inconsistentSpatialAssets }
            }
            partCount += partIndices.count
            groupCount += groups.count
            prepared.append(.init(entity: model, contract: expected, component: weights))
        }
        return .init(models: prepared, partCount: partCount, morphGroupCount: groupCount,
                     maximumRestWorldCoefficientError: maximumError)
    }
}
