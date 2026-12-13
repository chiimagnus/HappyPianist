import Testing
import simd
@testable import PianoPerformance

private enum MaterialBacktrackingFixture {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver

    struct Fixture: Sendable {
        let kinematics: K
        let geometry: S.ClearanceGeometry
        let targets: [S.PointTarget]
        let surface: PianoHandSurfaceConstraints
    }

    static func make(sign: Double, curvature: Double, origin: Double = 0.1) throws -> Fixture {
        let identity = simd_quatd(angle: 0, axis: [0, 0, 1])
        let kinematics = try K(joints: [
            .init(parent: nil, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: [0, 0, 0.2], rotation: identity, scale: SIMD3(repeating: 1))
        ], rotations: [
            .init(joint: 1, axis: [0, 0, 1], range: -0.5...0.5),
            .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5)
        ], cmcDrivers: [.init(joint: 1, restLocalRotation: identity, side: .right)])
        func point(_ p: SIMD3<Double>, joint: Int) -> K.MaterialPoint {
            .init(influences: [.init(joint: joint, localPosition: SIMD4(p, 1), weight: 1)])
        }
        // Exact polynomial displacement 0.04 q + curvature q² from a root-bound material.
        // Its current linear support cannot predict the quadratic term.
        let controls = [-0.032 + 0.64 * curvature, -0.64 * curvature, 0.032 + 0.64 * curvature]
        let offsets = (0..<27).map { SIMD4<Double>(controls[$0 % 3], 0, 0, 0) }
        func watched(_ p: SIMD3<Double>) -> K.MaterialPoint {
            .init(influences: [.init(joint: 0, localPosition: SIMD4(p, 1), weight: 1)],
                  cmcCorrection: .init(driver: 0, influenceOffsets: [offsets]))
        }
        let left = point([0, 0.02, 0], joint: 1)
        let right = point([0, 0.02, 0], joint: 2)
        let points = [left, watched([origin, 0.01, 0]), watched([origin, 0.011, 0]),
                      watched([origin, 0.01, 0.001]), right]
        let desired = try kinematics.positions(values: [sign * 0.2, 0.04], points: [left, right])
        let geometry = S.ClearanceGeometry(points: points, groups: [], surfaces: [])
        let surface = try PianoHandSurfaceConstraints(
            pointIndices: Array(points.indices), triangles: [[1, 2, 3]],
            materialVertexIDs: Array(points.indices), parts: [.init(id: "moving-material", triangles: 0..<1)], keys: [],
            nativeVertices: { values in
                try kinematics.positions(values: values, points: points).map(SIMD3<Float>.init)
            })
        return .init(kinematics: kinematics, geometry: geometry,
            targets: [.init(point: left, target: desired[0]), .init(point: right, target: desired[1])],
            surface: surface)
    }

    static func assertGates(_ f: Fixture, _ result: S.Result) throws -> Double {
        let before = try f.kinematics.positions(values: [0, 0], points: f.geometry.points)
        let after = try f.kinematics.positions(values: result.values, points: f.geometry.points)
        let maximum = zip(before, after).map { simd_distance($0, $1) }.max() ?? 0
        #expect(maximum <= S.maximumMaterialStepMeters)
        #expect(result.values.indices.allSatisfy {
            f.kinematics.rotations[$0].range.contains(result.values[$0])
                && abs(result.values[$0]) <= S.maximumAngularStepRadians
        })
        #expect(try f.kinematics.cmcDomainViolations(values: result.values).isEmpty)
        let initial = try f.surface.review(values: [0, 0])
        let final = try f.surface.review(values: result.values, previous: initial)
        #expect(final.trace.clear)
        #expect(result.steps.count == 1)
        #expect(result.steps[0].sharedBacktrackingTrials <= 16)
        return maximum
    }
}

@Test(arguments: [-1.0, 1.0])
private func materialBacktrackingUsesMeasuredCurvatureWithoutLosingTheIndependentBlock(_ sign: Double) throws {
    typealias S = PianoHandContactSolver
    let f = try MaterialBacktrackingFixture.make(sign: sign, curvature: sign * 0.02)
    let result = try S.solve(kinematics: f.kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: f.geometry, pointTargets: f.targets, maximumIterations: 1, surfaceConstraints: f.surface)
    let maximum = try MaterialBacktrackingFixture.assertGates(f, result)
    #expect(maximum > 0.0017)
    #expect(result.constraintTrials.contains { !$0.rejectedMaterialDistances.isEmpty })
    #expect(result.surfaceReview?.clear == true)
    let independent = try S.solve(kinematics: f.kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: f.geometry, pointTargets: [f.targets[1]], maximumIterations: 1, surfaceConstraints: f.surface)
    #expect(result.values[1] == independent.values[1])
    #expect(result.values[1] != 0)
    #expect(result.steps[0].blocks.map(\.parameterIndices) == [[0], [1]])
    #expect(result.constraintTrials.count <= 16)
}

@Test
private func materialBacktrackingUsesActualFloatMaterialFailure() throws {
    typealias S = PianoHandContactSolver
    // A large finite world coordinate makes Float rounding independently reject an otherwise legal Double step.
    let f = try MaterialBacktrackingFixture.make(sign: 1, curvature: 0, origin: 1000)
    let result = try S.solve(kinematics: f.kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: f.geometry, pointTargets: f.targets, maximumIterations: 1, surfaceConstraints: f.surface)
    let maximum = try MaterialBacktrackingFixture.assertGates(f, result)
    let rejected = try #require(result.constraintTrials.first {
        $0.rejectedMaterialIndices.isEmpty && $0.surfaceReview?.materialStepViolations.isEmpty == false
    })
    let distance = try #require(rejected.surfaceReview?.maximumMaterialStep?.distanceMeters)
    #expect(distance > S.maximumMaterialStepMeters)
    let endpoint = try #require(rejected.evaluatedValues)
    let initial = try f.surface.review(values: [0, 0])
    let ratioOnly = try f.surface.review(
        values: [endpoint[0] * S.maximumMaterialStepMeters / distance, endpoint[1]], previous: initial)
    #expect(!ratioOnly.trace.materialStepViolations.isEmpty)
    #expect(maximum > 0.0017)
    #expect(result.surfaceReview?.clear == true)
}

@Test(arguments: [-1.0, 1.0])
private func preparationMaterialBacktrackingRechecksAnUnsafeProportionalEstimate(_ sign: Double) throws {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    let kinematics = try K(joints: [
        .init(parent: nil, translation: .zero, rotation: .init(angle: 0, axis: [0, 0, 1]), scale: [1, 1, 1])
    ], rotations: [.init(joint: 0, axis: [0, 0, 1], range: -0.5...0.5)])
    let point = K.MaterialPoint(influences: [.init(joint: 0, localPosition: [0, 0.04, 0, 1], weight: 1)])
    let start = try kinematics.positions(values: [0], points: [point])[0]
    let target = try kinematics.positions(values: [sign * 0.15], points: [point])[0]
    let result = try S.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
        pointTargets: [.init(point: point, target: target)], maximumIterations: 1)
    let step = try #require(result.steps.first)
    let firstFraction = min(2, S.maximumAngularStepRadians / abs(step.quadraticStep[0]))
    let first = try kinematics.positions(values: [firstFraction * step.quadraticStep[0]], points: [point])[0]
    let estimatedFraction = firstFraction * S.maximumMaterialStepMeters / simd_distance(first, start)
    let estimated = try kinematics.positions(values: [estimatedFraction * step.quadraticStep[0]], points: [point])[0]
    #expect(simd_distance(estimated, start) > S.maximumMaterialStepMeters)
    let final = try kinematics.positions(values: result.values, points: [point])[0]
    let moved = simd_distance(final, start)
    #expect(moved > 0.0017)
    #expect(moved <= S.maximumMaterialStepMeters)
    #expect(step.materialStepRejections >= 2)
    #expect(step.sharedBacktrackingTrials <= 16)
    #expect(step.objectiveAfter < step.objectiveBefore)
    #expect(result.values[0] != estimatedFraction * step.quadraticStep[0])
    #expect(result.constraintTrials.isEmpty)
}

@Test
private func materialBacktrackingCountsFloatOnlyVetoesOncePerTrialAndBlock() throws {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    let f = try MaterialBacktrackingFixture.make(sign: 1, curvature: 0, origin: 1000)
    let rotations = f.kinematics.rotations.enumerated().map { index, value in
        K.Rotation(joint: value.joint, axis: value.axis, range: index == 0 ? -0.05...0.05 : value.range)
    }
    let bounded = try K(joints: f.kinematics.joints, rotations: rotations, cmcDrivers: f.kinematics.cmcDrivers)
    // The Float vertex order deliberately differs from ClearanceGeometry.points.
    // Two target rows precede clearance points inside the solver; neither index space may leak into the trace.
    let order = [4, 0, 3, 1, 2]
    let model = try PianoHandSurfaceConstraints(pointIndices: order, triangles: [[3, 4, 2]],
        materialVertexIDs: order, parts: [.init(id: "permuted-materials", triangles: 0..<1)], keys: []) { values in
            let p = try f.kinematics.positions(values: values, points: f.geometry.points)
            return order.map { SIMD3<Float>(p[$0]) }
        }
    let result = try S.solve(kinematics: bounded, initial: [0, 0], contacts: [],
        clearanceGeometry: f.geometry, pointTargets: f.targets, maximumIterations: 1, surfaceConstraints: model)
    let step = try #require(result.steps.first)
    #expect(result.constraintTrials.allSatisfy { $0.rejectedMaterialIndices.isEmpty })
    let failures = result.constraintTrials.compactMap(\.surfaceReview).filter { !$0.materialStepViolations.isEmpty }
    #expect(!failures.isEmpty)
    #expect(failures.allSatisfy { $0.materialStepViolations.count == 3 })
    #expect(step.materialStepRejections == failures.count)
    #expect(step.blocks[0].materialStepRejections == failures.count)
    #expect(step.blocks[1].materialStepRejections == 0)
    let allFailures = failures.flatMap(\.materialStepViolations)
    let maximum = try #require(allFailures.map(\.distanceMeters).max())
    let strongest = try #require(allFailures.first { $0.distanceMeters == maximum })
    #expect(step.maximumRejectedMaterialStepMeters == maximum)
    #expect(step.blocks[0].maximumRejectedMaterialStepMeters == maximum)
    #expect(step.maximumRejectedMaterialPointIndex == order[strongest.vertex])
    #expect(step.blocks[0].maximumRejectedMaterialPointIndex == order[strongest.vertex])
    #expect(result.values.indices.allSatisfy { bounded.rotations[$0].range.contains(result.values[$0]) })
    _ = try MaterialBacktrackingFixture.assertGates(f, result)
}

@Test
private func materialBacktrackingPropagatesCancellationFromTheActualFloatRecheck() async throws {
    typealias S = PianoHandContactSolver
    let f = try MaterialBacktrackingFixture.make(sign: 1, curvature: 0.02)
    let surface = try PianoHandSurfaceConstraints(
        pointIndices: f.surface.pointIndices, triangles: f.surface.triangles,
        materialVertexIDs: f.surface.materialVertexIDs, parts: f.surface.parts, keys: []) { values in
            if values[0] != 0 { withUnsafeCurrentTask { $0?.cancel() } }
            return try f.kinematics.positions(values: values, points: f.geometry.points).map(SIMD3<Float>.init)
        }
    let task = Task {
        try S.solve(kinematics: f.kinematics, initial: [0, 0], contacts: [],
            clearanceGeometry: f.geometry, pointTargets: f.targets, maximumIterations: 1, surfaceConstraints: surface)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test(arguments: [Double(0.002).nextDown, 0.002, Double(0.002).nextUp, 1e-12])
private func materialBacktrackingKeepsExactBoundaryAndSmallFiniteInputs(_ distance: Double) throws {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    let identity = simd_quatd(angle: 0, axis: [1, 0, 0])
    let kinematics = try K(joints: [
        .init(parent: nil, translation: .zero, rotation: identity, scale: [1, 1, 1]),
        .init(parent: 0, translation: .zero, rotation: identity, scale: [1, 1, 1])
    ], rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.5...0.5)],
       cmcDrivers: [.init(joint: 1, restLocalRotation: identity, side: .right)])
    let offsets = (0..<27).map { SIMD4<Double>(0.8 * Double($0 % 3 - 1), 0, 0, 0) }
    let point = K.MaterialPoint(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: 1)],
        cmcCorrection: .init(driver: 0, influenceOffsets: [offsets]))
    let result = try S.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
        pointTargets: [.init(point: point, target: [distance, 0, 0])], maximumIterations: 1)
    let p = try kinematics.positions(values: result.values, points: [point])[0]
    #expect(p.x.isFinite)
    #expect(simd_length(p) <= S.maximumMaterialStepMeters)
    #expect(result.steps.allSatisfy { $0.sharedBacktrackingTrials <= 16 })
    #expect(result.values.allSatisfy { abs($0) <= S.maximumAngularStepRadians })
    if distance == 1e-12 {
        #expect(result.steps.isEmpty)
        #expect(result.termination == .residualThresholdsReached)
    }
}
