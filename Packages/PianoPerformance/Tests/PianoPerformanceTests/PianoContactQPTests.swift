import Foundation
import Testing
@testable import PianoPerformance

private typealias ContactQP = PianoContactQP

@Test
func contactQPChecksCoupledSolutionAgainstOriginalUnits() throws {
    // min 0.5*(x*x+y*y), x+y >= 1, x >= 0, y >= 0.
    let answer = try ContactQP.solve(matrix: [1, 0, 0, 1], gradient: [0, 0], constraints: [
        .init(coefficients: [1, 1], lower: 1, upper: 10),
        .init(coefficients: [1, 0], lower: 0, upper: 10),
        .init(coefficients: [0, 1], lower: 0, upper: 10)
    ])
    guard case .success(let result) = answer else { Issue.record("The independently soluble coupled QP failed: \(answer)"); return }
    #expect(abs(result.values[0] - 0.5) < 1e-10)
    #expect(abs(result.values[1] - 0.5) < 1e-10)
    #expect(result.maximumPrimalBackwardError <= 1e-8)
    #expect(result.maximumStationarityBackwardError <= 1e-6)
    #expect(result.maximumComplementarityBackwardError <= 1e-8)
    #expect(result.peakOwnedBytes > 0)
}

@Test
func contactQPHandlesFixedCoordinatesRedundancyAndLinearProgress() throws {
    let fixed = try ContactQP.solve(matrix: [1, 0, 0, 1], gradient: [-5, 2], constraints: [
        .init(coefficients: [1, 0], lower: 0.25, upper: 0.25),
        .init(coefficients: [2, 0], lower: 0.5, upper: 0.5),
        .init(coefficients: [0, 1], lower: -1, upper: 1)
    ])
    guard case .success(let fixedResult) = fixed else { Issue.record("Fixed-coordinate QP failed: \(fixed)"); return }
    #expect(abs(fixedResult.values[0] - 0.25) < 1e-10)
    #expect(abs(fixedResult.values[1] + 1) < 1e-10)
    let linear = try ContactQP.solve(matrix: [0], gradient: [-1], constraints: [
        .init(coefficients: [1], lower: 0, upper: 1)
    ])
    guard case .success(let linearResult) = linear else { Issue.record("Linear progress solve failed: \(linear)"); return }
    #expect(abs(linearResult.values[0] - 1) < 1e-8)
}

@Test
func contactQPRejectsNominalOptimalWithOverflowOrNonfiniteOutput() throws {
    let falseFinite = try ContactQP.solve(matrix: [1], gradient: [0], constraints: [
        .init(coefficients: [Double.greatestFiniteMagnitude],
            lower: Double.greatestFiniteMagnitude, upper: Double.greatestFiniteMagnitude)
    ])
    guard case .failure = falseFinite else {
        Issue.record("Library success cannot certify the original DBL_MAX equality"); return
    }
    let infiniteObjective = try ContactQP.solve(matrix: [1],
        gradient: [Double.greatestFiniteMagnitude], constraints: [])
    guard case .failure = infiniteObjective else {
        Issue.record("A finite iterate with an infinite objective must be rejected"); return
    }
    let nonfinite = try ContactQP.solve(matrix: [Double.leastNormalMagnitude],
        gradient: [Double.greatestFiniteMagnitude], constraints: [])
    guard case .failure = nonfinite else { Issue.record("An infinite iterate must never escape the adapter"); return }
}

@Test
func contactQPRejectsInvalidShapesValuesAndBoundsBeforeCallingC() throws {
    let cases: [([Double], [Double], [ContactQP.Constraint])] = [
        ([], [0], []),
        ([1], [.nan], []),
        ([.infinity], [0], []),
        ([1, 2, 0, 1], [0, 0], []),
        ([1], [0], [.init(coefficients: [], lower: 0, upper: 1)]),
        ([1], [0], [.init(coefficients: [.nan], lower: 0, upper: 1)]),
        ([1], [0], [.init(coefficients: [1], lower: 1, upper: 0)]),
        ([1], [0], [.init(coefficients: [1], lower: -.infinity, upper: 0)])
    ]
    for (matrix, gradient, rows) in cases {
        let answer = try ContactQP.solve(matrix: matrix, gradient: gradient, constraints: rows)
        guard case .failure(.invalidInput) = answer else { Issue.record("Invalid QP accepted: \(answer)"); continue }
    }
    var settings = ContactQP.Settings()
    settings.maximumIterations = 0
    let answer = try ContactQP.solve(matrix: [1], gradient: [0], constraints: [], settings: settings)
    guard case .failure(.invalidInput) = answer else { Issue.record("Invalid settings accepted"); return }
}

@Test
func contactQPReportsInfeasibleAndNonconvexWithoutExposingIterates() throws {
    let impossible = try ContactQP.solve(matrix: [1], gradient: [0], constraints: [
        .init(coefficients: [1], lower: 1, upper: 2),
        .init(coefficients: [1], lower: -2, upper: 0)
    ])
    guard case .failure(.libraryStatus(-1)) = impossible else {
        Issue.record("Contradictory hard rows must report infeasible: \(impossible)"); return
    }
    let nonconvex = try ContactQP.solve(matrix: [-1], gradient: [0], constraints: [])
    guard case .failure = nonconvex else { Issue.record("Nonconvex input exposed an unchecked iterate"); return }
}

@Test
func contactQPResourceAndAllocationFailuresRecoverForTheNextCall() throws {
    for settings in [
        ContactQP.Settings(memoryLimitBytes: 1),
        ContactQP.Settings(allocationFailureAt: 1)
    ] {
        let failed = try ContactQP.solve(matrix: [1], gradient: [-2], constraints: [
            .init(coefficients: [1], lower: -1, upper: 1)
        ], settings: settings)
        guard case .failure = failed else { Issue.record("Injected resource failure exposed a candidate"); continue }
        let recovered = try ContactQP.solve(matrix: [1], gradient: [-2], constraints: [
            .init(coefficients: [1], lower: -1, upper: 1)
        ])
        guard case .success(let result) = recovered else { Issue.record("Next solve did not recover"); continue }
        #expect(abs(result.values[0] - 1) < 1e-10)
    }
    let tooMany = try ContactQP.solve(matrix: Array(repeating: 0, count: 129 * 129),
        gradient: Array(repeating: 0, count: 129), constraints: [])
    guard case .failure(.resourceLimit) = tooMany else { Issue.record("Explicit variable capacity ignored"); return }
    let tooManyRows = try ContactQP.solve(matrix: [1], gradient: [0], constraints:
        Array(repeating: .init(coefficients: [1], lower: -1, upper: 1), count: 8_193))
    guard case .failure(.resourceLimit) = tooManyRows else { Issue.record("Explicit row capacity was truncated"); return }
}

@Test
func contactQPVariableEquilibrationPreservesOriginalSolutionAndTinyFiniteHessian() throws {
    let illConditioned = try ContactQP.solve(matrix: [0.001, 0, 0, 1e9], gradient: [-0.002, -3e9], constraints: [
        .init(coefficients: [1, 1], lower: 5, upper: 10)
    ])
    guard case .success(let result) = illConditioned else { Issue.record("Equivalent variable scaling failed: \(illConditioned)"); return }
    #expect(abs(result.values[0] - 2) < 1e-8)
    #expect(abs(result.values[1] - 3) < 1e-8)
    let tiny = try ContactQP.solve(matrix: [1e-320], gradient: [-1e-320], constraints: [])
    guard case .success(let result) = tiny else { Issue.record("Intermediate scale multiplication overflowed a finite QP: \(tiny)"); return }
    #expect(abs(result.values[0] - 1) < 1e-8)
}

@Test
func contactQPIterationAndDeadlineStatusesNeverExposePartialIterates() throws {
    let rows: [ContactQP.Constraint] = [
        .init(coefficients: [1, 2], lower: -1000, upper: 0.7),
        .init(coefficients: [-1, 1], lower: -1000, upper: 0.5),
        .init(coefficients: [3, -1], lower: -1000, upper: 1)
    ]
    let limited = try ContactQP.solve(matrix: [4, 1, 1, 2], gradient: [-1, -1], constraints: rows,
        settings: .init(maximumIterations: 1))
    guard case .failure(.libraryStatus(-4)) = limited else {
        Issue.record("Iteration-limited library status exposed a candidate: \(limited)"); return
    }
    let expired = try ContactQP.solve(matrix: [4, 1, 1, 2], gradient: [-1, -1], constraints: rows,
        settings: .init(timeLimitSeconds: 1e-300))
    guard case .failure(.deadlineExceeded) = expired else {
        Issue.record("Expired adapter budget exposed a candidate: \(expired)"); return
    }
}

@Test
func contactQPCancellationIsOwnedByTheAdapter() async throws {
    let ready = AsyncStream<Void>.makeStream()
    let gate = AsyncStream<Void>.makeStream()
    let task = Task {
        ready.continuation.yield()
        ready.continuation.finish()
        for await _ in gate.stream { break }
        return try ContactQP.solve(matrix: [1], gradient: [0], constraints: [])
    }
    for await _ in ready.stream { break }
    task.cancel()
    gate.continuation.yield()
    gate.continuation.finish()
    do {
        _ = try await task.value
        Issue.record("A pre-cancelled invocation returned an iterate")
    } catch is CancellationError {
        // The function itself checks cancellation; the caller supplies no pre/post check.
    }
}

@Test
func contactQPIndependentConcurrentCallsKeepTheirOwnWorkspace() async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
        for index in 0..<32 {
            group.addTask {
                let target = Double(index + 1) / 100
                let answer = try ContactQP.solve(matrix: [1], gradient: [-target], constraints: [
                    .init(coefficients: [1], lower: 0, upper: 1)
                ])
                guard case .success(let result) = answer else { Issue.record("Independent QP failed"); return }
                #expect(abs(result.values[0] - target) < 1e-10)
            }
        }
        try await group.waitForAll()
    }
}
