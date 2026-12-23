import Foundation
import simd
import Testing
@testable import PianoPerformance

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
        let positions = try kinematics.positions(values: result.values, points: targets.map(\.point))
        #expect(simd_length(positions[0] - first) <= ContactSolver.contactDistanceScaleMeters)
        #expect(simd_length(positions[1] - second) <= ContactSolver.contactDistanceScaleMeters)
        #expect(abs(result.values[0] - 0.35) < 0.015)
        #expect(abs(result.values[1] + 0.55) < 0.015)
        #expect(result.values.allSatisfy { $0.isFinite && (-1.4...1.4).contains($0) })
        #expect(result.objective.isFinite)
        #expect(result.minimumSearchMarginLowerBoundMeters == nil)
    }
}

@Test
func handContactSolverRespectsCoupledTravelOnThePoseItActuallyEvaluates() throws {
    let original = [0.5, -0.23]
    let radius = 11.85 * (0.004375 / 1.25)
    let axes = try ContactKinematics(joints: [solverJoint()], rotations: [
        .init(joint: 0, axis: [1, 0, 0], range: 0.4...0.6),
        .init(joint: 0, axis: [0, 0, 1], range: -0.33 ... -0.13)
    ])
    let material = solverPoint([0, 0.6, 0])
    let motion = ContactSolver.JointPairTravel(axes: [0, 1], radius: radius)
    func finish(_ change: SIMD2<Double>) throws -> ContactSolver.Result {
        let angles = zip(original, [change.x, change.y]).map(+)
        let target = try axes.positions(values: angles, points: [material])[0]
        return try ContactSolver.solve(kinematics: axes, initial: original, contacts: [],
            pointTargets: [.init(point: material, target: target)], jointTravel: [motion])
    }
    let legal = try finish([0.024, -0.026])
    #expect(legal.termination == .residualThresholdsReached)
    let diagonal = try finish([0.039, -0.039])
    #expect(diagonal.termination != .residualThresholdsReached)
    #expect(!diagonal.steps.isEmpty)
    for state in diagonal.steps.map(\.values) + [legal.values, diagonal.values] {
        let actual = SIMD2(state[0] - original[0], state[1] - original[1])
        #expect(ContactSolver.JointPairTravel.extent(actual) <= radius)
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
        let vertices = try kinematics.positions(values: result.values, points: contact.vertices)
        let actual = try cap.closestContact(to: PianoContactGeometry.Triangle(vertices[0], vertices[1], vertices[2]))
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
        (solverContact(center: [0.03, 0, 0], cap: edge), 0.018),
        (solverContact(center: [0.0101, 0, 0], cap: edge, size: 0.00005), 0.00005),
        (solverContact(center: .zero, cap: hole, size: 0.0005), 0.004),
        (solverContact(center: [0.0049, 0, 0], cap: hole, size: 0.00005), 0.00005)
    ]
    for (contact, expectedDistance) in fixtures {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [contact])
        #expect(result.termination == .noEffectiveStep)
        #expect(abs(result.maximumContactDistanceMeters - expectedDistance) < 1e-12)
        #expect(result.maximumNormalViolation == 0)
        #expect(result.objective.isFinite)
    }
    let throughHole = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: solverClearanceGeometry([solverPoint([0, -0.01, 0])], surface: try solverRingBody()))
    #expect(throughHole.termination == .residualThresholdsReached)
    let holeMargin = try #require(throughHole.minimumSearchMarginLowerBoundMeters)
    #expect(abs(holeMargin - 0.005) < 1e-12)
    #expect(throughHole.maximumClearanceDeficitMeters == 0)
}

@Test
func handContactSolverMovesAlongFiniteCapEdgeGradient() throws {
    let kinematics = try solverHinge(axis: [0, 1, 0], range: 0...1.2)
    let cap = try solverCap(x: -0.05...0.05, z: -0.2...0.2)
    let contact = solverContact(center: [0.1, 0, 0], cap: cap)
    for initial in [0.4, acos(0.55)] {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [initial], contacts: [contact])
        #expect(result.termination == .residualThresholdsReached)
        #expect(result.values[0] > initial)
        #expect(result.maximumContactDistanceMeters <= ContactSolver.contactDistanceScaleMeters)
        #expect(result.maximumNormalViolation == 0)
        let vertices = try kinematics.positions(values: result.values, points: contact.vertices)
        let pair = try cap.closestContact(to: PianoContactGeometry.Triangle(vertices[0], vertices[1], vertices[2]))
        #expect(try cap.projectedMargin(at: pair.skinPoint).projectionInside)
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
    let vertices = try kinematics.positions(values: result.values, points: contact.vertices)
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
    let contact = solverContact(center: .zero, cap: cap)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [contact])
    let vertices = try kinematics.positions(values: result.values, points: contact.vertices)
    let actual = simd_normalize(simd_cross(vertices[1] - vertices[0], vertices[2] - vertices[0]))
    let capNormal = try cap.closestContact(to: .zero).geometricNormal
    #expect(simd_dot(actual, capNormal) < ContactSolver.maximumNormalDot)
    #expect(abs(actual.y + 0.1) < 1e-12)
    #expect(result.termination == .noEffectiveStep)
    #expect(abs(result.maximumNormalViolation - 0.1) < 1e-12)
}

@Test
func handContactSolverDeepInteriorMaterialExitsThroughItsNearestBodyFace() throws {
    let kinematics = try solverHinge(range: -0.6...0.6)
    let surface = try solverBody()
    let initial = -0.3
    let materials = [solverPoint([0.1, 0, 0])]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [initial], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: surface))
    #expect(result.termination == .residualThresholdsReached)
    #expect(result.values[0] > initial)
    let point = try kinematics.positions(values: result.values, points: materials)[0]
    #expect(point.y >= ContactSolver.minimumSearchClearanceMeters)
    #expect(try !surface.signedDistance(to: point).isInside)
    let margin = try #require(result.minimumSearchMarginLowerBoundMeters)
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
    #expect(abs(simd_distance(actual.pointPositions[0], target.target) - one.maximumPointTargetDistanceMeters) < 1e-12)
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
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                clearanceGeometry: solverClearanceGeometry([point], surface: try solverBody()))
        }
    }
    #expect(throws: ContactSolver.Failure.nonfiniteEvaluation) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            pointTargets: [.init(point: solverPoint(.zero), target: [.greatestFiniteMagnitude, 0, 0])])
    }
}

@Test(arguments: [2, 5, 10], [0.0, 1e-10, 0.0002])
func handContactSolverRaisesAllSimultaneouslyBlockedMaterialPoints(_ count: Int, _ depthIncrement: Double) throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()] + (0..<count).map { _ in solverJoint(parent: 0) },
        rotations: (1...count).map { .init(joint: $0, axis: [0, 0, 1], range: -0.1...0.1) })
    let materials = (0..<count).map { solverPoint([0.1, -0.001 - Double($0) * depthIncrement, 0], joint: $0 + 1) }
    let surface = try solverBody()
    let initial = Array(repeating: 0.0, count: count)
    let before = try kinematics.positions(values: initial, points: materials)
    // Grouping accelerates queries; it must not prevent jointly feasible motion at tied or near-tied depths.
    let partitions = [[Array(materials.indices)], materials.indices.map { [$0] }]
    var groupedValues: [Double]?
    for partition in partitions {
        let geometry = ContactSolver.ClearanceGeometry(points: materials,
            groups: partition.map { .init(pointIndices: $0, surfaceIndex: 0) }, surfaces: [surface])
        let result = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
            clearanceGeometry: geometry, maximumIterations: 24)
        #expect(result.termination == .residualThresholdsReached)
        #expect(!result.steps.isEmpty)
        #expect(result.maximumClearanceDeficitMeters == 0)
        #expect(result.values.allSatisfy { $0 > 0 && $0 <= 0.1 })
        let after = try kinematics.positions(values: result.values, points: materials)
        for point in after {
            #expect(point.y >= ContactSolver.minimumSearchClearanceMeters)
            #expect(try !surface.signedDistance(to: point).isInside)
        }
        var previous = before
        for step in result.steps {
            let positions = try kinematics.positions(values: step.values, points: materials)
            #expect(zip(previous, positions).allSatisfy {
                simd_distance($0.0, $0.1) <= ContactSolver.maximumMaterialStepMeters
            })
            previous = positions
        }
        if let groupedValues { #expect(result.values == groupedValues) }
        else { groupedValues = result.values }
    }
}

@Test
func handContactSolverCountsOverlappingGroupsOncePerMaterialAndKey() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()] + (0..<3).map { _ in solverJoint(parent: 0) },
        rotations: (1...3).map { .init(joint: $0, axis: [0, 0, 1], range: -0.1...0.1) })
    let materials = (0..<3).map { solverPoint([0.1, -0.001 - Double($0) * 0.0001, 0], joint: $0 + 1) }
    let surface = try solverBody()
    let initial = [0.0, 0.0, 0.0]
    let merged = solverClearanceGeometry(materials, surface: surface)
    let overlapping = ContactSolver.ClearanceGeometry(points: materials, groups: [
        .init(pointIndices: [0, 1], surfaceIndex: 0),
        .init(pointIndices: [1, 2], surfaceIndex: 0),
        .init(pointIndices: [0, 1, 2], surfaceIndex: 0)
    ], surfaces: [surface])
    for budget in [0, 24] {
        let first = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
            clearanceGeometry: merged, maximumIterations: budget)
        let second = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
            clearanceGeometry: overlapping, maximumIterations: budget)
        #expect(first.values == second.values && first.steps == second.steps)
        #expect(first.objective == second.objective)
        #expect(first.maximumClearanceDeficitMeters == second.maximumClearanceDeficitMeters)
        if budget > 0 { #expect(second.termination == .residualThresholdsReached) }
    }
    // Surface identity also belongs to the constraint: a different key is not deduplicated.
    let twoKeys = ContactSolver.ClearanceGeometry(points: materials, groups: [
        .init(pointIndices: [0, 1, 2], surfaceIndex: 0),
        .init(pointIndices: [0, 1, 2], surfaceIndex: 1)
    ], surfaces: [surface, surface])
    let one = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: merged, maximumIterations: 0)
    let two = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: twoKeys, maximumIterations: 0)
    #expect(abs(two.objective - 2 * one.objective) < 1e-10)
}

@Test
func handContactSolverRecomputesEveryViolatedGroupMemberAndItsNonlinearObjective() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(translation: [0, 0.002, 0])],
        rotations: [.init(joint: 0, axis: [0, 0, 1], range: -0.1...0.1)])
    let materials = [solverPoint([0.1, -0.003, 0]), solverPoint([-0.1, 0.003, 0])]
    let surface = try solverBody()
    let angle = 0.08
    let target = SIMD3(0.1 * cos(angle) + 0.003 * sin(angle), 0.002 + 0.1 * sin(angle) - 0.003 * cos(angle), 0)
    let before = try kinematics.positions(values: [0], points: materials)
    #expect(try solverMargin(before[0], surface: surface) < solverMargin(before[1], surface: surface))
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: surface),
        pointTargets: [.init(point: materials[0], target: target)], maximumIterations: 24)
    let after = try kinematics.positions(values: result.values, points: materials)
    let margins = try after.map { try solverMargin($0, surface: surface) }
    #expect(margins[1] < margins[0])
    let deficits = margins.map { max(0, ContactSolver.minimumSearchClearanceMeters - $0) }
    let deficit = deficits.max()!
    let distance = simd_distance(after[0], target)
    let expected = deficits.reduce(0.0) {
        $0 + 0.5 * pow($1 / ContactSolver.clearanceDeficitScaleMeters, 2)
    } + 0.5 * pow(distance / ContactSolver.contactDistanceScaleMeters, 2)
        + 0.5 * pow(result.values[0] * 0.001, 2)
    #expect(abs(result.maximumClearanceDeficitMeters - deficit) < 1e-12)
    #expect(abs(result.objective - expected) < 1e-8)
    #expect(result.termination != .residualThresholdsReached)
}

@Test
func handContactSolverFindsANewCollisionOutsideTheInitialProximityBand() throws {
    let kinematics = try solverHinge(range: -0.3...0.1)
    let material = solverPoint([0.1, 0.01, 0])
    let surface = try solverBody()
    let before = try kinematics.positions(values: [0], points: [material])[0]
    #expect(try solverMargin(before, surface: surface) > 0.008)
    let angle = -0.2
    let target = SIMD3(0.1 * cos(angle) - 0.01 * sin(angle), 0.1 * sin(angle) + 0.01 * cos(angle), 0)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: solverClearanceGeometry([material], surface: surface),
        pointTargets: [.init(point: material, target: target)], maximumIterations: 24)
    let after = try kinematics.positions(values: result.values, points: [material])[0]
    let actualDeficit = max(0, ContactSolver.minimumSearchClearanceMeters - (try solverMargin(after, surface: surface)))
    #expect(result.termination != .residualThresholdsReached)
    #expect(result.maximumPointTargetDistanceMeters > ContactSolver.contactDistanceScaleMeters)
    #expect(abs(result.maximumClearanceDeficitMeters - actualDeficit) < 1e-12)
    #expect(after.y > target.y + 0.005)
}

@Test
func handContactSolverLimitsEveryMaterialPointStepOnlyWhenGeometryIsPresent() throws {
    let kinematics = try solverHinge()
    let materials = [solverPoint([0.1, 0.02, 0]), solverPoint([0.3, 0.02, 0])]
    let target = ContactSolver.PointTarget(point: materials[0],
        target: [0.1 * cos(0.3) - 0.02 * sin(0.3), 0.1 * sin(0.3) + 0.02 * cos(0.3), 0])
    let before = try kinematics.positions(values: [0], points: materials)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: solverBody(x: -0.4...0.4)),
        pointTargets: [target], maximumIterations: 1)
    let after = try kinematics.positions(values: result.values, points: materials)
    let moves = zip(before, after).map { simd_distance($0.0, $0.1) }
    #expect(result.iterations == 1 && result.termination == .iterationLimit)
    #expect(moves.max()! <= ContactSolver.maximumMaterialStepMeters)
    #expect(moves[1] > moves[0] && moves[0] > 0)
    let withoutGeometry = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        pointTargets: [target], maximumIterations: 1)
    let unrestricted = try kinematics.positions(values: withoutGeometry.values, points: materials)
    #expect(simd_distance(before[0], unrestricted[0]) > ContactSolver.maximumMaterialStepMeters)
}

@Test
func handContactSolverTrustOnlyGeometryLimitsRemoteMaterialsInContactMeters() throws {
    let kinematics = try solverHinge()
    let local = [SIMD3<Double>(0.02, 0, 0), SIMD3<Double>(0.2, 0, 0)]
    let materials = local.map { solverPoint($0) }
    let transforms = [matrix_identity_double4x4,
        simd_double4x4([2, 0.3, 0, 0], [0.2, 3, 0, 0], [0, 0, 0.5, 0], [0.03, 0.7, -0.02, 1])]
    for transform in transforms {
        let target = ContactSolver.PointTarget(point: materials[0],
            target: solverMapped(solverRotateZ(local[0], 0.06), by: transform))
        let geometry = ContactSolver.ClearanceGeometry(points: materials, groups: [], surfaces: [])
        let before = local.map { solverMapped($0, by: transform) }
        let limited = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: geometry, modelToContact: transform, pointTargets: [target], maximumIterations: 1)
        #expect(limited.termination == .iterationLimit)
        #expect(limited.maximumPointTargetDistanceMeters > ContactSolver.contactDistanceScaleMeters)
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: geometry, modelToContact: transform, pointTargets: [target], maximumIterations: 24)
        #expect(result.termination == .residualThresholdsReached)
        #expect(result.iterations > 1 && result.iterations <= 24)
        #expect(result.minimumSearchMarginLowerBoundMeters == nil)
        #expect(result.maximumClearanceDeficitMeters == 0)
        #expect(result.steps.contains { $0.materialStepRejections > 0 })
        var previous = before
        for step in result.steps {
            let current = try kinematics.positions(values: step.values, points: materials)
                .map { solverMapped($0, by: transform) }
            let moves = zip(previous, current).map { simd_distance($0, $1) }
            #expect(moves[1] > moves[0] && moves[0] > 0)
            #expect(moves.max()! <= ContactSolver.maximumMaterialStepMeters)
            if step.materialStepRejections > 0 {
                #expect(step.maximumRejectedMaterialPointIndex == 1)
                let rejectedStep = try #require(step.maximumRejectedMaterialStepMeters)
                #expect(rejectedStep > ContactSolver.maximumMaterialStepMeters)
            }
            previous = current
        }
        let actualError = simd_distance(previous[0], target.target)
        #expect(actualError <= ContactSolver.contactDistanceScaleMeters)
        #expect(abs(actualError - result.maximumPointTargetDistanceMeters) < 1e-12)

        let withoutMaterials = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            modelToContact: transform, pointTargets: [target], maximumIterations: 1)
        let unrestricted = try kinematics.positions(values: withoutMaterials.values, points: materials)
            .map { solverMapped($0, by: transform) }
        #expect(simd_distance(before[1], unrestricted[1]) > ContactSolver.maximumMaterialStepMeters)
    }
}

@Test
func handContactSolverTrustOnlyTargetSuccessDoesNotCertifyAnUnqueriedObstacle() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let point = solverPoint([0, -0.001, 0])
    let target = ContactSolver.PointTarget(point: point, target: [0, -0.001, 0])
    let materialOnly = ContactSolver.ClearanceGeometry(points: [point], groups: [], surfaces: [])
    let unqueried = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: materialOnly, pointTargets: [target], maximumIterations: 24)
    #expect(unqueried.termination == .residualThresholdsReached && unqueried.iterations == 0)
    #expect(unqueried.maximumPointTargetDistanceMeters == 0)
    #expect(unqueried.minimumSearchMarginLowerBoundMeters == nil)
    #expect(unqueried.maximumClearanceDeficitMeters == 0)

    let unmet = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: materialOnly, pointTargets: [.init(point: point, target: [0, 0.001, 0])])
    #expect(unmet.termination == .noEffectiveStep)
    #expect(unmet.maximumPointTargetDistanceMeters == 0.002 && unmet.minimumSearchMarginLowerBoundMeters == nil)

    let queried = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: solverClearanceGeometry([point], surface: solverBody()), pointTargets: [target])
    #expect(queried.termination == .noEffectiveStep)
    let queriedMargin = try #require(queried.minimumSearchMarginLowerBoundMeters)
    #expect(queriedMargin < 0)
    #expect(abs(queried.maximumClearanceDeficitMeters - 0.00102) < 1e-12)
}

@Test
func handContactSolverTrustOnlyGeometryRequiresATargetAndCompleteEmptyQueryPair() throws {
    let kinematics = try solverHinge()
    let point = solverPoint(.zero)
    let target = ContactSolver.PointTarget(point: point, target: .zero)
    #expect(throws: ContactSolver.Failure.emptyProblem) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: .init(points: [point], groups: [], surfaces: []), maximumIterations: 0)
    }
    let surface = try solverBody()
    for invalid in [
        ContactSolver.ClearanceGeometry(points: [], groups: [], surfaces: []),
        .init(points: [point], groups: [], surfaces: [surface]),
        .init(points: [point], groups: [.init(pointIndices: [0], surfaceIndex: 0)], surfaces: [])
    ] {
        #expect(throws: ContactSolver.Failure.invalidClearanceGeometry) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                clearanceGeometry: invalid, pointTargets: [target])
        }
    }
}

@Test
func handContactSolverTrustOnlyGeometryValidatesAllMaterialsTransformsAndCancellation() async throws {
    let kinematics = try solverHinge()
    let target = ContactSolver.PointTarget(point: solverPoint(.zero), target: .zero)
    let invalidPoints: [ContactKinematics.MaterialPoint] = [
        .init(influences: []),
        .init(influences: [.init(joint: Int.max, localPosition: [0, 0, 0, 1], weight: 0),
                           .init(joint: 0, localPosition: [0, 0, 0, 1], weight: 1)]),
        .init(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: -1)]),
        .init(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: 0)]),
        .init(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: .nan)]),
        .init(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: .infinity)]),
        .init(influences: [.init(joint: 0, localPosition: [0, 0, 0, .nan], weight: 1)])
    ]
    for point in invalidPoints {
        #expect(throws: ContactKinematics.Failure.invalidMaterialPoint(1)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                clearanceGeometry: .init(points: [point], groups: [], surfaces: []), pointTargets: [target])
        }
    }
    let geometry = ContactSolver.ClearanceGeometry(points: [solverPoint([0.1, 0, 0])], groups: [], surfaces: [])
    var noncanonical = matrix_identity_double4x4
    noncanonical[3].w = 2
    var nonfinite = matrix_identity_double4x4
    nonfinite[0].x = .nan
    for transform in [noncanonical, nonfinite, simd_double4x4(diagonal: SIMD4(0, 1, 1, 1))] {
        #expect(throws: ContactSolver.Failure.invalidModelToContact) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                clearanceGeometry: geometry, modelToContact: transform, pointTargets: [target])
        }
    }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: geometry, pointTargets: [target])
    }
    do {
        _ = try await task.value
        Issue.record("Cancellation must not return a successful target-only preparation.")
    } catch is CancellationError {
        // Cancellation remains checked before target acceptance.
    }
}

@Test
func handContactSolverCanonicalizesDuplicateGroupMembersAndRejectsInvalidGroups() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let point = solverPoint([0, -0.001, 0])
    let surface = try solverBody()
    let base = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: solverClearanceGeometry([point], surface: surface))
    let duplicates: [(ContactSolver.ClearanceGeometry, Double)] = [
        (.init(points: [point], groups: [.init(pointIndices: [0, 0], surfaceIndex: 0), .init(pointIndices: [0], surfaceIndex: 0)], surfaces: [surface]), 1),
        // Distinct supplied material IDs remain distinct; they are not welded by coincident positions.
        (.init(points: [point, point], groups: [.init(pointIndices: [1, 0, 1], surfaceIndex: 0)], surfaces: [surface]), 2)
    ]
    for (geometry, materialCount) in duplicates {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [], clearanceGeometry: geometry)
        #expect(result.termination == .noEffectiveStep)
        #expect(result.objective == materialCount * base.objective)
        #expect(result.maximumClearanceDeficitMeters == base.maximumClearanceDeficitMeters)
    }
    for group in [
        ContactSolver.ClearanceGroup(pointIndices: [], surfaceIndex: 0),
        .init(pointIndices: [-1], surfaceIndex: 0), .init(pointIndices: [1], surfaceIndex: 0),
        .init(pointIndices: [0], surfaceIndex: -1), .init(pointIndices: [0], surfaceIndex: 1)
    ] {
        #expect(throws: ContactSolver.Failure.invalidClearanceGroup(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
                clearanceGeometry: .init(points: [point], groups: [group], surfaces: [surface]))
        }
    }
    for geometry in [
        ContactSolver.ClearanceGeometry(points: [], groups: [.init(pointIndices: [0], surfaceIndex: 0)], surfaces: [surface]),
        .init(points: [point], groups: [], surfaces: [surface]),
        .init(points: [point], groups: [.init(pointIndices: [0], surfaceIndex: 0)], surfaces: [])
    ] {
        #expect(throws: ContactSolver.Failure.invalidClearanceGeometry) {
            try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [], clearanceGeometry: geometry)
        }
    }
}

@Test
func handContactSolverSharedGroupBroadPhaseMatchesEnumerationAndUnprunedSteps() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.3...0.3)])
    let materials = [solverPoint([0.1, 0.005, 0], joint: 1), solverPoint([0.2, 0.01, 0], joint: 1)]
    let surfaces = try [solverBody(x: 0.08...0.12), solverBody(x: 0.8...1), solverBody(x: -1...(-0.8))]
    let groups = surfaces.indices.map { ContactSolver.ClearanceGroup(pointIndices: [0, 1], surfaceIndex: $0) }
    let geometry = ContactSolver.ClearanceGeometry(points: materials, groups: groups, surfaces: surfaces)
    let angle = -0.06
    let target = SIMD3(0.1 * cos(angle) - 0.005 * sin(angle), 0.1 * sin(angle) + 0.005 * cos(angle), 0)
    let targets = [ContactSolver.PointTarget(point: materials[0], target: target)]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 24)

    // Fixed clear points straddle every XYZ bound without adding objective rows or moving materials.
    let reference = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: solverForceGroupQueries(geometry), pointTargets: targets, maximumIterations: 24)
    #expect(result.values == reference.values)
    #expect(result.steps == reference.steps)
    #expect(result.objective == reference.objective)
    #expect(result.maximumClearanceDeficitMeters == reference.maximumClearanceDeficitMeters)

    let points = try kinematics.positions(values: result.values, points: materials)
    let enumerated = try solverEnumeratedClearance(points, geometry: geometry)
    let expected = enumerated.objective + 0.5 * pow(simd_distance(points[0], target) / 0.0004, 2)
        + 0.5 * pow(result.values[0] * 0.001, 2)
    #expect(abs(result.objective - expected) < 1e-8)
    #expect(result.maximumClearanceDeficitMeters == enumerated.deficit)
    let lowerBound = try #require(result.minimumSearchMarginLowerBoundMeters)
    #expect(lowerBound <= enumerated.margin)
}

@Test
func handContactSolverBroadPhasePreservesTheExactClearanceBoundary() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let surface = try solverBody(x: -0.1...0)
    let threshold = ContactSolver.minimumSearchClearanceMeters
    for margin in [threshold.nextDown, threshold, threshold.nextUp, 0.001] {
        let point = SIMD3(margin, -0.01, 0)
        let geometry = solverClearanceGeometry([solverPoint(point)], surface: surface)
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [], clearanceGeometry: geometry)
        let enumerated = try solverEnumeratedClearance([point], geometry: geometry)
        #expect(result.objective == enumerated.objective)
        #expect(result.maximumClearanceDeficitMeters == enumerated.deficit)
        let lowerBound = try #require(result.minimumSearchMarginLowerBoundMeters)
        #expect(lowerBound <= enumerated.margin)
        #expect(result.termination == (margin < threshold ? .noEffectiveStep : .residualThresholdsReached))
        #expect(result.steps.isEmpty)
    }
}

@Test
func handContactSolverRecomputesSharedBoundsWhenMembersEnterTheBody() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 1, 0], range: 0...0.3)])
    let material = solverPoint([0.1, -0.001, 0], joint: 1)
    let surface = try solverBody(x: 0.095...0.099, z: -0.03...0.03)
    let geometry = solverClearanceGeometry([material], surface: surface)
    let target = SIMD3(0.1 * cos(0.2), -0.001, -0.1 * sin(0.2))
    let targets = [ContactSolver.PointTarget(point: material, target: target)]
    let before = try kinematics.positions(values: [0], points: [material])[0]
    #expect(before.x - surface.maximum.x > 0.0009)
    #expect(try surface.signedDistance(to: target).isInside)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 24)
    let reference = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: solverForceGroupQueries(geometry), pointTargets: targets, maximumIterations: 24)
    #expect(result.values == reference.values)
    #expect(result.steps == reference.steps)
    #expect(result.objective == reference.objective)
    #expect(result.termination != .residualThresholdsReached)
    #expect(result.maximumPointTargetDistanceMeters > 0.003)
    let points = try kinematics.positions(values: result.values, points: [material])
    let enumerated = try solverEnumeratedClearance(points, geometry: geometry)
    #expect(result.maximumClearanceDeficitMeters == enumerated.deficit)
    let expected = enumerated.objective + 0.5 * pow(simd_distance(points[0], target) / 0.0004, 2)
        + 0.5 * pow(result.values[0] * 0.001, 2)
    #expect(abs(result.objective - expected) < 1e-8)
}

@Test
func handContactSolverAppliesAffineOutputAfterTheNonunitHomogeneousSkinSum() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(translation: [0.01, 0.02, 0.03])], rotations: [])
    let point = ContactKinematics.MaterialPoint(influences: [
        .init(joint: 0, localPosition: [0.1, 0.2, 0.3, 2], weight: 2),
        .init(joint: 0, localPosition: [0.2, 0.1, -0.1, 0.5], weight: 0.5)
    ])
    let transform = simd_double4x4([2, 0.1, 0, 0], [0.3, 0.5, 0.2, 0], [0, 0.4, 1.5, 0], [1, -0.2, 0.3, 1])
    // LBS xyz=[.3425,.535,.6775], accumulated w=4.25. The output translation is applied exactly once.
    let expected = SIMD3(1.8455, 0.37275, 1.42325)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        modelToContact: transform, pointTargets: [.init(point: point, target: expected)])
    #expect(result.termination == .residualThresholdsReached)
    #expect(result.maximumPointTargetDistanceMeters < 1e-12)
    #expect(result.steps.isEmpty)
}

@Test
func handContactSolverTransformsJacobiansAndTracesTheActualDampedStep() throws {
    let kinematics = try solverHinge()
    let point = ContactKinematics.MaterialPoint(influences: [
        .init(joint: 0, localPosition: [0.1, 0, 0, 1], weight: 2)
    ])
    let transform = simd_double4x4([-2, 0.15, 0.05, 0], [0.4, 0.5, -0.1, 0], [0.2, 0.05, 1.5, 0], [0.15, 0.2, -0.05, 1])
    func position(_ angle: Double) -> SIMD3<Double> {
        solverMapped(SIMD3(0.2 * cos(angle), 0.2 * sin(angle), 0), by: transform)
    }
    let target = position(0.35)
    for initial in [0.2, 0.6] {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [initial], contacts: [],
            modelToContact: transform, pointTargets: [.init(point: point, target: target)])
        #expect(result.termination == .residualThresholdsReached)
        #expect(simd_distance(position(result.values[0]), target) <= ContactSolver.contactDistanceScaleMeters)
        let first = try #require(result.steps.first)
        let derivative4 = transform * SIMD4(-0.2 * sin(initial), 0.2 * cos(initial), 0, 0)
        let derivative = SIMD3(derivative4.x, derivative4.y, derivative4.z) / 0.0004
        let residual = (position(initial) - target) / 0.0004
        let normal = simd_dot(derivative, derivative) + 0.000001
        let expectedRawStep = -simd_dot(derivative, residual) / (normal + first.blocks[0].damping * max(1, normal))
        let expectedBoundedStep = min(0.25, max(-0.25, expectedRawStep))
        #expect(abs(first.quadraticStep[0] - expectedBoundedStep) < 1e-10)
        #expect(first.quadraticIterations > 0)
        #expect(first.maximumNormalizedKKTResidual <= 64 * 3 * Double.ulpOfOne)
        #expect(abs(first.values[0] - (initial + first.quadraticStep[0] * first.blocks[0].acceptedFraction)) < 1e-14)
        #expect(abs(first.objectiveBefore - 0.5 * simd_dot(residual, residual)) < 1e-8)
        #expect(result.steps.count == result.iterations)
        #expect(result.steps.last?.values == result.values)
        #expect(result.steps.last?.objectiveAfter == result.objective)
        for (index, step) in result.steps.enumerated() {
            #expect(step.iteration == index + 1)
            #expect(step.materialStepRejections == 0)
            #expect(step.maximumRejectedMaterialPointIndex == nil)
            #expect(step.maximumRejectedMaterialStepMeters == nil)
            if index > 0 { #expect(step.objectiveBefore == result.steps[index - 1].objectiveAfter) }
        }
    }
}

@Test
func handContactSolverMeasuresTriangleNormalsAfterShearAndReflection() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let contact = try solverContact(center: .zero, cap: solverCap())
    let fixtures: [(simd_double4x4, Double)] = [
        (.init([1, 10, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]), 0.2 - 1 / sqrt(101)),
        (.init([-1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]), 1.2)
    ]
    for (transform, expectedViolation) in fixtures {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [contact], modelToContact: transform)
        #expect(result.termination == .noEffectiveStep)
        #expect(result.maximumContactDistanceMeters < 1e-12)
        #expect(abs(result.maximumNormalViolation - expectedViolation) < 1e-12)
        #expect(result.steps.isEmpty)
    }
}

@Test
func handContactSolverPhysicalTrustRegionAndRejectionTraceUseContactMeters() throws {
    let kinematics = try solverHinge()
    let materials = [solverPoint([0.1, 0.02, 0]), solverPoint([0.3, 0.02, 0])]
    let transform = simd_double4x4([3, 0.5, 0, 0], [0.4, 8, 0, 0], [0, 0, 2, 0], [0.5, 0.7, -0.2, 1])
    let geometry = solverClearanceGeometry(materials, surface: try solverBody(x: -1...(-0.8)))
    let targetModel = SIMD3(0.1 * cos(0.3) - 0.02 * sin(0.3), 0.1 * sin(0.3) + 0.02 * cos(0.3), 0)
    let target = ContactSolver.PointTarget(point: materials[0], target: solverMapped(targetModel, by: transform))
    func positions(_ values: [Double]) throws -> [SIMD3<Double>] {
        try kinematics.positions(values: values, points: materials).map { solverMapped($0, by: transform) }
    }
    let before = try positions([0])
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: geometry, modelToContact: transform, pointTargets: [target], maximumIterations: 1)
    let after = try positions(result.values)
    #expect(result.iterations == 1)
    #expect(zip(before, after).allSatisfy { simd_distance($0.0, $0.1) <= ContactSolver.maximumMaterialStepMeters })
    let step = try #require(result.steps.first)
    #expect(step.materialStepRejections > 0)
    #expect(step.maximumRejectedMaterialPointIndex == 1)
    let rejectedDistance = try #require(step.maximumRejectedMaterialStepMeters)
    #expect(rejectedDistance > ContactSolver.maximumMaterialStepMeters)
    let rejectedTrial = try #require(result.constraintTrials.first { $0.rejectedMaterialIndices.contains(1) })
    let rejectedPositions = try positions(rejectedTrial.proposedValues)
    #expect(abs(rejectedDistance - simd_distance(before[1], rejectedPositions[1])) < 1e-12)
    #expect(step.values == result.values)
    #expect(step.objectiveAfter == result.objective)
    let withoutGeometry = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        modelToContact: transform, pointTargets: [target], maximumIterations: 1)
    let unrestricted = try positions(withoutGeometry.values)
    #expect(simd_distance(before[1], unrestricted[1]) > ContactSolver.maximumMaterialStepMeters)
}

@Test
func handContactSolverRejectsNoncanonicalSingularAndNonfiniteOutputTransforms() throws {
    let kinematics = try solverHinge()
    let target = ContactSolver.PointTarget(point: solverPoint(.zero), target: .zero)
    var invalid: [simd_double4x4] = []
    for column in 0..<4 {
        var matrix = matrix_identity_double4x4
        matrix[column].w = column == 3 ? 0.9999998211860657 : 0.0001
        invalid.append(matrix)
    }
    var singular = matrix_identity_double4x4
    singular[1] = singular[0]
    invalid.append(singular)
    for column in 0..<4 {
        for row in 0..<4 {
            for value in [Double.nan, Double.infinity, -Double.infinity] {
                var matrix = matrix_identity_double4x4
                matrix[column][row] = value
                invalid.append(matrix)
            }
        }
    }
    for transform in invalid {
        #expect(throws: ContactSolver.Failure.invalidModelToContact) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                modelToContact: transform, pointTargets: [target])
        }
    }
    var large = matrix_identity_double4x4
    large[0].x = 2
    #expect(throws: ContactSolver.Failure.nonfiniteEvaluation) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            modelToContact: large,
            pointTargets: [.init(point: solverPoint([.greatestFiniteMagnitude, 0, 0]), target: .zero)])
    }
}

@Test
func handContactSolverBoundedStepReleasesInitialActiveCoordinatesAndPreservesMatrixScaling() throws {
    let matrix = [1.001, -0.9, -0.9, 1.001]
    let gradient = [0.001, -0.01]
    let determinant = 1.001 * 1.001 - 0.9 * 0.9
    let expected = [(0.009 - 0.001001) / determinant, (0.01001 - 0.0009) / determinant]
    for scale in [1e-12, 1.0, 1e12] {
        let result = try ContactSolver.boundedStep(matrix: matrix.map { $0 * scale },
            gradient: gradient.map { $0 * scale }, lower: [0, -0.1], upper: [0.1, 0.1]).get()
        #expect(zip(result.step, expected).allSatisfy { abs($0 - $1) < 1e-12 })
        #expect(result.step[0] > 0)
        #expect(result.iterations > 1)
        #expect(result.maximumNormalizedKKTResidual <= 64 * 4 * Double.ulpOfOne)
    }

    // Different physical row scales must not become a global absolute KKT tolerance.
    let unequal = [0.0001, 0.9, 0.9, 10000.0]
    let desired = [0.04, 0.03]
    let unequalGradient = [-(unequal[0] * desired[0] + unequal[1] * desired[1]),
                           -(unequal[2] * desired[0] + unequal[3] * desired[1])]
    let result = try ContactSolver.boundedStep(matrix: unequal, gradient: unequalGradient,
        lower: [-0.1, -0.1], upper: [0.1, 0.1]).get()
    #expect(zip(result.step, desired).allSatisfy { abs($0 - $1) < 1e-8 })
    #expect(result.maximumNormalizedKKTResidual <= 64 * 4 * Double.ulpOfOne)
}

@Test
func handContactSolverBoundedStepReleasesACoordinateAfterTwoNewBoundaryHits() throws {
    // Unconstrained [.05,.25] first hits x=.025, then y=.225.
    // The full gradient at [.025,.225] requires releasing x again.
    let result = try ContactSolver.boundedStep(matrix: [1, -2, -2, 5],
        gradient: [0.45, -1.15], lower: [-0.025, -0.025], upper: [0.025, 0.225]).get()
    #expect(abs(result.step[0]) < 1e-14)
    #expect(result.step[1] == 0.225)
    #expect(result.iterations >= 4)
    #expect(result.maximumNormalizedKKTResidual <= 64 * 4 * Double.ulpOfOne)
}

@Test
func handContactSolverBoundedStepSolvesTheCoupledRemainingJointDomain() throws {
    let result = try ContactSolver.boundedStep(matrix: [1.001, 0.9, 0.9, 1.001],
        gradient: [-1, -0.1], lower: [-0.1, -0.1], upper: [1e-9, 0.1]).get()
    let expectedSecond = (0.1 - 0.9e-9) / 1.001
    #expect(result.step[0] == 1e-9)
    #expect(abs(result.step[1] - expectedSecond) < 1e-14)
    #expect(-result.step[0] - 0.1 * result.step[1] < 0)
    #expect(result.maximumNormalizedKKTResidual <= 64 * 4 * Double.ulpOfOne)
}

@Test
func handContactSolverBoundedStepDoesNotScaleAnIndependentHandByTheOtherRawStep() throws {
    let result = try ContactSolver.boundedStep(matrix: [1, 0, 0, 1],
        gradient: [-79.31674626993656, -0.06096341537291039],
        lower: [-0.25, -0.25], upper: [0.25, 0.25]).get()
    #expect(result.step == [0.25, 0.06096341537291039])
    #expect(result.maximumNormalizedKKTResidual <= 64 * 4 * Double.ulpOfOne)
}

@Test
func handContactSolverIndependentHandAdvancesWithAPathologicalOtherBlockAndStillHonorsTwoMillimeters() throws {
    let kinematics = try ContactKinematics(joints: [
        solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0)
    ], rotations: [
        .init(joint: 1, axis: [0, 0, 1], range: -0.5...0.5),
        .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5)
    ])
    let materials = [solverPoint([0.000001, 0, 0], joint: 1), solverPoint([0.1, 0, 0], joint: 2)]
    let targets: [ContactSolver.PointTarget] = [
        .init(point: materials[0], target: [0.000001, 0.01, 0]),
        .init(point: materials[1], target: [0.1 * cos(0.2), 0.1 * sin(0.2), 0])
    ]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        pointTargets: targets, maximumIterations: 1)
    #expect(result.termination == .iterationLimit)
    let step = try #require(result.steps.first)
    #expect(step.quadraticStep[0] == 0.25)
    #expect(step.quadraticStep[1] > 0.19 && step.quadraticStep[1] < 0.2)
    let positions = try kinematics.positions(values: result.values, points: materials)
    let initialPositions = try kinematics.positions(values: [0, 0], points: materials)
    let initialDistance = simd_distance(initialPositions[1], targets[1].target)
    let firstDistance = simd_distance(positions[1], targets[1].target)
    #expect(firstDistance < initialDistance)
    let rightGradient = simd_dot(initialPositions[1] - targets[1].target, SIMD3(0, 0.1, 0)) / pow(0.0004, 2)
    let initialCost = 0.5 * pow(initialDistance / 0.0004, 2)
    let firstCost = 0.5 * pow(firstDistance / 0.0004, 2) + 0.5 * pow(result.values[1] * 0.001, 2)
    #expect(firstCost <= initialCost + 0.1 * rightGradient * result.values[1])
    #expect(simd_distance(positions[0], targets[0].target) > 0.009)
    #expect(step.blocks.map(\.parameterIndices) == [[0], [1]])
    #expect(step.blocks[0].acceptedFraction == 1)
    #expect(step.blocks[1].acceptedFraction > 1)
    let independent = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        pointTargets: [targets[1]], maximumIterations: 1)
    #expect(result.values[1] == independent.values[1])

    let twoSteps = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        pointTargets: targets, maximumIterations: 2)
    let independentTwoSteps = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        pointTargets: [targets[1]], maximumIterations: 2)
    let settled = try kinematics.positions(values: twoSteps.values, points: materials)
    #expect(twoSteps.values[1] == independentTwoSteps.values[1])
    #expect(simd_distance(settled[1], targets[1].target) <= ContactSolver.contactDistanceScaleMeters)
    #expect(twoSteps.termination == .iterationLimit)

    // The same independent solve with actual material geometry still uses the physical trust region.
    let geometry = solverClearanceGeometry(materials, surface: try solverBody(x: -1...(-0.8)))
    let limited = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 1)
    let limitedStep = try #require(limited.steps.first)
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let after = try kinematics.positions(values: limited.values, points: materials)
    #expect(limited.termination == .iterationLimit)
    #expect(limited.values[1] > 0)
    #expect(limitedStep.constraintSteps.count == 2)
    #expect(limitedStep.constraintSteps.allSatisfy { $0.maximumLinearMaterialStepMeters <= ContactSolver.maximumMaterialStepMeters })
    #expect(limitedStep.materialStepRejections > 0)
    #expect(limitedStep.maximumRejectedMaterialPointIndex == 1)
    #expect(limitedStep.blocks.allSatisfy { $0.acceptedFraction > 0 })
    #expect(limitedStep.sharedBacktrackingTrials <= 16)
    #expect(limitedStep.blocks[0].materialStepRejections == 0)
    #expect(limitedStep.blocks[1].materialStepRejections == limitedStep.materialStepRejections)
    #expect(zip(before, after).allSatisfy { simd_distance($0.0, $0.1) <= ContactSolver.maximumMaterialStepMeters })
}

@Test
func handContactSolverTriesTheQuadraticStepAfterABoxLimitedRelaxationFailsTheMaterialLimit() throws {
    let kinematics = try solverHinge(range: -0.1...0.024)
    let point = solverPoint([0.1, 0, 0])
    let target = ContactSolver.PointTarget(point: point, target: [0.1 * cos(0.018), 0.1 * sin(0.018), 0])
    let geometry = solverClearanceGeometry([point], surface: try solverBody(x: -1...(-0.8)))
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        clearanceGeometry: geometry, pointTargets: [target], maximumIterations: 1)
    let step = try #require(result.steps.first)
    let initialFraction = 0.024 / step.quadraticStep[0]
    #expect(initialFraction > 1 && initialFraction < 2)
    #expect(step.materialStepRejections == 1)
    #expect(step.blocks.count == 1 && step.blocks[0].acceptedFraction == 1)
    #expect(step.values[0] == step.quadraticStep[0])
    #expect(result.termination == .iterationLimit)
    #expect(result.maximumPointTargetDistanceMeters < simd_distance([0.1, 0, 0], target.target))
    #expect(result.maximumPointTargetDistanceMeters > ContactSolver.contactDistanceScaleMeters)
    let rejectedDistance = try #require(step.maximumRejectedMaterialStepMeters)
    #expect(abs(rejectedDistance - 0.2 * sin(0.024 / 2)) < 1e-12)

    let unrestricted = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
        pointTargets: [target], maximumIterations: 1)
    let relaxed = try #require(unrestricted.steps.first)
    #expect(relaxed.blocks[0].acceptedFraction > 1 && relaxed.blocks[0].acceptedFraction < 2)
    #expect(relaxed.values[0] <= 0.024)
    #expect(abs(relaxed.values[0] - relaxed.blocks[0].acceptedFraction * relaxed.quadraticStep[0]) < 1e-14)
}

@Test
func handContactSolverBoundedStepHandlesSimultaneousBoundsFixedDomainsAndNegativeZero() throws {
    let simultaneous = try ContactSolver.boundedStep(matrix: [1, 0, 0, 1],
        gradient: [-1, -1], lower: [-0.25, -0.25], upper: [0.25, 0.25]).get()
    #expect(simultaneous.step == [0.25, 0.25])
    #expect(simultaneous.maximumNormalizedKKTResidual == 0)
    let stationary = try ContactSolver.boundedStep(matrix: [1, 0, 0, 1],
        gradient: [1, 2], lower: [-0.0, 0], upper: [0.25, 0.25]).get()
    #expect(stationary.step == [0, 0])
    #expect(stationary.maximumNormalizedKKTResidual == 0)
    let fixed = try ContactSolver.boundedStep(matrix: [1, 0, 0, 1],
        gradient: [10, -20], lower: [0, -0.0], upper: [0, 0]).get()
    #expect(fixed.step == [0, 0])
    #expect(fixed.maximumNormalizedKKTResidual == 0)
}

@Test
func handContactSolverBoundedStepNeverReturnsAnUncheckedBudgetOrInvalidLinearSolve() throws {
    for budget in [0, 1] {
        #expect(throws: ContactSolver.BoundedStepFailure.iterationLimit) {
            try ContactSolver.boundedStep(matrix: [1.001, -0.9, -0.9, 1.001],
                gradient: [0.001, -0.01], lower: [0, -0.1], upper: [0.1, 0.1],
                maximumIterations: budget).get()
        }
    }
    let singular = ContactSolver.boundedStep(matrix: [0], gradient: [1], lower: [-0.25], upper: [0.25])
    switch singular {
    case .failure(.linearSolveFailure(let status)):
        #expect(status != 0)
    case .failure(.optimalityNotResolved):
        // Accelerate can return a buffer for this singular system; complete KKT must still reject it.
        break
    default:
        #expect(Bool(false))
    }
    for invalid in [Double.nan, Double.infinity, -Double.infinity] {
        #expect(throws: ContactSolver.BoundedStepFailure.nonfinite) {
            try ContactSolver.boundedStep(matrix: [invalid], gradient: [1], lower: [-0.25], upper: [0.25]).get()
        }
    }
    #expect(throws: ContactSolver.BoundedStepFailure.invalidInput) {
        try ContactSolver.boundedStep(matrix: [1], gradient: [1], lower: [0.1], upper: [0.25]).get()
    }
    #expect(throws: ContactSolver.BoundedStepFailure.invalidInput) {
        try ContactSolver.boundedStep(matrix: [1, 0, 0.1, 1], gradient: [0, 0],
            lower: [-0.25, -0.25], upper: [0.25, 0.25]).get()
    }
    #expect(throws: ContactSolver.BoundedStepFailure.invalidInput) {
        try ContactSolver.boundedStep(matrix: [], gradient: [1], lower: [-0.25], upper: [0.25]).get()
    }
}

@Test
func handContactSolverRetainsIndependentDescentWhileAnotherBlockActivatesCollision() throws {
    let kinematics = try solverIndependentBranches()
    let materials = [solverPoint([0.1, 0.02, -0.1], joint: 1), solverPoint([0.1, 0.0002, 0.1], joint: 2)]
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let targets = zip(materials, [0.015, -0.015]).enumerated().map { index, pair in
        ContactSolver.PointTarget(point: pair.0, target: solverRotateZ(before[index], pair.1))
    }
    // The same query group and surface do not couple two independent material points.
    let geometry = solverClearanceGeometry(materials, surface: try solverBody())
    let initial = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 0)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.blocks.map(\.parameterIndices) == [[0], [1]])
    #expect(trace.blocks[0].acceptedFraction > 0)
    #expect(trace.blocks[1].acceptedFraction > 0)
    #expect(trace.sharedBacktrackingTrials <= 16)
    let after = try kinematics.positions(values: result.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= ContactSolver.maximumMaterialStepMeters })
    #expect(try after.allSatisfy { try geometry.surfaces[0].signedDistance(to: $0).signedDistanceMeters >= ContactSolver.minimumSearchClearanceMeters })
    var directionalChange = 0.0
    for index in 0..<2 {
        let derivative = SIMD3(-before[index].y, before[index].x, 0)
        let gradient = simd_dot(before[index] - targets[index].target, derivative) / pow(0.0004, 2)
        let oldClearance = try solverEnumeratedClearance([before[index]], geometry:
            solverClearanceGeometry([materials[index]], surface: geometry.surfaces[0]))
        let newClearance = try solverEnumeratedClearance([after[index]], geometry:
            solverClearanceGeometry([materials[index]], surface: geometry.surfaces[0]))
        let oldObjective = oldClearance.objective + 0.5 * pow(simd_distance(before[index], targets[index].target) / 0.0004, 2)
        let newObjective = newClearance.objective + 0.5 * pow(simd_distance(after[index], targets[index].target) / 0.0004, 2)
            + 0.5 * pow(result.values[index] * 0.001, 2)
        #expect(newObjective <= oldObjective + 0.1 * gradient * result.values[index])
        directionalChange += gradient * result.values[index]
    }
    #expect(result.objective <= initial.objective + 0.1 * directionalChange)
    #expect(result.termination == .iterationLimit)
}

@Test
func handContactSolverRejectsAllOverlongBlocksInOneSharedTrial() throws {
    let kinematics = try solverIndependentBranches()
    let materials = [solverPoint([0.1, 0, 0], joint: 1), solverPoint([0.2, 0, 0], joint: 2)]
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let targets = materials.indices.map {
        ContactSolver.PointTarget(point: materials[$0], target: solverRotateZ(before[$0], 0.04))
    }
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: solverBody(x: -1...(-0.8))),
        pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.sharedBacktrackingTrials <= 16)
    #expect(trace.materialStepRejections > 0)
    #expect(trace.blocks.allSatisfy { $0.acceptedFraction > 0 && $0.materialStepRejections > 0 })
    let rejected = try #require(result.constraintTrials.first { !$0.rejectedMaterialIndices.isEmpty })
    #expect(Set(rejected.rejectedMaterialIndices) == [0, 1])
    #expect(rejected.rejectedMaterialDistances.allSatisfy { $0 > ContactSolver.maximumMaterialStepMeters })
    #expect(trace.constraintSteps.allSatisfy { $0.maximumLinearMaterialStepMeters <= ContactSolver.maximumMaterialStepMeters })
    #expect(trace.blocks.map(\.maximumRejectedMaterialPointIndex) == [0, 1])
    #expect(trace.maximumRejectedMaterialPointIndex == 1)
    let after = try kinematics.positions(values: result.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= ContactSolver.maximumMaterialStepMeters })
}

@Test(arguments: [false, true])
func handContactSolverStructuralBlocksRespectSharedVariableAndFixedAncestors(_ fixed: Bool) throws {
    let kinematics = try ContactKinematics(joints: [
        solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0)
    ], rotations: [
        .init(joint: 0, axis: [0, 0, 1], range: fixed ? 0...0 : -0.5...0.5),
        .init(joint: 1, axis: [0, 0, 1], range: -0.5...0.5),
        .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5)
    ])
    let materials = [solverPoint([0.1, 0.02, -0.1], joint: 1), solverPoint([0.1, 0.02, 0.1], joint: 2)]
    let before = try kinematics.positions(values: [0, 0, 0], points: materials)
    let targets = materials.indices.map {
        ContactSolver.PointTarget(point: materials[$0], target: solverRotateZ(before[$0], 0.015))
    }
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0, 0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: solverBody()),
        pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.blocks.map(\.parameterIndices) == (fixed ? [[1], [2]] : [[0, 1, 2]]))
    if fixed { #expect(result.values[0] == 0) }
}

@Test(arguments: [0.0, 1e-300, 0.5])
func handContactSolverUsesAllInfluenceAncestorsEvenForUnqueriedStationaryMaterials(_ secondWeight: Double) throws {
    let kinematics = try solverIndependentBranches()
    let materials = [solverPoint([0.1, 0.02, 0], joint: 1), solverPoint([0.1, 0.02, 0.1], joint: 2)]
    // This unqueried point is on both rotation axes: its current Jacobian is exactly zero.
    let mixed = ContactKinematics.MaterialPoint(influences: [
        .init(joint: 1, localPosition: [0, 0, 0, 1], weight: 1),
        .init(joint: 2, localPosition: [0, 0, 0, 1], weight: secondWeight)
    ])
    let derivative = try kinematics.evaluate(values: [0, 0], points: [mixed])
    #expect(derivative.pointJacobians[0] == [.zero, .zero])
    let geometry = ContactSolver.ClearanceGeometry(points: materials + [mixed],
        groups: [.init(pointIndices: [0, 1], surfaceIndex: 0)], surfaces: [try solverBody()])
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let targets = materials.indices.map {
        ContactSolver.PointTarget(point: materials[$0], target: solverRotateZ(before[$0], 0.015))
    }
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.blocks.map(\.parameterIndices) == (secondWeight == 0 ? [[0], [1]] : [[0, 1]]))
}

@Test
func handContactSolverRegionNormalJoinsAllFacetVerticesBeforeItIsActive() throws {
    let kinematics = try solverIndependentBranches()
    let vertices = [solverPoint([0.1, 0.02, -0.01]), solverPoint([0.11, 0.02, -0.01], joint: 1),
                    solverPoint([0.1, 0.02, 0.01], joint: 2)]
    let cap = try solverCap()
    let contact = ContactSolver.Contact(vertices: vertices, barycentric: [1, 0, 0], cap: cap)
    let initial = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact], maximumIterations: 0)
    #expect(initial.maximumNormalViolation == 0)
    let targets: [ContactSolver.PointTarget] = [
        .init(point: vertices[1], target: solverRotateZ([0.11, 0.02, -0.01], 0.01)),
        .init(point: vertices[2], target: solverRotateZ([0.1, 0.02, 0.01], -0.01))
    ]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.blocks.map(\.parameterIndices) == [[0, 1]])
    let posed = try kinematics.positions(values: result.values, points: vertices)
    let actual = try cap.closestContact(to: PianoContactGeometry.Triangle(posed[0], posed[1], posed[2]))
    #expect(abs(result.maximumContactDistanceMeters - actual.distanceMeters) < 1e-12)
    #expect(result.maximumContactDistanceMeters < initial.maximumContactDistanceMeters)
    #expect(result.termination != .residualThresholdsReached)
}

@Test
func handContactSolverKeepsConstantRowsInTheGlobalDecreaseAndPhysicalGates() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.1...0.1)])
    let moving = ContactSolver.PointTarget(point: solverPoint([0.1, 0, 0], joint: 1),
        target: solverRotateZ([0.1, 0, 0], 0.01))
    for constantDistance in [0.01, 1e100] {
        let targets = [moving, ContactSolver.PointTarget(point: solverPoint(.zero), target: [0, constantDistance, 0])]
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            pointTargets: targets, maximumIterations: 1)
        #expect(result.termination != .residualThresholdsReached)
        #expect(result.maximumPointTargetDistanceMeters == constantDistance)
        if constantDistance == 1e100 {
            // Block descent is real, but cannot pass the original total-objective comparison at this scale.
            #expect(result.values == [0] && result.steps.isEmpty)
            #expect(result.termination == .noEffectiveStep)
        } else {
            #expect(result.values[0] > 0 && result.steps.count == 1)
        }
    }
}

@Test
func handContactSolverKeepsGlobalThresholdAcceptanceAheadOfBlockArmijo() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 0, 1], range: 0...0.01),
                    .init(joint: 2, axis: [0, 0, 1], range: -0.1...0.1)])
    let targets: [ContactSolver.PointTarget] = [
        .init(point: solverPoint([0.1, 0, 0], joint: 1), target: solverRotateZ([0.1, 0, 0], 0.01)),
        .init(point: solverPoint([0.1, 0, 0], joint: 2), target: solverRotateZ([0.1, 0, 0], 0.001))
    ]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(result.termination == .residualThresholdsReached)
    #expect(trace.sharedBacktrackingTrials == 1)
    #expect(trace.blocks[1].acceptedFraction == 2)
    let before = SIMD3<Double>(0.1, 0, 0)
    let after = solverRotateZ(before, result.values[1])
    let oldCost = 0.5 * pow(simd_distance(before, targets[1].target) / 0.0004, 2)
    let newCost = 0.5 * pow(simd_distance(after, targets[1].target) / 0.0004, 2)
        + 0.5 * pow(result.values[1] * 0.001, 2)
    let gradient = simd_dot(before - targets[1].target, SIMD3(0, 0.1, 0)) / pow(0.0004, 2)
    #expect(newCost > oldCost + 0.1 * gradient * result.values[1])
    #expect(result.maximumPointTargetDistanceMeters <= ContactSolver.contactDistanceScaleMeters)
}

@Test
func handContactSolverLastSharedTrialCanKeepOnlyPreviouslyAcceptedBlocks() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 0, 1], range: 0...0.01),
                    .init(joint: 2, axis: [0, 0, 1], range: 0...0.2)])
    let materials = [solverPoint([0.1, 0.02, 0], joint: 1), solverPoint([0, 0.00002, 0], joint: 2)]
    let targets: [ContactSolver.PointTarget] = [
        .init(point: materials[0], target: solverRotateZ([0.1, 0.02, 0], 0.01)),
        .init(point: solverPoint([0.01, 0, 0], joint: 2), target: solverRotateZ([0.01, 0, 0], 0.1))
    ]
    let geometry = solverClearanceGeometry(materials, surface: try solverBody(x: -0.01...0.01))
    let initial = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 0)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.sharedBacktrackingTrials == 16)
    #expect(trace.blocks[0].acceptedFraction > 0 && trace.blocks[1].acceptedFraction == 0)
    // The boundary point has zero first derivative, but every nonzero rotation lowers it.
    #expect(trace.quadraticStep[1] > 0 && result.values[1] == 0)
    #expect(result.constraintTrials.count == 16)
    #expect(result.constraintTrials.dropLast().allSatisfy { !$0.accepted })
    #expect(result.constraintTrials.last?.accepted == true)
    #expect(result.values[0] == 0.01)
    #expect(result.termination == .iterationLimit)
    #expect(result.maximumPointTargetDistanceMeters > ContactSolver.contactDistanceScaleMeters)
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let after = try kinematics.positions(values: result.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= ContactSolver.maximumMaterialStepMeters })
    let derivative = SIMD3(-0.02, 0.1, 0.0)
    let gradient = simd_dot(before[0] - targets[0].target, derivative) / pow(0.0004, 2)
    #expect(result.objective <= initial.objective + 0.1 * gradient * result.values[0])
}

@Test
func handContactSolverStructuralPreparationPreservesInvalidInputAndCancellationErrors() async throws {
    let kinematics = try solverIndependentBranches()
    let invalid = ContactKinematics.MaterialPoint(influences: [
        .init(joint: Int.max, localPosition: [0, 0, 0, 1], weight: 0),
        .init(joint: 1, localPosition: [0.1, 0, 0, 1], weight: 1)
    ])
    #expect(throws: ContactKinematics.Failure.invalidMaterialPoint(0)) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
            pointTargets: [.init(point: invalid, target: .zero)])
    }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
            pointTargets: [.init(point: solverPoint([0.1, 0, 0], joint: 1), target: [0, 0.1, 0])])
    }
    do {
        _ = try await task.value
        Issue.record("Cancellation must leave the solver without an accepted result.")
    } catch is CancellationError {
        // Expected before structural analysis or any search step.
    }
}

@Test
func handContactSolverTangentialPreferenceHasNoNormalCostOnSlopedAffineCaps() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let transforms = [matrix_identity_double4x4,
        simd_double4x4([2, 0.6, 0, 0], [0.2, 3, 0.1, 0], [0, -0.4, 0.5, 0], [0.03, 0.7, -0.02, 1])]
    for transform in transforms {
        let x = SIMD3(transform[0].x, transform[0].y, transform[0].z)
        let z = SIMD3(transform[2].x, transform[2].y, transform[2].z)
        let normal = simd_normalize(simd_cross(z, x))
        let u = simd_normalize(x), v = simd_normalize(simd_cross(normal, u))
        let reference = solverMapped([0.02, 0, -0.03], by: transform)
        let cap = try PianoContactGeometry.KeyCap(triangles:
            solverCapTriangles(x: -0.2...0.2, z: -0.2...0.2).map {
                .init(solverMapped($0.a, by: transform), solverMapped($0.b, by: transform), solverMapped($0.c, by: transform))
            })
        for height in [-0.01, 0, 0.01] {
            for tangentLength in [0.0, 0.011] {
                let center = reference + height * normal + tangentLength * u + (tangentLength / 2) * v
                let modelCenter = solverMapped(center, by: simd_inverse(transform))
                let contact = solverContact(center: modelCenter, cap: cap, size: 0.0005)
                let baseline = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [contact],
                                                      modelToContact: transform, maximumIterations: 0)
                for scale in [0.01, 0.03] {
                    let preferred = ContactSolver.Contact(vertices: contact.vertices, barycentric: contact.barycentric,
                        cap: cap, tangentialPreference: .init(locationXZ: [reference.x, reference.z], scaleMeters: scale))
                    let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [preferred],
                                                        modelToContact: transform, maximumIterations: 0)
                    // The two orthonormal tangent coordinates give an independent scalar cost.
                    let expected = 0.5 * (pow(tangentLength, 2) + pow(tangentLength / 2, 2)) / pow(scale, 2)
                    #expect(abs(result.objective - baseline.objective - expected) < 1e-9)
                    #expect(result.maximumContactDistanceMeters == baseline.maximumContactDistanceMeters)
                    #expect(result.maximumNormalViolation == baseline.maximumNormalViolation)
                    #expect(result.termination == baseline.termination && result.values == baseline.values)
                }
            }
        }
    }
}

@Test
func handContactSolverTangentialPreferenceDifferentiatesTheActualAffineMaterialPoint() throws {
    let kinematics = try solverHinge(axis: [0, 1, 0])
    let radius = 0.1, height = 0.004, targetAngle = 0.13, scale = 0.025
    let transforms = [matrix_identity_double4x4,
        simd_double4x4([2, 0.6, 0, 0], [0.2, 3, 0.1, 0], [0, -0.4, 0.5, 0], [0.03, 0.7, -0.02, 1])]
    for transform in transforms {
        let x = SIMD3(transform[0].x, transform[0].y, transform[0].z)
        let z = SIMD3(transform[2].x, transform[2].y, transform[2].z)
        let n = simd_normalize(simd_cross(z, x)), u = simd_normalize(x)
        let v = simd_normalize(simd_cross(n, u))
        let cap = try PianoContactGeometry.KeyCap(triangles:
            solverCapTriangles(x: -0.2...0.2, z: -0.2...0.2).map {
                .init(solverMapped($0.a, by: transform), solverMapped($0.b, by: transform), solverMapped($0.c, by: transform))
            })
        let reference = solverMapped([radius * cos(targetAngle), 0, -radius * sin(targetAngle)], by: transform)
        let plain = solverContact(center: [radius, height, 0], cap: cap)
        let contact = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric, cap: cap,
            tangentialPreference: .init(locationXZ: [reference.x, reference.z], scaleMeters: scale))
        for angle in [-0.07, 0.2] {
            let p = solverMapped([radius * cos(angle), height, -radius * sin(angle)], by: transform)
            let d4 = transform * SIMD4(-radius * sin(angle), 0, -radius * cos(angle), 0)
            let dp = SIMD3(d4.x, d4.y, d4.z)
            let error = SIMD2(simd_dot(p - reference, u), simd_dot(p - reference, v)) / scale
            let derivative = SIMD2(simd_dot(dp, u), simd_dot(dp, v)) / scale
            let gradient = simd_dot(error, derivative)
            let epsilon = 1e-6
            let plus = try ContactSolver.solve(kinematics: kinematics, initial: [angle + epsilon],
                contacts: [contact], modelToContact: transform, maximumIterations: 0)
            let minus = try ContactSolver.solve(kinematics: kinematics, initial: [angle - epsilon],
                contacts: [contact], modelToContact: transform, maximumIterations: 0)
            let plainPlus = try ContactSolver.solve(kinematics: kinematics, initial: [angle + epsilon],
                contacts: [plain], modelToContact: transform, maximumIterations: 0)
            let plainMinus = try ContactSolver.solve(kinematics: kinematics, initial: [angle - epsilon],
                contacts: [plain], modelToContact: transform, maximumIterations: 0)
            // Isolate the added soft cost; finite-cap distance rounding at fixed normal height is unrelated.
            let addedDerivative = ((plus.objective - plainPlus.objective) - (minus.objective - plainMinus.objective))
                / (2 * epsilon)
            #expect(abs(addedDerivative - gradient) < 1e-6)
            let one = try ContactSolver.solve(kinematics: kinematics, initial: [angle],
                contacts: [contact], modelToContact: transform, maximumIterations: 1)
            // Rotation around this plane normal cannot close the physical height gap.
            // A correct soft derivative must not turn that unattainable contact into success.
            #expect(one.maximumContactDistanceMeters > ContactSolver.contactDistanceScaleMeters)
            #expect(one.termination != .residualThresholdsReached)
        }
    }
}

@Test
func handContactSolverRejectsInvalidOrUnsupportedTangentialReferences() throws {
    let kinematics = try solverHinge()
    let cap = try solverCap()
    let plain = solverContact(center: .zero, cap: cap)
    var locations: [SIMD2<Double>] = [[0.201, 0], [0, -0.201], [.greatestFiniteMagnitude, 0]]
    for value in [Double.nan, Double.infinity, -Double.infinity] {
        locations += [[value, 0], [0, value]]
    }
    for location in locations {
        let contact = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric, cap: cap,
            tangentialPreference: .init(locationXZ: location, scaleMeters: 0.01))
        #expect(throws: ContactSolver.Failure.invalidContact(1)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [plain, contact])
        }
    }
    for scale in [0.0, -0.0, -0.01, .nan, .infinity, -.infinity] {
        let contact = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric, cap: cap,
            tangentialPreference: .init(locationXZ: .zero, scaleMeters: scale))
        #expect(throws: ContactSolver.Failure.invalidContact(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [contact])
        }
    }
    let hole = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric, cap: try solverRingCap(),
        tangentialPreference: .init(locationXZ: .zero, scaleMeters: 0.01))
    #expect(throws: ContactSolver.Failure.invalidContact(0)) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [hole])
    }
    for location: SIMD2<Double> in [[-0.2, -0.2], [0.2, 0], [0, 0.2]] {
        let contact = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric, cap: cap,
            tangentialPreference: .init(locationXZ: location, scaleMeters: 0.01))
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [contact])
        #expect(result.termination == .residualThresholdsReached && result.iterations == 0)
    }
    let overflow = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric, cap: cap,
        tangentialPreference: .init(locationXZ: [0.01, 0], scaleMeters: .leastNonzeroMagnitude))
    #expect(throws: ContactSolver.Failure.nonfiniteEvaluation) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [overflow])
    }
}

@Test
func handContactSolverTangentialPreferenceNeverBecomesAPhysicalGate() throws {
    let cap = try solverCap()
    let plain = solverContact(center: [0.1, 0, 0], cap: cap)
    let preference = ContactSolver.TangentialPreference(locationXZ: [-0.1, 0.1], scaleMeters: 0.001)
    let preferred = ContactSolver.Contact(vertices: plain.vertices, barycentric: plain.barycentric,
                                         cap: cap, tangentialPreference: preference)
    let configurations: [(ContactKinematics, [Double])] = [
        (try ContactKinematics(joints: [solverJoint()], rotations: []), []),
        (try solverHinge(range: 0...0), [0]), (try solverHinge(), [0])
    ]
    for (kinematics, initial) in configurations {
        let result = try ContactSolver.solve(kinematics: kinematics, initial: initial, contacts: [preferred])
        #expect(result.termination == .residualThresholdsReached && result.iterations == 0)
        #expect(result.values == initial && result.steps.isEmpty && result.objective > 20_000)
    }
    let fixed = try ContactKinematics(joints: [solverJoint()], rotations: [])
    for center: SIMD3<Double> in [[0, 0.01, 0], [0.21, 0, 0]] {
        let contact = solverContact(center: center, cap: cap)
        let withPreference = ContactSolver.Contact(vertices: contact.vertices, barycentric: contact.barycentric, cap: cap,
            tangentialPreference: .init(locationXZ: .zero, scaleMeters: 0.01))
        let result = try ContactSolver.solve(kinematics: fixed, initial: [], contacts: [withPreference])
        #expect(result.termination == .noEffectiveStep)
        #expect(result.maximumContactDistanceMeters > ContactSolver.contactDistanceScaleMeters)
    }
    let upward = ContactSolver.Contact(vertices: [plain.vertices[0], plain.vertices[2], plain.vertices[1]],
        barycentric: plain.barycentric, cap: cap, tangentialPreference: preference)
    let badNormal = try ContactSolver.solve(kinematics: fixed, initial: [], contacts: [upward])
    #expect(badNormal.termination == .noEffectiveStep && badNormal.maximumNormalViolation > 0)
    let buried = try ContactSolver.solve(kinematics: fixed, initial: [], contacts: [preferred],
        clearanceGeometry: solverClearanceGeometry([solverPoint([0, -0.01, 0])], surface: try solverBody()))
    #expect(buried.termination == .noEffectiveStep && buried.maximumClearanceDeficitMeters > 0)
    let target = ContactSolver.PointTarget(point: solverPoint(.zero), target: [0.01, 0, 0])
    let unmetTarget = try ContactSolver.solve(kinematics: fixed, initial: [], contacts: [preferred], pointTargets: [target])
    #expect(unmetTarget.termination == .noEffectiveStep && unmetTarget.maximumPointTargetDistanceMeters == 0.01)
}

@Test
func handContactSolverTangentialRowsPreserveIndependentPhysicalProgressAndMaterialLimits() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.5...0.5),
                    .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5)])
    let cap = try solverCap(x: -0.4...0.4, z: -0.4...0.4)
    let radii = [0.1, 0.2], angles = [0.015, 0.04], scale = 0.01
    let contacts = (0..<2).map { index -> ContactSolver.Contact in
        let vertices = solverTriangle(center: [radii[index], 0.01, 0]).map { point in
            ContactKinematics.MaterialPoint(influences: point.influences.map {
                .init(joint: index + 1, localPosition: $0.localPosition, weight: $0.weight)
            })
        }
        return .init(vertices: vertices, barycentric: SIMD3(repeating: 1.0 / 3), cap: cap,
            tangentialPreference: .init(locationXZ: [radii[index] * cos(angles[index]), -radii[index] * sin(angles[index])],
                                       scaleMeters: scale))
    }
    let materials = contacts.flatMap(\.vertices)
    let geometry = solverClearanceGeometry(materials, surface: try solverBody(x: -0.4...0.4, z: -0.4...0.4))
    let initial = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: contacts,
                                         clearanceGeometry: geometry, maximumIterations: 0)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: contacts,
                                        clearanceGeometry: geometry, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.blocks.map(\.parameterIndices) == [[0], [1]])
    #expect(trace.blocks.allSatisfy { $0.acceptedFraction > 0 })
    #expect(trace.sharedBacktrackingTrials <= 16)
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let after = try kinematics.positions(values: result.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= ContactSolver.maximumMaterialStepMeters })
    #expect(try after.allSatisfy { try geometry.surfaces[0].signedDistance(to: $0).signedDistanceMeters >= ContactSolver.minimumSearchClearanceMeters })
    for index in 0..<2 {
        let alone = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contacts[index]],
                                           clearanceGeometry: geometry, maximumIterations: 1)
        #expect(result.values[index] == alone.values[index])
        #expect(result.values[index] < 0)
    }
    #expect(result.maximumContactDistanceMeters < initial.maximumContactDistanceMeters)
    #expect(result.termination == .iterationLimit && result.maximumContactDistanceMeters > ContactSolver.contactDistanceScaleMeters)
}


@Test
func handContactSolverFindsMaterialInsideTheBodyOutsideItsFiniteCapProjection() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let point = SIMD3(0.0107, -0.007, 0)
    let cap = try solverCap(x: -0.01...0.01, z: -0.05...0.05)
    let surface = try PianoContactGeometry.ClosedSurface(triangles:
        solverBodyTriangles(x: -0.012...0.012, y: -0.01...0, z: -0.05...0.05, topX: -0.01...0.01))
    #expect(try !cap.projectedMargin(at: point).projectionInside)
    #expect(try cap.verticalContact(at: point) == nil)
    let expectedMargin = (point.x + 0.2 * point.y - 0.01) / sqrt(1.04)
    let actual = try surface.signedDistance(to: point)
    #expect(actual.isInside && abs(actual.signedDistanceMeters - expectedMargin) < 1e-14)
    #expect(simd_distance(actual.gradient, simd_normalize(SIMD3(1, 0.2, 0))) < 1e-12)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: solverClearanceGeometry([solverPoint(point)], surface: surface))
    let deficit = ContactSolver.minimumSearchClearanceMeters - expectedMargin
    #expect(result.termination == .noEffectiveStep)
    #expect(abs(result.maximumClearanceDeficitMeters - deficit) < 1e-14)
    #expect(abs(result.objective - 0.5 * pow(deficit / ContactSolver.clearanceDeficitScaleMeters, 2)) < 1e-8)

    let moving = try solverHinge(range: 0...0.2)
    let materials = [solverPoint(point)]
    let escaped = try ContactSolver.solve(kinematics: moving, initial: [0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: surface), maximumIterations: 24)
    #expect(escaped.termination == .residualThresholdsReached && !escaped.steps.isEmpty)
    #expect(escaped.maximumClearanceDeficitMeters == 0 && escaped.objective < result.objective)
    let after = try moving.positions(values: escaped.values, points: materials)[0]
    let separation = try surface.signedDistance(to: after)
    #expect(!separation.isInside && separation.signedDistanceMeters >= ContactSolver.minimumSearchClearanceMeters)
    var previous = point
    for step in escaped.steps {
        let current = try moving.positions(values: step.values, points: materials)[0]
        #expect(simd_distance(previous, current) <= ContactSolver.maximumMaterialStepMeters)
        previous = current
    }
}

@Test
func handContactSolverUsesAllSixFiniteBodyFacesAndLeavesExteriorBelowItClear() throws {
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let surface = try solverBody(x: -0.1...0.2, y: -0.2...0, z: -0.3...0.4)
    let facets: [(SIMD3<Double>, SIMD3<Double>)] = [
        ([-0.1, -0.1, 0.05], [-1, 0, 0]), ([0.2, -0.1, 0.05], [1, 0, 0]),
        ([0.05, -0.2, 0.05], [0, -1, 0]), ([0.05, 0, 0.05], [0, 1, 0]),
        ([0.05, -0.1, -0.3], [0, 0, -1]), ([0.05, -0.1, 0.4], [0, 0, 1])
    ]
    for (facePoint, outward) in facets {
        for gap in [-0.0003, 0, 0.0003] {
            let point = facePoint + gap * outward
            let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
                clearanceGeometry: solverClearanceGeometry([solverPoint(point)], surface: surface))
            let deficit = max(0, ContactSolver.minimumSearchClearanceMeters - gap)
            #expect(abs(result.maximumClearanceDeficitMeters - deficit) < 1e-13)
            #expect(abs(result.objective - 0.5 * pow(deficit / ContactSolver.clearanceDeficitScaleMeters, 2)) < 1e-8)
            #expect(result.termination == (gap >= ContactSolver.minimumSearchClearanceMeters
                ? .residualThresholdsReached : .noEffectiveStep))
            let distance = try surface.signedDistance(to: point)
            #expect(abs(distance.signedDistanceMeters - gap) < 1e-13)
            if gap != 0 { #expect(simd_distance(distance.gradient, outward) < 1e-10) }
        }
    }
    let below = SIMD3(0.05, -0.21, 0.05)
    let cap = try solverCap(x: -0.1...0.2, z: -0.3...0.4)
    #expect(try cap.projectedMargin(at: below).projectionInside)
    #expect(try cap.closestContact(to: below).signedNormalGapMeters < -0.2)
    let clear = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
        clearanceGeometry: solverClearanceGeometry([solverPoint(below)], surface: surface))
    #expect(clear.termination == .residualThresholdsReached && clear.maximumClearanceDeficitMeters == 0)
}

@Test
func handContactSolverCompleteBodyMarginDifferentiatesTheActualAffineMaterialPoint() throws {
    let kinematics = try solverHinge(axis: [0, 1, 0])
    let local = SIMD3(0.0998, -0.04, 0.05)
    let material = solverPoint(local)
    let transforms = [matrix_identity_double4x4,
        simd_double4x4([2, 0.6, 0, 0], [0.2, 3, 0.1, 0], [0, -0.4, 0.5, 0], [0.03, 0.7, -0.02, 1]),
        simd_double4x4([-2, 0.6, 0, 0], [0.2, 3, 0.1, 0], [0, -0.4, 0.5, 0], [0.03, 0.7, -0.02, 1])]
    for transform in transforms {
        let triangles = solverBodyTriangles(x: -0.2...0.1, y: -0.2...0, z: -0.2...0.2).map {
            PianoContactGeometry.Triangle(solverMapped($0.a, by: transform),
                solverMapped($0.b, by: transform), solverMapped($0.c, by: transform))
        }
        let surface = try PianoContactGeometry.ClosedSurface(triangles: triangles)
        let geometry = solverClearanceGeometry([material], surface: surface)
        let inverseNormal = simd_transpose(simd_inverse(transform)) * SIMD4<Double>(1, 0, 0, 0)
        let normal = simd_normalize(SIMD3(inverseNormal.x, inverseNormal.y, inverseNormal.z))
        let point = solverMapped(local, by: transform), face = solverMapped([0.1, local.y, local.z], by: transform)
        let dp4 = transform * SIMD4(local.z, 0, -local.x, 0)
        let derivative = simd_dot(normal, SIMD3(dp4.x, dp4.y, dp4.z))
        let margin = simd_dot(point - face, normal)
        let residual = (ContactSolver.minimumSearchClearanceMeters - margin) / ContactSolver.clearanceDeficitScaleMeters
        let row = -derivative / ContactSolver.clearanceDeficitScaleMeters
        let gradient = residual * row
        let epsilon = 1e-7
        let plus = try ContactSolver.solve(kinematics: kinematics, initial: [epsilon], contacts: [],
            clearanceGeometry: geometry, modelToContact: transform, maximumIterations: 0)
        let minus = try ContactSolver.solve(kinematics: kinematics, initial: [-epsilon], contacts: [],
            clearanceGeometry: geometry, modelToContact: transform, maximumIterations: 0)
        #expect(abs((plus.objective - minus.objective) / (2 * epsilon) - gradient) < 1e-4)
        let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: geometry, modelToContact: transform, maximumIterations: 1)
        let step = try #require(result.steps.first)
        let hessian = row * row + 1e-6
        let expected = -gradient / (hessian + step.blocks[0].damping * max(1, hessian))
        #expect(abs(step.quadraticStep[0] - min(0.25, max(-0.25, expected))) < 1e-10)
        #expect(step.objectiveAfter < step.objectiveBefore)
        let after = solverMapped(try kinematics.positions(values: result.values, points: [material])[0], by: transform)
        #expect(simd_distance(point, after) <= ContactSolver.maximumMaterialStepMeters)
    }
}

@Test(arguments: [false, true])
func handContactSolverMaterialBoundaryCannotConsumeAnotherBlocksPhysicalProgress(_ reverse: Bool) throws {
    let kinematics = try solverIndependentBranches()
    let hardJoint = reverse ? 2 : 1, longJoint = reverse ? 1 : 2
    let hardMaterial = solverPoint([-0.1, 0.00002, 0], joint: hardJoint)
    let longMaterial = solverPoint([1, 0, 0], joint: longJoint)
    let hardTarget = ContactSolver.PointTarget(point: solverPoint([0.01, 0, 0], joint: hardJoint),
        target: solverRotateZ([0.01, 0, 0], 0.1))
    let longTarget = ContactSolver.PointTarget(point: solverPoint([0.1, 0, 0], joint: longJoint),
        target: solverRotateZ([0.1, 0, 0], 0.04))
    let surface = try solverBody(x: -0.11...(-0.09))
    let isolated = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: solverClearanceGeometry([hardMaterial], surface: surface),
        pointTargets: [hardTarget], maximumIterations: 1)
    let materials = [hardMaterial, longMaterial]
    let combined = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: surface),
        pointTargets: [hardTarget, longTarget], maximumIterations: 1)
    let hard = hardJoint - 1
    let together = try #require(combined.steps.first)
    // At the exact clearance boundary, the hard target points into the body.
    // Its zero feasible direction cannot suppress the independent long material.
    #expect(isolated.steps.isEmpty && isolated.values[hard] == 0)
    #expect(isolated.termination == .noEffectiveStep)
    #expect(combined.values[hard] == 0)
    #expect(combined.values[longJoint - 1] > 0)
    #expect(together.blocks[hard].acceptedFraction == 0)
    #expect(together.sharedBacktrackingTrials <= 16)
    #expect(together.blocks[longJoint - 1].materialStepRejections > 0)
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let after = try kinematics.positions(values: combined.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= ContactSolver.maximumMaterialStepMeters })
    #expect(combined.termination == .iterationLimit)
}

@Test(arguments: [false, true])
func handContactSolverBlockedPhysicalDirectionDoesNotBorrowTheOtherBlocksProgress(_ reverse: Bool) throws {
    let kinematics = try solverIndependentBranches()
    let stalledJoint = reverse ? 2 : 1, advancingJoint = reverse ? 1 : 2
    let materials = [solverPoint([-1, 0.00002, 0], joint: stalledJoint),
                     solverPoint([0.1, 0.02, 0], joint: advancingJoint)]
    let targets: [ContactSolver.PointTarget] = [
        .init(point: solverPoint([0.01, 0, 0], joint: stalledJoint),
              target: solverRotateZ([0.01, 0, 0], 0.1)),
        .init(point: materials[1], target: solverRotateZ([0.1, 0.02, 0], 0.1))
    ]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: solverBody(x: -1.01...(-0.99))),
        pointTargets: targets, maximumIterations: 2)
    let first = try #require(result.steps.first)
    let second = try #require(result.steps.count == 2 ? result.steps.last : nil)
    let stalled = stalledJoint - 1, advancing = advancingJoint - 1
    #expect(first.blocks[stalled].acceptedFraction == 0)
    #expect(first.blocks[advancing].acceptedFraction > 0)
    // The same exact physical boundary remains binding after the other block advances.
    #expect(first.quadraticStep[stalled] == 0 && second.quadraticStep[stalled] == 0)
    #expect(second.values[stalled] == 0)
    #expect(second.blocks[stalled].acceptedFraction == 0)
    #expect(second.blocks[advancing].acceptedFraction > 0)
    #expect(second.values[advancing] > first.values[advancing])
    #expect(result.steps.allSatisfy { $0.sharedBacktrackingTrials <= 16 })
    #expect(result.termination == .iterationLimit)
}

@Test
func handContactSolverLinearMaterialTrustAvoidsKnownDegeneracyWhileAnotherBlockAdvances() throws {
    let kinematics = try solverIndependentBranches()
    let moving = solverPoint([1, 0, 0], joint: 1)
    // At the first boxed trial the moving vertex exactly meets this fixed vertex.
    let coincident = try kinematics.positions(values: [0.25, 0], points: [moving])[0]
    let contact = try ContactSolver.Contact(
        vertices: [solverPoint(.zero), moving, solverPoint(coincident)],
        barycentric: [1, 0, 0], cap: solverCap())
    let otherMaterial = solverPoint([0.1, 0, 0], joint: 2)
    let otherTarget = ContactSolver.PointTarget(point: otherMaterial,
        target: solverRotateZ([0.1, 0, 0], 0.01))
    let isolated = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        clearanceGeometry: .init(points: [otherMaterial], groups: [], surfaces: []),
        pointTargets: [otherTarget], maximumIterations: 1)
    let materials = [moving, otherMaterial]
    let combined = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        clearanceGeometry: .init(points: materials, groups: [], surfaces: []),
        pointTargets: [.init(point: moving, target: solverRotateZ([1, 0, 0], 1)), otherTarget],
        maximumIterations: 1)
    let alone = try #require(isolated.steps.first), together = try #require(combined.steps.first)
    #expect(throws: PianoContactGeometry.GeometryError.nonfiniteGeometry) {
        try ContactSolver.solve(kinematics: kinematics, initial: [0.25, 0], contacts: [contact], maximumIterations: 0)
    }
    #expect(together.quadraticStep[0] < 0.25)
    #expect(combined.values[1] > 0)
    #expect(together.constraintSteps.allSatisfy { $0.maximumLinearMaterialStepMeters <= ContactSolver.maximumMaterialStepMeters })
    // The whole region belongs to its moving vertex's block, even though its soft material anchor is fixed.
    #expect(together.blocks.map(\.parameterIndices) == [[0], [1]])
    #expect(together.blocks[0].materialStepRejections > 0)
    #expect(together.blocks[1].materialStepRejections == 0)
    #expect(together.blocks[1].acceptedFraction == alone.blocks[1].acceptedFraction)
    #expect(abs(combined.values[1] - isolated.values[1]) < 1e-14)
    #expect(together.sharedBacktrackingTrials <= 16)
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let after = try kinematics.positions(values: combined.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= ContactSolver.maximumMaterialStepMeters })
    #expect(combined.termination == .iterationLimit)
}

@Test
func handContactSolverIdleAndBlockedBranchesStayFixedWhileAnotherBranchAdvances() throws {
    let kinematics = try ContactKinematics(
        joints: [solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0), solverJoint(parent: 0)],
        rotations: (1...3).map { .init(joint: $0, axis: [0, 0, 1], range: -0.5...0.5) })
    let materials = [solverPoint([-1, 0.00002, 0], joint: 1),
                     solverPoint([0.1, 0.02, 0], joint: 2),
                     solverPoint([0.05, 0.04, 0], joint: 3)]
    let targets: [ContactSolver.PointTarget] = [
        .init(point: solverPoint([0.01, 0, 0], joint: 1), target: solverRotateZ([0.01, 0, 0], 0.1)),
        .init(point: materials[1], target: solverRotateZ([0.1, 0.02, 0], 0.1)),
        .init(point: materials[2], target: [0.05, 0.04, 0])
    ]
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0, 0], contacts: [],
        clearanceGeometry: solverClearanceGeometry(materials, surface: solverBody(x: -1.01...(-0.99))),
        pointTargets: targets, maximumIterations: 2)
    let first = try #require(result.steps.first)
    let second = try #require(result.steps.count == 2 ? result.steps.last : nil)
    #expect(first.blocks.map(\.parameterIndices) == [[0], [1], [2]])
    #expect(first.blocks[0].acceptedFraction == 0)
    #expect(first.blocks[1].acceptedFraction > 0)
    #expect(first.blocks[2].acceptedFraction == 0)
    #expect(second.blocks[0].acceptedFraction == 0)
    #expect(second.values[0] == 0)
    #expect(second.values[1] > first.values[1])
    #expect(second.blocks[2].acceptedFraction == 0)
    #expect(result.steps.allSatisfy { $0.quadraticStep[2] == 0 && $0.values[2] == 0 })
    #expect(result.steps.allSatisfy { $0.sharedBacktrackingTrials <= 16 })
    #expect(result.termination == .iterationLimit)
}

@Test
func handContactSolverAcceptsActualPalmarTriangleWithoutPinningAuthoredMarker() throws {
    let vertices = [SIMD3<Double>(-0.005, 0.008, 0), SIMD3(0.005, 0.00005, -0.005), SIMD3(0.005, 0.00005, 0.005)]
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let contact = try ContactSolver.Contact(vertices: vertices.map { solverPoint($0) },
        barycentric: [1, 0, 0], cap: solverCap())
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: [contact])
    // The authored marker is 8 mm above the cap; the same real palmar face is 50 µm above it.
    #expect(result.termination == .residualThresholdsReached)
    #expect(abs(result.maximumContactDistanceMeters - 0.00005) < 1e-14)
    #expect(result.maximumNormalViolation == 0)
}

@Test
func handContactSolverRegionLayoutsKeepTargetsClearanceAndAuthoredFacetIdentitySeparate() throws {
    let cap = try solverCap()
    let first = solverTriangle(center: [0, 0.003, 0]) + solverTriangle(center: [0, 0.0001, 0])
    let contacts = [ContactSolver.Contact(vertices: first, triangles: [[0, 1, 2], [3, 4, 5]], cap: cap),
                    solverContact(center: [0.03, 0.0002, 0], cap: cap)]
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [], contacts: contacts,
        clearanceGeometry: solverClearanceGeometry([solverPoint([1, 1, 1])], surface: solverBody()),
        pointTargets: [.init(point: solverPoint([0.5, 0.5, 0.5]), target: [0.5, 0.5, 0.5])])
    #expect(result.termination == .residualThresholdsReached)
    #expect(abs(result.maximumContactDistanceMeters - 0.0002) < 1e-14)
    #expect(result.maximumPointTargetDistanceMeters == 0)
    #expect(result.maximumClearanceDeficitMeters == 0)
    let positions = try kinematics.positions(values: [], points: first)
    let actual = try ContactSolver.measureContact(vertices: positions, triangles: contacts[0].triangles, cap: cap)
    #expect(actual.triangleIndex == 1)
    #expect(abs(actual.capContact.distanceMeters - 0.0001) < 1e-14)
    #expect(actual.projectionInside && actual.normal.y == -1)
    let ids = contacts[0].triangles[actual.triangleIndex], bary = actual.capContact.skinBarycentric
    let rebuilt = positions[ids.x] * bary.x + positions[ids.y] * bary.y + positions[ids.z] * bary.z
    #expect(simd_distance(rebuilt, actual.capContact.skinPoint) < 1e-14)
}

@Test
func handContactSolverRejectsInvalidRegionTopologyAndReferenceIdentity() throws {
    let cap = try solverCap(), kinematics = try solverHinge()
    let points = solverTriangle(center: [0.1, 0.01, 0])
    let positions = try kinematics.positions(values: [0], points: points)
    let invalid: [[SIMD3<Int>]] = [[], [[0, 1, 3]], [[0, 0, 2]], [[-1, 1, 2]]]
    for triangles in invalid {
        #expect(throws: ContactSolver.Failure.invalidContact(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [
                .init(vertices: points, triangles: triangles, cap: cap)])
        }
        #expect(throws: ContactSolver.Failure.invalidContact(0)) {
            try ContactSolver.measureContact(vertices: positions, triangles: triangles, cap: cap)
        }
    }
    for reference in [-1, 1] {
        #expect(throws: ContactSolver.Failure.invalidContact(0)) {
            try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [
                .init(vertices: points, referenceTriangle: reference, cap: cap)])
        }
    }
    #expect(throws: ContactSolver.Failure.nonfiniteEvaluation) {
        try ContactSolver.measureContact(vertices: [.zero, [.nan, 0, 0], [1, 0, 1]], triangles: [[0, 1, 2]], cap: cap)
    }
}

@Test
func handContactSolverUnselectedRegionFacetsKeepTheirStructuralDependencies() throws {
    let kinematics = try solverIndependentBranches(), cap = try solverCap()
    let first = solverTriangle(center: [0.05, 0.01, 0]).map { point in
        ContactKinematics.MaterialPoint(influences: point.influences.map {
            .init(joint: 1, localPosition: $0.localPosition, weight: $0.weight)
        })
    }
    let second = solverTriangle(center: [0.1, 0.04, 0]).map { point in
        ContactKinematics.MaterialPoint(influences: point.influences.map {
            .init(joint: 2, localPosition: $0.localPosition, weight: $0.weight)
        })
    }
    let contact = ContactSolver.Contact(vertices: first + second, triangles: [[0, 1, 2], [3, 4, 5]], cap: cap)
    let positions = try kinematics.positions(values: [0, 0], points: contact.vertices)
    #expect(try ContactSolver.measureContact(vertices: positions, triangles: contact.triangles, cap: cap).triangleIndex == 0)
    let target = ContactSolver.PointTarget(point: second[0], target: solverRotateZ([0.098, 0.04, -0.002], -0.02))
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        pointTargets: [target], maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == [[0, 1]])
    #expect(step.sharedBacktrackingTrials <= 16)
}

@Test
func handContactSolverTangentialAnchorStaysOnItsAuthoredMaterialWhenTheClosestFacetDiffers() throws {
    let cap = try solverCap()
    let kinematics = try solverHinge(axis: [0, 1, 0], range: -0.5...0.5)
    let vertices = solverTriangle(center: [0.04, 0.01, 0]) + solverTriangle(center: [0, 0.001, 0])
    let contact = ContactSolver.Contact(vertices: vertices, triangles: [[0, 1, 2], [3, 4, 5]],
        referenceTriangle: 0, cap: cap, tangentialPreference: .init(locationXZ: [0.02, 0.01], scaleMeters: 0.001))
    let initial = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [contact], maximumIterations: 0)
    let expectedObjective = 0.5 * (pow(0.001 / 0.0004, 2) + pow(0.02 / 0.001, 2) + pow(0.01 / 0.001, 2))
    #expect(abs(initial.objective - expectedObjective) < 1e-10)
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [0], contacts: [contact], maximumIterations: 1)
    // The selected physical facet stays 1 mm high under every allowed rotation.
    // Its independent reference derivative still comes from the authored 40 mm arm.
    let epsilon = 1e-6
    let plus = try ContactSolver.solve(kinematics: kinematics, initial: [epsilon], contacts: [contact], maximumIterations: 0)
    let minus = try ContactSolver.solve(kinematics: kinematics, initial: [-epsilon], contacts: [contact], maximumIterations: 0)
    #expect(abs((plus.objective - minus.objective) / (2 * epsilon) - 400) < 1e-6)
    #expect(result.termination != .residualThresholdsReached)
    #expect(abs(result.maximumContactDistanceMeters - 0.001) < 1e-13)
}

@Test
func handContactSolverRegionTiesRetainAuthoredOrderWithoutTreatingIntersectionAsClearance() throws {
    let cap = try solverCap()
    let first: [SIMD3<Double>] = [[-0.01, 0.0001, -0.01], [0, 0.0001, -0.01], [-0.005, 0.0001, 0.01]]
    let second = first.map { $0 + SIMD3(0.02, 0, 0) }
    let sample = try ContactSolver.measureContact(vertices: first + second, triangles: [[0, 1, 2], [3, 4, 5]], cap: cap)
    #expect(sample.triangleIndex == 0)
    let crossing: [SIMD3<Double>] = [[-0.01, -0.001, -0.01], [0.01, 0.001, -0.01], [0, 0.001, 0.01]]
    let intersection = try ContactSolver.measureContact(vertices: crossing, triangles: [[0, 1, 2]], cap: cap)
    #expect(intersection.capContact.distanceMeters == 0)
    let kinematics = try ContactKinematics(joints: [solverJoint()], rotations: [])
    let result = try ContactSolver.solve(kinematics: kinematics, initial: [],
        contacts: [.init(vertices: crossing.map { solverPoint($0) }, cap: cap)],
        clearanceGeometry: solverClearanceGeometry(crossing.map { solverPoint($0) }, surface: solverBody()))
    #expect(result.termination != .residualThresholdsReached)
    #expect(result.maximumClearanceDeficitMeters > 0.001)
}

private func solverIndependentBranches() throws -> ContactKinematics {
    try .init(joints: [solverJoint(), solverJoint(parent: 0), solverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.5...0.5),
                    .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5)])
}

private func solverRotateZ(_ point: SIMD3<Double>, _ angle: Double) -> SIMD3<Double> {
    [point.x * cos(angle) - point.y * sin(angle), point.x * sin(angle) + point.y * cos(angle), point.z]
}

private func solverMapped(_ point: SIMD3<Double>, by transform: simd_double4x4) -> SIMD3<Double> {
    let value = transform * SIMD4(point, 1)
    return [value.x, value.y, value.z]
}

private func solverForceGroupQueries(_ geometry: ContactSolver.ClearanceGeometry) -> ContactSolver.ClearanceGeometry {
    var points = geometry.points
    let groups = geometry.groups.map { group in
        let surface = geometry.surfaces[group.surfaceIndex]
        let marker = points.count
        points.append(solverPoint(surface.minimum - SIMD3(repeating: 1)))
        points.append(solverPoint(surface.maximum + SIMD3(repeating: 1)))
        return ContactSolver.ClearanceGroup(pointIndices: group.pointIndices + [marker, marker + 1],
                                             surfaceIndex: group.surfaceIndex)
    }
    return .init(points: points, groups: groups, surfaces: geometry.surfaces)
}

private func solverEnumeratedClearance(_ points: [SIMD3<Double>], geometry: ContactSolver.ClearanceGeometry) throws
    -> (objective: Double, margin: Double, deficit: Double) {
    var objective = 0.0, minimum = Double.infinity, maximumDeficit = 0.0
    for group in geometry.groups {
        let surface = geometry.surfaces[group.surfaceIndex]
        for member in group.pointIndices {
            let margin = try solverMargin(points[member], surface: surface)
            let deficit = max(0, ContactSolver.minimumSearchClearanceMeters - margin)
            objective += 0.5 * pow(deficit / ContactSolver.clearanceDeficitScaleMeters, 2)
            minimum = min(minimum, margin)
            maximumDeficit = max(maximumDeficit, deficit)
        }
    }
    return (objective, minimum, maximumDeficit)
}

private func solverMargin(_ point: SIMD3<Double>, surface: PianoContactGeometry.ClosedSurface) throws -> Double {
    try surface.signedDistance(to: point).signedDistanceMeters
}

private func solverClearanceGeometry(_ points: [ContactKinematics.MaterialPoint],
                                     surface: PianoContactGeometry.ClosedSurface) -> ContactSolver.ClearanceGeometry {
    .init(points: points, groups: [.init(pointIndices: Array(points.indices), surfaceIndex: 0)], surfaces: [surface])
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

private func solverBody(x: ClosedRange<Double> = -0.2...0.2,
                        y: ClosedRange<Double> = -0.2...0,
                        z: ClosedRange<Double> = -0.2...0.2) throws -> PianoContactGeometry.ClosedSurface {
    try .init(triangles: solverBodyTriangles(x: x, y: y, z: z))
}

private func solverBodyTriangles(x: ClosedRange<Double>, y: ClosedRange<Double>, z: ClosedRange<Double>,
                                topX: ClosedRange<Double>? = nil) -> [PianoContactGeometry.Triangle] {
    let top = topX ?? x
    let a = SIMD3(x.lowerBound, y.lowerBound, z.lowerBound), b = SIMD3(x.upperBound, y.lowerBound, z.lowerBound)
    let c = SIMD3(x.upperBound, y.lowerBound, z.upperBound), d = SIMD3(x.lowerBound, y.lowerBound, z.upperBound)
    let A = SIMD3(top.lowerBound, y.upperBound, z.lowerBound), B = SIMD3(top.upperBound, y.upperBound, z.lowerBound)
    let C = SIMD3(top.upperBound, y.upperBound, z.upperBound), D = SIMD3(top.lowerBound, y.upperBound, z.upperBound)
    return [.init(a, b, c), .init(a, c, d), .init(A, D, C), .init(A, C, B),
            .init(a, A, B), .init(a, B, b), .init(d, c, C), .init(d, C, D),
            .init(a, d, D), .init(a, D, A), .init(b, B, C), .init(b, C, c)]
}

private func solverRingBody() throws -> PianoContactGeometry.ClosedSurface {
    let outer: [SIMD3<Double>] = [[-0.02, 0, -0.02], [-0.02, 0, 0.02], [0.02, 0, 0.02], [0.02, 0, -0.02]]
    let inner: [SIMD3<Double>] = [[-0.005, 0, -0.005], [-0.005, 0, 0.005], [0.005, 0, 0.005], [0.005, 0, -0.005]]
    let down = SIMD3(0.0, -0.02, 0.0)
    var triangles: [PianoContactGeometry.Triangle] = []
    func quad(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>, _ d: SIMD3<Double>) {
        triangles += [.init(a, b, c), .init(a, c, d)]
    }
    for i in 0..<4 {
        let j = (i + 1) % 4
        quad(outer[i], outer[j], inner[j], inner[i])
        quad(outer[i] + down, inner[i] + down, inner[j] + down, outer[j] + down)
        quad(outer[i], outer[i] + down, outer[j] + down, outer[j])
        quad(inner[i], inner[j], inner[j] + down, inner[i] + down)
    }
    return try .init(triangles: triangles)
}

@Test func physicalSearchCorrectsCurvedClearanceWithoutRelaxingTheSafeMaterialGate() throws {
    typealias K=PianoHandKinematics
    typealias S=PianoHandContactSolver
    let kinematics=try K(joints:[.init(parent:nil,translation:.zero,rotation:simd_quatd(angle:0,axis:[0,0,1]),scale:SIMD3(repeating:1)),.init(parent:0,translation:.zero,rotation:simd_quatd(angle:0,axis:[0,0,1]),scale:SIMD3(repeating:1)),.init(parent:0,translation:.zero,rotation:simd_quatd(angle:0,axis:[0,0,1]),scale:SIMD3(repeating:1))],
        rotations:[.init(joint:1,axis:[0,0,1],range:-0.5...0.5),.init(joint:2,axis:[0,0,1],range:-0.5...0.5)])
    let targetMaterial=K.MaterialPoint(influences:[.init(joint:1,localPosition:[0,0.02,0,1],weight:1)])
    let clearanceMaterial=K.MaterialPoint(influences:[
        .init(joint:1,localPosition:[0,0.04,0,1],weight:0.5),
        .init(joint:2,localPosition:[0.04,0,0,1],weight:0.5)])
    let p: [SIMD3<Double>]=[[-0.1,-0.1,-0.1],[0.1,-0.1,-0.1],[0.1,-0.1,0.1],[-0.1,-0.1,0.1],
        [-0.1,0.019979999,-0.1],[0.1,0.019979999,-0.1],[0.1,0.019979999,0.1],[-0.1,0.019979999,0.1]]
    let ids=[[0,1,2],[0,2,3],[4,7,6],[4,6,5],[0,4,5],[0,5,1],[3,2,6],[3,6,7],[0,3,7],[0,7,4],[1,5,6],[1,6,2]]
    let body=try PianoContactGeometry.ClosedSurface(triangles:ids.map{.init(p[$0[0]],p[$0[1]],p[$0[2]])})
    let geometry=S.ClearanceGeometry(points:[clearanceMaterial],groups:[.init(pointIndices:[0],surfaceIndex:0)],surfaces:[body])
    let before=try kinematics.positions(values:[0,0],points:[clearanceMaterial])[0]
    let solved=try S.solve(kinematics:kinematics,initial:[0,0],contacts:[],clearanceGeometry:geometry,
        pointTargets:[.init(point:targetMaterial,target:[-0.001,0.019975,0])],maximumIterations:1)
    let after=try kinematics.positions(values:solved.values,points:[clearanceMaterial])[0]
    #expect(solved.maximumPointTargetDistanceMeters <= S.contactDistanceScaleMeters)
    #expect(try body.signedDistance(to:after).signedDistanceMeters >= S.minimumSearchClearanceMeters)
    #expect(simd_distance(before,after) <= S.maximumMaterialStepMeters)
    #expect(solved.values.allSatisfy{abs($0)<=S.maximumAngularStepRadians})
    #expect(solved.steps.count == 1)
    #expect(solved.steps[0].sharedBacktrackingTrials <= 16)
}

@Test
func aNearerOutsidePadPointCannotHideAnActualFiniteCapSupport() throws {
    let cap = try solverCap(x: 0...0.001, z: 0...0.001)
    let a = SIMD3<Double>(-0.00003, 0.00019, 0.00050)
    let b = SIMD3<Double>(0.00003, 0.00024, 0.00050)
    let c = SIMD3<Double>(0.00003, 0.00024, 0.00055)
    let original = [a, b, c]
    let face = SIMD3<Int>(0, 1, 2)
    let nearest = try ContactSolver.measureContact(vertices: original, triangles: [face], cap: cap)
    #expect(!nearest.projectionInside)
    #expect(nearest.capContact.distanceMeters < ContactSolver.contactDistanceScaleMeters)
    let evidence = try ContactSolver.contactEvidence(vertices: original, triangles: [face], cap: cap)
    #expect(evidence.closest.capContact == nearest.capContact)
    let support = try #require(evidence.support)
    #expect(support.projectionInside)
    let witness = support.capContact
    #expect(witness.distanceMeters <= ContactSolver.contactDistanceScaleMeters)
    #expect(simd_dot(support.normal, witness.geometricNormal) <= ContactSolver.maximumNormalDot)
    #expect(simd_distance(witness.skinPoint,
        a * witness.skinBarycentric.x + b * witness.skinBarycentric.y + c * witness.skinBarycentric.z) < 1e-12)
    let outside = original.map { $0 - SIMD3<Double>(0.00004, 0, 0) }
    #expect(try ContactSolver.contactEvidence(vertices: outside, triangles: [face], cap: cap).support == nil)
    #expect(try ContactSolver.contactEvidence(vertices: original, triangles: [[0, 2, 1]], cap: cap).support == nil)
    let below = original.map { $0 - SIMD3<Double>(0, 0.0003, 0) }
    #expect(try ContactSolver.contactEvidence(vertices: below, triangles: [face], cap: cap).support == nil)
}

@Test
func aDifferentCapsProjectionCannotQualifyANearbyLowerFacet() throws {
    let up = SIMD3<Double>(0, 0.001, 0)
    let low = solverCapTriangles(x: 0...0.001, z: 0...0.001)
    let high = solverCapTriangles(x: 0.00105...0.00205, z: 0...0.001).map {
        PianoContactGeometry.Triangle($0.a + up, $0.b + up, $0.c + up)
    }
    let cap = try PianoContactGeometry.KeyCap(triangles: low + high)
    let pad: [SIMD3<Double>] = [[0.00108, 0.0001, 0.0005], [0.00111, 0.0001, 0.0005], [0.0011, 0.0001, 0.00055]]
    let match = try ContactSolver.contactEvidence(vertices: pad, triangles: [[0, 1, 2]], cap: cap)
    #expect(match.closest.projectionInside)
    #expect(match.closest.capContact.triangleIndex < low.count)
    #expect(match.closest.capContact.distanceMeters < ContactSolver.contactDistanceScaleMeters)
    #expect(match.support == nil)
}
