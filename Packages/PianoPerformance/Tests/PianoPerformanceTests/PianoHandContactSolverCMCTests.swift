import Foundation
import simd
import Testing
import PianoPerformance

private typealias CMCSolver = PianoHandContactSolver
private typealias CMCSolverKinematics = PianoHandKinematics

private func cmcSolverJoint(parent: Int? = nil) -> CMCSolverKinematics.Joint {
    .init(parent: parent, translation: .zero, rotation: .init(vector: [0, 0, 0, 1]), scale: [1, 1, 1])
}

private func cmcSolverPoint(_ position: SIMD3<Double>, joint: Int, mode: String? = nil,
                            component: Int = 0, direction: SIMD4<Double> = [0, 0.02, 0, 0], driver: Int = 0)
    -> CMCSolverKinematics.MaterialPoint {
    let influence = CMCSolverKinematics.Influence(joint: joint, localPosition: SIMD4(position, 1), weight: 1)
    guard let mode else { return .init(influences: [influence]) }
    let controls: [Double]
    switch mode {
    case "linear": controls = [-0.8, 0, 0.8]
    case "quadratic": controls = [0.64, -0.64, 0.64]
    default: controls = [0, 0, 0]
    }
    let divisor = component == 0 ? 9 : component == 1 ? 3 : 1
    let offsets = (0..<27).map { controls[($0 / divisor) % 3] * direction }
    return .init(influences: [influence], cmcCorrection: .init(driver: driver, influenceOffsets: [offsets]))
}

private func cmcSolverBranches(fixedDriver: Bool = false) throws -> CMCSolverKinematics {
    try .init(joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0),
                      cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [
            .init(joint: 1, axis: [0, 0, 1], range: -0.7...0.7),
            .init(joint: 2, axis: [1, 0, 0], range: fixedDriver ? 0...0 : -0.7...0.7),
            .init(joint: 3, axis: [0, 0, 1], range: -0.7...0.7)
        ], cmcDrivers: [.init(joint: 2, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
}

private func cmcSolverCap() throws -> PianoContactGeometry.KeyCap {
    try .init(triangles: [
        .init([-1, 0, -1], [-1, 0, 1], [1, 0, 1]),
        .init([-1, 0, -1], [1, 0, 1], [1, 0, -1])
    ])
}

private func cmcSolverTriangle(center: SIMD3<Double>, joint: Int) -> [CMCSolverKinematics.MaterialPoint] {
    [[-0.002, 0, -0.002], [0.002, 0, -0.002], [0, 0, 0.002]].map {
        cmcSolverPoint(center + SIMD3<Double>($0[0], $0[1], $0[2]), joint: joint)
    }
}

@Test(arguments: ["linear", "quadratic", "zero"], ["target", "material", "unselectedRegion"])
func handContactSolverCMCStructuralSupportSurvivesZeroWeightsAndInactiveRows(_ mode: String, _ placement: String) throws {
    let kinematics = try cmcSolverBranches()
    let initial = [0.0, 0.0, 0.0], desired = [0.08, 0.12, -0.04]
    let bridge = cmcSolverPoint([0.02, 0.01, 0], joint: 1, mode: mode)
    let receiver = cmcSolverPoint([0.02, 0.01, 0], joint: 1)
    let other = cmcSolverPoint([0.03, 0.01, 0], joint: 3)
    let original = try kinematics.evaluate(values: initial, points: [bridge])
    #expect(try kinematics.cmcWeights(values: initial)[0].allSatisfy { $0 == 0 })
    #expect(bridge.influences.allSatisfy { $0.joint != 2 })
    if mode == "linear" {
        #expect(simd_length(original.pointJacobians[0][1]) > 0.01)
    } else {
        #expect(simd_length(original.pointJacobians[0][1]) < 1e-16)
    }
    if mode == "quadratic" {
        let later = try kinematics.positions(values: [0, 0.1, 0], points: [bridge])[0]
        #expect(simd_distance(later, original.pointPositions[0]) > 0.00019)
    }
    let otherTarget = try CMCSolver.PointTarget(point: other,
        target: kinematics.positions(values: desired, points: [other])[0])
    var targets = [otherTarget]
    var contacts: [CMCSolver.Contact] = []
    var materials: [CMCSolverKinematics.MaterialPoint]
    switch placement {
    case "target":
        targets.append(.init(point: bridge, target: try kinematics.positions(values: desired, points: [bridge])[0]))
        materials = [bridge, other]
    case "material":
        targets.append(.init(point: receiver, target: try kinematics.positions(values: desired, points: [receiver])[0]))
        materials = [bridge, receiver, other]
    default:
        let first = cmcSolverTriangle(center: [0.04, 0.01, 0], joint: 1)
        var second = cmcSolverTriangle(center: [0.1, 0.04, 0], joint: 1)
        second[0] = cmcSolverPoint([0.098, 0.04, -0.002], joint: 1, mode: mode)
        let contact = try CMCSolver.Contact(vertices: first + second,
            triangles: [[0, 1, 2], [3, 4, 5]], cap: cmcSolverCap())
        let positions = try kinematics.positions(values: initial, points: contact.vertices)
        #expect(try CMCSolver.measureContact(vertices: positions, triangles: contact.triangles,
                                             cap: contact.cap).triangleIndex == 0)
        contacts = [contact]
        materials = contact.vertices + [other]
    }
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: contacts,
        clearanceGeometry: .init(points: materials, groups: [], surfaces: []),
        pointTargets: targets, maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == [[0, 1], [2]])
    #expect(step.objectiveAfter < step.objectiveBefore)
    #expect(step.sharedBacktrackingTrials <= 16)
    let before = try kinematics.positions(values: initial, points: materials)
    let after = try kinematics.positions(values: result.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= CMCSolver.maximumMaterialStepMeters })
}

@Test
func handContactSolverCMCFixedDriverDoesNotMergeAnImmovableParameter() throws {
    let kinematics = try cmcSolverBranches(fixedDriver: true)
    let points = [cmcSolverPoint([0.02, 0.01, 0], joint: 1, mode: "linear"),
                  cmcSolverPoint([0.03, 0.01, 0], joint: 3)]
    let desired = try kinematics.positions(values: [0.08, 0, -0.04], points: points)
    let targets = points.indices.map { CMCSolver.PointTarget(point: points[$0], target: desired[$0]) }
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0, 0], contacts: [],
        clearanceGeometry: .init(points: points, groups: [], surfaces: []), pointTargets: targets, maximumIterations: 1)
    let trace = try #require(result.steps.first)
    #expect(trace.blocks.map(\.parameterIndices) == [[0], [2]])
    #expect(result.values[1] == 0)
    #expect(trace.objectiveAfter < trace.objectiveBefore)
}

@Test
func handContactSolverCMCRegistrationDoesNotChangeIndependentStaticPoints() throws {
    let registered = try cmcSolverBranches()
    let plain = try CMCSolverKinematics(joints: registered.joints, rotations: registered.rotations)
    let points = [cmcSolverPoint([0.02, 0.01, 0], joint: 1),
                  cmcSolverPoint([0.03, 0.01, 0], joint: 3)]
    let desired = try plain.positions(values: [0.08, 0, -0.04], points: points)
    let targets = points.indices.map { CMCSolver.PointTarget(point: points[$0], target: desired[$0]) }
    let geometry = CMCSolver.ClearanceGeometry(points: points, groups: [], surfaces: [])
    let baseline = try CMCSolver.solve(kinematics: plain, initial: [0, 0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 2)
    let dynamic = try CMCSolver.solve(kinematics: registered, initial: [0, 0, 0], contacts: [],
        clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 2)
    #expect(dynamic.values == baseline.values)
    #expect(dynamic.steps == baseline.steps)
    #expect(dynamic.objective == baseline.objective)
    #expect(dynamic.termination == baseline.termination)
    #expect(try #require(dynamic.steps.first).blocks.map(\.parameterIndices) == [[0], [1], [2]])
}

@Test(arguments: [1.0, 4.0])
func handContactSolverCMCAllMaterialStepLimitAttributesPureMorphMotionToItsOwnBlock(_ outputScale: Double) throws {
    let kinematics = try CMCSolverKinematics(joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: -0.7...0.7),
                    .init(joint: 2, axis: [1, 0, 0], range: -0.7...0.7)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let targetMaterial = cmcSolverPoint([0, 0.02, 0], joint: 1)
    let pureMorph = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.2, 0, 0, 0])
    let other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let transform = simd_double4x4(diagonal: [outputScale, 1, 1, 1])
    func mapped(_ value: SIMD3<Double>) -> SIMD3<Double> {
        let result = transform * SIMD4(value, 1)
        return [result.x, result.y, result.z]
    }
    let desired = try kinematics.positions(values: [0.3, 0.05], points: [targetMaterial, other]).map(mapped)
    let targets = [CMCSolver.PointTarget(point: targetMaterial, target: desired[0]),
                   CMCSolver.PointTarget(point: other, target: desired[1])]
    let materials = [cmcSolverPoint(.zero, joint: 0), pureMorph, targetMaterial, other]
    let isolated = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: .init(points: [other], groups: [], surfaces: []), modelToContact: transform,
        pointTargets: [targets[1]], maximumIterations: 1)
    let combined = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [],
        clearanceGeometry: .init(points: materials, groups: [], surfaces: []), modelToContact: transform,
        pointTargets: targets, maximumIterations: 3)
    let first = try #require(combined.steps.first), alone = try #require(isolated.steps.first)
    #expect(first.blocks.map(\.parameterIndices) == [[0], [1]])
    #expect(first.materialStepRejections > 0)
    #expect(first.maximumRejectedMaterialPointIndex == 1)
    #expect(try #require(first.maximumRejectedMaterialStepMeters) > CMCSolver.maximumMaterialStepMeters)
    #expect(first.blocks[0].materialStepRejections > 0)
    #expect(first.blocks[0].maximumRejectedMaterialPointIndex == 1)
    #expect(first.blocks[1].materialStepRejections == 0)
    #expect(first.blocks[1].acceptedFraction == alone.blocks[1].acceptedFraction)
    #expect(abs(first.values[1] - isolated.values[1]) < 1e-14)
    let staticVersion = CMCSolverKinematics.MaterialPoint(influences: pureMorph.influences)
    #expect(try kinematics.positions(values: [0, 0], points: [staticVersion])
            == kinematics.positions(values: first.values, points: [staticVersion]))
    var previous = [0.0, 0.0]
    for step in combined.steps {
        let before = try kinematics.positions(values: previous, points: materials).map(mapped)
        let after = try kinematics.positions(values: step.values, points: materials).map(mapped)
        #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= CMCSolver.maximumMaterialStepMeters })
        #expect(simd_distance(before[1], after[1]) > 0)
        #expect(step.sharedBacktrackingTrials <= 16)
        #expect(step.objectiveAfter < step.objectiveBefore)
        previous = step.values
    }
}

private func cmcSolverDomainCase(left: Bool) throws -> (CMCSolverKinematics, CMCSolverKinematics.MaterialPoint, Double) {
    let component = left ? 1 : 0
    let axis = left ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(1, 0, 0)
    let kinematics = try CMCSolverKinematics(joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: axis, range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: left ? .left : .right)])
    let point = cmcSolverPoint(.zero, joint: 0, mode: "linear", component: component, direction: [0.01, 0, 0, 0])
    return (kinematics, point, left ? -1 : 1)
}

@Test(arguments: [-1.0, 1.0], [false, true])
func handContactSolverCMCOutOfFieldTrialsBacktrackWithoutClamping(_ sign: Double, _ left: Bool) throws {
    let (kinematics, point, mirror) = try cmcSolverDomainCase(left: left)
    let initial = [sign * 0.75]
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
        pointTargets: [.init(point: point, target: [sign * mirror * 0.02, 0, 0])], maximumIterations: 1)
    let step = try #require(result.steps.first), block = try #require(step.blocks.first)
    #expect(abs(step.quadraticStep[0] - sign * 0.25) < 2e-15)
    for fraction in [1.0, 0.5, 0.25] {
        #expect(throws: PianoCMCCorrectiveField.Failure.self) {
            try kinematics.positions(values: [initial[0] + fraction * step.quadraticStep[0]], points: [point])
        }
    }
    #expect(block.acceptedFraction == 0.125)
    #expect(block.backtrackingReductions == 3)
    #expect(step.sharedBacktrackingTrials == 4)
    #expect(step.materialStepRejections == 0)
    #expect(step.cmcDomainRejections == 3)
    #expect(block.cmcDomainRejections == 3)
    #expect(step.rejectedCMCDriverIndices == [0])
    #expect(block.rejectedCMCDriverIndices == [0])
    #expect(result.values[0] == initial[0] + block.acceptedFraction * step.quadraticStep[0])
    #expect(abs(result.values[0]) < 0.8)
    #expect(result.termination == .iterationLimit)
    #expect(result.maximumPointTargetDistanceMeters > CMCSolver.contactDistanceScaleMeters)
    let pointAfter = try kinematics.positions(values: result.values, points: [point])[0]
    #expect(abs(pointAfter.x - 0.01 * mirror * result.values[0]) < 2e-17)
    #expect(step.objectiveAfter < step.objectiveBefore)
}

@Test(arguments: [-1.0, 1.0])
func handContactSolverCMCUnsupportedDirectionAtFieldBoundaryDoesNotBecomeAcceptance(_ sign: Double) throws {
    let (kinematics, point, _) = try cmcSolverDomainCase(left: false)
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [sign * 0.8], contacts: [],
        clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
        pointTargets: [.init(point: point, target: [sign * 0.02, 0, 0])], maximumIterations: 1)
    #expect(result.values == [sign * 0.8])
    #expect(result.steps.isEmpty)
    #expect(result.termination == .noEffectiveStep)
    #expect(result.maximumPointTargetDistanceMeters > CMCSolver.contactDistanceScaleMeters)
}

@Test(arguments: [0, 1])
func handContactSolverCMCInvalidInitialDomainPropagatesBeforeBudgetOrThresholdAcceptance(_ budget: Int) throws {
    let (kinematics, point, _) = try cmcSolverDomainCase(left: false)
    #expect(throws: PianoCMCCorrectiveField.Failure.self) {
        try CMCSolver.solve(kinematics: kinematics, initial: [0.81], contacts: [],
            clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
            pointTargets: [.init(point: point, target: [0.0081, 0, 0])], maximumIterations: budget)
    }
}

@Test
func handContactSolverCMCMalformedMaterialErrorsAreNotConvertedToTrialRejections() throws {
    let (kinematics, point, _) = try cmcSolverDomainCase(left: false)
    let correction = try #require(point.cmcCorrection)
    var nonfinite = correction.influenceOffsets
    nonfinite[0][7].w = .nan
    let invalid: [CMCSolverKinematics.CMCCorrection] = [
        .init(driver: 1, influenceOffsets: correction.influenceOffsets),
        .init(driver: 0, influenceOffsets: []),
        .init(driver: 0, influenceOffsets: [Array(correction.influenceOffsets[0].dropLast())]),
        .init(driver: 0, influenceOffsets: nonfinite)
    ]
    for correction in invalid {
        let bad = CMCSolverKinematics.MaterialPoint(influences: point.influences, cmcCorrection: correction)
        #expect(throws: CMCSolverKinematics.Failure.invalidMaterialPoint(0)) {
            try CMCSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                pointTargets: [.init(point: bad, target: .zero)], maximumIterations: 0)
        }
        #expect(throws: CMCSolverKinematics.Failure.invalidMaterialPoint(1)) {
            try CMCSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
                clearanceGeometry: .init(points: [bad], groups: [], surfaces: []),
                pointTargets: [.init(point: point, target: .zero)], maximumIterations: 1)
        }
    }
    #expect(throws: CMCSolverKinematics.Failure.invalidValue(0)) {
        try CMCSolver.solve(kinematics: kinematics, initial: [.nan], contacts: [],
            pointTargets: [.init(point: point, target: .zero)])
    }
}

@Test
func handContactSolverCMCCancellationRemainsAnErrorBeforeAnOtherwiseSuccessfulPose() async throws {
    let (kinematics, point, _) = try cmcSolverDomainCase(left: false)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try CMCSolver.solve(kinematics: kinematics, initial: [0], contacts: [],
            clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
            pointTargets: [.init(point: point, target: .zero)])
    }
    do {
        _ = try await task.value
        Issue.record("Cancellation must not be converted into CMC trial rejection or acceptance.")
    } catch is CancellationError {}
}

@Test
func handContactSolverCMCTwoHandDriversJoinOnlyTheirOwnMaterialBranches() throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0),
                 cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [
            .init(joint: 1, axis: [1, 0, 0], range: -0.7...0.7),
            .init(joint: 2, axis: [1, 0, 0], range: -0.7...0.7),
            .init(joint: 3, axis: [0, 0, 1], range: -0.7...0.7),
            .init(joint: 4, axis: [0, 0, 1], range: -0.7...0.7)
        ],
        cmcDrivers: [
            .init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .left),
            .init(joint: 2, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)
        ])
    let left = cmcSolverPoint([0.02, 0.01, -0.02], joint: 3, mode: "linear", direction: [0.02, 0, 0, 0])
    let rightSource = cmcSolverPoint([-0.02, 0.01, 0.02], joint: 4, mode: "linear", direction: [0.02, 0, 0, 0])
    let offsets = try #require(rightSource.cmcCorrection).influenceOffsets
    let right = CMCSolverKinematics.MaterialPoint(influences: rightSource.influences,
        cmcCorrection: .init(driver: 1, influenceOffsets: offsets))
    let points = [left, right], initial = [0.0, 0.0, 0.0, 0.0]
    let evaluation = try kinematics.evaluate(values: initial, points: points)
    #expect(evaluation.pointJacobians[0][1] == .zero)
    #expect(evaluation.pointJacobians[1][0] == .zero)
    #expect(simd_length(evaluation.pointJacobians[0][0]) > 0)
    #expect(simd_length(evaluation.pointJacobians[1][1]) > 0)
    let desired = try kinematics.positions(values: [0.08, -0.1, 0.06, -0.05], points: points)
    let targets = points.indices.map { CMCSolver.PointTarget(point: points[$0], target: desired[$0]) }
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: points, groups: [], surfaces: []),
        pointTargets: targets, maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == [[0, 2], [1, 3]])
    #expect(step.objectiveAfter < step.objectiveBefore)
    #expect(step.sharedBacktrackingTrials <= 16)
}

@Test(arguments: [-1.0, 1.0], [false, true])
func handContactSolverCMCDomainBlockedHandMustPreserveIndependentDescent(_ sign: Double, _ left: Bool) throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: left ? [0, 1, 0] : [1, 0, 0], range: -1...1),
                    .init(joint: 2, axis: [1, 0, 0], range: -0.7...0.7)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: left ? .left : .right)])
    let mirror = left ? -1.0 : 1.0
    let blocked = cmcSolverPoint(.zero, joint: 0, mode: "linear", component: left ? 1 : 0,
        direction: [0.01, 0, 0, 0])
    let other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let initial = [sign * 0.8, 0.0]
    let target = try CMCSolver.PointTarget(point: other,
        target: kinematics.positions(values: [initial[0], 0.05], points: [other])[0])
    #expect(try kinematics.parameterDependencies(of: blocked) == [0])
    #expect(try kinematics.parameterDependencies(of: other) == [1])
    let isolated = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [other], groups: [], surfaces: []),
        pointTargets: [target], maximumIterations: 1)
    let combined = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [blocked, other], groups: [], surfaces: []),
        pointTargets: [.init(point: blocked, target: [sign * mirror * 0.02, 0, 0]), target], maximumIterations: 1)
    #expect(isolated.steps.count == 1)
    #expect(isolated.maximumPointTargetDistanceMeters < CMCSolver.contactDistanceScaleMeters)
    // The first block has no supported positive step. It cannot veto the other block's measured descent.
    #expect(!combined.steps.isEmpty)
    #expect(combined.values[0] == initial[0])
    #expect(abs(combined.values[1] - isolated.values[1]) < 1e-14)
    let before = try kinematics.positions(values: initial, points: [blocked, other])
    let after = try kinematics.positions(values: combined.values, points: [blocked, other])
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= CMCSolver.maximumMaterialStepMeters })
    #expect(combined.steps.allSatisfy { $0.sharedBacktrackingTrials <= 16 && $0.objectiveAfter < $0.objectiveBefore })
    let step = try #require(combined.steps.first)
    #expect(step.sharedBacktrackingTrials == 16)
    #expect(step.cmcDomainRejections == 15)
    #expect(step.rejectedCMCDriverIndices == [0])
    #expect(step.blocks[0].cmcDomainRejections == 15)
    #expect(step.blocks[0].acceptedFraction == 0)
    #expect(step.blocks[1].cmcDomainRejections == 0)
    #expect(step.blocks[1].rejectedCMCDriverIndices.isEmpty)
    #expect(step.blocks[1].acceptedFraction == isolated.steps[0].blocks[1].acceptedFraction)
    #expect(combined.termination == .iterationLimit)
    #expect(abs(combined.maximumPointTargetDistanceMeters - 0.012) < 1e-16)
}

@Test(arguments: [-1.0, 1.0], [false, true])
func handContactSolverCMCTwoDriversRetainOnlySupportedIndependentBlocks(_ sign: Double, _ bothBlocked: Bool) throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: (1...3).map { .init(joint: $0, axis: [1, 0, 0], range: -1...1) },
        cmcDrivers: [
            .init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .left),
            .init(joint: 2, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)
        ])
    let first = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0])
    let second = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0], driver: 1)
    let other = cmcSolverPoint([0, 0.02, 0], joint: 3)
    let initial = [sign * 0.8, bothBlocked ? -sign * 0.8 : 0, 0]
    let desired = try kinematics.positions(values: [initial[0], initial[1], 0.05], points: [other])[0]
    let otherTarget = CMCSolver.PointTarget(point: other, target: desired)
    let secondTarget = CMCSolver.PointTarget(point: second, target: [bothBlocked ? -sign * 0.02 : 0.0005, 0, 0])
    let isolated = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: bothBlocked ? [other] : [second, other], groups: [], surfaces: []),
        pointTargets: bothBlocked ? [otherTarget] : [secondTarget, otherTarget], maximumIterations: 1)
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [first, second, other], groups: [], surfaces: []),
        pointTargets: [.init(point: first, target: [sign * 0.02, 0, 0]), secondTarget, otherTarget], maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == [[0], [1], [2]])
    #expect(result.values[0] == initial[0])
    #expect(abs(result.values[1] - isolated.values[1]) < 1e-14)
    #expect(abs(result.values[2] - isolated.values[2]) < 1e-14)
    #expect(step.sharedBacktrackingTrials == 16)
    #expect(step.cmcDomainRejections == 15)
    #expect(step.rejectedCMCDriverIndices == (bothBlocked ? [0, 1] : [0]))
    #expect(step.blocks[0].cmcDomainRejections == 15)
    #expect(step.blocks[1].cmcDomainRejections == (bothBlocked ? 15 : 0))
    #expect(step.blocks[2].cmcDomainRejections == 0)
    #expect(result.maximumPointTargetDistanceMeters > 0.011)
    #expect(result.termination == .iterationLimit)
    let before = try kinematics.positions(values: initial, points: [first, second, other])
    let after = try kinematics.positions(values: result.values, points: [first, second, other])
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= CMCSolver.maximumMaterialStepMeters })
}

@Test(arguments: [false, true])
func handContactSolverCMCDomainRejectionPreservesSharedMaterialCoupling(_ bothBlocked: Bool) throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: (1...3).map { .init(joint: $0, axis: [1, 0, 0], range: -1...1) },
        cmcDrivers: [
            .init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right),
            .init(joint: 2, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .left)
        ])
    let blocked = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0])
    let dependent = bothBlocked
        ? cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0], driver: 1)
        : cmcSolverPoint([0, 0.02, 0], joint: 2)
    let bridge = cmcSolverPoint([0, 0.02, 0], joint: 2, mode: "zero")
    let other = cmcSolverPoint([0, 0.02, 0], joint: 3)
    let initial = [0.8, bothBlocked ? -0.8 : 0, 0]
    var desired = try kinematics.positions(values: [0.8, bothBlocked ? -0.8 : 0.05, 0.05], points: [dependent, other])
    if bothBlocked { desired[0] = [-0.02, 0, 0] }
    let otherTarget = CMCSolver.PointTarget(point: other, target: desired[1])
    let isolated = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [other], groups: [], surfaces: []), pointTargets: [otherTarget], maximumIterations: 1)
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [blocked, dependent, bridge, other], groups: [], surfaces: []),
        pointTargets: [.init(point: blocked, target: [0.02, 0, 0]),
                       .init(point: dependent, target: desired[0]), otherTarget], maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == [[0, 1], [2]])
    #expect(result.values[0] == initial[0])
    #expect(result.values[1] == initial[1])
    #expect(abs(result.values[2] - isolated.values[2]) < 1e-14)
    #expect(step.blocks[0].acceptedFraction == 0)
    #expect(step.blocks[0].rejectedCMCDriverIndices == (bothBlocked ? [0, 1] : [0]))
    #expect(step.blocks[0].cmcDomainRejections == 15)
    #expect(step.cmcDomainRejections == 15)
    #expect(step.rejectedCMCDriverIndices == (bothBlocked ? [0, 1] : [0]))
    #expect(step.sharedBacktrackingTrials == 16)
    #expect(result.termination == .iterationLimit)
}

@Test(arguments: [false, true])
func handContactSolverCMCFieldDomainJoinsLocalAxesWithoutMaterialAttachment(_ firstFixed: Bool) throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: firstFixed ? 0...0 : -1...1),
                    .init(joint: 1, axis: [0, 1, 0], range: -1...1),
                    .init(joint: 2, axis: [1, 0, 0], range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let point = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let target = try kinematics.positions(values: [0, 0, 0.05], points: [point])[0]
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0, 0], contacts: [],
        clearanceGeometry: .init(points: [point], groups: [], surfaces: []),
        pointTargets: [.init(point: point, target: target)], maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == (firstFixed ? [[1], [2]] : [[0, 1], [2]]))
    #expect(result.values[0] == 0 && result.values[1] == 0)
    #expect(step.cmcDomainRejections == 0)
    #expect(step.rejectedCMCDriverIndices.isEmpty)
    #expect(result.termination == .residualThresholdsReached)
}

@Test
func handContactSolverCMCFixedParameterAtFieldBoundaryLeavesAnIndependentLegalStep() throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: 0.8...0.8),
                    .init(joint: 2, axis: [1, 0, 0], range: -0.7...0.7)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let blocked = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0])
    let other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let target = try kinematics.positions(values: [0.8, 0.05], points: [other])[0]
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [0.8, 0], contacts: [],
        clearanceGeometry: .init(points: [blocked, other], groups: [], surfaces: []),
        pointTargets: [.init(point: blocked, target: [0.02, 0, 0]), .init(point: other, target: target)],
        maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(step.blocks.map(\.parameterIndices) == [[1]])
    #expect(step.quadraticStep[0] == 0)
    #expect(result.values[0] == 0.8 && result.values[1] > 0)
    #expect(step.cmcDomainRejections == 0)
    #expect(step.rejectedCMCDriverIndices.isEmpty)
    #expect(result.termination == .iterationLimit)
    #expect(abs(result.maximumPointTargetDistanceMeters - 0.012) < 1e-16)
}

@Test
func handContactSolverCMCDomainMaskRetainsEveryRowAndGlobalThresholdPriority() throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: -1...1),
                    .init(joint: 2, axis: [1, 0, 0], range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let blocked = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0])
    let other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let target = try kinematics.positions(values: [0.8, 0.05], points: [other])[0]
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [0.8, 0], contacts: [],
        clearanceGeometry: .init(points: [blocked, other], groups: [], surfaces: []),
        pointTargets: [.init(point: blocked, target: [0.0083, 0, 0]), .init(point: other, target: target)],
        maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(result.termination == .residualThresholdsReached)
    #expect(result.values[0] == 0.8)
    #expect(step.blocks[0].acceptedFraction == 0)
    #expect(step.blocks[0].backtrackingReductions == step.cmcDomainRejections)
    #expect(step.cmcDomainRejections > 0)
    #expect(step.sharedBacktrackingTrials < 16)
    // The frozen block's real residual must still be present in the complete accepted state.
    #expect(abs(result.maximumPointTargetDistanceMeters - 0.0003) < 1e-16)
    #expect(result.objective >= 0.5 * pow(0.0003 / CMCSolver.contactDistanceScaleMeters, 2) - 1e-14)
    #expect(try kinematics.cmcDomainViolations(values: result.values).isEmpty)
}

@Test
func handContactSolverCMCAttributedDomainFailureDoesNotHideAnUnattributedDegenerateTrial() throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: -1...1),
                    .init(joint: 2, axis: [0, 0, 1], range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let blocked = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0])
    let moving = cmcSolverPoint([0.001, 0, 0], joint: 2)
    let coincident = try kinematics.positions(values: [0.8, 0.25], points: [moving])[0]
    let vertices = [moving, cmcSolverPoint(coincident, joint: 0), cmcSolverPoint(.zero, joint: 0)]
    let contact = try CMCSolver.Contact(vertices: vertices, cap: cmcSolverCap())
    #expect(throws: CMCSolver.Failure.degenerateContact(0)) {
        try CMCSolver.solve(kinematics: kinematics, initial: [0.8, 0.25], contacts: [contact], maximumIterations: 0)
    }
    let target = try CMCSolver.PointTarget(point: moving,
        target: kinematics.positions(values: [0.8, 1], points: [moving])[0])
    let initial = [0.8, 0.0]
    let isolated = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [contact],
        clearanceGeometry: .init(points: vertices, groups: [], surfaces: []), pointTargets: [target], maximumIterations: 1)
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [contact],
        clearanceGeometry: .init(points: [blocked] + vertices, groups: [], surfaces: []),
        pointTargets: [.init(point: blocked, target: [0.02, 0, 0]), target], maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(result.constraintTrials.contains { $0.proposedValues[1] == 0.25
        && $0.rejection?.contains("degenerateContact") == true })
    #expect(result.values[0] == initial[0])
    #expect(abs(result.values[1] - isolated.values[1]) < 1e-14)
    #expect(result.values[1] > 0 && result.values[1] < 0.25)
    #expect(step.blocks[1].backtrackingReductions > 0)
    #expect(step.cmcDomainRejections > 0)
    #expect(step.sharedBacktrackingTrials <= 16)
    #expect(result.maximumNormalViolation > 0)
    #expect(result.termination == .iterationLimit)
}

@Test
func handContactSolverCMCAttributedDomainFailureCannotAcceptOtherNonfiniteMaterial() throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: -1...1),
                    .init(joint: 2, axis: [0, 0, 1], range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let blocked = cmcSolverPoint(.zero, joint: 0, mode: "linear", direction: [0.01, 0, 0, 0])
    let moving = cmcSolverPoint([0.001, 0, 0], joint: 2)
    let magnitude = 0.9 * Double.greatestFiniteMagnitude
    let huge = cmcSolverPoint([magnitude, magnitude, 0], joint: 2)
    let initial = [0.8, 0.0]
    #expect(try kinematics.positions(values: initial, points: [huge])[0].x.isFinite)
    #expect(throws: CMCSolverKinematics.Failure.nonfiniteEvaluation) {
        try kinematics.positions(values: [0.8, 0.25], points: [huge])
    }
    let target = try kinematics.positions(values: [0.8, 1], points: [moving])[0]
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [],
        clearanceGeometry: .init(points: [blocked, moving, huge], groups: [], surfaces: []),
        pointTargets: [.init(point: blocked, target: [0.02, 0, 0]), .init(point: moving, target: target)],
        maximumIterations: 1)
    #expect(result.values == initial)
    #expect(result.steps.isEmpty)
    #expect(result.termination == .noEffectiveStep)
    #expect(result.maximumPointTargetDistanceMeters > CMCSolver.contactDistanceScaleMeters)
}



@Test(arguments: ["linear", "quadratic"])
func handContactSolverPhysicalCMCTrustUsesPureMorphMotionAndActualAffineMeters(_ mode: String) throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: -1...1),
                    .init(joint: 2, axis: [1, 0, 0], range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let morph = cmcSolverPoint(.zero, joint: 0, mode: mode, direction: [0.32, 0, 0, 0])
    let first = cmcSolverPoint([0, 0.02, 0], joint: 1), other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let fixed = cmcSolverTriangle(center: [0, 0.0002, 0], joint: 0)
    let materials = [morph, first, other] + fixed
    let contact = try CMCSolver.Contact(vertices: fixed, cap: cmcSolverCap())
    let transform = simd_double4x4(diagonal: [4, 1, 1, 1])
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        clearanceGeometry: .init(points: materials, groups: [], surfaces: []), modelToContact: transform,
        pointTargets: [.init(point: first, target: [0, 0.02 * cos(0.3), 0.02 * sin(0.3)]),
                       .init(point: other, target: [0, 0.02 * cos(0.05), 0.02 * sin(0.05)])], maximumIterations: 2)
    #expect(try kinematics.parameterDependencies(of: morph) == [0])
    let initial = try kinematics.evaluate(values: [0, 0], points: [morph])
    if mode == "quadratic" { #expect(initial.pointJacobians[0][0] == .zero) }
    else { #expect(simd_length(initial.pointJacobians[0][0]) > 0.1) }
    #expect(!result.steps.isEmpty)
    #expect(result.steps.allSatisfy { !$0.constraintSteps.isEmpty && $0.sharedBacktrackingTrials <= 16 })
    func positions(_ values: [Double]) throws -> [SIMD3<Double>] {
        try kinematics.positions(values: values, points: materials).map {
            let p = transform * SIMD4($0, 1); return SIMD3(p.x, p.y, p.z)
        }
    }
    var previous = try positions([0, 0])
    for step in result.steps {
        let current = try positions(step.values)
        #expect(zip(previous, current).allSatisfy { simd_distance($0, $1) <= CMCSolver.maximumMaterialStepMeters })
        #expect(try kinematics.cmcDomainViolations(values: step.values).isEmpty)
        previous = current
    }
    #expect(result.values[0] > 0 && result.values[1] > 0)
}

@Test(arguments: [-1.0, 1.0], [false, true])
func handContactSolverPhysicalCMCDomainRetainsIndependentBlocksAndSharedMaterialCoupling(_ sign: Double, _ shared: Bool) throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: -1...1),
                    .init(joint: 2, axis: [1, 0, 0], range: -1...1)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let first = cmcSolverPoint([0, 0.02, 0], joint: 1), other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let morph = cmcSolverPoint(.zero, joint: shared ? 2 : 0, mode: "linear", direction: [0.2, 0, 0, 0])
    let fixed = cmcSolverTriangle(center: [0, 0.0002, 0], joint: 0)
    let materials = [morph, first, other] + fixed
    let contact = try CMCSolver.Contact(vertices: fixed, cap: cmcSolverCap())
    let initial = [sign * 0.8, 0.0]
    let transform = simd_double4x4(diagonal: [4, 1, 1, 1])
    let otherTarget = CMCSolver.PointTarget(point: other, target: [0, 0.02 * cos(0.05), 0.02 * sin(0.05)])
    let geometry = CMCSolver.ClearanceGeometry(points: materials, groups: [], surfaces: [])
    let result = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [contact],
        clearanceGeometry: geometry, modelToContact: transform,
        pointTargets: [.init(point: first, target: [0, 0.02 * cos(sign * 0.9), 0.02 * sin(sign * 0.9)]), otherTarget],
        maximumIterations: 1)
    #expect(result.values[0] == initial[0])
    #expect(try kinematics.cmcDomainViolations(values: result.values).isEmpty)
    if shared {
        #expect(try kinematics.parameterDependencies(of: morph) == [0, 1])
        #expect(result.values == initial && result.steps.isEmpty)
        #expect(result.termination == .noEffectiveStep)
        #expect(result.constraintTrials.count == 16)
        #expect(result.constraintTrials.allSatisfy { !$0.accepted && $0.rejectedCMCDrivers == [0] })
    } else {
        let step = try #require(result.steps.first)
        let isolated = try CMCSolver.solve(kinematics: kinematics, initial: initial, contacts: [contact],
            clearanceGeometry: geometry, modelToContact: transform, pointTargets: [otherTarget], maximumIterations: 1)
        #expect(step.blocks.map(\.parameterIndices) == [[0], [1]])
        #expect(step.constraintSteps.count == 2)
        #expect(step.sharedBacktrackingTrials == 16 && step.cmcDomainRejections == 15)
        #expect(step.blocks[0].acceptedFraction == 0 && step.blocks[1].acceptedFraction > 0)
        #expect(result.values[1] == isolated.values[1] && result.values[1] > 0)
        let before = try kinematics.positions(values: initial, points: materials)
        let after = try kinematics.positions(values: result.values, points: materials)
        for (a, b) in zip(before, after) {
            let delta = transform * SIMD4(b - a, 0)
            #expect(simd_length(SIMD3(delta.x, delta.y, delta.z)) <= CMCSolver.maximumMaterialStepMeters)
        }
        #expect(result.termination == .iterationLimit)
    }
}

@Test
func handContactSolverPhysicalCMCOverlongMaterialMasksItsExactDegeneracyWithoutHidingAnotherBlock() throws {
    let kinematics = try CMCSolverKinematics(
        joints: [cmcSolverJoint(), cmcSolverJoint(parent: 0), cmcSolverJoint(parent: 0)],
        rotations: [.init(joint: 1, axis: [1, 0, 0], range: 0...0.25),
                    .init(joint: 2, axis: [1, 0, 0], range: 0...0.2)],
        cmcDrivers: [.init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)])
    let moving = cmcSolverPoint([0, 0.001, 0], joint: 0, mode: "quadratic", direction: [0.32, 0, 0, 0])
    let coincident = try kinematics.positions(values: [0.25, 0], points: [moving])[0]
    let vertices = [moving, cmcSolverPoint(coincident, joint: 0), cmcSolverPoint([0, 0.001, 0.01], joint: 0)]
    let contact = try CMCSolver.Contact(vertices: vertices, cap: cmcSolverCap())
    let driven = cmcSolverPoint([0, 0.001, 0], joint: 1), other = cmcSolverPoint([0, 0.02, 0], joint: 2)
    let materials = vertices + [driven, other]
    let geometry = CMCSolver.ClearanceGeometry(points: materials, groups: [], surfaces: [])
    let otherTarget = CMCSolver.PointTarget(point: other, target: [0, 0.02 * cos(0.05), 0.02 * sin(0.05)])
    let initial = try kinematics.evaluate(values: [0, 0], points: [moving])
    #expect(initial.pointJacobians[0].allSatisfy { $0 == .zero })
    #expect(try kinematics.parameterDependencies(of: moving) == [0])
    let degenerate = try kinematics.positions(values: [0.25, 0], points: vertices)
    #expect(degenerate[0] == degenerate[1])
    #expect(throws: PianoContactGeometry.GeometryError.degenerateTriangle) {
        try CMCSolver.measureContact(vertices: degenerate, triangles: contact.triangles, cap: contact.cap)
    }
    let isolated = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        clearanceGeometry: geometry, pointTargets: [otherTarget], maximumIterations: 1)
    let result = try CMCSolver.solve(kinematics: kinematics, initial: [0, 0], contacts: [contact],
        clearanceGeometry: geometry, pointTargets: [
            .init(point: driven, target: [0, 0.001 * cos(1), 0.001 * sin(1)]), otherTarget], maximumIterations: 1)
    let first = try #require(result.constraintTrials.first)
    #expect(first.proposedValues[0] == 0.25)
    #expect(first.rejectedMaterialIndices == [0] && first.rejectedMaterialDistances[0] > 0.019)
    #expect(first.retainedBlocks == [false, true] && !first.accepted)
    #expect(first.rejection?.contains("degenerate") == false)
    let step = try #require(result.steps.first)
    // A quadratic displacement must not skip the useful step found by the original binary path.
    // An unclamped cap/distance proposal regressed this same fixture to 0.025 rad and 0.20 mm.
    #expect(step.sharedBacktrackingTrials == 3 && step.materialStepRejections == 2)
    #expect(step.blocks[0].materialStepRejections == 2 && step.blocks[1].materialStepRejections == 0)
    #expect(result.constraintTrials[2].accepted && result.constraintTrials[2].rejectedMaterialIndices.isEmpty)
    #expect(result.values[0] >= 0.0625)
    #expect(result.values[1] == isolated.values[1] && result.values[1] > 0)
    let before = try kinematics.positions(values: [0, 0], points: materials)
    let after = try kinematics.positions(values: result.values, points: materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= CMCSolver.maximumMaterialStepMeters })
    #expect(simd_distance(before[0], after[0]) >= 0.00125)
    #expect(result.maximumContactDistanceMeters > CMCSolver.contactDistanceScaleMeters)
    #expect(result.termination == .iterationLimit)
}
