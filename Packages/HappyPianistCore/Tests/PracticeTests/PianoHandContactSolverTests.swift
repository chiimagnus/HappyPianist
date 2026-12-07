import Foundation
import simd
import Testing
import Practice

private typealias ContactSolver = PianoHandContactSolver
private typealias ContactKinematics = PianoHandKinematics

@Test
func handContactSolverRecoversKnownReachableTwoJointFKFromDifferentInitialPoses() throws {
    let kinematics = try ContactKinematics(joints: [
        solverJoint(), solverJoint(parent: 0, translation: [0.1, 0, 0])
    ], rotations: [
        .init(joint: 0, axis: [0, 0, 1], range: -1.4...1.4),
        .init(joint: 1, axis: [0, 0, 1], range: -1.4...1.4)
    ])
    // ponytail: 解析平面二连杆给出独立目标，不能让被测 FK 同时充当目标真值。
    let first = SIMD3(0.1 * cos(0.35), 0.1 * sin(0.35), 0)
    let second = first + SIMD3(0.1 * cos(-0.2), 0.1 * sin(-0.2), 0)
    let targets: [ContactSolver.PointTarget] = [
        .init(point: solverPoint([0.1, 0, 0]), target: first),
        .init(point: solverPoint([0.1, 0, 0], joint: 1), target: second)
    ]
    for initial in [[-0.6, 0.5], [0.8, -0.8], [0.0, 0.0]] {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [], pointTargets: targets)
        #expect(result.termination == .residualThresholdsReached)
        #expect(result.maximumPointTargetDistanceMeters <= ContactSolver.contactDistanceScaleMeters)
        #expect(simd_length(result.evaluation.pointPositions[0] - first) <= ContactSolver.contactDistanceScaleMeters)
        #expect(simd_length(result.evaluation.pointPositions[1] - second) <= ContactSolver.contactDistanceScaleMeters)
        #expect(abs(result.values[0] - 0.35) < 0.015)
        #expect(abs(result.values[1] + 0.55) < 0.015)
        #expect(result.values.allSatisfy { $0.isFinite && (-1.4...1.4).contains($0) })
        #expect(result.objective.isFinite)
        #expect(result.minimumSearchMarginMeters == nil)
    }
}

@Test
func handContactSolverUsesActualMaterialTriangleAndFiniteCapFromDifferentInitialPoses() throws {
    let kinematics = try solverHinge()
    let cap = try solverCap()
    let contact = solverContact(center: [0.1, 0, 0], cap: cap)
    for initial in [-0.9, 0.5, 1.1] {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [initial], contacts: [contact])
        #expect(result.termination == .residualThresholdsReached)
        #expect(result.maximumContactDistanceMeters <= ContactSolver.contactDistanceScaleMeters)
        #expect(result.maximumNormalViolation == 0)
        let vertices = result.evaluation.pointPositions
        let point = (vertices[0] + vertices[1] + vertices[2]) / 3
        let actual = try cap.closestContact(to: point)
        #expect(abs(actual.distanceMeters - result.maximumContactDistanceMeters) < 1e-12)
        let normal = simd_normalize(simd_cross(vertices[1] - vertices[0], vertices[2] - vertices[0]))
        #expect(simd_dot(normal, actual.geometricNormal) <= ContactSolver.maximumNormalDot)
        #expect(normal.y <= ContactSolver.maximumNormalDot)
        #expect(result.values[0].isFinite)
    }
}

@Test
func handContactSolverDoesNotReplaceFiniteCapEdgeOrHoleWithAnInfinitePlane() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let edge = try solverCap(x: -0.01...0.01, z: -0.01...0.01)
    let hole = try solverRingCap()
    let fixtures: [(ContactSolver.Contact, Double)] = [
        (solverContact(center: [0.03, 0, 0], cap: edge), 0.02),
        (solverContact(center: [0.0101, 0, 0], cap: edge, size: 0.00005), 0.0001),
        (solverContact(center: .zero, cap: hole, size: 0.0005), 0.005),
        (solverContact(center: [0.0049, 0, 0], cap: hole, size: 0.00005), 0.0001)
    ]
    for (contact, expectedDistance) in fixtures {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [contact])
        #expect(result.termination == .noEffectiveStep)
        #expect(abs(result.maximumContactDistanceMeters - expectedDistance) < 1e-12)
        #expect(result.maximumNormalViolation == 0)
        #expect(result.objective.isFinite)
    }
    let throughHole = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearances: [.init(point: solverPoint([0, -0.01, 0]), cap: hole)])
    #expect(throughHole.termination == .residualThresholdsReached)
    let holeMargin = try #require(throughHole.minimumSearchMarginMeters)
    #expect(abs(holeMargin - 0.005) < 1e-12)
    #expect(throughHole.maximumClearanceDeficitMeters == 0)
}

@Test
func handContactSolverMovesAlongFiniteCapEdgeGradient() throws {
    let kinematics = try solverHinge(axis: [0, 1, 0], range: 0...1.2)
    let cap = try solverCap(x: -0.05...0.05, z: -0.2...0.2)
    for initial in [0.4, acos(0.501)] {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [initial],
            contacts: [solverContact(center: [0.1, 0, 0], cap: cap)])
        #expect(result.termination == .residualThresholdsReached)
        #expect(result.values[0] > initial)
        #expect(result.maximumContactDistanceMeters <= ContactSolver.contactDistanceScaleMeters)
        #expect(result.maximumNormalViolation == 0)
        let p = result.evaluation.pointPositions.reduce(SIMD3<Double>.zero, +) / 3
        #expect(try cap.projectedMargin(at: p).projectionInside)
    }
}

@Test
func handContactSolverDifferentiatesOriginalTriangleNormalAndCrossesItsFeasibleBoundary() throws {
    let kinematics = try solverHinge(axis: [1, 0, 0], range: 0...2.5)
    let downward = solverTriangle(center: .zero)
    let contact = ContactSolver.Contact(vertices: [downward[0], downward[2], downward[1]],
        barycentric: SIMD3(repeating: 1.0 / 3), cap: try solverCap())
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [1.2], contacts: [contact])
    #expect(result.termination == .residualThresholdsReached)
    #expect(result.maximumNormalViolation == 0)
    #expect(result.values[0] >= acos(ContactSolver.maximumNormalDot))
    #expect(result.maximumContactDistanceMeters < 1e-12)
    let vertices = result.evaluation.pointPositions
    let actual = simd_normalize(simd_cross(vertices[1] - vertices[0], vertices[2] - vertices[0]))
    #expect(actual.y <= ContactSolver.maximumNormalDot)
}

@Test
func handContactSolverRequiresWorldDownwardNormalAsWellAsCapOpposition() throws {
    let kinematics = try ContactKinematics(joints: [
        solverJoint(rotation: simd_quatd(angle: acos(0.1), axis: [1, 0, 0]))
    ], rotations: [])
    let slope = 1.2
    func onCap(_ x: Double, _ z: Double) -> SIMD3<Double> { [x, -tan(slope) * z, z] }
    let a = onCap(-0.2, -0.2), b = onCap(-0.2, 0.2)
    let c = onCap(0.2, 0.2), d = onCap(0.2, -0.2)
    let cap = try PianoContactGeometry.KeyCap(triangles: [.init(a, b, c), .init(a, c, d)])
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [],
        contacts: [solverContact(center: .zero, cap: cap)])
    let vertices = result.evaluation.pointPositions
    let actual = simd_normalize(simd_cross(vertices[1] - vertices[0], vertices[2] - vertices[0]))
    let capNormal = try cap.closestContact(to: .zero).geometricNormal
    #expect(simd_dot(actual, capNormal) < ContactSolver.maximumNormalDot)
    #expect(abs(actual.y + 0.1) < 1e-12)
    #expect(result.termination == .noEffectiveStep)
    #expect(abs(result.maximumNormalViolation - 0.1) < 1e-12)
}

@Test
func handContactSolverDeepPenetrationEscapesTowardCapTopRatherThanKeyBottom() throws {
    let kinematics = try solverHinge(range: -0.6...0.6)
    let cap = try solverCap()
    let initial = -0.3
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [initial], contacts: [],
        clearances: [.init(point: solverPoint([0.1, 0, 0]), cap: cap)])
    #expect(result.termination == .residualThresholdsReached)
    #expect(result.values[0] > initial)
    let point = result.evaluation.pointPositions[0]
    #expect(point.y >= ContactSolver.minimumSearchClearanceMeters)
    #expect(try cap.projectedMargin(at: point).projectionInside)
    let margin = try #require(result.minimumSearchMarginMeters)
    #expect(margin >= ContactSolver.minimumSearchClearanceMeters)
    #expect(result.maximumClearanceDeficitMeters == 0)
    #expect(result.objective.isFinite)
}

@Test
func handContactSolverDampingHandlesRedundantParametersAndReportsStationaryUnmetConstraints() throws {
    for count in [2, 3, 6] {
        let redundant = try ContactKinematics(joints: [solverJoint()], rotations: Array(
            repeating: .init(joint: 0, axis: [0, 0, 1], range: -1...1), count: count))
        for angle in [-0.4, 0.03, 0.4] {
            let target = SIMD3(0.1 * cos(angle), 0.1 * sin(angle), 0)
            let solved = try ContactSolver.solve(kinematics: redundant,
                initial: Array(repeating: 0, count: count), contacts: [],
                pointTargets: [.init(point: solverPoint([0.1, 0, 0]), target: target)])
            #expect(solved.termination == .residualThresholdsReached)
            #expect(solved.values.allSatisfy { $0.isFinite })
            #expect(solved.maximumPointTargetDistanceMeters <= ContactSolver.contactDistanceScaleMeters)
        }
    }

    let stationary = try ContactSolver.solve(kinematics: solverHinge(), initial: [0], contacts: [],
        pointTargets: [.init(point: solverPoint(.zero), target: [0, 0.01, 0])])
    #expect(stationary.termination == .noEffectiveStep)
    #expect(stationary.values == [0])
    #expect(abs(stationary.maximumPointTargetDistanceMeters - 0.01) < 1e-12)
    #expect(stationary.objective.isFinite)
}

@Test
func handContactSolverRespectsClosedBoundsAndDoesNotCallUnmetPoseSolved() throws {
    let target = ContactSolver.PointTarget(point: solverPoint([0.1, 0, 0]),
        target: [0.1 * cos(1.0), 0.1 * sin(1.0), 0])
    let bounded = try ContactSolver.solve(kinematics: solverHinge(range: 0...0.2), initial: [0],
        contacts: [], pointTargets: [target])
    #expect(bounded.termination == .noEffectiveStep)
    #expect(bounded.values == [0.2])
    #expect(bounded.maximumPointTargetDistanceMeters > ContactSolver.contactDistanceScaleMeters)
    #expect(bounded.objective.isFinite)
    let fixed = try ContactSolver.solve(kinematics: solverHinge(range: 0...0), initial: [0],
        contacts: [], pointTargets: [target])
    #expect(fixed.termination == .noEffectiveStep)
    #expect(fixed.values == [0])
    #expect(fixed.maximumPointTargetDistanceMeters > ContactSolver.contactDistanceScaleMeters)
}

@Test
func handContactSolverReportsIterationBudgetWithActualLastPose() throws {
    let kinematics = try solverHinge()
    let target = ContactSolver.PointTarget(point: solverPoint([0.1, 0, 0]),
        target: [0.1 * cos(1.0), 0.1 * sin(1.0), 0])
    let none = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        pointTargets: [target], maximumIterations: 0)
    #expect(none.termination == .iterationLimit)
    #expect(none.iterations == 0 && none.values == [0])
    let one = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        pointTargets: [target], maximumIterations: 1)
    #expect(one.termination == .iterationLimit)
    #expect(one.iterations == 1)
    #expect(one.values[0] > 0 && one.values[0] <= 0.25)
    #expect(one.maximumPointTargetDistanceMeters < none.maximumPointTargetDistanceMeters)
    let actual = try kinematics.evaluate(values: one.values, points: [target.point])
    #expect(actual.pointPositions == one.evaluation.pointPositions)
}

@Test
func handContactSolverRejectsInvalidProblemGeometryAndNonfiniteInputs() throws {
    let kinematics = try solverHinge()
    let cap = try solverCap()
    let vertices = solverTriangle(center: [0.1, 0, 0])
    #expect(throws: ContactSolver.Failure.emptyProblem) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [])
    }
    #expect(throws: ContactSolver.Failure.invalidIterationBudget) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [], maximumIterations: -1)
    }
    let invalidBarycentrics: [SIMD3<Double>] = [[-0.1, 0.5, 0.6], [0.2, 0.2, 0.2], [.nan, 0, 1]]
    for barycentric in invalidBarycentrics {
        #expect(throws: ContactSolver.Failure.invalidContact(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [
                .init(vertices: vertices, barycentric: barycentric, cap: cap)
            ])
        }
    }
    #expect(throws: ContactSolver.Failure.invalidContact(0)) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [
            .init(vertices: Array(vertices.prefix(2)), barycentric: [0.5, 0.5, 0], cap: cap)
        ])
    }
    #expect(throws: ContactSolver.Failure.degenerateContact(0)) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [
            .init(vertices: Array(repeating: vertices[0], count: 3), barycentric: [1, 0, 0], cap: cap)
        ])
    }
    for invalid in [Double.nan, Double.infinity, -Double.infinity] {
        #expect(throws: ContactSolver.Failure.invalidPointTarget(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                pointTargets: [.init(point: vertices[0], target: [invalid, 0, 0])])
        }
    }
    #expect(throws: ContactKinematics.Failure.valueCount(expected: 1, actual: 0)) {
        try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [solverContact(center: .zero, cap: cap)])
    }
    for invalid in [Double.nan, Double.infinity, 1.3] {
        #expect(throws: ContactKinematics.Failure.invalidValue(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [invalid], contacts: [solverContact(center: .zero, cap: cap)])
        }
    }
    let malformed: [ContactKinematics.MaterialPoint] = [
        solverPoint(.zero, joint: 1),
        .init(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: -1)]),
        .init(influences: [.init(joint: 0, localPosition: [0, .nan, 0, 1], weight: 1)])
    ]
    for point in malformed {
        #expect(throws: ContactKinematics.Failure.invalidMaterialPoint(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [], clearances: [.init(point: point, cap: cap)])
        }
    }
    #expect(throws: ContactSolver.Failure.nonfiniteEvaluation) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            pointTargets: [.init(point: solverPoint(.zero), target: [.greatestFiniteMagnitude, 0, 0])])
    }
}

private func solverJoint(parent: Int? = nil, translation: SIMD3<Double> = .zero,
                         rotation: simd_quatd = simd_quatd(real: 1, imag: .zero)) -> ContactKinematics.Joint {
    .init(parent: parent, translation: translation, rotation: rotation, scale: SIMD3(repeating: 1))
}

private func solverHinge(axis: SIMD3<Double> = [0, 0, 1], range: ClosedRange<Double> = -1.2...1.2) throws -> ContactKinematics {
    try .init(joints: [solverJoint()], rotations: [.init(joint: 0, axis: axis, range: range)])
}

private func solverPoint(_ point: SIMD3<Double>, joint: Int = 0) -> ContactKinematics.MaterialPoint {
    .init(influences: [.init(joint: joint, localPosition: SIMD4(point, 1), weight: 1)])
}

private func solverTriangle(center: SIMD3<Double>, size: Double = 0.002) -> [ContactKinematics.MaterialPoint] {
    [center + SIMD3(-size, 0, -size), center + SIMD3(size, 0, -size), center + SIMD3(0, 0, 2 * size)].map { solverPoint($0) }
}

private func solverContact(center: SIMD3<Double>, cap: PianoContactGeometry.KeyCap, size: Double = 0.002) -> ContactSolver.Contact {
    .init(vertices: solverTriangle(center: center, size: size), barycentric: SIMD3(repeating: 1.0 / 3), cap: cap)
}

private func solverCap(x: ClosedRange<Double> = -0.2...0.2, z: ClosedRange<Double> = -0.2...0.2) throws -> PianoContactGeometry.KeyCap {
    try .init(triangles: solverCapTriangles(x: x, z: z))
}

private func solverCapTriangles(x: ClosedRange<Double>, z: ClosedRange<Double>) -> [PianoContactGeometry.Triangle] {
    let a = SIMD3(x.lowerBound, 0, z.lowerBound), b = SIMD3(x.lowerBound, 0, z.upperBound)
    let c = SIMD3(x.upperBound, 0, z.upperBound), d = SIMD3(x.upperBound, 0, z.lowerBound)
    return [.init(a, b, c), .init(a, c, d)]
}

private func solverRingCap() throws -> PianoContactGeometry.KeyCap {
    let boundaries = [-0.02, -0.005, 0.005, 0.02]
    var triangles: [PianoContactGeometry.Triangle] = []
    for x in 0..<3 {
        for z in 0..<3 where x != 1 || z != 1 {
            triangles += solverCapTriangles(x: boundaries[x]...boundaries[x + 1], z: boundaries[z]...boundaries[z + 1])
        }
    }
    return try .init(triangles: triangles)
}
