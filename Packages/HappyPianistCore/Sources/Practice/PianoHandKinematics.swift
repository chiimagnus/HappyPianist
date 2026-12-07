import Foundation
import simd

/// Fixed skeletal transforms and sparse material points in the caller's model coordinate system.
/// This evaluates geometry and derivatives; it does not solve contacts or certify a performance.
public struct PianoHandKinematics: Sendable {
    public struct Joint: Sendable {
        public let parent: Int?
        public let translation: SIMD3<Double>
        public let rotation: simd_quatd
        public let scale: SIMD3<Double>

        public init(parent: Int?, translation: SIMD3<Double>, rotation: simd_quatd, scale: SIMD3<Double>) {
            self.parent = parent
            self.translation = translation
            self.rotation = rotation
            self.scale = scale
        }
    }

    public struct Rotation: Sendable {
        public let joint: Int
        public let axis: SIMD3<Double>
        public let range: ClosedRange<Double>

        /// Angles are radians. Rotations for one joint multiply after its rest rotation in array order.
        public init(joint: Int, axis: SIMD3<Double>, range: ClosedRange<Double>) {
            self.joint = joint
            self.axis = axis
            self.range = range
        }
    }

    public struct Influence: Sendable {
        public let joint: Int
        /// The adapter has already applied this joint's inverse bind matrix, including its w value.
        public let localPosition: SIMD4<Double>
        public let weight: Double

        public init(joint: Int, localPosition: SIMD4<Double>, weight: Double) {
            self.joint = joint
            self.localPosition = localPosition
            self.weight = weight
        }
    }

    public struct MaterialPoint: Sendable {
        public let influences: [Influence]

        /// Nonnegative weights need a finite positive total, but need not sum to one.
        /// Repeated joints are retained, as are zero weights; nothing is normalized or merged.
        public init(influences: [Influence]) {
            self.influences = influences
        }
    }

    public struct Evaluation: Sendable {
        public let localMatrices: [simd_double4x4]
        public let worldMatrices: [simd_double4x4]
        public let pointPositions: [SIMD3<Double>]
        /// Outer index: material point. Inner index: rotation parameter, in the input array order.
        public let pointJacobians: [[SIMD3<Double>]]
    }

    public enum Failure: Error, Equatable, Sendable {
        case invalidSkeleton
        case invalidJoint(Int)
        case invalidRotation(Int)
        case valueCount(expected: Int, actual: Int)
        case invalidValue(Int)
        case invalidMaterialPoint(Int)
        case nonfiniteEvaluation
    }

    public let joints: [Joint]
    public let rotations: [Rotation]
    private let restMatrices: [simd_double4x4]
    private let scaleMatrices: [simd_double4x4]
    private let rotationsByJoint: [[Int]]

    /// Exactly one root is required; each parent must precede its child.
    /// Quaternion squared-norm tolerance is 1e-6 for preserved Float imports; axis tolerance is 1e-12.
    /// Accepted quaternions, axes, offsets and nonzero scales are used unchanged.
    public init(joints: [Joint], rotations: [Rotation]) throws {
        guard !joints.isEmpty, joints.filter({ $0.parent == nil }).count == 1 else {
            throw Failure.invalidSkeleton
        }
        for (index, joint) in joints.enumerated() {
            guard joint.parent.map({ $0 >= 0 && $0 < index }) ?? true else {
                throw Failure.invalidJoint(index)
            }
            guard Self.finite(joint.translation), Self.finite(joint.scale),
                  (0..<3).allSatisfy({ joint.scale[$0] != 0 }), Self.finite(joint.rotation.vector),
                  abs(simd_length_squared(joint.rotation.vector) - 1) <= 1e-6 else {
                throw Failure.invalidJoint(index)
            }
        }
        var grouped = Array(repeating: [Int](), count: joints.count)
        for (index, rotation) in rotations.enumerated() {
            guard joints.indices.contains(rotation.joint), Self.finite(rotation.axis),
                  abs(simd_length_squared(rotation.axis) - 1) <= 1e-12,
                  rotation.range.lowerBound.isFinite, rotation.range.upperBound.isFinite,
                  rotation.range.lowerBound <= rotation.range.upperBound else {
                throw Failure.invalidRotation(index)
            }
            grouped[rotation.joint].append(index)
        }
        self.joints = joints
        self.rotations = rotations
        rotationsByJoint = grouped
        restMatrices = joints.map { joint in
            var matrix = simd_double4x4(joint.rotation)
            matrix.columns.3 = SIMD4(joint.translation, 1)
            return matrix
        }
        scaleMatrices = joints.map { simd_double4x4(diagonal: SIMD4($0.scale, 1)) }
    }

    /// L = T * Rrest * R1 * ... * Rn * S, W = Wparent * L.
    /// Material positions are sum(weight * Wjoint * localPosition). No division by w is performed.
    /// Values outside the supplied closed domains are rejected, never clamped.
    public func evaluate(values: [Double], points: [MaterialPoint]) throws -> Evaluation {
        try evaluate(values: values, points: points, includingJacobians: true)
    }

    /// Uses the same FK, material validation and LBS path, without allocating or computing Jacobians.
    public func positions(values: [Double], points: [MaterialPoint]) throws -> [SIMD3<Double>] {
        try evaluate(values: values, points: points, includingJacobians: false).pointPositions
    }

    private func evaluate(values: [Double], points: [MaterialPoint], includingJacobians: Bool) throws -> Evaluation {
        guard values.count == rotations.count else {
            throw Failure.valueCount(expected: rotations.count, actual: values.count)
        }
        for (index, value) in values.enumerated() {
            guard value.isFinite, rotations[index].range.contains(value) else {
                throw Failure.invalidValue(index)
            }
        }
        for (index, point) in points.enumerated() {
            var total = 0.0
            guard !point.influences.isEmpty else { throw Failure.invalidMaterialPoint(index) }
            for influence in point.influences {
                guard joints.indices.contains(influence.joint), Self.finite(influence.localPosition),
                      influence.weight.isFinite, influence.weight >= 0 else {
                    throw Failure.invalidMaterialPoint(index)
                }
                total += influence.weight
            }
            guard total.isFinite, total > 0 else { throw Failure.invalidMaterialPoint(index) }
        }

        let zero = simd_double4x4(diagonal: .zero)
        let derivativeCount = includingJacobians ? rotations.count : 0
        var localMatrices: [simd_double4x4] = [], worldMatrices: [simd_double4x4] = []
        var worldDerivatives: [[simd_double4x4]] = []
        localMatrices.reserveCapacity(joints.count)
        worldMatrices.reserveCapacity(joints.count)
        if includingJacobians { worldDerivatives.reserveCapacity(joints.count) }
        for index in joints.indices {
            var local = restMatrices[index]
            var localDerivatives = Array(repeating: zero, count: derivativeCount)
            var preceding: [Int] = []
            for parameter in rotationsByJoint[index] {
                let (rotation, derivative) = Self.rotation(values[parameter], about: rotations[parameter].axis)
                if includingJacobians {
                    for prior in preceding { localDerivatives[prior] = localDerivatives[prior] * rotation }
                    localDerivatives[parameter] = local * derivative
                    preceding.append(parameter)
                }
                local = local * rotation
            }
            local = local * scaleMatrices[index]
            for parameter in preceding { localDerivatives[parameter] = localDerivatives[parameter] * scaleMatrices[index] }
            let parent = joints[index].parent
            let parentWorld = parent.map { worldMatrices[$0] } ?? matrix_identity_double4x4
            let world = parentWorld * local
            guard Self.finite(local), Self.finite(world) else { throw Failure.nonfiniteEvaluation }
            var derivatives = Array(repeating: zero, count: derivativeCount)
            for parameter in 0..<derivativeCount {
                let inherited = parent.map { worldDerivatives[$0][parameter] * local } ?? zero
                let derivative = inherited + parentWorld * localDerivatives[parameter]
                guard Self.finite(derivative) else { throw Failure.nonfiniteEvaluation }
                derivatives[parameter] = derivative
            }
            localMatrices.append(local)
            worldMatrices.append(world)
            if includingJacobians { worldDerivatives.append(derivatives) }
        }

        var positions: [SIMD3<Double>] = [], jacobians: [[SIMD3<Double>]] = []
        positions.reserveCapacity(points.count)
        if includingJacobians { jacobians.reserveCapacity(points.count) }
        for point in points {
            var position = SIMD4<Double>.zero
            var derivatives = Array(repeating: SIMD4<Double>.zero, count: derivativeCount)
            for influence in point.influences where influence.weight != 0 {
                position += influence.weight * (worldMatrices[influence.joint] * influence.localPosition)
                for parameter in 0..<derivativeCount {
                    derivatives[parameter] += influence.weight
                        * (worldDerivatives[influence.joint][parameter] * influence.localPosition)
                }
            }
            guard Self.finite(position), derivatives.allSatisfy({ Self.finite($0) }) else {
                throw Failure.nonfiniteEvaluation
            }
            positions.append(SIMD3(position.x, position.y, position.z))
            if includingJacobians { jacobians.append(derivatives.map { SIMD3($0.x, $0.y, $0.z) }) }
        }
        return Evaluation(localMatrices: localMatrices, worldMatrices: worldMatrices,
                          pointPositions: positions, pointJacobians: jacobians)
    }

    private static func rotation(_ angle: Double, about axis: SIMD3<Double>) -> (simd_double4x4, simd_double4x4) {
        let x = axis.x, y = axis.y, z = axis.z
        let c = cos(angle), s = sin(angle), t = 1 - c
        let matrix = simd_double4x4(columns: (
            SIMD4(c + x * x * t, y * x * t + z * s, z * x * t - y * s, 0),
            SIMD4(x * y * t - z * s, c + y * y * t, z * y * t + x * s, 0),
            SIMD4(x * z * t + y * s, y * z * t - x * s, c + z * z * t, 0),
            SIMD4(0, 0, 0, 1)))
        let derivative = simd_double4x4(columns: (
            SIMD4(-s + x * x * s, y * x * s + z * c, z * x * s - y * c, 0),
            SIMD4(x * y * s - z * c, -s + y * y * s, z * y * s + x * c, 0),
            SIMD4(x * z * s + y * c, y * z * s - x * c, -s + z * z * s, 0),
            .zero))
        return (matrix, derivative)
    }

    private static func finite(_ value: SIMD3<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }

    private static func finite(_ value: SIMD4<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite && value.w.isFinite
    }

    private static func finite(_ value: simd_double4x4) -> Bool {
        (0..<4).allSatisfy { finite(value[$0]) }
    }
}
