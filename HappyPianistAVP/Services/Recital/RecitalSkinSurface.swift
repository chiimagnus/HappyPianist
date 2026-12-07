import Foundation
import Practice
import RealityKit
import simd

/// CPU positions from the imported RealityKit binding, not a second rig or renderer.
/// The source exporter uses identity geometry-bind and mesh-instance transforms.
/// POSITION morphs are applied before linear skinning; shading normals are not sampled.
struct RecitalSkinSurface: Sendable {
    enum Hand: String, CaseIterable, Sendable { case left, right }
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
        let id: String
        let hand: Hand
        let positions: [SIMD3<Float>]
        let triangles: [UInt32]
        let influences: [Influence]
        let influencesPerVertex: Int
        let morphGroupID: String?
        let morphs: [Morph]
    }

    struct CMCCorrection: Sendable {
        let driver: Int
        /// Native names resolved in canonical source-channel order, 000...222.
        let morphNames: [String]
    }

    struct Pose: Sendable {
        let jointNames: [String]
        let jointTransforms: [simd_float4x4]
        let morphWeights: [String: [String: Float]]
        /// Transforms model-space skin positions into the caller's common measurement space.
        let modelToOutput: simd_float4x4

        init(jointNames: [String], jointTransforms: [simd_float4x4],
             morphWeights: [String: [String: Float]], modelToOutput: simd_float4x4 = matrix_identity_float4x4) {
            self.jointNames = jointNames
            self.jointTransforms = jointTransforms
            self.morphWeights = morphWeights
            self.modelToOutput = modelToOutput
        }

        /// Captures the default FK pose only when no IKComponent is installed.
        /// For final IK, supply the actual complete joint transforms explicitly, or remove IK
        /// and accurately replay its captured pose through FK before using this initializer.
        @MainActor
        init(model: ModelEntity, relativeTo reference: Entity? = nil) throws {
            guard model.components[IKComponent.self] == nil else {
                throw Failure.pose("IKComponent is installed; default skeletal pose is FK input")
            }
            guard let skeletal = model.components[SkeletalPosesComponent.self]?.poses.default else {
                throw Failure.pose("Missing default skeletal pose")
            }
            var weights: [String: [String: Float]] = [:]
            if let component = model.components[BlendShapeWeightsComponent.self] {
                for group in component.weightSet {
                    guard weights[group.id] == nil, group.weightNames.count == group.weights.count,
                          Set(group.weightNames).count == group.weightNames.count else {
                        throw Failure.pose("Ambiguous morph weights: \(group.id)")
                    }
                    weights[group.id] = Dictionary(uniqueKeysWithValues: zip(group.weightNames, group.weights))
                }
            }
            self.init(jointNames: skeletal.jointNames, jointTransforms: skeletal.jointTransforms.map(\.matrix),
                      morphWeights: weights, modelToOutput: model.transformMatrix(relativeTo: reference))
        }
    }

    struct Surface: Sendable {
        let id: String
        let hand: Hand
        let positions: [SIMD3<Float>]
        /// Authored triangle order and vertex identities are retained for collision/contact witnesses.
        let triangles: [UInt32]

        struct Contact: Sendable {
            let position: SIMD3<Float>
            let geometricNormal: SIMD3<Float>
        }

        func contact(triangle: Int, barycentric: SIMD3<Float>) throws -> Contact {
            guard triangle >= 0, triangle < triangles.count / 3, Self.finite(barycentric),
                  simd_reduce_min(barycentric) >= 0, abs(simd_reduce_add(barycentric) - 1) <= 1e-6 else {
                throw Failure.sample("Invalid triangle or barycentric coordinates")
            }
            let offset = triangle * 3
            let a = positions[Int(triangles[offset])]
            let b = positions[Int(triangles[offset + 1])]
            let c = positions[Int(triangles[offset + 2])]
            let cross = simd_cross(b - a, c - a)
            let length = simd_length(cross)
            guard length.isFinite, length > 0 else { throw Failure.sample("Degenerate posed triangle") }
            return .init(position: a * barycentric.x + b * barycentric.y + c * barycentric.z,
                         geometricNormal: cross / length)
        }

        private static func finite(_ value: SIMD3<Float>) -> Bool {
            value.x.isFinite && value.y.isFinite && value.z.isFinite
        }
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
    static func capture(model: ModelEntity) throws -> Capture {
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
            let mapping = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            let weightGroups = Array(mapping.weightSet)
            var parts: [Part] = []
            var geometry: [RecitalNativeImportContract.PartGeometry] = []
            for item in contents.models {
                let hand: Hand?
                if item.id.hasPrefix("Performer_Hand_l_P") { hand = .left }
                else if item.id.hasPrefix("Performer_Hand_r_P") { hand = .right }
                else { hand = nil }
                if hand != nil {
                    let instances = contents.instances.filter { $0.model == item.id }
                    // ponytail: 当前导出源 geomBind=identity，实际导入每 primitive 一个 identity instance。
                    // 未验证的实例变换不能猜乘法顺序；该资产合同改变时先核对实际 GPU 再扩展。
                    guard instances.count == 1, instances.first?.transform == matrix_identity_float4x4 else {
                        throw Failure.binding("Unsupported hand instance transform: \(item.id)")
                    }
                }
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
                    geometry.append(.init(modelID: item.id, partID: part.id,
                        materialIndex: part.materialIndex, skeletonID: part.skeletonID,
                        positions: positions, normals: normals.elements.map { $0 }, triangleIndices: indices,
                        morphs: Dictionary(uniqueKeysWithValues: morphs.map { ($0.name, $0.offsets) })))
                    guard let hand else { continue }
                    guard part.skeletonID == skeleton.id, let skin = part.jointInfluences,
                          !positions.isEmpty, skin.influences.count % positions.count == 0 else {
                        throw Failure.binding("Incomplete skin or triangle topology: \(item.id)")
                    }
                    let matches = weightGroups.filter {
                        $0.id.hasPrefix(item.id + "/") && Set($0.weightNames) == Set(names)
                            && $0.weightNames.count == names.count
                    }
                    guard names.isEmpty || matches.count == 1 else {
                        throw Failure.binding("Ambiguous morph group: \(item.id)")
                    }
                    parts.append(.init(id: item.id + "/" + part.id, hand: hand,
                        positions: positions, triangles: indices,
                        influences: skin.influences.elements.map { .init(joint: $0.jointIndex, weight: $0.weight) },
                        influencesPerVertex: skin.influences.count / positions.count,
                        morphGroupID: names.isEmpty ? nil : matches.first?.id, morphs: morphs))
                }
            }
            return Capture(joints: joints, parts: parts, geometry: geometry)
        }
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

    /// Original part/triangle order is also the report's flattened triangle order.
    func makeSurfaceReviewer() throws -> PianoSkinSurfaceReview {
        var offset = 0
        let triangles: [SIMD3<Int>] = parts.flatMap { part in
            defer { offset += part.positions.count }
            return stride(from: 0, to: part.triangles.count, by: 3).map { index in
                SIMD3(Int(part.triangles[index]) + offset, Int(part.triangles[index + 1]) + offset,
                      Int(part.triangles[index + 2]) + offset)
            }
        }
        return try .init(triangles: triangles, materialVertexIDs: materialVertexIDs.flatMap { $0 })
    }

    /// Original part/vertex order, with each nonzero skin influence expressed in its joint's bind space.
    /// Morph accumulation and inverse-bind multiplication use the imported Float values before conversion.
    /// Zero-weight padding is omitted; joint indices, weights and homogeneous w are otherwise unchanged.
    /// The consumer supplies the complete matching skeleton and any model-to-output transform.
    func materialPoints(morphWeights: [String: [String: Float]],
                        cmcCorrections: [String: CMCCorrection] = [:]) throws -> [[PianoHandKinematics.MaterialPoint]] {
        guard Set(cmcCorrections.keys).isSubset(of: Set(parts.map(\.id))) else {
            throw Failure.binding("Unknown CMC material part")
        }
        return try parts.map { part in
            var baseWeights = morphWeights
            let correction = cmcCorrections[part.id]
            var channels: [Morph] = []
            if let correction {
                guard correction.driver >= 0, let group = part.morphGroupID,
                      let weights = morphWeights[group], Set(weights.keys) == Set(part.morphs.map(\.name)),
                      weights.values.allSatisfy(\.isFinite),
                      correction.morphNames.count == PianoCMCCorrectiveField.channelCount,
                      Set(correction.morphNames).count == correction.morphNames.count else {
                    throw Failure.binding("Invalid CMC material mapping: \(part.id)")
                }
                let byName = Dictionary(uniqueKeysWithValues: part.morphs.map { ($0.name, $0) })
                channels = try correction.morphNames.map { name in
                    guard let morph = byName[name] else {
                        throw Failure.binding("Missing CMC material channel: \(name)")
                    }
                    baseWeights[group]?[name] = 0
                    return morph
                }
            }
            let morphed = try morphedPositions(in: part, weights: baseWeights)
            return try morphed.enumerated().map { vertex, point in
                if vertex % 1024 == 0 { try Task.checkCancellation() }
                let dynamic = channels.contains { $0.offsets[vertex] != .zero }
                var influences: [PianoHandKinematics.Influence] = []
                var offsets: [[SIMD4<Double>]] = []
                influences.reserveCapacity(part.influencesPerVertex)
                for index in vertex * part.influencesPerVertex..<(vertex + 1) * part.influencesPerVertex {
                    let influence = part.influences[index]
                    guard influence.weight != 0 else { continue }
                    let inverseBind = joints[influence.joint].inverseBind
                    let local = inverseBind * SIMD4(point, 1)
                    guard (0..<4).allSatisfy({ local[$0].isFinite }) else {
                        throw Failure.pose("Nonfinite material binding: \(part.id)")
                    }
                    influences.append(.init(joint: influence.joint, localPosition: SIMD4<Double>(local),
                                            weight: Double(influence.weight)))
                    if dynamic {
                        offsets.append(try channels.map { morph in
                            let value = inverseBind * SIMD4(morph.offsets[vertex], 0)
                            guard (0..<4).allSatisfy({ value[$0].isFinite }) else {
                                throw Failure.pose("Nonfinite CMC material binding: \(part.id)")
                            }
                            return SIMD4<Double>(value)
                        })
                    }
                }
                let field = dynamic ? correction.map {
                    PianoHandKinematics.CMCCorrection(driver: $0.driver, influenceOffsets: offsets)
                } : nil
                return PianoHandKinematics.MaterialPoint(influences: influences, cmcCorrection: field)
            }
        }
    }

    func deform(_ pose: Pose) throws -> [Surface] {
        guard pose.jointNames.count == joints.count, pose.jointTransforms.count == joints.count,
              Set(pose.jointNames).count == joints.count, Set(pose.jointNames) == Set(joints.map(\.name)),
              pose.jointTransforms.allSatisfy(Self.affine), Self.affine(pose.modelToOutput) else {
            throw Failure.pose("Incomplete, nonfinite or non-affine joint pose")
        }
        let indexes = Dictionary(uniqueKeysWithValues: pose.jointNames.enumerated().map { ($0.element, $0.offset) })
        var worlds: [simd_float4x4] = [], skin: [simd_float4x4] = []
        worlds.reserveCapacity(joints.count)
        skin.reserveCapacity(joints.count)
        for joint in joints {
            guard let index = indexes[joint.name] else { throw Failure.pose("Missing joint: \(joint.name)") }
            let world = (joint.parent.map { worlds[$0] } ?? matrix_identity_float4x4) * pose.jointTransforms[index]
            worlds.append(world)
            skin.append(world * joint.inverseBind)
        }
        return try parts.map { part in
            let morphed = try morphedPositions(in: part, weights: pose.morphWeights)
            var positions: [SIMD3<Float>] = []
            positions.reserveCapacity(part.positions.count)
            for (vertex, point) in morphed.enumerated() {
                var deformed = SIMD4<Float>.zero
                for index in vertex * part.influencesPerVertex..<(vertex + 1) * part.influencesPerVertex {
                    let influence = part.influences[index]
                    if influence.weight != 0 {
                        deformed += influence.weight * (skin[influence.joint] * SIMD4(point, 1))
                    }
                }
                // Do not normalize weights or divide by accumulated w: match the documented LBS sum.
                let output = pose.modelToOutput * SIMD4(deformed.x, deformed.y, deformed.z, 1)
                let position = SIMD3(output.x, output.y, output.z)
                guard Self.finite(position) else { throw Failure.pose("Nonfinite deformed surface: \(part.id)") }
                positions.append(position)
            }
            return Surface(id: part.id, hand: part.hand, positions: positions, triangles: part.triangles)
        }
    }

    private func morphedPositions(in part: Part, weights: [String: [String: Float]]) throws -> [SIMD3<Float>] {
        var active: [(Float, [SIMD3<Float>])] = []
        if let groupID = part.morphGroupID {
            guard let values = weights[groupID], Set(values.keys) == Set(part.morphs.map(\.name)),
                  values.values.allSatisfy(\.isFinite) else {
                throw Failure.pose("Missing or mismatched morph weights: \(groupID)")
            }
            // ponytail: 实际 blendShapeNames 枚举跨进程会变；固定具名累加次序，避免同原材料拆点因Float结合律分离。
            // 这是CPU后验的确定性约定，不声称与未公开的GPU累加次序逐位相同。
            for morph in part.morphs.sorted(by: { $0.name < $1.name }) {
                guard let weight = values[morph.name] else { throw Failure.pose("Missing morph: \(morph.name)") }
                if weight != 0 { active.append((weight, morph.offsets)) }
            }
        }
        guard !active.isEmpty else { return part.positions }
        return try part.positions.enumerated().map { vertex, original in
            var point = original
            for (weight, offsets) in active { point += weight * offsets[vertex] }
            guard Self.finite(point) else { throw Failure.pose("Nonfinite morphed surface: \(part.id)") }
            return point
        }
    }

    private static func finite(_ value: SIMD3<Float>) -> Bool {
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
