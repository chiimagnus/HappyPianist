import Foundation
import simd
import Testing
@testable import PianoPerformance

private typealias TerminalSolver = PianoHandContactSolver
private typealias TerminalKinematics = PianoHandKinematics
private typealias TerminalSurface = PianoHandSurfaceConstraints

@Suite
struct PianoHandContactTerminalGoalTests {
    @Test(arguments: [false, true])
    func handContactTerminalGoalsTradeProgressAndReachEveryFinalContactWithinOnePass(
        initiallySatisfiedFirstContact: Bool
    ) throws {
        let fixture = try TerminalContactFixture(initiallySatisfiedFirstContact: initiallySatisfiedFirstContact)
        let start = try fixture.kinematics.evaluate(values: [0], points: fixture.materials)
        let initialSamples = try fixture.samples(start.pointPositions)
        let residuals = initialSamples.map { $0.capContact.distanceMeters / TerminalSolver.contactDistanceScaleMeters - 1 }
        if initiallySatisfiedFirstContact {
            #expect(residuals[0] < 0 && residuals[1] > 0)
        } else {
            #expect(residuals.allSatisfy { $0 > 0 })
            let gradients = initialSamples.enumerated().map { index, sample in
                let w = sample.capContact.skinBarycentric
                let derivative = start.pointJacobians[index * 3][0] * w.x
                    + start.pointJacobians[index * 3 + 1][0] * w.y
                    + start.pointJacobians[index * 3 + 2][0] * w.z
                let outward = (sample.capContact.skinPoint - sample.capContact.point) / sample.capContact.distanceMeters
                return simd_dot(outward, derivative) / TerminalSolver.contactDistanceScaleMeters
            }
            // Actual finite-contact Jacobians have opposite signs. Requiring each positive
            // terminal residual to be nonincreasing leaves only d = 0, despite descent of their sum.
            #expect(abs(gradients[0] - 1) < 1e-10)
            #expect(abs(gradients[1] + 3) < 1e-10)
            #expect(2 * zip(residuals, gradients).reduce(0) { $0 + $1.0 * $1.1 } < 0)
        }

        // Known geometry supplies a feasible endpoint and bounded endpoint sequence independently
        // of the optimizer. These safety checks do not certify interpolation or musical frames.
        var previousFloat: TerminalSurface.Snapshot?
        var previousCore: [SIMD3<Double>]?
        for index in 0...8 {
            let q = Double(index) * TerminalContactFixture.goalAngle / 8
            let core = try fixture.kinematics.positions(values: [q], points: fixture.materials)
            let actual = try fixture.surface.review(values: [q], previous: previousFloat)
            #expect(actual.trace.clear)
            #expect(try fixture.minimumClearance(core) >= TerminalSolver.minimumSearchClearanceMeters)
            if let previousCore {
                #expect(zip(previousCore, core).allSatisfy {
                    simd_distance($0, $1) <= TerminalSolver.maximumMaterialStepMeters
                })
            }
            if index == 8 {
                try fixture.expectContacts(core)
                try fixture.expectContacts(actual.vertices.map { SIMD3<Double>($0) })
            }
            previousFloat = actual
            previousCore = core
        }

        let one = try fixture.solve(iterations: 1)
        #expect(one.steps.count == 1)
        #expect(one.values[0] > 0)
        #expect(one.constraintTrials.count <= 16)
        #expect(one.termination == .iterationLimit)
        #expect(one.maximumNormalViolation == 0 && one.maximumClearanceDeficitMeters == 0)
        let firstActual = try fixture.surface.review(values: one.values,
            previous: fixture.surface.review(values: [0]))
        #expect(firstActual.trace.clear)
        if initiallySatisfiedFirstContact {
            // This is an unplayed search iterate. The originally satisfied terminal row is
            // allowed to trade error with the other goal; it remains mandatory at the final pose.
            let samples = try fixture.samples(firstActual.vertices.map { SIMD3<Double>($0) })
            #expect(samples[0].capContact.distanceMeters > TerminalSolver.contactDistanceScaleMeters)
            let accepted = try #require(one.constraintTrials.last { $0.accepted })
            let comparison = try #require(accepted.blockAcceptance.first)
            #expect(comparison.parameterIndices == [0])
            #expect(!comparison.createsSafetyViolation && comparison.newSafetyViolations.isEmpty)
            #expect(comparison.physicalMeritDecreased && comparison.armijoSatisfied == true)
            #expect(comparison.retained)
        }

        let solved = try fixture.solve(iterations: 24)
        #expect(solved.termination == .residualThresholdsReached)
        #expect(solved.steps.count <= 24)
        #expect(solved.maximumContactDistanceMeters < TerminalSolver.contactDistanceScaleMeters)
        #expect(solved.maximumNormalViolation == 0)
        #expect(solved.maximumClearanceDeficitMeters == 0)
        #expect(solved.constraintTrials.allSatisfy { (1...16).contains($0.trial) })
        #expect(solved.constraintTrials.filter(\.accepted).allSatisfy { $0.surfaceReview?.clear == true })

        var previousValues = [0.0]
        var previousPositions = start.pointPositions
        var previousSnapshot = try fixture.surface.review(values: previousValues)
        for step in solved.steps {
            #expect((-0.18...0.18).contains(step.values[0]))
            #expect(abs(step.values[0] - previousValues[0]) <= TerminalSolver.maximumAngularStepRadians)
            let positions = try fixture.kinematics.positions(values: step.values, points: fixture.materials)
            #expect(zip(previousPositions, positions).allSatisfy {
                simd_distance($0, $1) <= TerminalSolver.maximumMaterialStepMeters
            })
            #expect(try fixture.minimumClearance(positions) >= TerminalSolver.minimumSearchClearanceMeters)
            let snapshot = try fixture.surface.review(values: step.values, previous: previousSnapshot)
            #expect(snapshot.trace.clear)
            previousValues = step.values
            previousPositions = positions
            previousSnapshot = snapshot
        }
        try fixture.expectContacts(previousPositions)
        try fixture.expectContacts(previousSnapshot.vertices.map { SIMD3<Double>($0) })
    }

    @Test
    func handContactTerminalGoalsRemainMandatoryAtZeroIterationAcceptance() throws {
        let fixture = try TerminalContactFixture()
        let unmet = try fixture.solve(iterations: 0)
        #expect(unmet.termination == .iterationLimit)
        #expect(unmet.values == [0] && unmet.steps.isEmpty && unmet.constraintTrials.isEmpty)
        #expect(unmet.maximumContactDistanceMeters > TerminalSolver.contactDistanceScaleMeters)
        let reached = try fixture.solve(initial: [TerminalContactFixture.goalAngle], iterations: 0)
        #expect(reached.termination == .residualThresholdsReached)
        #expect(reached.steps.isEmpty && reached.constraintTrials.isEmpty)
        let actual = try fixture.surface.review(values: reached.values)
        #expect(actual.trace.clear)
        try fixture.expectContacts(actual.vertices.map { SIMD3<Double>($0) })
    }

    @Test
    func handContactTerminalToleranceNeverAcceptsInitialOriginalSkinInsideAKey() throws {
        let fixture = try TerminalContactFixture(downshift: 0.001)
        let positions = try fixture.kinematics.positions(values: [0], points: fixture.materials)
        // Unsigned contact distance alone is already within 0.4 mm, with correct normals and
        // finite-cap projection. Original closed-body/Float geometry must still reject the pose.
        try fixture.expectContacts(positions)
        #expect(try fixture.minimumClearance(positions) < 0)
        let result = try fixture.solve(iterations: 24)
        #expect(result.termination == .initialSurfaceNotClear)
        #expect(result.values == [0] && result.steps.isEmpty && result.constraintTrials.isEmpty)
        #expect(result.surfaceReview?.clear == false)
        #expect(result.surfaceReview?.keyWitnesses.isEmpty == false)
    }

}

private struct TerminalContactFixture {
    typealias G = PianoContactGeometry
    static let goalAngle = 0.125
    let kinematics: TerminalKinematics
    let materials: [TerminalKinematics.MaterialPoint]
    let contacts: [TerminalSolver.Contact]
    let geometry: TerminalSolver.ClearanceGeometry
    let surface: TerminalSurface
    let caps: [G.KeyCap]
    let bodies: [G.ClosedSurface]

    init(initiallySatisfiedFirstContact: Bool = false, downshift: Double = 0) throws {
        let delta = TerminalSolver.contactDistanceScaleMeters
        let theta = Self.goalAngle, edge = 0.00005
        let b = (1.25 * delta + delta * sin(theta)) / (1 - cos(theta))
        let pivotY = 2 * delta - b - downshift
        let firstX = initiallySatisfiedFirstContact ? 0.004 : delta
        let firstY = initiallySatisfiedFirstContact ? b - 0.000401 : b
        let locals: [SIMD3<Double>] = [
            [firstX,firstY,0], [firstX+edge,firstY,0], [firstX,firstY,edge],
            [-3*delta,b,0.004], [-3*delta+edge,b,0.004], [-3*delta,b,0.004+edge]
        ]
        kinematics = try .init(joints: [.init(parent: nil, translation: [0,pivotY,0],
            rotation: simd_quatd(angle: 0, axis: [0,0,1]), scale: .one)],
            rotations: [.init(joint: 0, axis: [0,0,1], range: -0.18...0.18)])
        let materialPoints: [TerminalKinematics.MaterialPoint] = locals.map {
            .init(influences: [.init(joint: 0, localPosition: SIMD4($0,1), weight: 1)])
        }
        materials = materialPoints
        let keyTriangles = [0.0, 0.004].map { Self.keyTriangles(centerZ: $0) }
        let keyCaps = try keyTriangles.map { try G.KeyCap(triangles: [$0[6],$0[7]]) }
        let keyBodies = try keyTriangles.map { try G.ClosedSurface(triangles: $0) }
        caps = keyCaps
        bodies = keyBodies
        contacts = (0..<2).map { i in
            .init(vertices: Array(materialPoints[(3*i)..<(3*i+3)]), cap: keyCaps[i])
        }
        geometry = .init(points: materialPoints,
            groups: (0..<2).map { .init(pointIndices: Array(0..<6), surfaceIndex: $0) },
            surfaces: keyBodies)
        let keys = try keyTriangles.enumerated().map {
            try TerminalSurface.Key(surfaceIndex: $0.offset, contactToKey: matrix_identity_double4x4,
                                    originalLocalTriangles: $0.element)
        }
        surface = try .init(pointIndices: Array(0..<6), triangles: [[0,1,2],[3,4,5]],
            materialVertexIDs: Array(0..<6),
            parts: [.init(id: "original-pad-1", triangles: 0..<1),
                    .init(id: "original-pad-2", triangles: 1..<2)], keys: keys) { q in
                // An independent Host Float TRS path, not a Native RealityKit measurement.
                let rotation = simd_normalize(simd_quatd(angle: q[0], axis: [0,0,1]))
                var matrix = simd_float4x4(simd_quatf(vector: SIMD4<Float>(rotation.vector)))
                matrix[3] = [0,Float(pivotY),0,1]
                return locals.map {
                    let p = matrix * SIMD4<Float>(SIMD3<Float>($0),1)
                    return SIMD3(p.x,p.y,p.z)
                }
            }
    }

    func solve(initial: [Double] = [0], iterations: Int) throws -> TerminalSolver.Result {
        try TerminalSolver.solve(kinematics: kinematics, initial: initial, contacts: contacts,
            clearanceGeometry: geometry, maximumIterations: iterations, surfaceConstraints: surface)
    }
    func samples(_ positions: [SIMD3<Double>]) throws -> [TerminalSolver.ContactSample] {
        try (0..<2).map {
            try TerminalSolver.measureContact(vertices: Array(positions[(3*$0)..<(3*$0+3)]),
                                               triangles: [[0,1,2]], cap: caps[$0])
        }
    }
    func expectContacts(_ positions: [SIMD3<Double>]) throws {
        for sample in try samples(positions) {
            #expect(sample.capContact.distanceMeters < TerminalSolver.contactDistanceScaleMeters)
            #expect(sample.projectionInside)
            #expect(simd_dot(sample.normal,sample.capContact.geometricNormal) <= TerminalSolver.maximumNormalDot)
            #expect(sample.normal.y <= TerminalSolver.maximumNormalDot)
        }
    }
    func minimumClearance(_ positions: [SIMD3<Double>]) throws -> Double {
        try bodies.flatMap { body in
            try positions.map { try body.signedDistance(to: $0).signedDistanceMeters }
        }.min()!
    }
    private static func keyTriangles(centerZ: Double) -> [G.Triangle] {
        let x0 = -0.015, x1 = 0.005, z0 = centerZ-0.001, z1 = centerZ+0.001
        let v: [SIMD3<Double>] = [
            [x0,-0.01,z0],[x1,-0.01,z0],[x1,0,z0],[x0,0,z0],
            [x0,-0.01,z1],[x1,-0.01,z1],[x1,0,z1],[x0,0,z1]
        ]
        let faces: [SIMD3<Int>] = [[0,2,1],[0,3,2],[4,5,6],[4,6,7],
            [0,1,5],[0,5,4],[3,7,6],[3,6,2],[0,4,7],[0,7,3],[1,2,6],[1,6,5]]
        return faces.map { G.Triangle(v[$0.x],v[$0.y],v[$0.z]) }
    }
}
