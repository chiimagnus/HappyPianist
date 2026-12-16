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

    public struct CMCCorrection: Sendable {
        /// Index into this kinematics value's cmcDrivers, not a skeletal joint index.
        public let driver: Int
        /// Outer index matches every original influence. Inner index is the 27 source channels 000...222.
        /// Each offset has already passed through that influence's inverse bind matrix with input w = 0.
        /// The resulting four components, including w, must be preserved without normalization.
        public let influenceOffsets: [[SIMD4<Double>]]

        public init(driver: Int, influenceOffsets: [[SIMD4<Double>]]) {
            self.driver = driver
            self.influenceOffsets = influenceOffsets
        }
    }

    public struct MaterialPoint: Sendable {
        public let influences: [Influence]
        public let cmcCorrection: CMCCorrection?

        /// Nonnegative weights need a finite positive total, but need not sum to one.
        /// Repeated joints are retained, as are zero weights; nothing is normalized or merged.
        /// Dynamic CMC offsets are added to these base positions; do not bake the current CMC weights into both.
        public init(influences: [Influence], cmcCorrection: CMCCorrection? = nil) {
            self.influences = influences
            self.cmcCorrection = cmcCorrection
        }
    }

    public struct Evaluation: Sendable {
        public let localMatrices: [simd_double4x4]
        public let worldMatrices: [simd_double4x4]
        public let pointPositions: [SIMD3<Double>]
        /// Outer index: material point. Inner index: rotation parameter, in the input array order.
        public let pointJacobians: [[SIMD3<Double>]]
    }

    public struct CMCDomainViolation: Equatable, Sendable {
        /// Index into cmcDrivers, with the same identity used by each material correction.
        public let driver: Int
        public let joint: Int
        /// The unclamped shortest rotation vector, after the author's left-hand reflection.
        public let canonicalRotationVector: SIMD3<Double>
    }

    public enum Failure: Error, Equatable, Sendable {
        case invalidSkeleton
        case invalidJoint(Int)
        case invalidRotation(Int)
        case invalidCMCDriver(Int)
        case valueCount(expected: Int, actual: Int)
        case invalidValue(Int)
        case invalidMaterialPoint(Int)
        case nonfiniteEvaluation
    }

    public let joints: [Joint]
    public let rotations: [Rotation]
    public let cmcDrivers: [PianoCMCCorrectiveField.Driver]
    private let movableAncestors: [[Int]]
    private let restMatrices: [simd_double4x4]
    private let scaleMatrices: [simd_double4x4]
    private let rotationsByJoint: [[Int]]

    /// Exactly one root is required; each parent must precede its child.
    /// Quaternion squared-norm tolerance is 1e-6 for preserved Float imports; axis tolerance is 1e-12.
    /// Accepted quaternions, axes, offsets and nonzero scales are used unchanged.
    public init(joints: [Joint], rotations: [Rotation],
                cmcDrivers: [PianoCMCCorrectiveField.Driver] = []) throws {
        try Task.checkCancellation()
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
        var driverJoints: Set<Int> = []
        for (index, driver) in cmcDrivers.enumerated() {
            guard joints.indices.contains(driver.joint),
                  driverJoints.insert(driver.joint).inserted,
                  PianoCMCCorrectiveField.validRotation(driver.restLocalRotation) else {
                throw Failure.invalidCMCDriver(index)
            }
        }
        var ancestors: [[Int]] = []
        for (index, joint) in joints.enumerated() {
            ancestors.append((joint.parent.map { ancestors[$0] } ?? [])
                + grouped[index].filter { rotations[$0].range.lowerBound < rotations[$0].range.upperBound })
        }
        self.joints = joints
        self.rotations = rotations
        self.cmcDrivers = cmcDrivers
        movableAncestors = ancestors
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
        try evaluate(values: values, points: points, jacobianColumns: rotations.indices)
    }

    /// Computes world transforms and skinned points together, without allocating or computing Jacobians.
    public func pose(values: [Double], points: [MaterialPoint]) throws
        -> (worldMatrices: [simd_double4x4], pointPositions: [SIMD3<Double>])
    {
        let result = try evaluate(values: values, points: points, jacobianColumns: nil)
        return (result.worldMatrices, result.pointPositions)
    }

    public func positions(values: [Double], points: [MaterialPoint]) throws -> [SIMD3<Double>] {
        try pose(values: values, points: points).pointPositions
    }

    /// Differentiate only the requested parameter range while applying every rotation in source order.
    /// Each row has one entry per column, starting at index zero.
    public func pointJacobians(values: [Double], points: [MaterialPoint], columns: Range<Int>) throws -> [[SIMD3<Double>]] {
        try Task.checkCancellation()
        guard columns.lowerBound >= 0 else { throw Failure.invalidRotation(columns.lowerBound) }
        guard columns.upperBound <= rotations.count else { throw Failure.invalidRotation(columns.upperBound - 1) }
        return try evaluate(values: values, points: points, jacobianColumns: columns).pointJacobians
    }

    /// The same ordered local-quaternion drivers used by evaluate, in cmcDrivers order.
    /// The caller maps these 27 source-order values to native channels by verified names.
    public func cmcWeights(values: [Double]) throws -> [[Double]] {
        try validate(values: values)
        return try cmcStates(values: values, includingJacobians: false).map(\.weights)
    }

    /// Reports all unsupported CMC drivers without evaluating a partial material pose.
    /// Uses the same ordered quaternion and field evaluation as positions, Jacobians and native weights.
    /// Invalid values, configuration errors, nonfinite evaluations and cancellation still throw.
    public func cmcDomainViolations(values: [Double]) throws -> [CMCDomainViolation] {
        try validate(values: values)
        var violations: [CMCDomainViolation] = []
        for (index, driver) in cmcDrivers.enumerated() {
            try Task.checkCancellation()
            do {
                _ = try cmcState(driver: driver, values: values, includingJacobians: false)
            } catch PianoCMCCorrectiveField.Failure.outOfDomain(let coordinates) {
                violations.append(.init(driver: index, joint: driver.joint, canonicalRotationVector: coordinates))
            }
        }
        return violations
    }

    /// Structural support, independent of today's numerical derivative or current morph weight.
    /// CMC depends on its driver's local rotations even when the point has no weight on that joint.
    /// Fixed-domain parameters and zero-weight skin influences do not join movable search blocks.
    public func parameterDependencies(of point: MaterialPoint) throws -> [Int] {
        try Task.checkCancellation()
        try validate(point, at: 0)
        var parameters: Set<Int> = []
        for influence in point.influences where influence.weight != 0 {
            parameters.formUnion(movableAncestors[influence.joint])
        }
        if let correction = point.cmcCorrection {
            for parameter in rotationsByJoint[cmcDrivers[correction.driver].joint]
                where rotations[parameter].range.lowerBound < rotations[parameter].range.upperBound {
                parameters.insert(parameter)
            }
        }
        return parameters.sorted()
    }

    private func validate(values: [Double]) throws {
        try Task.checkCancellation()
        guard values.count == rotations.count else {
            throw Failure.valueCount(expected: rotations.count, actual: values.count)
        }
        for (index, value) in values.enumerated() {
            guard value.isFinite, rotations[index].range.contains(value) else {
                throw Failure.invalidValue(index)
            }
        }
    }

    private func validate(_ point: MaterialPoint, at index: Int) throws {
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
        if let correction = point.cmcCorrection {
            guard cmcDrivers.indices.contains(correction.driver),
                  correction.influenceOffsets.count == point.influences.count,
                  correction.influenceOffsets.allSatisfy({ row in
                      row.count == PianoCMCCorrectiveField.channelCount && row.allSatisfy { Self.finite($0) }
                  }) else { throw Failure.invalidMaterialPoint(index) }
        }
    }

    private struct CMCState {
        let weights: [Double]
        let parameters: [Int]
        /// Outer index is the driver's local parameter order; inner index is source channel order.
        let derivatives: [[Double]]
    }

    private func cmcStates(values: [Double], includingJacobians: Bool) throws -> [CMCState] {
        try cmcDrivers.map { try cmcState(driver: $0, values: values, includingJacobians: includingJacobians) }
    }

    private func cmcState(driver: PianoCMCCorrectiveField.Driver, values: [Double],
                          includingJacobians: Bool) throws -> CMCState {
        let parameters = rotationsByJoint[driver.joint]
        var current = joints[driver.joint].rotation
        var derivatives: [simd_quatd] = []
        if includingJacobians { derivatives.reserveCapacity(parameters.count) }
        for parameter in parameters {
            let angle = values[parameter] / 2
            let axis = rotations[parameter].axis
            let rotation = simd_quatd(vector: SIMD4(sin(angle) * axis, cos(angle)))
            if includingJacobians {
                for index in derivatives.indices { derivatives[index] = derivatives[index] * rotation }
                let derivative = simd_quatd(vector: SIMD4((0.5 * cos(angle)) * axis, -0.5 * sin(angle)))
                derivatives.append(current * derivative)
            }
            current = current * rotation
        }
        let field = try PianoCMCCorrectiveField.evaluate(driver: driver, currentLocalRotation: current)
        let weightDerivatives = derivatives.map { derivative in
            field.weightGradients.map { simd_dot($0, derivative.vector) }
        }
        guard weightDerivatives.allSatisfy({ $0.allSatisfy(\.isFinite) }) else {
            throw Failure.nonfiniteEvaluation
        }
        return CMCState(weights: field.weights, parameters: parameters, derivatives: weightDerivatives)
    }

    private func evaluate(values: [Double], points: [MaterialPoint], jacobianColumns: Range<Int>?) throws -> Evaluation {
        let columns = jacobianColumns ?? 0..<0
        let includingJacobians = jacobianColumns != nil
        try validate(values: values)
        for (index, point) in points.enumerated() {
            if index % 1024 == 0 { try Task.checkCancellation() }
            try validate(point, at: index)
        }
        let corrections = try cmcStates(values: values, includingJacobians: includingJacobians)

        let zero = simd_double4x4(diagonal: .zero)
        let derivativeCount = columns.count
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
                    if columns.contains(parameter) {
                        let slot = parameter - columns.lowerBound
                        localDerivatives[slot] = local * derivative
                        preceding.append(slot)
                    }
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
        for (pointIndex, point) in points.enumerated() {
            if pointIndex % 1024 == 0 { try Task.checkCancellation() }
            var position = SIMD4<Double>.zero
            var derivatives = Array(repeating: SIMD4<Double>.zero, count: derivativeCount)
            if let correction = point.cmcCorrection {
                let state = corrections[correction.driver]
                for (index, influence) in point.influences.enumerated() where influence.weight != 0 {
                    let offsets = correction.influenceOffsets[index]
                    var local = influence.localPosition
                    for channel in 0..<PianoCMCCorrectiveField.channelCount where state.weights[channel] != 0 {
                        local += state.weights[channel] * offsets[channel]
                    }
                    position += influence.weight * (worldMatrices[influence.joint] * local)
                    for parameter in 0..<derivativeCount {
                        derivatives[parameter] += influence.weight * (worldDerivatives[influence.joint][parameter] * local)
                    }
                    if includingJacobians {
                        for (index, parameter) in state.parameters.enumerated() where columns.contains(parameter) {
                            var localDerivative = SIMD4<Double>.zero
                            for channel in 0..<PianoCMCCorrectiveField.channelCount
                                where state.derivatives[index][channel] != 0 {
                                localDerivative += state.derivatives[index][channel] * offsets[channel]
                            }
                            derivatives[parameter - columns.lowerBound] += influence.weight * (worldMatrices[influence.joint] * localDerivative)
                        }
                    }
                }
            } else {
                // Keep the original static FK/LBS accumulation order exactly.
                for influence in point.influences where influence.weight != 0 {
                    position += influence.weight * (worldMatrices[influence.joint] * influence.localPosition)
                    for parameter in 0..<derivativeCount {
                        derivatives[parameter] += influence.weight
                            * (worldDerivatives[influence.joint][parameter] * influence.localPosition)
                    }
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
