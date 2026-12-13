import Foundation
import simd
import Testing
@testable import PianoPerformance

private typealias PreferenceSolver = PianoHandContactSolver
private typealias PreferenceKinematics = PianoHandKinematics

private struct MaterialSegmentCase: Sendable {
    let name: String
    let first: SIMD3<Double>
    let last: SIMD3<Double>
    let expected: Double?
}

@Test(arguments: [
    MaterialSegmentCase(name: "zero", first: .zero, last: .zero, expected: 1),
    .init(name: "same", first: [0.001, 0, 0], last: [0.001, 0, 0], expected: 1),
    .init(name: "inside", first: [-0.001, 0, 0], last: [0, 0.001, 0], expected: 1),
    .init(name: "radial", first: .zero, last: [0.004, 0, 0], expected: 0.5),
    .init(name: "outwardBoundary", first: [0.002, 0, 0], last: [0.004, 0, 0], expected: 0),
    .init(name: "tangentBoundary", first: [0.002, 0, 0], last: [0.002, 0.001, 0], expected: 0),
    .init(name: "inwardBoundary", first: [0.002, 0, 0], last: [-0.004, 0, 0], expected: 2.0 / 3),
    .init(name: "cancellation", first: [-0.002, 0, 0], last: [0.006, 0, 0], expected: 0.5),
    .init(name: "outsidePhysical", first: [(0.002).nextUp, 0, 0], last: .zero, expected: nil),
    .init(name: "nonfinitePhysical", first: [.nan, 0, 0], last: .zero, expected: nil),
    .init(name: "nonfinitePreference", first: .zero, last: [.infinity, 0, 0], expected: nil)
])
private func preferenceMaterialSegmentBoundaries(_ sample: MaterialSegmentCase) throws {
    let result = PreferenceSolver.materialPreferenceFraction(physical: sample.first, preference: sample.last)
    guard let expected = sample.expected else { #expect(result == nil); return }
    let actual = try #require(result)
    #expect(actual.isFinite && actual >= 0 && actual <= 1)
    #expect(abs(actual - expected) <= 4 * Double.ulpOfOne)
}

@Test
private func preferenceMaterialSegmentScalesWithoutSquaringHugeVectors() throws {
    let large = try #require(PreferenceSolver.materialPreferenceFraction(
        physical: .zero, preference: [1e308, -1e308, 1e308]))
    #expect(large.isFinite && large > 0 && large < 1e-308)
    let a = SIMD3<Double>((0.002).nextDown, 0, 0)
    let narrow = try #require(PreferenceSolver.materialPreferenceFraction(physical: a, preference: [0.004, 0, 0]))
    #expect(narrow > 0 && narrow < 1e-12)
    let tangent = try #require(PreferenceSolver.materialPreferenceFraction(physical: a, preference: [a.x, 0.002, 0]))
    #expect(tangent > narrow && tangent < 1e-6)
    // The interval helper is only a proposal. Actual J * the final parameter direction is rechecked.
    let hugeMovement = SIMD3<Double>(1e308, -1e308, 1e308) * large.nextDown
    #expect(simd_length(hugeMovement) <= PreferenceSolver.maximumMaterialStepMeters)
}

@Test
private func preferenceMaterialSegmentUsesEveryConstraintWhenTheTightMaterialChanges() throws {
    let first = try #require(PreferenceSolver.materialPreferenceFraction(
        physical: [0.001, 0, 0], preference: [0.003, 0, 0]))
    let second = try #require(PreferenceSolver.materialPreferenceFraction(
        physical: [0, 0.001, 0], preference: [0, 0.005, 0]))
    #expect(abs(first - 0.5) < 1e-15)
    #expect(abs(second - 0.25) < 1e-15)
    let bound = min(first, second).nextDown
    #expect(simd_length(SIMD3<Double>(0.001 + bound * 0.002, 0, 0)) <= PreferenceSolver.maximumMaterialStepMeters)
    #expect(simd_length(SIMD3<Double>(0, 0.001 + bound * 0.004, 0)) <= PreferenceSolver.maximumMaterialStepMeters)
}

private enum PreferenceFixture {
    typealias K = PreferenceKinematics
    typealias S = PreferenceSolver
    struct Fixture {
        let k: K
        let contact: S.Contact
        let materials: [K.MaterialPoint]
        let independent: S.PointTarget
        var geometry: S.ClearanceGeometry { .init(points: materials, groups: [], surfaces: []) }
    }
    static func make(sign: Double = 1, quadraticMaterial: Bool = false, preference: Bool = true, spatial: Bool = false) throws -> Fixture {
        let identity = simd_quatd(angle: 0, axis: SIMD3<Double>(0, 1, 0))
        let joints: [K.Joint] = [
            .init(parent: nil, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: [0, 0, 0.3], rotation: identity, scale: SIMD3(repeating: 1))]
        let k = try K(joints: joints, rotations: [
            .init(joint: 1, axis: [0, 1, 0], range: sign > 0 ? -0.25...0 : 0...0.25),
            .init(joint: 1, axis: [0, 0, 1], range: -0.25...0),
            .init(joint: 1, axis: [1, 0, 0], range: spatial ? -0.25...0.25 : 0...0),
            .init(joint: 2, axis: [0, 0, 1], range: -0.25...0.25)],
            cmcDrivers: quadraticMaterial ? [.init(joint: 1, restLocalRotation: identity, side: .right)] : [])
        func point(_ p: SIMD3<Double>, joint: Int = 1) -> K.MaterialPoint {
            .init(influences: [.init(joint: joint, localPosition: SIMD4(p, 1), weight: 1)])
        }
        let triangle = [point([0.0197, 0.001, -0.0003]), point([0.0203, 0.001, -0.0003]), point([0.02, 0.001, 0.0003])]
        let cap = try PianoContactGeometry.KeyCap(triangles: [
            .init([-0.1, 0, -0.1], [-0.1, 0, 0.1], [0.1, 0, 0.1]),
            .init([-0.1, 0, -0.1], [0.1, 0, 0.1], [0.1, 0, -0.1])])
        let contact = S.Contact(vertices: triangle, barycentric: SIMD3(repeating: 1.0 / 3), cap: cap,
            tangentialPreference: preference ? .init(locationXZ: [spatial ? 0.05 : 0.02, sign * 0.05], scaleMeters: 0.001) : nil)
        let independent = point([0.02, 0, 0], joint: 2)
        var materials = triangle + [independent]
        if spatial { materials += [point([0.015, -0.012, 0.009]), point([-0.01, 0.024, 0.014])] }
        if quadraticMaterial {
            // Centered quadratic field; floating accumulation can leave a derivative tail.
            let channels = (0..<3).flatMap { _ in (0..<3).flatMap { y in
                (0..<3).map { _ in SIMD4<Double>(y == 1 ? -0.64 : 0.64, 0, 0, 0) }
            }}
            materials.append(.init(influences: [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: 1)],
                cmcCorrection: .init(driver: 0, influenceOffsets: [channels])))
        }
        return .init(k: k, contact: contact, materials: materials,
            independent: .init(point: independent, target: [0.019975, 0.001, 0.3]))
    }
}

@Test(arguments: [1.0, -1.0], [false, true])
private func preferenceCombinationRetainsOriginalNonlinearGatesAndIndependentBlock(_ sign: Double, _ quadratic: Bool) throws {
    let f = try PreferenceFixture.make(sign: sign, quadraticMaterial: quadratic)
    let initial = [0.0, 0, 0, 0]
    let result = try PreferenceSolver.solve(kinematics: f.k, initial: initial, contacts: [f.contact],
        clearanceGeometry: f.geometry, pointTargets: [f.independent], maximumIterations: 1)
    let step = try #require(result.steps.first)
    let left = try #require(step.constraintSteps.first { $0.parameterIndices.contains(0) })
    #expect(left.preferenceAccepted)
    #expect(left.preferenceCombinationFraction != nil)
    #expect((left.preferenceCombinationObjectiveDecrease ?? 0) > 0)
    #expect(left.preferenceFailure == "complete material support repeated")
    #expect(left.supportPlaneCount <= 9)
    #expect(left.maximumLinearMaterialStepMeters <= PreferenceSolver.maximumMaterialStepMeters)
    #expect(left.maximumLinearPhysicalBackwardError <= PianoContactQP.primalBackwardErrorLimit)
    #expect(step.sharedBacktrackingTrials <= 16)
    let before = try f.k.positions(values: initial, points: f.materials)
    let after = try f.k.positions(values: result.values, points: f.materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= PreferenceSolver.maximumMaterialStepMeters })
    #expect(result.values.indices.allSatisfy { f.k.rotations[$0].range.contains(result.values[$0]) &&
        abs(result.values[$0] - initial[$0]) <= PreferenceSolver.maximumAngularStepRadians })
    #expect(result.values[2] == 0)
    let withoutPreference = try PreferenceFixture.make(sign: sign, quadraticMaterial: quadratic, preference: false)
    let independentControl = try PreferenceSolver.solve(kinematics: withoutPreference.k, initial: initial,
        contacts: [withoutPreference.contact], clearanceGeometry: withoutPreference.geometry,
        pointTargets: [withoutPreference.independent], maximumIterations: 1)
    #expect(independentControl.steps.allSatisfy { step in
        step.constraintSteps.allSatisfy { $0.preferenceCombinationFraction == nil }
    })
    #expect(result.values[3] == independentControl.values[3])
    #expect(result.values[3] != 0)
    if quadratic {
        #expect(result.constraintTrials.contains { $0.rejectedMaterialIndices.contains(f.materials.count - 1) })
        let derivative = try f.k.evaluate(values: initial, points: [f.materials.last!]).pointJacobians[0]
        let linearMovement = zip(derivative, step.quadraticStep).reduce(SIMD3<Double>.zero) { $0 + $1.0 * $1.1 }
        #expect(simd_length(linearMovement) <= PreferenceSolver.maximumMaterialStepMeters)
        let rejected = try #require(result.constraintTrials.first { $0.rejectedMaterialIndices.contains(f.materials.count - 1) })
        let rejectedValues = try #require(rejected.evaluatedValues)
        let rejectedPoint = try f.k.positions(values: rejectedValues, points: [f.materials.last!])[0]
        #expect(simd_distance(rejectedPoint, before.last!) > PreferenceSolver.maximumMaterialStepMeters)
        #expect(step.sharedBacktrackingTrials > 1)
    }
}

@Test
private func preferenceCombinationCancellationDoesNotReturnCandidate() async throws {
    let f = try PreferenceFixture.make(quadraticMaterial: true)
    let ready = AsyncStream<Void>.makeStream(), gate = AsyncStream<Void>.makeStream()
    let task = Task {
        ready.continuation.yield(); ready.continuation.finish()
        for await _ in gate.stream { break }
        return try PreferenceSolver.solve(kinematics: f.k, initial: [0, 0, 0, 0], contacts: [f.contact],
            clearanceGeometry: f.geometry, pointTargets: [f.independent], maximumIterations: 1)
    }
    for await _ in ready.stream { break }
    task.cancel(); gate.continuation.yield(); gate.continuation.finish()
    do { _ = try await task.value; Issue.record("Cancelled combination-capable solve returned a candidate") }
    catch is CancellationError {}
}


@Test
private func preferenceCombinationRetainsTheEighthProposalWithoutAnotherQP() throws {
    let f = try PreferenceFixture.make(spatial: true)
    let result = try PreferenceSolver.solve(kinematics: f.k, initial: [0, 0, 0, 0],
        contacts: [f.contact], clearanceGeometry: f.geometry,
        pointTargets: [f.independent], maximumIterations: 1)
    let step = try #require(result.steps.first)
    let trace = try #require(step.constraintSteps.first { $0.parameterIndices.contains(0) })
    let fraction = try #require(trace.preferenceCombinationFraction)
    #expect(trace.preferenceAccepted)
    #expect(fraction > 0 && fraction < 1)
    #expect((trace.preferenceCombinationObjectiveDecrease ?? 0) > 0)
    // One initial plane and the original eight separating planes; no ninth preference QP.
    #expect(trace.supportPlaneCount == 9)
    #expect(trace.preferenceFailure == "complete material support iteration limit")
    #expect(trace.maximumLinearMaterialStepMeters <= PreferenceSolver.maximumMaterialStepMeters)
    #expect(trace.maximumLinearPhysicalBackwardError <= PianoContactQP.primalBackwardErrorLimit)
    #expect(step.sharedBacktrackingTrials <= 16)
    let before = try f.k.positions(values: [0, 0, 0, 0], points: f.materials)
    let after = try f.k.positions(values: result.values, points: f.materials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= PreferenceSolver.maximumMaterialStepMeters })
    #expect(result.values.indices.allSatisfy { f.k.rotations[$0].range.contains(result.values[$0]) })
}
