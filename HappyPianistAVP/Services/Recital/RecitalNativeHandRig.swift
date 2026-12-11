import Foundation
import Practice
import RealityKit
import simd

/// An anatomical interpretation of the imported skeleton, not a second character mesh.
/// Reparenting in the solver preserves every rest-world matrix and inverse bind.
struct RecitalNativeHandRig: Sendable {
    struct Semantics: Codable, Sendable {
        struct Chain: Codable, Sendable {
            /// Upper arm, forearm, wrist, in anatomical order.
            let arm: [String]
            /// Thumb through little finger; each chain starts at the metacarpal.
            let digits: [[String]]
        }
        let version: Int
        let modelSHA256: String
        let left: Chain
        let right: Chain

        func chain(_ side: RecitalSkinSurface.Hand) -> Chain { side == .left ? left : right }
        func validate(modelSHA256: String) throws {
            guard version == 1, self.modelSHA256 == modelSHA256 else { throw Failure.invalidSemantics }
            var all: [String] = []
            for side in RecitalSkinSurface.Hand.allCases {
                let chain = chain(side)
                guard chain.arm.count == 3, chain.digits.count == 5,
                      chain.digits.allSatisfy({ $0.count >= 3 }) else { throw Failure.invalidSemantics }
                all += chain.arm + chain.digits.flatMap { $0 }
            }
            guard all.allSatisfy({ !$0.isEmpty }), Set(all).count == all.count else {
                throw Failure.invalidSemantics
            }
        }
    }

    enum Failure: Error, Equatable {
        case invalidSemantics
        case missingJoint(String)
        case unsupportedTransform
        case invalidPose
    }

    struct Parameter: Sendable {
        let joint: String
        let axis: SIMD3<Double>
        let range: ClosedRange<Double>
    }

    let semantics: Semantics
    let skin: RecitalSkinSurface
    let rest: RecitalSkinSurface.Pose
    let nativeRestWorlds: [simd_double4x4]
    private let nativeIndex: [String: Int]
    private let nativeToSemantic: [Int]
    private let semanticToNative: [Int]
    private let semanticJoints: [PianoHandKinematics.Joint]

    /// The caller supplies a pose from the actual imported rest model, before installing IK.
    init(semantics: Semantics, skin: RecitalSkinSurface, rest: RecitalSkinSurface.Pose) throws {
        try semantics.validate(modelSHA256: semantics.modelSHA256)
        guard rest.jointNames.count == skin.joints.count, rest.jointTransforms.count == skin.joints.count,
              Set(rest.jointNames).count == rest.jointNames.count,
              Set(rest.jointNames) == Set(skin.joints.map(\.name)) else { throw Failure.invalidPose }
        self.semantics = semantics
        self.skin = skin
        self.rest = rest
        let indexes = Dictionary(uniqueKeysWithValues: skin.joints.enumerated().map { ($0.element.name, $0.offset) })
        nativeIndex = indexes
        let poseIndexes = Dictionary(uniqueKeysWithValues: rest.jointNames.enumerated().map { ($0.element, $0.offset) })
        var worlds: [simd_double4x4] = []
        for joint in skin.joints {
            let local = Self.doubleMatrix(rest.jointTransforms[poseIndexes[joint.name]!])
            _ = try Self.trs(local)
            worlds.append((joint.parent.map { worlds[$0] } ?? matrix_identity_double4x4) * local)
        }
        nativeRestWorlds = worlds
        var parents = skin.joints.map(\.parent)
        func index(_ name: String) throws -> Int {
            guard let index = indexes[name] else { throw Failure.missingJoint(name) }
            return index
        }
        for side in RecitalSkinSurface.Hand.allCases {
            let chain = semantics.chain(side)
            for names in [chain.arm] + chain.digits.map({ [chain.arm[2]] + $0 }) {
                for (parent, child) in zip(names, names.dropFirst()) {
                    parents[try index(child)] = try index(parent)
                }
            }
        }

        // Stable topological order; authoring bones not in the anatomical map
        // keep their imported parents. Cycles or disconnected roots are invalid.
        var order: [Int] = [], mapped = Array(repeating: -1, count: parents.count)
        while order.count < parents.count {
            let count = order.count
            for i in parents.indices where mapped[i] == -1 {
                if let parent = parents[i], mapped[parent] == -1 { continue }
                mapped[i] = order.count
                order.append(i)
            }
            guard order.count > count else { throw Failure.invalidSemantics }
        }
        nativeToSemantic = mapped
        semanticToNative = order
        semanticJoints = try order.map { i in
            let parent = parents[i]
            let local = parent.map { simd_inverse(worlds[$0]) * worlds[i] } ?? worlds[i]
            let (translation, rotation, scale) = try Self.trs(local)
            return .init(parent: parent.map { mapped[$0] }, translation: translation,
                         rotation: rotation, scale: scale)
        }
    }

    /// Uses the same shared numerical solver for every calibrated character.
    func kinematics(parameters: [Parameter]) throws -> PianoHandKinematics {
        try .init(joints: semanticJoints, rotations: parameters.map { parameter in
            guard let index = nativeIndex[parameter.joint] else { throw Failure.missingJoint(parameter.joint) }
            return .init(joint: nativeToSemantic[index], axis: parameter.axis, range: parameter.range)
        })
    }

    func materialPoints() throws -> [[PianoHandKinematics.MaterialPoint]] {
        try skin.materialPoints(morphWeights: rest.morphWeights).map { part in
            part.map { point in
                .init(influences: point.influences.map {
                    .init(joint: nativeToSemantic[$0.joint], localPosition: $0.localPosition, weight: $0.weight)
                })
            }
        }
    }

    var modelToContact: simd_double4x4 { Self.doubleMatrix(rest.modelToOutput) }

    /// Convert the solver's anatomical world matrices back to the imported local hierarchy.
    /// The same native skeleton and weights render the candidate. No shear is silently discarded.
    func nativePose(worlds: [simd_double4x4]) throws -> RecitalSkinSurface.Pose {
        guard worlds.count == semanticToNative.count else { throw Failure.invalidPose }
        let nativeWorlds = nativeToSemantic.map { worlds[$0] }
        let matrices = try skin.joints.enumerated().map { i, joint -> simd_float4x4 in
            let local = joint.parent.map { simd_inverse(nativeWorlds[$0]) * nativeWorlds[i] } ?? nativeWorlds[i]
            let (t, r, s) = try Self.trs(local)
            return Transform(scale: SIMD3<Float>(s), rotation: simd_quatf(vector: SIMD4<Float>(r.vector)),
                             translation: SIMD3<Float>(t)).matrix
        }
        return .init(jointNames: rest.jointNames,
                     jointTransforms: rest.jointNames.map { matrices[nativeIndex[$0]!] },
                     morphWeights: rest.morphWeights, modelToOutput: rest.modelToOutput)
    }

    /// Rest-world axes are converted into the named bone's local rotational frame.
    func localAxis(joint name: String, modelAxis: SIMD3<Double>) throws -> SIMD3<Double> {
        guard let index = nativeIndex[name] else { throw Failure.missingJoint(name) }
        let value = simd_inverse(nativeRestWorlds[index]) * SIMD4(modelAxis, 0)
        let direction = SIMD3(value.x, value.y, value.z)
        guard simd_length(direction) > 0 else { throw Failure.unsupportedTransform }
        return simd_normalize(direction)
    }

    func position(joint name: String) throws -> SIMD3<Double> {
        guard let index = nativeIndex[name] else { throw Failure.missingJoint(name) }
        let point = nativeRestWorlds[index].columns.3
        return SIMD3(point.x, point.y, point.z)
    }

    @MainActor
    static func capture(model: ModelEntity, relativeTo reference: Entity, semantics: Semantics,
                        modelSHA256: String) throws -> RecitalNativeHandRig {
        try semantics.validate(modelSHA256: modelSHA256)
        let roots = Dictionary(uniqueKeysWithValues: RecitalSkinSurface.Hand.allCases.map { side in
            (side, semantics.chain(side).arm[2])
        })
        let native = try RecitalSkinSurface.capture(model: model, handRoots: roots)
        return try .init(semantics: semantics, skin: RecitalSkinSurface(joints: native.joints, parts: native.parts),
                         rest: RecitalSkinSurface.Pose(model: model, relativeTo: reference))
    }

    private static func doubleMatrix(_ m: simd_float4x4) -> simd_double4x4 {
        .init(SIMD4<Double>(m[0]), SIMD4<Double>(m[1]), SIMD4<Double>(m[2]), SIMD4<Double>(m[3]))
    }

    private static func trs(_ m: simd_double4x4) throws -> (SIMD3<Double>, simd_quatd, SIMD3<Double>) {
        guard (0..<4).allSatisfy({ c in (0..<4).allSatisfy({ m[c][$0].isFinite }) }),
              abs(m[0].w) < 1e-8, abs(m[1].w) < 1e-8, abs(m[2].w) < 1e-8, abs(m[3].w - 1) < 1e-6 else {
            throw Failure.unsupportedTransform
        }
        let a = SIMD3(m[0].x, m[0].y, m[0].z), b = SIMD3(m[1].x, m[1].y, m[1].z), c = SIMD3(m[2].x, m[2].y, m[2].z)
        let scale = SIMD3(simd_length(a), simd_length(b), simd_length(c))
        guard simd_reduce_min(scale) > 0 else { throw Failure.unsupportedTransform }
        let rotation = simd_double3x3(a / scale.x, b / scale.y, c / scale.z)
        let gram = rotation.transpose * rotation
        guard simd_determinant(rotation) > 0,
              (0..<3).allSatisfy({ i in simd_reduce_max(simd_abs(gram[i] - matrix_identity_double3x3[i])) < 1e-5 }) else {
            throw Failure.unsupportedTransform
        }
        return (SIMD3(m[3].x, m[3].y, m[3].z), simd_normalize(simd_quatd(rotation)), scale)
    }
}
