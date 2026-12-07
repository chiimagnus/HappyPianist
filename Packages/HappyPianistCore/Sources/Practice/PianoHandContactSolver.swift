import Accelerate
import Foundation
import simd

/// Searches one pose on the actual material geometry. A result is never a whole-surface,
/// self-collision, continuous-motion or complete-performance acceptance.
public enum PianoHandContactSolver {
    public typealias MaterialPoint = PianoHandKinematics.MaterialPoint
    public typealias KeyCap = PianoContactGeometry.KeyCap

    public static let contactDistanceScaleMeters = 0.0004
    public static let clearanceDeficitScaleMeters = 0.00005
    public static let minimumSearchClearanceMeters = 0.00002
    public static let maximumNormalDot = -0.2
    /// A nonlinear search trust region, not a performance velocity limit.
    public static let maximumMaterialStepMeters = 0.002
    public static let maximumAngularStepRadians = 0.25

    public struct Contact: Sendable {
        public let vertices: [MaterialPoint]
        public let barycentric: SIMD3<Double>
        public let cap: KeyCap

        public init(vertices: [MaterialPoint], barycentric: SIMD3<Double>, cap: KeyCap) {
            self.vertices = vertices
            self.barycentric = barycentric
            self.cap = cap
        }
    }

    public struct ClearanceGroup: Hashable, Sendable {
        public let pointIndices: [Int]
        public let capIndex: Int

        public init(pointIndices: [Int], capIndex: Int) {
            self.pointIndices = pointIndices
            self.capIndex = capIndex
        }
    }

    public struct ClearanceGeometry: Sendable {
        public let points: [MaterialPoint]
        /// Static broad-phase membership. Every currently violated material point is differentiated.
        public let groups: [ClearanceGroup]
        public let caps: [KeyCap]

        public init(points: [MaterialPoint], groups: [ClearanceGroup], caps: [KeyCap]) {
            self.points = points
            self.groups = groups
            self.caps = caps
        }
    }

    public struct PointTarget: Sendable {
        public let point: MaterialPoint
        public let target: SIMD3<Double>

        public init(point: MaterialPoint, target: SIMD3<Double>) {
            self.point = point
            self.target = target
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case emptyProblem
        case invalidIterationBudget
        case invalidModelToContact
        case invalidContact(Int)
        case invalidPointTarget(Int)
        case invalidClearanceGeometry
        case invalidClearanceGroup(Int)
        case degenerateContact(Int)
        case nonfiniteEvaluation
    }

    public enum Termination: Equatable, Sendable {
        /// Only the supplied finite-cap projection, point/normal and search-margin thresholds are met.
        case residualThresholdsReached
        case noEffectiveStep
        case iterationLimit
        case boundedStepIterationLimit
        case boundedStepOptimalityFailure
        /// The actual Accelerate status; no substitute factorization is attempted.
        case linearSolveFailure(info: Int)
    }

    /// Diagnostics of accepted nonlinear search steps, not a performance motion track.
    public struct StepTrace: Equatable, Sendable {
        public let iteration: Int
        public let damping: Double
        /// KKT applies to this box-constrained quadratic minimizer, before nonlinear relaxation/backtracking.
        public let quadraticStep: [Double]
        public let quadraticIterations: Int
        public let maximumNormalizedKKTResidual: Double
        public let values: [Double]
        public let acceptedFraction: Double
        public let materialStepRejections: Int
        /// Index in ClearanceGeometry.points, with no contact/target prefix.
        public let maximumRejectedMaterialPointIndex: Int?
        public let maximumRejectedMaterialStepMeters: Double?
        public let objectiveBefore: Double
        public let objectiveAfter: Double
    }

    public struct Result: Sendable {
        public let values: [Double]
        public let iterations: Int
        public let termination: Termination
        public let maximumContactDistanceMeters: Double
        public let maximumPointTargetDistanceMeters: Double
        public let maximumNormalViolation: Double
        /// Conservative minimum: skipped safe groups contribute their current XZ separation lower bound.
        public let minimumSearchMarginLowerBoundMeters: Double?
        public let maximumClearanceDeficitMeters: Double
        /// Vertical recovery depth of projected material points; not a geometric distance or collision certificate.
        public let maximumUpwardRecoveryMeters: Double
        public let objective: Double
        public let steps: [StepTrace]
    }

    /// Caps, targets, normals and metre thresholds use the canonical affine modelToContact output space.
    public static func solve(
        kinematics: PianoHandKinematics,
        initial: [Double],
        contacts: [Contact],
        clearanceGeometry: ClearanceGeometry? = nil,
        modelToContact: simd_double4x4 = matrix_identity_double4x4,
        pointTargets: [PointTarget] = [],
        maximumIterations: Int = 80
    ) throws -> Result {
        try Task.checkCancellation()
        guard maximumIterations >= 0 else { throw Failure.invalidIterationBudget }
        try validate(modelToContact)
        let geometry = try clearanceGeometry.map { try validated($0) }
        guard !contacts.isEmpty || geometry != nil || !pointTargets.isEmpty else { throw Failure.emptyProblem }
        for (index, contact) in contacts.enumerated() {
            guard contact.vertices.count == 3, finite(contact.barycentric),
                  simd_reduce_min(contact.barycentric) >= 0,
                  abs(simd_reduce_add(contact.barycentric) - 1) <= 1e-10 else {
                throw Failure.invalidContact(index)
            }
        }
        for (index, target) in pointTargets.enumerated() where !finite(target.target) {
            throw Failure.invalidPointTarget(index)
        }
        let points = contacts.flatMap(\.vertices) + pointTargets.map(\.point) + (geometry?.points ?? [])
        let count = kinematics.rotations.count
        let squaredCount = count.multipliedReportingOverflow(by: count)
        guard !squaredCount.overflow else { throw Failure.nonfiniteEvaluation }
        var values = initial
        var current = try evaluate(kinematics, values: values, initial: initial, points: points,
                                   contacts: contacts, clearanceGeometry: geometry, targets: pointTargets,
                                   modelToContact: modelToContact)
        if current.thresholdsMet { return result(values, current, 0, .residualThresholdsReached) }
        if maximumIterations == 0 { return result(values, current, 0, .iterationLimit) }
        guard count > 0 else { return result(values, current, 0, .noEffectiveStep) }

        var damping = 0.001
        var steps: [StepTrace] = []
        for iteration in 0..<maximumIterations {
            try Task.checkCancellation()
            var gradient = Array(repeating: 0.0, count: count)
            var normal = Array(repeating: 0.0, count: squaredCount.partialValue)
            for row in current.rows {
                for i in 0..<count {
                    gradient[i] += row.gradient[i] * row.value
                    for j in 0..<count {
                        normal[i * count + j] += row.gradient[i] * row.gradient[j]
                    }
                }
            }
            guard gradient.allSatisfy(\.isFinite), normal.allSatisfy(\.isFinite) else {
                throw Failure.nonfiniteEvaluation
            }
            let lower = values.indices.map {
                max(-maximumAngularStepRadians, kinematics.rotations[$0].range.lowerBound - values[$0])
            }
            let upper = values.indices.map {
                min(maximumAngularStepRadians, kinematics.rotations[$0].range.upperBound - values[$0])
            }
            var next: (values: [Double], state: State)?
            var materialStepRejections = 0
            var maximumRejectedMaterial: (index: Int, distance: Double)?
            for _ in 0..<8 {
                var damped = normal
                for i in 0..<count {
                    damped[i * count + i] += damping * max(1, normal[i * count + i])
                }
                guard damped.allSatisfy(\.isFinite) else { throw Failure.nonfiniteEvaluation }
                let quadratic: BoundedStep
                switch boundedStep(matrix: damped, gradient: gradient, lower: lower, upper: upper) {
                case .success(let solution):
                    quadratic = solution
                case .failure(.linearSolveFailure(let info)):
                    return result(values, current, iteration, .linearSolveFailure(info: info), steps)
                case .failure(.iterationLimit):
                    return result(values, current, iteration, .boundedStepIterationLimit, steps)
                case .failure(.optimalityNotResolved):
                    return result(values, current, iteration, .boundedStepOptimalityFailure, steps)
                case .failure(.invalidInput), .failure(.nonfinite):
                    throw Failure.nonfiniteEvaluation
                }
                if quadratic.step.allSatisfy({ $0 == 0 }) { break }
                // A squared one-sided penalty plus the weak pose term can settle just outside
                // a strict feasible side. Preserve over-relaxation only along this verified
                // bounded direction, within the same joint/angular box.
                var fraction = 2.0
                for i in 0..<count {
                    let value = quadratic.step[i]
                    if value > 0, fraction * value > upper[i] {
                        fraction = min(fraction, upper[i] / value)
                    } else if value < 0, fraction * value < lower[i] {
                        fraction = min(fraction, lower[i] / value)
                    }
                }
                // A rounded ratio must not move any component outside the box.
                while fraction > 1, (0..<count).contains(where: {
                    let value = fraction * quadratic.step[$0]
                    return value < lower[$0] || value > upper[$0]
                }) { fraction = fraction.nextDown }
                for _ in 0..<16 {
                    try Task.checkCancellation()
                    let trialValues = values.indices.map { i in
                        let domain = kinematics.rotations[i].range
                        // The quadratic step already satisfies the joint box; min/max only rounds its interpolation into that same box.
                        return min(domain.upperBound, max(domain.lowerBound, values[i] + fraction * quadratic.step[i]))
                    }
                    if trialValues == values { break }
                    do {
                        // Every actual material position, violated constraint and finite-cap branch is re-evaluated.
                        let trial = try evaluate(kinematics, values: trialValues, initial: initial, points: points,
                            contacts: contacts, clearanceGeometry: geometry, targets: pointTargets,
                            modelToContact: modelToContact, previousPositions: geometry == nil ? nil : current.positions)
                        let directionalChange = values.indices.reduce(0.0) {
                            $0 + gradient[$1] * (trialValues[$1] - values[$1])
                        }
                        // ponytail: 至少兑现线性预测下降的 10%，避免近两倍步长仅微降却反复越过目标。
                        let sufficientDecrease = directionalChange.isFinite && directionalChange < 0
                            && trial.objective < current.objective
                            && trial.objective <= current.objective + 0.1 * directionalChange
                        if trial.thresholdsMet || sufficientDecrease {
                            next = (trialValues, trial)
                            steps.append(.init(iteration: iteration + 1, damping: damping,
                                quadraticStep: quadratic.step, quadraticIterations: quadratic.iterations,
                                maximumNormalizedKKTResidual: quadratic.maximumNormalizedKKTResidual,
                                values: trialValues, acceptedFraction: fraction,
                                materialStepRejections: materialStepRejections,
                                maximumRejectedMaterialPointIndex: maximumRejectedMaterial?.index,
                                maximumRejectedMaterialStepMeters: maximumRejectedMaterial?.distance,
                                objectiveBefore: current.objective, objectiveAfter: trial.objective))
                            break
                        }
                    } catch {
                        if case let TrialFailure.materialStep(index, distance) = error {
                            materialStepRejections += 1
                            if distance > (maximumRejectedMaterial?.distance ?? 0) {
                                maximumRejectedMaterial = (index, distance)
                            }
                        }
                        guard invalidTrial(error) else { throw error }
                    }
                    // Try the actual quadratic minimizer before backtracking below it.
                    fraction = fraction > 1 ? 1 : fraction * 0.5
                }
                if next != nil { break }
                damping *= 10
            }
            guard let next else { return result(values, current, iteration, .noEffectiveStep, steps) }
            values = next.values
            current = next.state
            if current.thresholdsMet { return result(values, current, iteration + 1, .residualThresholdsReached, steps) }
            damping = max(1e-9, damping * 0.3)
        }
        return result(values, current, maximumIterations, .iterationLimit, steps)
    }

    private struct Row {
        let value: Double
        let gradient: [Double]
    }

    private struct State {
        let positions: [SIMD3<Double>]
        let rows: [Row]
        let contactDistance: Double
        let contactProjectionsInside: Bool
        let targetDistance: Double
        let normalViolation: Double
        let minimumMargin: Double?
        let clearanceDeficit: Double
        let upwardRecovery: Double
        let objective: Double

        var thresholdsMet: Bool {
            contactProjectionsInside && contactDistance <= contactDistanceScaleMeters
                && targetDistance <= contactDistanceScaleMeters
                && normalViolation == 0 && clearanceDeficit == 0 && upwardRecovery == 0
        }
    }

    private enum TrialFailure: Error { case materialStep(pointIndex: Int, distanceMeters: Double) }

    private struct MaterialRow {
        let pointIndex: Int
        let value: Double
        let gradient: SIMD3<Double>
    }

    private struct PreparedClearanceGeometry {
        let points: [MaterialPoint]
        let caps: [KeyCap]
        let memberships: [[Int]]
        let groups: [(capIndex: Int, membership: Int)]
    }

    private static func validated(_ geometry: ClearanceGeometry) throws -> PreparedClearanceGeometry {
        guard !geometry.points.isEmpty, !geometry.groups.isEmpty, !geometry.caps.isEmpty else {
            throw Failure.invalidClearanceGeometry
        }
        var unique = Set<ClearanceGroup>()
        var memberships: [[Int]] = [], membershipIndexes: [[Int]: Int] = [:]
        var groups: [(capIndex: Int, membership: Int)] = []
        for (index, group) in geometry.groups.enumerated() {
            guard geometry.caps.indices.contains(group.capIndex), !group.pointIndices.isEmpty else {
                throw Failure.invalidClearanceGroup(index)
            }
            let membership: Int
            if let existing = membershipIndexes[group.pointIndices] {
                membership = existing
            } else {
                guard group.pointIndices.allSatisfy({ geometry.points.indices.contains($0) }) else {
                    throw Failure.invalidClearanceGroup(index)
                }
                let canonical = Set(group.pointIndices).sorted()
                if let existing = membershipIndexes[canonical] {
                    membership = existing
                } else {
                    membership = memberships.count
                    memberships.append(canonical)
                    membershipIndexes[canonical] = membership
                }
                membershipIndexes[group.pointIndices] = membership
            }
            let canonical = ClearanceGroup(pointIndices: memberships[membership], capIndex: group.capIndex)
            if unique.insert(canonical).inserted { groups.append((group.capIndex, membership)) }
        }
        // Groups only accelerate queries. The same material/key constraint is counted once,
        // including when two different groups overlap. Keep memory bounded to one key's IDs.
        var retainedGroups = groups.map { Optional($0) }
        for capIndex in geometry.caps.indices {
            var seen = Set<Int>()
            for (index, group) in groups.enumerated() where group.capIndex == capIndex {
                let members = memberships[group.membership]
                let retained = members.filter { seen.insert($0).inserted }
                guard retained.count != members.count else { continue }
                guard !retained.isEmpty else {
                    retainedGroups[index] = nil
                    continue
                }
                let membership: Int
                if let existing = membershipIndexes[retained] {
                    membership = existing
                } else {
                    membership = memberships.count
                    memberships.append(retained)
                    membershipIndexes[retained] = membership
                }
                retainedGroups[index] = (capIndex, membership)
            }
        }
        return .init(points: geometry.points, caps: geometry.caps, memberships: memberships,
            groups: retainedGroups.compactMap { $0 })
    }

    private static func validate(_ matrix: simd_double4x4) throws {
        let linear = simd_double3x3(SIMD3(matrix[0].x, matrix[0].y, matrix[0].z),
                                  SIMD3(matrix[1].x, matrix[1].y, matrix[1].z),
                                  SIMD3(matrix[2].x, matrix[2].y, matrix[2].z))
        let determinant = simd_determinant(linear)
        guard finite(linear[0]), finite(linear[1]), finite(linear[2]),
              finite(SIMD3(matrix[3].x, matrix[3].y, matrix[3].z)),
              matrix[0].w == 0, matrix[1].w == 0, matrix[2].w == 0, matrix[3].w == 1,
              determinant.isFinite, determinant != 0 else { throw Failure.invalidModelToContact }
    }

    private static func evaluate(
        _ kinematics: PianoHandKinematics, values: [Double], initial: [Double], points: [MaterialPoint],
        contacts: [Contact], clearanceGeometry: PreparedClearanceGeometry?, targets: [PointTarget],
        modelToContact: simd_double4x4, previousPositions: [SIMD3<Double>]? = nil
    ) throws -> State {
        let targetOffset = contacts.count * 3
        let clearanceOffset = targetOffset + targets.count
        // ponytail: LBS先按原合同累计并取xyz，再施加唯一仿射输出；非单位累计w不能再次缩放平移。
        let positions = try kinematics.positions(values: values, points: points).map { point in
            let mapped = modelToContact * SIMD4(point, 1)
            let value = SIMD3(mapped.x, mapped.y, mapped.z)
            guard finite(value) else { throw Failure.nonfiniteEvaluation }
            return value
        }
        if let previousPositions {
            guard previousPositions.count == positions.count else { throw Failure.nonfiniteEvaluation }
            var largest: (index: Int, distance: Double)?
            for index in clearanceOffset..<positions.count {
                let distance = simd_distance(previousPositions[index], positions[index])
                guard distance.isFinite else { throw Failure.nonfiniteEvaluation }
                if distance > (largest?.distance ?? 0) { largest = (index - clearanceOffset, distance) }
            }
            if let largest, largest.distance > maximumMaterialStepMeters {
                throw TrialFailure.materialStep(pointIndex: largest.index, distanceMeters: largest.distance)
            }
        }
        let count = values.count
        var materialRows: [MaterialRow] = []
        var minimumMargin: Double?, clearanceDeficit = 0.0, upwardRecovery = 0.0
        if let geometry = clearanceGeometry {
            let bounds = geometry.memberships.map { members in
                var minimum = positions[clearanceOffset + members[0]], maximum = minimum
                for member in members.dropFirst() {
                    minimum = simd_min(minimum, positions[clearanceOffset + member])
                    maximum = simd_max(maximum, positions[clearanceOffset + member])
                }
                return (minimum: minimum, maximum: maximum)
            }
            for group in geometry.groups {
                try Task.checkCancellation()
                let cap = geometry.caps[group.capIndex], range = bounds[group.membership]
                let groupLowerBound = try outsideXZLowerBound(minimum: range.minimum, maximum: range.maximum, cap: cap)
                // ponytail: 同成员组每次试探重算范围；投影分离下界已达20µm时原g必满足且无竖直恢复。
                if groupLowerBound >= minimumSearchClearanceMeters {
                    minimumMargin = minimumMargin.map { min($0, groupLowerBound) } ?? groupLowerBound
                    continue
                }
                for member in geometry.memberships[group.membership] {
                    let index = clearanceOffset + member, point = positions[index]
                    let outsideLowerBound = try outsideXZLowerBound(minimum: point, maximum: point, cap: cap)
                    if outsideLowerBound >= minimumSearchClearanceMeters {
                        minimumMargin = minimumMargin.map { min($0, outsideLowerBound) } ?? outsideLowerBound
                        continue
                    }
                    let nearest = try cap.closestContact(to: point)
                    let projected = try cap.projectedMargin(at: point)
                    let outside = -projected.signedMarginMeters
                    let gap = nearest.signedNormalGapMeters
                    let margin = max(gap, outside)
                    let gradient = gap >= outside ? nearest.geometricNormal : -projected.gradient
                    guard margin.isFinite, finite(gradient) else { throw Failure.nonfiniteEvaluation }
                    minimumMargin = minimumMargin.map { min($0, margin) } ?? margin
                    let deficit = max(0, minimumSearchClearanceMeters - margin)
                    clearanceDeficit = max(clearanceDeficit, deficit)
                    // ponytail: 单一最差点的导数会漏掉同时活动的材料约束，导致可行抬升也被回溯拒绝。
                    if deficit > 0 {
                        materialRows.append(.init(pointIndex: index, value: deficit / clearanceDeficitScaleMeters,
                            gradient: -gradient / clearanceDeficitScaleMeters))
                    }
                    if projected.projectionInside, point.y < cap.maximum.y,
                       let vertical = try cap.verticalContact(at: point), vertical.signedVerticalGapMeters < 0 {
                        let depth = -vertical.signedVerticalGapMeters
                        guard depth.isFinite, finite(vertical.gradient) else { throw Failure.nonfiniteEvaluation }
                        upwardRecovery = max(upwardRecovery, depth)
                        // ponytail: 用既有20µm间隙渐入恢复代价，消除投影边缘跳跃；真实深度仍决定停止。
                        let insideMargin = projected.signedMarginMeters
                        let weight = min(1, max(0, insideMargin / minimumSearchClearanceMeters))
                        var recoveryGradient = -vertical.gradient * weight
                        if insideMargin > 0, insideMargin < minimumSearchClearanceMeters {
                            recoveryGradient += projected.gradient * (depth / minimumSearchClearanceMeters)
                        }
                        materialRows.append(.init(pointIndex: index, value: depth * weight / clearanceDeficitScaleMeters,
                            gradient: recoveryGradient / clearanceDeficitScaleMeters))
                    }
                }
            }
        }
        var selected = Set(0..<clearanceOffset)
        selected.formUnion(materialRows.map(\.pointIndex))
        let selectedIndices = selected.sorted()
        var jacobians: [Int: [SIMD3<Double>]] = [:]
        if !selectedIndices.isEmpty {
            let geometry = try kinematics.evaluate(values: values, points: selectedIndices.map { points[$0] })
            for (index, derivatives) in zip(selectedIndices, geometry.pointJacobians) {
                jacobians[index] = try derivatives.map { derivative in
                    let mapped = modelToContact * SIMD4(derivative, 0)
                    let value = SIMD3(mapped.x, mapped.y, mapped.z)
                    guard finite(value) else { throw Failure.nonfiniteEvaluation }
                    return value
                }
            }
        }
        var rows: [Row] = []
        var contactDistance = 0.0, targetDistance = 0.0, normalViolation = 0.0
        var contactProjectionsInside = true
        func append(_ value: Double, _ gradient: [Double]) throws {
            guard value.isFinite, gradient.count == count, gradient.allSatisfy(\.isFinite) else {
                throw Failure.nonfiniteEvaluation
            }
            rows.append(.init(value: value, gradient: gradient))
        }
        for (index, contact) in contacts.enumerated() {
            let offset = index * 3
            let a = positions[offset], b = positions[offset + 1], c = positions[offset + 2]
            let first = b - a, second = c - a
            let cross = simd_cross(first, second), length = simd_length(cross)
            guard finite(cross), length.isFinite, length > 0 else { throw Failure.degenerateContact(index) }
            let normal = cross / length
            let weights = contact.barycentric
            let point = a * weights.x + b * weights.y + c * weights.z
            let nearest = try contact.cap.closestContact(to: point)
            let projection = try contact.cap.projectedMargin(at: point)
            contactProjectionsInside = contactProjectionsInside && projection.projectionInside
            let distanceGradient = nearest.distanceMeters > 0
                ? (point - nearest.point) / nearest.distanceMeters : nearest.geometricNormal
            contactDistance = max(contactDistance, nearest.distanceMeters)
            var distanceRow = Array(repeating: 0.0, count: count)
            var normalRow = Array(repeating: 0.0, count: count)
            var upwardRow = Array(repeating: 0.0, count: count)
            let oppositionViolation = max(0, simd_dot(normal, nearest.geometricNormal) - maximumNormalDot)
            let upwardViolation = max(0, normal.y - maximumNormalDot)
            normalViolation = max(normalViolation, max(oppositionViolation, upwardViolation))
            for parameter in 0..<count {
                let da = jacobians[offset]![parameter]
                let db = jacobians[offset + 1]![parameter]
                let dc = jacobians[offset + 2]![parameter]
                let derivative = da * weights.x + db * weights.y + dc * weights.z
                distanceRow[parameter] = simd_dot(distanceGradient, derivative) / contactDistanceScaleMeters
                let crossDerivative = simd_cross(db - da, second) + simd_cross(first, dc - da)
                let normalDerivative = (crossDerivative - normal * simd_dot(normal, crossDerivative)) / length
                if oppositionViolation > 0 {
                    normalRow[parameter] = simd_dot(normalDerivative, nearest.geometricNormal) / 0.2
                }
                if upwardViolation > 0 { upwardRow[parameter] = normalDerivative.y / 0.2 }
            }
            try append(nearest.distanceMeters / contactDistanceScaleMeters, distanceRow)
            try append(oppositionViolation / 0.2, normalRow)
            try append(upwardViolation / 0.2, upwardRow)
        }
        for row in materialRows {
            try append(row.value, jacobians[row.pointIndex]!.map { simd_dot(row.gradient, $0) })
        }
        for (index, target) in targets.enumerated() {
            let pointIndex = targetOffset + index
            let delta = positions[pointIndex] - target.target
            let distance = simd_length(delta)
            guard distance.isFinite else { throw Failure.nonfiniteEvaluation }
            targetDistance = max(targetDistance, distance)
            for axis in 0..<3 {
                try append(delta[axis] / contactDistanceScaleMeters,
                           jacobians[pointIndex]!.map { $0[axis] / contactDistanceScaleMeters })
            }
        }
        // A weak pose preference is excluded from all physical/search threshold metrics.
        for index in values.indices {
            var row = Array(repeating: 0.0, count: count)
            row[index] = 0.001
            try append((values[index] - initial[index]) * 0.001, row)
        }
        let objective = rows.reduce(0.0) { $0 + 0.5 * $1.value * $1.value }
        guard objective.isFinite else { throw Failure.nonfiniteEvaluation }
        return .init(positions: positions, rows: rows, contactDistance: contactDistance,
                     contactProjectionsInside: contactProjectionsInside, targetDistance: targetDistance,
                     normalViolation: normalViolation, minimumMargin: minimumMargin,
                     clearanceDeficit: clearanceDeficit, upwardRecovery: upwardRecovery, objective: objective)
    }

    struct BoundedStep {
        let step: [Double]
        let iterations: Int
        let maximumNormalizedKKTResidual: Double
    }

    enum BoundedStepFailure: Error, Equatable {
        case invalidInput
        case nonfinite
        case linearSolveFailure(info: Int)
        case iterationLimit
        case optimalityNotResolved
    }

    /// The regularized normal matrix from this hand solver; not a general quadratic-programming API.
    static func boundedStep(matrix: [Double], gradient: [Double], lower: [Double], upper: [Double],
                            maximumIterations: Int? = nil) -> Swift.Result<BoundedStep, BoundedStepFailure> {
        let count = gradient.count
        let squared = count.multipliedReportingOverflow(by: count)
        let budgetSize = count.multipliedReportingOverflow(by: 8)
        guard !squared.overflow, !budgetSize.overflow, matrix.count == squared.partialValue,
              lower.count == count, upper.count == count, (maximumIterations ?? 0) >= 0 else {
            return .failure(.invalidInput)
        }
        guard matrix.allSatisfy({ $0.isFinite }), gradient.allSatisfy({ $0.isFinite }),
              lower.allSatisfy({ $0.isFinite }), upper.allSatisfy({ $0.isFinite }) else {
            return .failure(.nonfinite)
        }
        for i in 0..<count {
            guard lower[i] <= 0, upper[i] >= 0, lower[i] <= upper[i] else { return .failure(.invalidInput) }
            for j in 0..<i where matrix[i * count + j] != matrix[j * count + i] {
                return .failure(.invalidInput)
            }
        }
        if count == 0 { return .success(.init(step: [], iterations: 0, maximumNormalizedKKTResidual: 0)) }
        let budget = maximumIterations ?? max(16, budgetSize.partialValue)
        // -1 lower, 0 free, 1 upper, 2 fixed; an active coordinate can be released by the complete gradient.
        var active = (0..<count).map { lower[$0] == upper[$0] ? 2 : lower[$0] == 0 ? -1 : upper[$0] == 0 ? 1 : 0 }
        var step = Array(repeating: 0.0, count: count)
        let roundoff = 64 * Double(count + 2) * Double.ulpOfOne

        for iteration in 0..<budget {
            let free = (0..<count).filter { active[$0] == 0 }
            if !free.isEmpty {
                var reduced: [Double] = [], right: [Double] = []
                reduced.reserveCapacity(free.count * free.count)
                for i in free {
                    var value = -gradient[i]
                    for j in 0..<count where active[j] != 0 {
                        value -= matrix[i * count + j] * step[j]
                    }
                    guard value.isFinite else { return .failure(.nonfinite) }
                    right.append(value)
                    for j in free { reduced.append(matrix[i * count + j]) }
                }
                let solution = linearStep(reduced, right: right, count: free.count)
                guard solution.status == LA_SUCCESS else {
                    return .failure(.linearSolveFailure(info: Int(solution.status)))
                }
                guard solution.step.allSatisfy({ $0.isFinite }) else { return .failure(.nonfinite) }
                var candidate = step
                for (index, value) in zip(free, solution.step) { candidate[index] = value }
                var blockers: [(index: Int, side: Int, fraction: Double)] = []
                for i in free {
                    let side = candidate[i] < lower[i] ? -1 : candidate[i] > upper[i] ? 1 : 0
                    if side != 0 {
                        let boundary = side < 0 ? lower[i] : upper[i]
                        let fraction = (boundary - step[i]) / (candidate[i] - step[i])
                        guard fraction.isFinite, fraction >= 0, fraction <= 1 else {
                            return .failure(.nonfinite)
                        }
                        blockers.append((i, side, fraction))
                    }
                }
                if let first = blockers.map(\.fraction).min() {
                    for i in free {
                        let value = step[i] + first * (candidate[i] - step[i])
                        guard value.isFinite else { return .failure(.nonfinite) }
                        step[i] = min(upper[i], max(lower[i], value))
                    }
                    for blocker in blockers where blocker.fraction == first {
                        active[blocker.index] = blocker.side
                        step[blocker.index] = blocker.side < 0 ? lower[blocker.index] : upper[blocker.index]
                    }
                    continue
                }
                step = candidate
            }

            var release: Int?, largestRelease = 0.0, maximumViolation = 0.0
            for i in 0..<count {
                var value = gradient[i], scale = abs(gradient[i])
                for j in 0..<count {
                    let term = matrix[i * count + j] * step[j]
                    value += term
                    scale += abs(term)
                }
                guard value.isFinite, scale.isFinite else { return .failure(.nonfinite) }
                // ponytail: 逐行backward-error只容纳浮点求和舍入，不改变接触/碰撞等物理误差门。
                scale = max(scale, Double.leastNormalMagnitude)
                let violation = active[i] == 2 ? 0 : active[i] == -1 ? max(0, -value)
                    : active[i] == 1 ? max(0, value) : abs(value)
                let normalized = violation / scale
                guard normalized.isFinite else { return .failure(.nonfinite) }
                maximumViolation = max(maximumViolation, normalized)
                if active[i] == 0, normalized > roundoff { return .failure(.optimalityNotResolved) }
                if active[i] != 0, active[i] != 2, normalized > roundoff, normalized > largestRelease {
                    release = i
                    largestRelease = normalized
                }
            }
            if let release {
                active[release] = 0
            } else {
                return .success(.init(step: step, iterations: iteration + 1,
                                      maximumNormalizedKKTResidual: maximumViolation))
            }
        }
        return .failure(.iterationLimit)
    }

    /// Accelerate copies these row-major buffers; no native object or input pointer escapes.
    private static func linearStep(_ normal: [Double], right: [Double], count: Int) -> (step: [Double], status: la_status_t) {
        let matrix = normal.withUnsafeBufferPointer {
            la_matrix_from_double_buffer($0.baseAddress!, la_count_t(count), la_count_t(count), la_count_t(count),
                                         la_hint_t(LA_NO_HINT), la_attribute_t(LA_DEFAULT_ATTRIBUTES))
        }
        let rhs = right.withUnsafeBufferPointer {
            la_matrix_from_double_buffer($0.baseAddress!, la_count_t(count), 1, 1,
                                         la_hint_t(LA_NO_HINT), la_attribute_t(LA_DEFAULT_ATTRIBUTES))
        }
        let solution = la_solve(matrix, rhs)
        var values = Array(repeating: 0.0, count: count)
        let status = values.withUnsafeMutableBufferPointer {
            la_matrix_to_double_buffer($0.baseAddress!, 1, solution)
        }
        return (values, status)
    }

    private static func invalidTrial(_ error: Error) -> Bool {
        if error is TrialFailure { return true }
        if let error = error as? Failure {
            switch error {
            case .degenerateContact, .nonfiniteEvaluation: return true
            default: return false
            }
        }
        if let error = error as? PianoHandKinematics.Failure, error == .nonfiniteEvaluation { return true }
        if let error = error as? PianoContactGeometry.GeometryError, error == .nonfiniteGeometry { return true }
        return false
    }

    private static func result(_ values: [Double], _ state: State, _ iterations: Int, _ termination: Termination,
                               _ steps: [StepTrace] = []) -> Result {
        .init(values: values, iterations: iterations, termination: termination,
              maximumContactDistanceMeters: state.contactDistance, maximumPointTargetDistanceMeters: state.targetDistance,
              maximumNormalViolation: state.normalViolation, minimumSearchMarginLowerBoundMeters: state.minimumMargin,
              maximumClearanceDeficitMeters: state.clearanceDeficit,
              maximumUpwardRecoveryMeters: state.upwardRecovery, objective: state.objective, steps: steps)
    }

    private static func outsideXZLowerBound(minimum: SIMD3<Double>, maximum: SIMD3<Double>, cap: KeyCap) throws -> Double {
        let value = max(0, max(max(cap.minimum.x - maximum.x, minimum.x - cap.maximum.x),
                               max(cap.minimum.z - maximum.z, minimum.z - cap.maximum.z)))
        guard value.isFinite else { throw Failure.nonfiniteEvaluation }
        // One downward rounding keeps a positive subtraction bound conservative at the exact clearance threshold.
        return value > 0 ? value.nextDown : 0
    }

    private static func finite(_ value: SIMD3<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }
}
