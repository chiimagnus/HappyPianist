import CryptoKit
import Foundation
import Practice
import RealityKit
import simd

/// RealityKit addresses a part by both its containing model and its part identifier.
struct RecitalNativePartID: Codable, Hashable, Sendable {
    let modelID: String
    let partID: String

    var isValid: Bool { !modelID.isEmpty && !partID.isEmpty }
}

/// Immutable values produced by a reviewed exact native import. The expected digest
/// must come from the app's independent resource identity, never the recital archive.
struct RecitalNativeImportContract: Codable, Sendable {
    struct Part: Codable, Sendable {
        let modelID: String
        let partID: String
        let vertices: Int
        let triangles: Int
        let materialIndex: Int
        let skeletonID: String
        let blendShapeNames: [String]
        let blendShapeOffsetCounts: [String: Int]

        var identity: RecitalNativePartID { .init(modelID: modelID, partID: partID) }

        // Some pinned imports contain metadata only. Absence is unverified geometry,
        // never permission for the solver to bind a raw surface.
        let positionBufferSHA256: String?
        let normalBufferSHA256: String?
        let triangleIndexBufferSHA256: String?
        let blendShapePositionBufferSHA256: [String: String]?
        var skinInfluencesPerVertex: Int? = nil
        var skinInfluenceBufferSHA256: String? = nil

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

        fileprivate func validateSkin(_ actual: PartGeometry, jointCount: Int) throws {
            let id = modelID + "/" + partID
            guard let width = skinInfluencesPerVertex, width > 0,
                  let expected = skinInfluenceBufferSHA256, RecitalSpatialAssets.isDigest(expected),
                  let skin = actual.skin, skin.influencesPerVertex == width else {
                throw GeometryFailure.missingEvidence(id + "/skin")
            }
            guard try Self.skinSHA256(skin, vertices: vertices, jointCount: jointCount) == expected else {
                throw GeometryFailure.mismatch(id + "/skin")
            }
        }

        /// Ordered signed Int64 little-endian joint index followed by Float32 weight bits.
        /// Zero-weight slots are hashed too; no index/weight sorting or renormalization.
        static func skinSHA256(_ skin: Skin, vertices: Int, jointCount: Int) throws -> String {
            guard vertices > 0, skin.influencesPerVertex > 0, jointCount > 0,
                  skin.influences.count.isMultiple(of: vertices),
                  skin.influences.count / vertices == skin.influencesPerVertex else {
                throw GeometryFailure.invalidEvidence("skin")
            }
            for vertex in 0..<vertices {
                if vertex % 1_024 == 0 { try Task.checkCancellation() }
                var total: Float = 0
                for index in vertex * skin.influencesPerVertex..<(vertex + 1) * skin.influencesPerVertex {
                    let influence = skin.influences[index]
                    guard influence.weight.isFinite, influence.weight >= 0,
                          influence.weight == 0 || (0..<jointCount).contains(influence.joint) else {
                        throw GeometryFailure.invalidEvidence("skin influence")
                    }
                    total += influence.weight
                }
                guard total.isFinite, abs(total - 1) <= 0.00001 else {
                    throw GeometryFailure.invalidEvidence("skin weights")
                }
            }
            var digest = SHA256()
            var words: [UInt32] = []
            words.reserveCapacity(3 * 1_024)
            for start in stride(from: 0, to: skin.influences.count, by: 1_024) {
                try Task.checkCancellation()
                words.removeAll(keepingCapacity: true)
                for influence in skin.influences[start..<min(start + 1_024, skin.influences.count)] {
                    let joint = UInt64(bitPattern: Int64(influence.joint))
                    words.append(UInt32(truncatingIfNeeded: joint).littleEndian)
                    words.append(UInt32(truncatingIfNeeded: joint >> 32).littleEndian)
                    words.append(influence.weight.bitPattern.littleEndian)
                }
                words.withUnsafeBytes { digest.update(bufferPointer: $0) }
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined()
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

    /// All imported slots are retained, including zero-weight padding and their original order.
    struct Skin: Sendable {
        let influencesPerVertex: Int
        let influences: [RecitalSkinSurface.Influence]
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
        var skin: Skin? = nil

        var identity: RecitalNativePartID { .init(modelID: modelID, partID: partID) }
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
        var skeletonBufferSHA256: String? = nil
        var modelToAsset: [Float]? = nil

        func requireGeometryIdentity() throws {
            guard !parts.isEmpty, Set(parts.map(\.identity)).count == parts.count else {
                throw GeometryFailure.invalidEvidence(entityName)
            }
            for part in parts { try part.requireGeometryIdentity() }
        }

        /// Hashes named native joint order, parent indices and every inverse-bind coefficient.
        static func skeletonSHA256(_ joints: [RecitalSkinSurface.Joint]) throws -> String {
            guard !joints.isEmpty, Set(joints.map(\.name)).count == joints.count else {
                throw GeometryFailure.invalidEvidence("skeleton")
            }
            var bytes = Data()
            for (index, joint) in joints.enumerated() {
                try Task.checkCancellation()
                guard !joint.name.isEmpty, RecitalSkinSurface.affine(joint.inverseBind),
                      joint.parent.map({ $0 >= 0 && $0 < index }) ?? true else {
                    throw GeometryFailure.invalidEvidence("skeleton joint")
                }
                let name = Array(joint.name.utf8)
                guard name.count <= Int(UInt32.max) else { throw GeometryFailure.invalidEvidence("joint name") }
                var length = UInt32(name.count).littleEndian
                withUnsafeBytes(of: &length) { bytes.append(contentsOf: $0) }
                bytes.append(contentsOf: name)
                var parent = Int64(joint.parent ?? -1).littleEndian
                withUnsafeBytes(of: &parent) { bytes.append(contentsOf: $0) }
                for column in 0..<4 {
                    for row in 0..<4 {
                        var word = joint.inverseBind[column][row].bitPattern.littleEndian
                        withUnsafeBytes(of: &word) { bytes.append(contentsOf: $0) }
                    }
                }
            }
            return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }

        func validateSkin(joints: [RecitalSkinSurface.Joint], geometry: [PartGeometry]) throws {
            guard let expected = skeletonBufferSHA256, RecitalSpatialAssets.isDigest(expected) else {
                throw GeometryFailure.missingEvidence(entityName + "/skeleton")
            }
            guard try Self.skeletonSHA256(joints) == expected,
                  geometry.count == parts.count, Set(geometry.map(\.identity)).count == geometry.count else {
                throw GeometryFailure.mismatch(entityName + "/skeleton")
            }
            let actual = Dictionary(uniqueKeysWithValues: geometry.map { ($0.identity, $0) })
            for part in parts {
                guard let value = actual[part.identity] else {
                    throw GeometryFailure.mismatch(part.modelID + "/" + part.partID)
                }
                try part.validateSkin(value, jointCount: joints.count)
            }
        }

        func validateGeometry(_ actual: [PartGeometry]) throws {
            try requireGeometryIdentity()
            guard actual.count == parts.count, Set(actual.map(\.identity)).count == actual.count,
                  Set(actual.map(\.identity)) == Set(parts.map(\.identity)) else {
                throw GeometryFailure.mismatch(entityName)
            }
            let byPart = Dictionary(uniqueKeysWithValues: actual.map { ($0.identity, $0) })
            for part in parts {
                try Task.checkCancellation()
                guard let imported = byPart[part.identity] else {
                    throw GeometryFailure.mismatch(part.modelID + "/" + part.partID)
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
        guard version == 3, performerSHA256 == assets.performer.sha256,
              performerSourceSha256 == assets.performerSourceSha256, rigSourceSha256 == assets.rigSourceSha256,
              pianoSHA256 == assets.piano.sha256, pianoSourceSha256 == assets.pianoSourceSha256,
              geometrySHA256 == assets.geometry.sha256,
              units == assets.units, upAxis == assets.upAxis, pianistDirection == assets.pianistDirection,
              sourceMeshes == assets.meshes, sourceJoints == assets.joints,
              !models.isEmpty, Set(models.map(\.entityName)).count == models.count else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let specs = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.native, $0) })
        let binding = try skeletonBinding()
        let paths = try binding.jointPaths()
        var seen = Set<RecitalNativePartID>()
        for model in models {
            guard !model.entityName.isEmpty, model.materialCount > 0,
                  model.expectedMaterialCount == model.materialCount,
                  model.jointPaths.count == paths.count, Set(model.jointPaths) == Set(paths),
                  !model.parts.isEmpty, Set(model.groups.map(\.id)).count == model.groups.count else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            var usedGroups = Set<String>()
            for part in model.parts {
                guard let spec = specs[part.identity], seen.insert(part.identity).inserted,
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
                              scale: $0.scale.map(Double.init)), anatomicalParent: $0.anatomicalParent)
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

    /// Verify the reviewed geometry, skin and inverse binds from one native Contents snapshot.
    /// Metadata-only historical fixtures cannot authorize a native publisher.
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
            guard let expectedTransform = expected.modelToAsset, expectedTransform.count == 16,
                  expectedTransform.allSatisfy(\.isFinite) else {
                throw GeometryFailure.missingEvidence(model.name + "/modelToAsset")
            }
            let modelToAsset = model.transformMatrix(relativeTo: performer)
            guard (0..<4).allSatisfy({ column in
                (0..<4).allSatisfy { row in
                    abs(modelToAsset[column][row] - expectedTransform[column * 4 + row]) <= 0.000001
                }
            }) else { throw GeometryFailure.mismatch(model.name + "/modelToAsset") }
            let capture = try RecitalSkinSurface.capture(model: model)
            try expected.validateGeometry(capture.geometry)
            try expected.validateSkin(joints: capture.joints, geometry: capture.geometry)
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
