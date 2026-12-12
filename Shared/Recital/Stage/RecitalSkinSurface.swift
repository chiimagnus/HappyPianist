import Foundation
import RealityKit
import simd

/// CPU positions from the imported RealityKit binding, not a second rig or renderer.
/// The source exporter uses identity geometry-bind and mesh-instance transforms.
/// POSITION morphs are applied before linear skinning; shading normals are not sampled.
struct RecitalSkinSurface: Sendable {
    enum Hand: String, CaseIterable, Codable, Sendable { case left, right }
    enum Failure: Error, Equatable {
        case binding(String)
        case pose(String)
        case sample(String)
    }

    struct Joint: Sendable {
        let name: String
        let parent: Int?
        let inverseBind: simd_float4x4
    }

    struct Influence: Sendable {
        let joint: Int
        let weight: Float
    }

    struct Morph: Sendable {
        let name: String
        let offsets: [SIMD3<Float>]
    }

    struct Part: Sendable {
        /// Exact source identity; the two index arrays map compact storage back to native buffers.
        struct Source: Sendable, Equatable {
            let part: RecitalNativePartID
            let vertexCount: Int
            let triangleCount: Int
            let vertexIndices: [Int]
            let triangleIndices: [Int]
        }

        let id: String
        let hand: Hand
        let positions: [SIMD3<Float>]
        let triangles: [UInt32]
        let influences: [Influence]
        let influencesPerVertex: Int
        let morphGroupID: String?
        let morphs: [Morph]
        // Pure numerical fixtures may have no native source; imported hand regions always do.
        var source: Source? = nil
    }

    let joints: [Joint]
    let parts: [Part]
    /// Static material equivalence across native render seams; original vertices and faces stay distinct.
    let materialVertexIDs: [[Int]]

    private struct StaticInfluence: Hashable {
        let joint: Int
        let weight: Float
    }

    private struct StaticVertex: Hashable {
        let hand: String
        let position: SIMD3<Float>
        let influences: [StaticInfluence]
        let morphNames: [String]
        let morphOffsets: [SIMD3<Float>]
    }

    struct Capture: Sendable {
        let joints: [Joint]
        let parts: [Part]
        let geometry: [RecitalNativeImportContract.PartGeometry]
    }

    /// A single native Contents read supplies both the hand surface and all-part identity.
    /// Hand arrays are shared by value with the geometry snapshot. No RealityKit object escapes.
    @MainActor
    static func capture(model: ModelEntity, handRoots: [Hand: String] = [:]) throws -> Capture {
        try autoreleasepool {
            guard let mesh = model.model?.mesh else { throw Failure.binding("Missing model mesh") }
            let contents = mesh.contents
            let skeletons = Array(contents.skeletons)
            guard skeletons.count == 1, let skeleton = skeletons.first else {
                throw Failure.binding("Expected one imported performer skeleton")
            }
            let joints = skeleton.joints.map { Joint(name: $0.name, parent: $0.parentIndex, inverseBind: $0.inverseBindPoseMatrix) }
            guard model.jointNames.count == joints.count, Set(model.jointNames) == Set(joints.map(\.name)) else {
                throw Failure.binding("Default pose does not cover the imported skeleton")
            }
            let regions = try Self.handJointRegions(joints: joints, roots: handRoots)
            let mapping = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            let weightGroups = Array(mapping.weightSet)
            var parts: [Part] = []
            var geometry: [RecitalNativeImportContract.PartGeometry] = []
            for item in contents.models {
                for part in item.parts {
                    guard let normals = part.normals, let triangles = part.triangleIndices else {
                        throw Failure.binding("Missing native geometry buffers: \(item.id)/\(part.id)")
                    }
                    let names = part.blendShapeNames
                    guard Set(names).count == names.count else {
                        throw Failure.binding("Duplicate POSITION morph: \(item.id)/\(part.id)")
                    }
                    let morphs = try names.map { name -> Morph in
                        guard let offsets = part.blendShapeOffsets(named: name) else {
                            throw Failure.binding("Missing POSITION morph: \(name)")
                        }
                        return .init(name: name, offsets: offsets.elements.map { $0 })
                    }
                    let positions = part.positions.elements.map { $0 }
                    let indices = triangles.elements.map { $0 }
                    let capturedSkin: RecitalNativeImportContract.Skin?
                    if let nativeSkin = part.jointInfluences {
                        guard !positions.isEmpty, nativeSkin.influences.count % positions.count == 0,
                              nativeSkin.influences.count >= positions.count else {
                            throw Failure.binding("Incomplete native skin: \(item.id)/\(part.id)")
                        }
                        let influences = nativeSkin.influences.elements.map { Influence(joint: $0.jointIndex, weight: $0.weight) }
                        capturedSkin = .init(influencesPerVertex: influences.count / positions.count, influences: influences)
                    } else { capturedSkin = nil }
                    geometry.append(.init(modelID: item.id, partID: part.id,
                        materialIndex: part.materialIndex, skeletonID: part.skeletonID,
                        positions: positions, normals: normals.elements.map { $0 }, triangleIndices: indices,
                        morphs: Dictionary(uniqueKeysWithValues: morphs.map { ($0.name, $0.offsets) }), skin: capturedSkin))
                    guard !regions.isEmpty, let skin = capturedSkin,
                          part.skeletonID == skeleton.id else { continue }
                    let influences = skin.influences
                    let width = skin.influencesPerVertex
                    let selected = regions.filter { _, joints in
                        influences.contains { $0.weight > 0 && joints.contains($0.joint) }
                    }
                    guard !selected.isEmpty else { continue }
                    let instances = contents.instances.filter { $0.model == item.id }
                    guard instances.count == 1, instances.first?.transform == matrix_identity_float4x4 else {
                        throw Failure.binding("Unsupported hand instance transform: " + item.id)
                    }
                    let matches = weightGroups.filter {
                        $0.id.hasPrefix(item.id + "/") && Set($0.weightNames) == Set(names)
                            && $0.weightNames.count == names.count
                    }
                    guard names.isEmpty || matches.count == 1 else {
                        throw Failure.binding("Ambiguous morph group: \(item.id)")
                    }
                    for hand in Hand.allCases {
                        guard let region = selected[hand] else { continue }
                        if let extracted = try extractHand(nativePart: .init(modelID: item.id, partID: part.id), hand: hand,
                            region: region, positions: positions, triangles: indices,
                            influences: influences, width: width,
                            morphGroupID: names.isEmpty ? nil : matches.first?.id, morphs: morphs) {
                            parts.append(extracted)
                        }
                    }
                }
            }
            return Capture(joints: joints, parts: parts, geometry: geometry)
        }
    }

    /// Descendants include all author deform/corrective joints under the calibrated wrist.
    /// Membership comes from the imported weights, not the name of a whole mesh or a position mask.
    private static func handJointRegions(joints: [Joint], roots: [Hand: String]) throws -> [Hand: Set<Int>] {
        guard !roots.isEmpty else { return [:] }
        guard Set(roots.keys) == Set(Hand.allCases),
              Set(joints.map(\.name)).count == joints.count else {
            throw Failure.binding("Incomplete hand semantics")
        }
        var regions: [Hand: Set<Int>] = [:]
        for side in Hand.allCases {
            guard let root = joints.firstIndex(where: { $0.name == roots[side] }) else {
                throw Failure.binding("Missing calibrated wrist")
            }
            var region: Set<Int> = [root]
            for (index, joint) in joints.enumerated() {
                guard joint.parent.map({ $0 >= 0 && $0 < index }) ?? true else {
                    throw Failure.binding("Invalid hand skeleton hierarchy")
                }
                if let parent = joint.parent, region.contains(parent) { region.insert(index) }
            }
            regions[side] = region
        }
        guard regions[.left]!.isDisjoint(with: regions[.right]!) else {
            throw Failure.binding("Overlapping hand skeletons")
        }
        return regions
    }

    /// Keep every triangle touching the selected weighted region, including the boundary,
    /// and all original influences of every retained vertex. Reindex only storage.
    static func extractHand(nativePart: RecitalNativePartID, hand: Hand, region: Set<Int>, positions: [SIMD3<Float>],
                            triangles: [UInt32], influences: [Influence], width: Int,
                            morphGroupID: String?, morphs: [Morph]) throws -> Part? {
        let id = nativePart.modelID + "/" + nativePart.partID
        guard nativePart.isValid, width > 0, influences.count == positions.count * width,
              triangles.count.isMultiple(of: 3), triangles.allSatisfy({ Int($0) < positions.count }),
              morphs.allSatisfy({ $0.offsets.count == positions.count }) else {
            throw Failure.binding("Invalid original hand buffers: " + id)
        }
        let selected = positions.indices.map { vertex in
            influences[(vertex * width)..<((vertex + 1) * width)].contains {
                $0.weight > 0 && region.contains($0.joint)
            }
        }
        var indices: [Int: UInt32] = [:]
        var sourceVertices: [Int] = [], sourceTriangles: [Int] = [], remapped: [UInt32] = []
        for offset in stride(from: 0, to: triangles.count, by: 3) {
            let face = triangles[offset..<(offset + 3)].map(Int.init)
            guard face.contains(where: { selected[$0] }) else { continue }
            sourceTriangles.append(offset / 3)
            for vertex in face {
                if let existing = indices[vertex] { remapped.append(existing) }
                else {
                    let index = UInt32(sourceVertices.count)
                    indices[vertex] = index
                    sourceVertices.append(vertex)
                    remapped.append(index)
                }
            }
        }
        guard !sourceTriangles.isEmpty else { return nil }
        return Part(id: id + "/" + hand.rawValue, hand: hand,
            positions: sourceVertices.map { positions[$0] }, triangles: remapped,
            influences: sourceVertices.flatMap { influences[($0 * width)..<(($0 + 1) * width)] },
            influencesPerVertex: width, morphGroupID: morphGroupID,
            morphs: morphs.map { morph in .init(name: morph.name, offsets: sourceVertices.map { morph.offsets[$0] }) },
            source: .init(part: nativePart, vertexCount: positions.count, triangleCount: triangles.count / 3,
                          vertexIndices: sourceVertices, triangleIndices: sourceTriangles))
    }

    init(joints: [Joint], parts: [Part]) throws {
        try Task.checkCancellation()
        guard !joints.isEmpty, Set(joints.map(\.name)).count == joints.count,
              Set(parts.map(\.hand)) == Set(Hand.allCases), Set(parts.map(\.id)).count == parts.count else {
            throw Failure.binding("Incomplete or duplicate skeleton/hand parts")
        }
        for (index, joint) in joints.enumerated() {
            guard !joint.name.isEmpty, Self.affine(joint.inverseBind),
                  joint.parent.map({ $0 >= 0 && $0 < index }) ?? true else {
                throw Failure.binding("Invalid joint hierarchy or inverse bind: \(joint.name)")
            }
        }
        for part in parts {
            try Task.checkCancellation()
            guard !part.id.isEmpty, !part.positions.isEmpty, part.positions.allSatisfy(Self.finite),
                  !part.triangles.isEmpty, part.triangles.count % 3 == 0,
                  part.triangles.allSatisfy({ Int($0) < part.positions.count }),
                  part.influencesPerVertex > 0,
                  part.influences.count % part.positions.count == 0,
                  part.influences.count / part.positions.count == part.influencesPerVertex,
                  Set(part.morphs.map(\.name)).count == part.morphs.count,
                  part.morphs.isEmpty == (part.morphGroupID == nil),
                  part.morphs.allSatisfy({ !$0.name.isEmpty && $0.offsets.count == part.positions.count
                      && $0.offsets.allSatisfy(Self.finite) }) else {
                throw Failure.binding("Invalid surface buffers: \(part.id)")
            }
            if let source = part.source {
                guard source.part.isValid, source.vertexCount >= part.positions.count,
                      source.triangleCount >= part.triangles.count / 3,
                      source.vertexIndices.count == part.positions.count,
                      source.triangleIndices.count == part.triangles.count / 3,
                      Set(source.vertexIndices).count == source.vertexIndices.count,
                      Set(source.triangleIndices).count == source.triangleIndices.count,
                      source.vertexIndices.allSatisfy({ (0..<source.vertexCount).contains($0) }),
                      source.triangleIndices.allSatisfy({ (0..<source.triangleCount).contains($0) }) else {
                    throw Failure.binding("Invalid original material mapping: \(part.id)")
                }
            }
            for vertex in part.positions.indices {
                var total: Float = 0
                for index in vertex * part.influencesPerVertex..<(vertex + 1) * part.influencesPerVertex {
                    let influence = part.influences[index]
                    guard influence.weight.isFinite, influence.weight >= 0,
                          influence.weight == 0 || joints.indices.contains(influence.joint) else {
                        throw Failure.binding("Invalid skin influence: \(part.id)")
                    }
                    total += influence.weight
                }
                guard abs(total - 1) <= 1e-5 else { throw Failure.binding("Non-unit skin weights: \(part.id)") }
            }
        }
        self.joints = joints
        self.parts = parts
        // ponytail: 只由同手完整静态绑定恢复作者UV拆点邻接；不按当前姿态焊接，不删除原面。
        var signatures: [StaticVertex: Int] = [:]
        materialVertexIDs = try parts.map { part in
            let morphs = part.morphs.sorted { $0.name < $1.name }
            return try part.positions.indices.map { vertex in
                if vertex % 1024 == 0 { try Task.checkCancellation() }
                let start = vertex * part.influencesPerVertex
                let end = start + part.influencesPerVertex
                var influences: [StaticInfluence] = []
                for influence in part.influences[start..<end] where influence.weight != 0 {
                    influences.append(.init(joint: influence.joint, weight: influence.weight))
                }
                influences.sort { $0.joint == $1.joint ? $0.weight < $1.weight : $0.joint < $1.joint }
                let signature = StaticVertex(hand: part.hand.rawValue, position: part.positions[vertex],
                    influences: influences, morphNames: morphs.map(\.name), morphOffsets: morphs.map { $0.offsets[vertex] })
                if let index = signatures[signature] { return index }
                let index = signatures.count
                signatures[signature] = index
                return index
            }
        }
    }

    static func finite(_ value: SIMD3<Float>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }

    static func affine(_ value: simd_float4x4) -> Bool {
        // RealityKit relative-space inversion can return the affine constant as 1 + Float.ulpOfOne.
        // Allow bounded homogeneous rounding only; any perspective term remains unsupported.
        (0..<4).allSatisfy { index in
            let column = value[index]
            return column.x.isFinite && column.y.isFinite && column.z.isFinite && column.w.isFinite
        } && value[0].w == 0 && value[1].w == 0 && value[2].w == 0
            && abs(value[3].w - 1) <= 4 * Float.ulpOfOne
    }
}
