import Testing
import simd
@testable import PianoPerformance

private enum RepeatedPhysicalRowFixture {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    typealias G = PianoContactGeometry

    struct Fixture {
        let kinematics: K
        let geometry: S.ClearanceGeometry
        let target: S.PointTarget
        let surface: G.ClosedSurface
    }

    static func make(repetitions: Int) throws -> Fixture {
        let identity = simd_quatd(angle: 0, axis: [0, 0, 1])
        let kinematics = try K(joints: [
            .init(parent: nil, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1))
        ], rotations: [
            .init(joint: 1, axis: [0, 0, 1], range: -0.9...0.9),
            .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5)
        ])
        let target = K.MaterialPoint(influences: [.init(joint: 1, localPosition: [0, 0.02, 0, 1], weight: 1)])
        let clearance = K.MaterialPoint(influences: [
            .init(joint: 1, localPosition: [0, 0.04, 0, 1], weight: 0.5),
            .init(joint: 2, localPosition: [0.04, 0, 0, 1], weight: 0.5)
        ])
        let top = 0.02 - S.minimumSearchClearanceMeters - 1e-9
        let vertices: [SIMD3<Double>] = [
            [-0.1, -0.1, -0.1], [0.1, -0.1, -0.1], [0.1, -0.1, 0.1], [-0.1, -0.1, 0.1],
            [-0.1, top, -0.1], [0.1, top, -0.1], [0.1, top, 0.1], [-0.1, top, 0.1]
        ]
        let indices = [[0,1,2], [0,2,3], [4,7,6], [4,6,5], [0,4,5], [0,5,1],
                       [3,2,6], [3,6,7], [0,3,7], [0,7,4], [1,5,6], [1,6,2]]
        let surface = try G.ClosedSurface(triangles: indices.map {
            .init(vertices[$0[0]], vertices[$0[1]], vertices[$0[2]])
        })
        return .init(kinematics: kinematics,
            geometry: .init(points: Array(repeating: clearance, count: repetitions) + [target],
                groups: [.init(pointIndices: Array(0..<repetitions), surfaceIndex: 0)], surfaces: [surface]),
            target: .init(point: target, target: [-0.001, 0.019975, 0]), surface: surface)
    }
}

@Test
func duplicateQPConstraintsPreserveEveryMaterialAcrossPhysicalPreferenceAndSOC() throws {
    typealias S = PianoHandContactSolver
    let repeated = try RepeatedPhysicalRowFixture.make(repetitions: 8_192)
    let initialTarget = try repeated.kinematics.positions(values: [0, 0], points: [repeated.target.point])[0]
    let initialTargetDistance = simd_distance(initialTarget, repeated.target.target)
    let result = try S.solve(kinematics: repeated.kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: repeated.geometry, pointTargets: [repeated.target], maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(result.steps.count == 1)
    #expect(step.sharedBacktrackingTrials <= 16)
    #expect(step.constraintSteps.contains {
        $0.physicalRowCount > 8_192 && $0.phaseOneIterations > 0 &&
            $0.preferenceIterations > 0 && $0.physicalProgress > 0
    })
    #expect(step.constraintCorrections.contains { $0.physicalRowCount > 8_192 })
    // Every distinct material keeps its original nonlinear residual weight. More copies can
    // change the line search, so a single-material endpoint is not an equivalence oracle.
    #expect(result.maximumPointTargetDistanceMeters < initialTargetDistance)
    #expect(step.objectiveAfter < step.objectiveBefore)
    let before = try repeated.kinematics.positions(values: [0, 0], points: repeated.geometry.points)
    let after = try repeated.kinematics.positions(values: result.values, points: repeated.geometry.points)
    #expect(before.count == 8_193 && after.count == before.count)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= S.maximumMaterialStepMeters })
    for point in after.dropLast() {
        #expect(try repeated.surface.signedDistance(to: point).signedDistanceMeters >= S.minimumSearchClearanceMeters)
    }
    #expect(result.values.indices.allSatisfy {
        repeated.kinematics.rotations[$0].range.contains(result.values[$0]) &&
            abs(result.values[$0]) <= S.maximumAngularStepRadians
    })
}

@Test
func duplicatePhysicalViolationsKeepTheirOriginalLeastSquaresWeights() throws {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    let identity = simd_quatd(angle: 0, axis: [0, 0, 1])
    let kinematics = try K(joints: [
        .init(parent: nil, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
        .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1))
    ], rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.1...0.1)])
    let point = K.MaterialPoint(influences: [.init(joint: 1, localPosition: [0, 1, 0, 1], weight: 1)])
    let surface = try RepeatedPhysicalRowFixture.make(repetitions: 1).surface
    let geometry = S.ClearanceGeometry(points: [point],
        groups: [.init(pointIndices: [0], surfaceIndex: 0)], surfaces: [surface])
    var directions: [Double] = []
    for repetitions in [1, 4] {
        let targets = Array(repeating: S.PointTarget(point: point, target: [-0.001, 1, 0]), count: repetitions)
            + [S.PointTarget(point: point, target: [-0.002, 1, 0])]
        let result = try S.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 1)
        let step = try #require(result.steps.first)
        let constraintStep = try #require(step.constraintSteps.first)
        // At q = 0, all target constraint gradients and bounds are identical.
        // Their positive residuals differ, so the original objective must retain every copy.
        let desired = (Double(repetitions) * 0.0006 + 0.0016) / Double(repetitions + 1)
        let expected = desired / 1.001
        #expect(constraintStep.physicalRowCount == repetitions + 1)
        #expect(constraintStep.phaseOneIterations > 0 && constraintStep.preferenceIterations > 0)
        #expect(abs(step.quadraticStep[0] - expected) <= 1e-10)
        // The accepted nonlinear step may additionally use the existing line search or SOC.
        #expect(result.values.count == 1 && result.values[0].isFinite)
        #expect(step.sharedBacktrackingTrials <= 16)
        #expect(result.maximumPointTargetDistanceMeters < 0.002)
        let moved = try kinematics.positions(values: result.values, points: [point])[0]
        #expect(simd_distance(moved, [0, 1, 0]) <= S.maximumMaterialStepMeters)
        directions.append(step.quadraticStep[0])
    }
    #expect(directions[0] - directions[1] > 0.0002)
}
