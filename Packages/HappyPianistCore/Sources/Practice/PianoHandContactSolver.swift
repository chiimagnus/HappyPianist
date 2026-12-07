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

    public struct Clearance: Sendable {
        public let point: MaterialPoint
        public let cap: KeyCap

        public init(point: MaterialPoint, cap: KeyCap) {
            self.point = point
            self.cap = cap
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
        case invalidContact(Int)
        case invalidPointTarget(Int)
        case degenerateContact(Int)
        case nonfiniteEvaluation
    }

    public enum Termination: Equatable, Sendable {
        /// Only the supplied finite-cap projection, point/normal and search-margin thresholds are met.
        case residualThresholdsReached
        case noEffectiveStep
        case iterationLimit
        /// The actual Accelerate status; no substitute factorization is attempted.
        case linearSolveFailure(info: Int)
    }

    public struct Result: Sendable {
        public let values: [Double]
        /// Point order: contact vertices, clearance points, then point-target points.
        public let evaluation: PianoHandKinematics.Evaluation
        public let iterations: Int
        public let termination: Termination
        public let maximumContactDistanceMeters: Double
        public let maximumPointTargetDistanceMeters: Double
        public let maximumNormalViolation: Double
        public let minimumSearchMarginMeters: Double?
        public let maximumClearanceDeficitMeters: Double
        public let objective: Double
    }

    public static func solve(
        kinematics: PianoHandKinematics,
        initial: [Double],
        contacts: [Contact],
        clearances: [Clearance] = [],
        pointTargets: [PointTarget] = [],
        maximumIterations: Int = 80
    ) throws -> Result {
        try Task.checkCancellation()
        guard maximumIterations >= 0 else { throw Failure.invalidIterationBudget }
        guard !contacts.isEmpty || !clearances.isEmpty || !pointTargets.isEmpty else { throw Failure.emptyProblem }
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
        let points = contacts.flatMap(\.vertices) + clearances.map(\.point) + pointTargets.map(\.point)
        let count = kinematics.rotations.count
        let squaredCount = count.multipliedReportingOverflow(by: count)
        guard !squaredCount.overflow else { throw Failure.nonfiniteEvaluation }
        var values = initial
        var current = try evaluate(kinematics, values: values, initial: initial, points: points,
                                   contacts: contacts, clearances: clearances, targets: pointTargets)
        if current.thresholdsMet { return result(values, current, 0, .residualThresholdsReached) }
        if maximumIterations == 0 { return result(values, current, 0, .iterationLimit) }
        guard count > 0 else { return result(values, current, 0, .noEffectiveStep) }

        var damping = 0.001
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
            // Fixed and outward-facing bound coordinates cannot absorb the linear correction.
            for i in 0..<count {
                let domain = kinematics.rotations[i].range
                if domain.lowerBound == domain.upperBound
                    || (values[i] == domain.lowerBound && gradient[i] > 0)
                    || (values[i] == domain.upperBound && gradient[i] < 0) {
                    gradient[i] = 0
                    for j in 0..<count {
                        normal[i * count + j] = 0
                        normal[j * count + i] = 0
                    }
                }
            }
            var next: (values: [Double], state: State)?
            for _ in 0..<8 {
                var damped = normal
                for i in 0..<count {
                    damped[i * count + i] += damping * max(1, normal[i * count + i])
                }
                guard damped.allSatisfy(\.isFinite) else { throw Failure.nonfiniteEvaluation }
                let linear = linearStep(damped, right: gradient.map { -$0 }, count: count)
                guard linear.status == LA_SUCCESS else {
                    return result(values, current, iteration, .linearSolveFailure(info: Int(linear.status)))
                }
                guard linear.step.allSatisfy(\.isFinite) else { throw Failure.nonfiniteEvaluation }
                let largest = linear.step.map(abs).max() ?? 0
                if largest == 0 { break }
                let factor = min(1, 0.125 / largest)
                let step = linear.step.map { $0 * factor }
                // ponytail: 回溯包含 2、1、1/2 倍，最大仍为 0.25 rad；实际重算才可跨到不等式可行侧。
                var fraction = 2.0
                for _ in 0..<16 {
                    try Task.checkCancellation()
                    let trialValues = values.indices.map { i in
                        let domain = kinematics.rotations[i].range
                        return min(domain.upperBound, max(domain.lowerBound, values[i] + fraction * step[i]))
                    }
                    if trialValues == values { break }
                    do {
                        // Nearest finite facet, normals and the clearance branch are re-evaluated.
                        let trial = try evaluate(kinematics, values: trialValues, initial: initial, points: points,
                                                 contacts: contacts, clearances: clearances, targets: pointTargets)
                        let directionalChange = values.indices.reduce(0.0) {
                            $0 + gradient[$1] * (trialValues[$1] - values[$1])
                        }
                        // ponytail: 至少兑现线性预测下降的 10%，避免近两倍步长仅微降却反复越过目标。
                        let sufficientDecrease = directionalChange.isFinite && directionalChange < 0
                            && trial.objective < current.objective
                            && trial.objective <= current.objective + 0.1 * directionalChange
                        if trial.thresholdsMet || sufficientDecrease {
                            next = (trialValues, trial)
                            break
                        }
                    } catch {
                        guard invalidTrial(error) else { throw error }
                    }
                    fraction *= 0.5
                }
                if next != nil { break }
                damping *= 10
            }
            guard let next else { return result(values, current, iteration, .noEffectiveStep) }
            values = next.values
            current = next.state
            if current.thresholdsMet { return result(values, current, iteration + 1, .residualThresholdsReached) }
            damping = max(1e-9, damping * 0.3)
        }
        return result(values, current, maximumIterations, .iterationLimit)
    }

    private struct Row {
        let value: Double
        let gradient: [Double]
    }

    private struct State {
        let evaluation: PianoHandKinematics.Evaluation
        let rows: [Row]
        let contactDistance: Double
        let contactProjectionsInside: Bool
        let targetDistance: Double
        let normalViolation: Double
        let minimumMargin: Double?
        let clearanceDeficit: Double
        let objective: Double

        var thresholdsMet: Bool {
            contactProjectionsInside && contactDistance <= contactDistanceScaleMeters
                && targetDistance <= contactDistanceScaleMeters
                && normalViolation == 0 && clearanceDeficit == 0
        }
    }

    private static func evaluate(
        _ kinematics: PianoHandKinematics, values: [Double], initial: [Double], points: [MaterialPoint],
        contacts: [Contact], clearances: [Clearance], targets: [PointTarget]
    ) throws -> State {
        let geometry = try kinematics.evaluate(values: values, points: points)
        let count = values.count
        var rows: [Row] = []
        var contactDistance = 0.0, targetDistance = 0.0, normalViolation = 0.0, clearanceDeficit = 0.0
        var contactProjectionsInside = true
        var minimumMargin: Double?
        func append(_ value: Double, _ gradient: [Double]) throws {
            guard value.isFinite, gradient.count == count, gradient.allSatisfy(\.isFinite) else {
                throw Failure.nonfiniteEvaluation
            }
            rows.append(.init(value: value, gradient: gradient))
        }
        for (index, contact) in contacts.enumerated() {
            let offset = index * 3
            let a = geometry.pointPositions[offset], b = geometry.pointPositions[offset + 1]
            let c = geometry.pointPositions[offset + 2]
            let first = b - a, second = c - a
            let cross = simd_cross(first, second), length = simd_length(cross)
            guard finite(cross), length.isFinite, length > 0 else { throw Failure.degenerateContact(index) }
            let normal = cross / length
            let weights = contact.barycentric
            let point = a * weights.x + b * weights.y + c * weights.z
            let nearest = try contact.cap.closestContact(to: point)
            // ponytail: 边界或孔洞外的近点仍须继续搜索，距离容差不能替代有限帽面投影门。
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
                let da = geometry.pointJacobians[offset][parameter]
                let db = geometry.pointJacobians[offset + 1][parameter]
                let dc = geometry.pointJacobians[offset + 2][parameter]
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
        let clearanceOffset = contacts.count * 3
        for (index, clearance) in clearances.enumerated() {
            let pointIndex = clearanceOffset + index
            let point = geometry.pointPositions[pointIndex]
            let nearest = try clearance.cap.closestContact(to: point)
            let projected = try clearance.cap.projectedMargin(at: point)
            let outside = -projected.signedMarginMeters
            let gap = nearest.signedNormalGapMeters
            let margin = max(gap, outside)
            let marginGradient = gap >= outside ? nearest.geometricNormal : -projected.gradient
            guard margin.isFinite, finite(marginGradient) else { throw Failure.nonfiniteEvaluation }
            minimumMargin = minimumMargin.map { min($0, margin) } ?? margin
            let deficit = max(0, minimumSearchClearanceMeters - margin)
            clearanceDeficit = max(clearanceDeficit, deficit)
            let row = geometry.pointJacobians[pointIndex].map {
                deficit > 0 ? -simd_dot(marginGradient, $0) / clearanceDeficitScaleMeters : 0
            }
            try append(deficit / clearanceDeficitScaleMeters, row)
        }
        let targetOffset = clearanceOffset + clearances.count
        for (index, target) in targets.enumerated() {
            let pointIndex = targetOffset + index
            let delta = geometry.pointPositions[pointIndex] - target.target
            let distance = simd_length(delta)
            guard distance.isFinite else { throw Failure.nonfiniteEvaluation }
            targetDistance = max(targetDistance, distance)
            for axis in 0..<3 {
                try append(delta[axis] / contactDistanceScaleMeters,
                           geometry.pointJacobians[pointIndex].map { $0[axis] / contactDistanceScaleMeters })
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
        return .init(evaluation: geometry, rows: rows, contactDistance: contactDistance,
                     contactProjectionsInside: contactProjectionsInside, targetDistance: targetDistance,
                     normalViolation: normalViolation, minimumMargin: minimumMargin,
                     clearanceDeficit: clearanceDeficit, objective: objective)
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

    private static func result(_ values: [Double], _ state: State, _ iterations: Int, _ termination: Termination) -> Result {
        .init(values: values, evaluation: state.evaluation, iterations: iterations, termination: termination,
              maximumContactDistanceMeters: state.contactDistance, maximumPointTargetDistanceMeters: state.targetDistance,
              maximumNormalViolation: state.normalViolation, minimumSearchMarginMeters: state.minimumMargin,
              maximumClearanceDeficitMeters: state.clearanceDeficit, objective: state.objective)
    }

    private static func finite(_ value: SIMD3<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }
}
