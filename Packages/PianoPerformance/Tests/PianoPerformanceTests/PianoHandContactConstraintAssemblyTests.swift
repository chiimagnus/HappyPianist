import Foundation
import Testing
@testable import PianoPerformance

private typealias AssemblyQP = PianoContactQP
private typealias AssemblySolver = PianoHandContactSolver

@Test
func qpAssemblyPreservesFirstExactRowAndEveryDistinctBound() throws {
    let first = AssemblyQP.Constraint(coefficients: [-0.0, 1], lower: -2, upper: 3)
    let inputs = [
        first,
        .init(coefficients: [0, 1], lower: -2, upper: 3),
        .init(coefficients: [0, Double(1).nextUp], lower: -2, upper: 3),
        .init(coefficients: [0, 1], lower: Double(-2).nextUp, upper: 3),
        .init(coefficients: [0, 1], lower: -2, upper: Double(3).nextDown),
        .init(coefficients: [0, 0], lower: 0, upper: 1),
        .init(coefficients: [-0.0, 0], lower: -0.0, upper: 1),
        .init(coefficients: [0, 0], lower: 0, upper: 2),
        .init(coefficients: [0, 0], lower: -1, upper: -Double.leastNonzeroMagnitude),
        .init(coefficients: [0, 0], lower: Double.leastNonzeroMagnitude, upper: 1)
    ]
    let output = try AssemblySolver.assembledQPConstraints(inputs, variableCount: 2).get()
    #expect(output.count == 8)
    #expect(output[0].coefficients[0].bitPattern == first.coefficients[0].bitPattern)
    #expect(output.map(\.coefficients) == [inputs[0], inputs[2], inputs[3], inputs[4],
                                        inputs[5], inputs[7], inputs[8], inputs[9]].map(\.coefficients))
    #expect(output.map(\.lower) == [inputs[0], inputs[2], inputs[3], inputs[4],
                                  inputs[5], inputs[7], inputs[8], inputs[9]].map(\.lower))
    #expect(output.map(\.upper) == [inputs[0], inputs[2], inputs[3], inputs[4],
                                  inputs[5], inputs[7], inputs[8], inputs[9]].map(\.upper))
}

@Test
func qpAssemblyKeepsOriginalQuadraticObjectiveAndExpandableDualCertificate() throws {
    let first = AssemblyQP.Constraint(coefficients: [1, 1], lower: 1, upper: 10)
    let inputs = [first, first, .init(coefficients: [0, 0], lower: -1, upper: 1),
                  .init(coefficients: [1, 0], lower: 0, upper: 10),
                  .init(coefficients: [0, 1], lower: 0, upper: 10)]
    let matrix = [4.0, 1, 1, 2], gradient = [0.0, 0]
    let constraints = try AssemblySolver.assembledQPConstraints(inputs, variableCount: 2).get()
    let original = try AssemblyQP.solve(matrix: matrix, gradient: gradient, constraints: inputs).get()
    let compact = try AssemblyQP.solve(matrix: matrix, gradient: gradient, constraints: constraints).get()
    #expect(zip(original.values, compact.values).allSatisfy { abs($0 - $1) <= 1e-10 })
    #expect(compact.multipliers.count == constraints.count)
    var expanded = Array(repeating: 0.0, count: inputs.count)
    for (index, row) in constraints.enumerated() {
        let originalIndex = try #require(inputs.firstIndex {
            $0.coefficients == row.coefficients && $0.lower == row.lower && $0.upper == row.upper
        })
        expanded[originalIndex] = compact.multipliers[index]
    }
    var stationarity = gradient
    for i in 0..<2 {
        for j in 0..<2 { stationarity[i] += matrix[i * 2 + j] * compact.values[j] }
    }
    for (index, row) in inputs.enumerated() {
        var actual = 0.0, products = 0.0
        for axis in 0..<2 {
            let value = row.coefficients[axis] * compact.values[axis]
            actual += value
            products += abs(value)
            stationarity[axis] += row.coefficients[axis] * expanded[index]
        }
        #expect(AssemblyQP.primalBackwardError(actual: actual, absoluteProducts: products,
                                               lower: row.lower, upper: row.upper) <= 1e-8)
        if expanded[index] != 0 {
            let bound = expanded[index] > 0 ? row.upper : row.lower
            #expect(abs(expanded[index] * (actual - bound)) <= 1e-8)
        }
    }
    #expect(stationarity.allSatisfy { abs($0) <= 1e-6 })
}

@Test
func qpAssemblyPreservesContradictoryZeroRowsAndOriginalNumericalDecision() throws {
    for ceiling in [-Double.leastNonzeroMagnitude, -1.0] {
        let zero = AssemblyQP.Constraint(coefficients: [0], lower: -2, upper: ceiling)
        let inputs = [zero, zero, .init(coefficients: [1], lower: -1, upper: 1)]
        let rows = try AssemblySolver.assembledQPConstraints(inputs, variableCount: 1).get()
        #expect(rows.count == 2)
        #expect(rows[0].upper == ceiling)
        let original = try AssemblyQP.solve(matrix: [1], gradient: [0], constraints: inputs)
        let compact = try AssemblyQP.solve(matrix: [1], gradient: [0], constraints: rows)
        switch (original, compact) {
        case let (.success(a), .success(b)):
            #expect(a.values == b.values)
        case let (.failure(a), .failure(b)):
            #expect(a == b)
        default:
            Issue.record("Assembly changed the existing QP decision for a zero row: \(original), \(compact)")
        }
    }
}

@Test
func qpAssemblyRejectsInvalidRowsAndRetainsTheUniqueCapacityLimit() throws {
    let invalid: [AssemblyQP.Constraint] = [
        .init(coefficients: [], lower: 0, upper: 1),
        .init(coefficients: [.nan], lower: 0, upper: 1),
        .init(coefficients: [.infinity], lower: 0, upper: 1),
        .init(coefficients: [0], lower: -.infinity, upper: 1),
        .init(coefficients: [0], lower: 0, upper: .nan),
        .init(coefficients: [0], lower: 1, upper: 0)
    ]
    for row in invalid {
        guard case .failure(.invalidInput) = try AssemblySolver.assembledQPConstraints([row, row], variableCount: 1) else {
            Issue.record("Invalid rows must not disappear during assembly"); continue
        }
    }
    let repeated = Array(repeating: AssemblyQP.Constraint(coefficients: [1], lower: -1, upper: 1), count: 8_193)
    #expect(try AssemblySolver.assembledQPConstraints(repeated, variableCount: 1).get().count == 1)
    guard case .failure(.resourceLimit) = try AssemblyQP.solve(matrix: [1], gradient: [0], constraints: repeated) else {
        Issue.record("The primitive QP input contract was changed"); return
    }
    let unique = (0..<8_193).map { AssemblyQP.Constraint(coefficients: [1], lower: -1, upper: Double($0 + 1)) }
    #expect(try AssemblySolver.assembledQPConstraints(Array(unique.prefix(8_192)), variableCount: 1).get().count == 8_192)
    guard case .failure(.resourceLimit) = try AssemblySolver.assembledQPConstraints(unique, variableCount: 1) else {
        Issue.record("Distinct rows over the original capacity must fail closed"); return
    }
    let widest = AssemblyQP.Constraint(coefficients: Array(repeating: 0, count: 128), lower: -1, upper: 1)
    #expect(try AssemblySolver.assembledQPConstraints([widest], variableCount: 128).get().count == 1)
    guard case .failure(.resourceLimit) = try AssemblySolver.assembledQPConstraints([], variableCount: 129) else {
        Issue.record("The original variable capacity was changed"); return
    }
    guard case .failure(.invalidInput) = try AssemblySolver.assembledQPConstraints([], variableCount: 0) else {
        Issue.record("A zero-dimensional QP must remain invalid"); return
    }
}

@Test
func qpAssemblyDoesNotAlterQPAllocationIterationOrDeadlineBudgets() throws {
    let rows = try AssemblySolver.assembledQPConstraints([
        .init(coefficients: [1, 2], lower: -1000, upper: 0.7),
        .init(coefficients: [-1, 1], lower: -1000, upper: 0.5),
        .init(coefficients: [3, -1], lower: -1000, upper: 1)
    ], variableCount: 2).get()
    for settings in [
        AssemblyQP.Settings(maximumIterations: 1),
        AssemblyQP.Settings(timeLimitSeconds: 1e-300),
        AssemblyQP.Settings(memoryLimitBytes: 1),
        AssemblyQP.Settings(allocationFailureAt: 1)
    ] {
        guard case .failure = try AssemblyQP.solve(matrix: [4, 1, 1, 2], gradient: [-1, -1],
                                                    constraints: rows, settings: settings) else {
            Issue.record("Assembly must not turn a failed QP budget into a candidate"); continue
        }
    }
}

@Test
func qpAssemblyChecksCancellationBeforeReturningAnyRows() async throws {
    let ready = AsyncStream<Void>.makeStream(), gate = AsyncStream<Void>.makeStream()
    let task = Task {
        ready.continuation.yield()
        ready.continuation.finish()
        for await _ in gate.stream { break }
        return try AssemblySolver.assembledQPConstraints([
            .init(coefficients: [1], lower: -1, upper: 1)
        ], variableCount: 1)
    }
    for await _ in ready.stream { break }
    task.cancel()
    gate.continuation.yield()
    gate.continuation.finish()
    do {
        _ = try await task.value
        Issue.record("Pre-cancelled assembly returned rows")
    } catch is CancellationError {}
}
