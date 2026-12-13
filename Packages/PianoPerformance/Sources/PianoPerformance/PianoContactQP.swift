import CPianoContactQP
import Foundation

// The fixed upstream kernel owns only a synchronous, task-local C workspace.
// No library status, including "optimal", bypasses original-unit verification.
enum PianoContactQP {
    struct Constraint: Sendable {
        let coefficients: [Double]
        let lower: Double
        let upper: Double
    }

    struct Settings: Sendable {
        var maximumIterations: Int32 = 4_000
        /// Soft wall-clock budget including Swift preparation and verification; C is not interruptible.
        var timeLimitSeconds: Double = 1
        var memoryLimitBytes: UInt64 = 32 * 1_024 * 1_024
        var allocationFailureAt: UInt64 = 0
    }

    struct Solution: Sendable {
        let values: [Double]
        let multipliers: [Double]
        let iterations: Int
        let maximumPrimalBackwardError: Double
        let maximumStationarityBackwardError: Double
        let maximumComplementarityBackwardError: Double
        let peakOwnedBytes: UInt64
    }

    enum Failure: Error, Sendable, Equatable {
        case invalidInput
        case resourceLimit
        case allocationFailure
        case deadlineExceeded
        case libraryStatus(Int)
        case nonfiniteResult
        case unverifiedResult(String)
    }

    static let maximumVariables = 128
    static let maximumConstraints = 8_192
    static let unbounded = 1e30
    static let primalBackwardErrorLimit = 1e-8

    /// Numerical feasibility of an original, unscaled linear row; never a physical tolerance.
    static func primalBackwardError(actual: Double, absoluteProducts: Double,
                                    lower: Double, upper: Double) -> Double {
        guard actual.isFinite, absoluteProducts.isFinite, absoluteProducts >= 0,
              lower.isFinite, upper.isFinite, lower <= upper else { return .infinity }
        let deficit = max(0, max(lower - actual, actual - upper))
        let activeBound = actual < lower ? lower : upper
        return deficit / max(1, max(abs(activeBound), absoluteProducts))
    }

    static func solve(
        matrix: [Double], gradient: [Double], constraints: [Constraint],
        settings: Settings = .init()
    ) throws -> Swift.Result<Solution, Failure> {
        try Task.checkCancellation()
        let started = ContinuousClock.now
        func elapsedSeconds() -> Double {
            let value = started.duration(to: .now).components
            return Double(value.seconds) + Double(value.attoseconds) / 1e18
        }
        let count = gradient.count, rowCount = constraints.count
        guard count > 0, count <= maximumVariables, rowCount <= maximumConstraints else {
            return .failure(.resourceLimit)
        }
        guard matrix.count == count * count,
              matrix.allSatisfy(\.isFinite), gradient.allSatisfy(\.isFinite),
              settings.maximumIterations > 0, settings.timeLimitSeconds.isFinite,
              settings.timeLimitSeconds > 0, settings.memoryLimitBytes > 0 else {
            return .failure(.invalidInput)
        }
        for i in 0..<count {
            for j in 0..<i where matrix[i * count + j] != matrix[j * count + i] {
                return .failure(.invalidInput)
            }
        }
        for row in constraints {
            guard row.coefficients.count == count, row.coefficients.allSatisfy(\.isFinite),
                  row.lower.isFinite, row.upper.isFinite, row.lower <= row.upper else {
                return .failure(.invalidInput)
            }
        }
        // Equivalent diagonal variable equilibration: x = scale * y.
        // Contact and clearance Jacobians can produce Hessian diagonals from 1e-3
        // to 1e9 in the same native block. Verification below still uses the original matrices.
        let scale = (0..<count).map { matrix[$0 * count + $0] > 0 ? 1 / sqrt(matrix[$0 * count + $0]) : 1 }
        var scaledMatrix = matrix
        for i in 0..<count {
            for j in 0..<count { scaledMatrix[i * count + j] = (matrix[i * count + j] * scale[i]) * scale[j] }
        }
        let scaledGradient = zip(gradient, scale).map(*)
        let coefficients = constraints.flatMap { row in zip(row.coefficients, scale).map(*) }
        guard scale.allSatisfy(\.isFinite), scaledMatrix.allSatisfy(\.isFinite),
              scaledGradient.allSatisfy(\.isFinite), coefficients.allSatisfy(\.isFinite) else {
            return .failure(.nonfiniteResult)
        }
        let lower = constraints.map(\.lower), upper = constraints.map(\.upper)
        var sense = constraints.map { $0.lower == $0.upper ? Int32(5) : Int32(0) }
        var values = [Double](repeating: 0, count: count)
        var multipliers = [Double](repeating: 0, count: max(1, rowCount))
        var controls = DAQPSettings()
        qp_daqp_default_settings(&controls)
        controls.primal_tol = 1e-8
        controls.iter_limit = settings.maximumIterations
        var result = QPDAGuardResult()
        var statistics = QPDAGuardStats()
        try Task.checkCancellation()
        let remainingSeconds = settings.timeLimitSeconds - elapsedSeconds()
        guard remainingSeconds > 0 else { return .failure(.deadlineExceeded) }
        controls.time_limit = remainingSeconds
        scaledMatrix.withUnsafeBufferPointer { hp in
            scaledGradient.withUnsafeBufferPointer { fp in
                coefficients.withUnsafeBufferPointer { ap in
                    lower.withUnsafeBufferPointer { lp in
                        upper.withUnsafeBufferPointer { up in
                            sense.withUnsafeMutableBufferPointer { sp in
                                values.withUnsafeMutableBufferPointer { xp in
                                    multipliers.withUnsafeMutableBufferPointer { yp in
                                        var problem = DAQPProblem()
                                        problem.n = Int32(count)
                                        problem.m = Int32(rowCount)
                                        problem.H = hp.baseAddress
                                        problem.f = fp.baseAddress
                                        problem.A = ap.baseAddress
                                        problem.blower = lp.baseAddress
                                        problem.bupper = up.baseAddress
                                        problem.sense = sp.baseAddress
                                        result.x = xp.baseAddress
                                        result.lam = yp.baseAddress
                                        _ = qp_daqp_guard_solve(&result, &problem, &controls,
                                            settings.memoryLimitBytes, settings.allocationFailureAt, &statistics)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        // Cancellation during C cannot interrupt it; the returned iterate is discarded here.
        try Task.checkCancellation()
        guard statistics.error == 0, statistics.live_allocations_after_cleanup == 0 else {
            if statistics.error == 1 { return .failure(.invalidInput) }
            return .failure(statistics.failure_kind == 2 ? .resourceLimit : .allocationFailure)
        }
        guard result.exitflag == 1 else { return .failure(.libraryStatus(Int(result.exitflag))) }
        guard elapsedSeconds() <= settings.timeLimitSeconds else { return .failure(.deadlineExceeded) }
        values = zip(values, scale).map(*)
        guard values.allSatisfy(\.isFinite), multipliers.allSatisfy(\.isFinite),
              result.fval.isFinite, result.setup_time.isFinite, result.solve_time.isFinite else {
            return .failure(.nonfiniteResult)
        }
        multipliers = Array(multipliers.prefix(rowCount))
        var primal = 0.0, stationarity = 0.0, complementarity = 0.0
        var dualGradient = gradient
        var dualScales = gradient.map { 1 + abs($0) }
        var originalObjective = 0.0
        for i in 0..<count {
            var hessianProduct = 0.0
            for j in 0..<count {
                let term = matrix[i * count + j] * values[j]
                dualGradient[i] += term
                dualScales[i] += abs(term)
                hessianProduct += term
            }
            originalObjective += values[i] * (0.5 * hessianProduct + gradient[i])
        }
        guard originalObjective.isFinite else { return .failure(.nonfiniteResult) }
        for (index, row) in constraints.enumerated() {
            var actual = 0.0, absoluteProducts = 0.0
            for j in 0..<count {
                let term = row.coefficients[j] * values[j]
                actual += term
                absoluteProducts += abs(term)
                let dualTerm = row.coefficients[j] * multipliers[index]
                dualGradient[j] += dualTerm
                dualScales[j] += abs(dualTerm)
            }
            guard actual.isFinite, absoluteProducts.isFinite else { return .failure(.nonfiniteResult) }
            let error = primalBackwardError(actual: actual, absoluteProducts: absoluteProducts,
                lower: row.lower, upper: row.upper)
            guard error.isFinite else { return .failure(.nonfiniteResult) }
            primal = max(primal, error)
            if row.lower != row.upper, multipliers[index] != 0 {
                let bound = multipliers[index] > 0 ? row.upper : row.lower
                let gap = actual - bound
                let product = abs(multipliers[index] * gap)
                let scale = max(1, abs(multipliers[index])) * max(1, max(abs(bound), absoluteProducts))
                guard product.isFinite, scale.isFinite else { return .failure(.nonfiniteResult) }
                complementarity = max(complementarity, product / scale)
            }
        }
        for i in 0..<count {
            guard dualGradient[i].isFinite, dualScales[i].isFinite else { return .failure(.nonfiniteResult) }
            stationarity = max(stationarity, abs(dualGradient[i]) / dualScales[i])
        }
        // These bounds certify a numerical linear solve, never a physical candidate.
        // The PSD/LP path uses upstream proximal iterations; the positive definite
        // fixed-progress QP is separately checked against its original matrix.
        guard primal <= primalBackwardErrorLimit, stationarity <= 1e-6, complementarity <= 1e-8 else {
            return .failure(.unverifiedResult("primal=\(primal), stationarity=\(stationarity), complementarity=\(complementarity)"))
        }
        try Task.checkCancellation()
        guard elapsedSeconds() <= settings.timeLimitSeconds else { return .failure(.deadlineExceeded) }
        return .success(.init(values: values, multipliers: multipliers, iterations: Int(result.iter),
            maximumPrimalBackwardError: primal, maximumStationarityBackwardError: stationarity,
            maximumComplementarityBackwardError: complementarity, peakOwnedBytes: statistics.peak_owned_bytes))
    }
}
