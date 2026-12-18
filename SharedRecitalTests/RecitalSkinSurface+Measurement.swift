import Foundation
import PianoPerformance
import RealityKit
import simd
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

/// CPU-only measurements for the native hand rig and surface review.
extension RecitalSkinSurface {
    struct CMCCorrection: Sendable {
        let driver: Int
        /// Native names resolved in canonical source-channel order, 000...222.
        let morphNames: [String]
    }

    struct Pose: Sendable {
        let jointNames: [String]
        let jointTransforms: [simd_float4x4]
        /// Exact native local components when captured or authored directly; never decomposed from matrices.
        let nativeTransforms: [Transform]?
        let morphWeights: [String: [String: Float]]
        /// Transforms model-space skin positions into the caller's common measurement space.
        let modelToOutput: simd_float4x4

        init(jointNames: [String], jointTransforms: [simd_float4x4],
             morphWeights: [String: [String: Float]], modelToOutput: simd_float4x4 = matrix_identity_float4x4,
             nativeTransforms: [Transform]? = nil) {
            self.jointNames = jointNames
            self.jointTransforms = jointTransforms
            self.nativeTransforms = nativeTransforms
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
            let localTransforms = skeletal.jointTransforms.map { $0 }
            self.init(jointNames: skeletal.jointNames, jointTransforms: localTransforms.map(\.matrix),
                      morphWeights: weights, modelToOutput: model.transformMatrix(relativeTo: reference),
                      nativeTransforms: localTransforms)
        }
    }

    struct Surface: Sendable {
        let id: String
        let hand: Hand
        let positions: [SIMD3<Float>]
        /// Authored triangle order and vertex identities are retained for collision/contact witnesses.
        let triangles: [UInt32]
        var source: Part.Source? = nil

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
            return Surface(id: part.id, hand: part.hand, positions: positions, triangles: part.triangles, source: part.source)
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
}
