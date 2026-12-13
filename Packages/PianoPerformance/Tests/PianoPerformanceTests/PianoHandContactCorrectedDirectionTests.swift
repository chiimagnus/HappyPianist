import Testing
import simd
@testable import PianoPerformance

private enum CorrectedDirectionFixture {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    typealias G = PianoContactGeometry

    struct Fixture: Sendable {
        let kinematics: K
        let geometry: S.ClearanceGeometry
        let targets: [S.PointTarget]
        let surface: G.ClosedSurface
        let keyTriangles: [G.Triangle]
    }

    // One tight curved clearance row couples the two left parameters.
    // The third parameter is structurally independent, including all material dependencies.
    static func make(sign: Double, canary: Double, pureMorph: Bool = false, morphOrigin: Double = 0.05) throws -> Fixture {
        let identity = simd_quatd(angle: 0, axis: [0, 0, 1])
        let kinematics = try K(joints: [
            .init(parent: nil, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: .zero, rotation: identity, scale: SIMD3(repeating: 1)),
            .init(parent: 0, translation: [0, 0, 0.2], rotation: identity, scale: SIMD3(repeating: 1))
        ], rotations: (1...3).map { .init(joint: $0, axis: [0, 0, 1], range: -0.5...0.5) },
           cmcDrivers: pureMorph ? [.init(joint: 2, restLocalRotation: identity, side: .right)] : [])
        let target = K.MaterialPoint(influences: [.init(joint: 1, localPosition: [0, 0.02, 0, 1], weight: 1)])
        let clearance = K.MaterialPoint(influences: [
            .init(joint: 1, localPosition: [0, 0.04, 0, 1], weight: 0.5),
            .init(joint: 2, localPosition: [sign * 0.04, 0, 0, 1], weight: 0.5)
        ])
        let independent = K.MaterialPoint(influences: [.init(joint: 3, localPosition: [0, 0.02, 0, 1], weight: 1)])
        let watched: K.MaterialPoint
        if pureMorph {
            let offsets = (0..<3).flatMap { _ in (0..<3).flatMap { _ in (0..<3).map { z in
                SIMD4<Double>(canary * 0.8 * Double(z - 1), 0, 0, 0)
            } } }
            watched = .init(influences: [.init(joint: 0, localPosition: [morphOrigin, 0, 0, 1], weight: 1)],
                cmcCorrection: .init(driver: 0, influenceOffsets: [offsets]))
        } else {
            watched = .init(influences: [.init(joint: 2, localPosition: [canary, 0, 0, 1], weight: 1)])
        }
        let top = (0.02 - S.minimumSearchClearanceMeters).nextDown
        let corners: [SIMD3<Double>] = [
            [-0.1, -0.1, -0.1], [0.1, -0.1, -0.1], [0.1, -0.1, 0.1], [-0.1, -0.1, 0.1],
            [-0.1, top, -0.1], [0.1, top, -0.1], [0.1, top, 0.1], [-0.1, top, 0.1]
        ]
        let indices = [[0, 1, 2], [0, 2, 3], [4, 7, 6], [4, 6, 5], [0, 4, 5], [0, 5, 1],
            [3, 2, 6], [3, 6, 7], [0, 3, 7], [0, 7, 4], [1, 5, 6], [1, 6, 2]]
        let keyTriangles = indices.map { G.Triangle(corners[$0[0]], corners[$0[1]], corners[$0[2]]) }
        let surface = try G.ClosedSurface(triangles: keyTriangles)
        return .init(kinematics: kinematics,
            geometry: .init(points: [clearance, target, independent, watched],
                groups: [.init(pointIndices: [0], surfaceIndex: 0)], surfaces: [surface]),
            targets: [.init(point: target, target: [-sign * 0.001, 0.019975, 0]),
                      .init(point: independent, target: [-0.001, 0.019975, 0.2])], surface: surface, keyTriangles: keyTriangles)
    }

    static func assertGates(_ fixture: Fixture, _ result: S.Result) throws {
        let initial = [0.0, 0.0, 0.0]
        let before = try fixture.kinematics.positions(values: initial, points: fixture.geometry.points)
        let after = try fixture.kinematics.positions(values: result.values, points: fixture.geometry.points)
        #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= S.maximumMaterialStepMeters })
        #expect(result.values.indices.allSatisfy {
            fixture.kinematics.rotations[$0].range.contains(result.values[$0])
                && abs(result.values[$0]) <= S.maximumAngularStepRadians
        })
        #expect(try fixture.kinematics.cmcDomainViolations(values: result.values).isEmpty)
        #expect(try fixture.surface.signedDistance(to: after[0]).signedDistanceMeters >= S.minimumSearchClearanceMeters)
        #expect(result.steps.count == 1)
        #expect(result.constraintTrials.count <= 16)
        #expect(result.constraintTrials.flatMap(\.correctionProposals).count == 1)
    }
}

private enum CorrectedDirectionMode: CaseIterable, Sendable {
    case positive, negative, positiveMorph, negativeMorph
    var sign: Double { self == .negative || self == .negativeMorph ? -1 : 1 }
    var pureMorph: Bool { self == .positiveMorph || self == .negativeMorph }
}

@Test(arguments: CorrectedDirectionMode.allCases)
private func correctedSOCUsesTheOriginalTotalDirectionAfterMaterialRejection(_ mode: CorrectedDirectionMode) throws {
    typealias S = PianoHandContactSolver
    let f = try CorrectedDirectionFixture.make(sign: mode.sign, canary: 10, pureMorph: mode.pureMorph)
    let initial = [0.0, 0.0, 0.0]
    let result = try S.solve(kinematics: f.kinematics, initial: initial, contacts: [], clearanceGeometry: f.geometry,
        pointTargets: f.targets, maximumIterations: 1)
    try CorrectedDirectionFixture.assertGates(f, result)
    #expect(result.values[0] != 0 && result.values[1] != 0)
    let source = try #require(result.constraintTrials.first {
        !$0.corrections.isEmpty && $0.rejectedMaterialIndices.contains(3)
    })
    let endpoint = try #require(source.evaluatedValues)
    let accepted = try #require(result.constraintTrials.last)
    #expect(accepted.accepted)
    #expect(accepted.trial > source.trial)
    #expect(!accepted.corrections.isEmpty)
    let fraction = accepted.fractions[0] / source.fractions[0]
    #expect(fraction > 0 && fraction < 1)
    for parameter in [0, 1] {
        #expect(result.values[parameter] == initial[parameter] + fraction * (endpoint[parameter] - initial[parameter]))
    }
    let independent = try S.solve(kinematics: f.kinematics, initial: initial, contacts: [], clearanceGeometry: f.geometry,
        pointTargets: [f.targets[1]], maximumIterations: 1)
    #expect(result.values[2] == independent.values[2])
    #expect(result.values[2] != 0)
    if mode.pureMorph {
        #expect(f.geometry.points[3].influences.allSatisfy { $0.joint == 0 })
        #expect(try f.kinematics.parameterDependencies(of: f.geometry.points[3]) == [1])
    }
}

@Test
private func correctedSOCTotalDirectionSurvivesAnActualFloatOnlyMaterialRejection() throws {
    typealias S = PianoHandContactSolver
    let initial = [0.0, 0.0, 0.0]
    // Calibrate the unused root-bound material from an actually evaluated correction.
    // It does not change the target or correction rows, and the full failure below must still occur.
    let calibration = try CorrectedDirectionFixture.make(sign: 1, canary: 1, pureMorph: true)
    let reference = try S.solve(kinematics: calibration.kinematics, initial: initial, contacts: [],
        clearanceGeometry: calibration.geometry, pointTargets: calibration.targets, maximumIterations: 1)
    let corrected = try #require(reference.constraintTrials.first { !$0.corrections.isEmpty })
    let endpoint = try #require(corrected.evaluatedValues)
    let startPoint = try calibration.kinematics.positions(values: initial, points: [calibration.geometry.points[3]])[0]
    let correctedPoint = try calibration.kinematics.positions(values: endpoint, points: [calibration.geometry.points[3]])[0]
    let displacement = simd_distance(startPoint, correctedPoint)
    #expect(displacement > 0)
    let f = try CorrectedDirectionFixture.make(sign: 1, canary: 0.0019999 / displacement,
                                               pureMorph: true, morphOrigin: 1000)
    let key = try PianoHandSurfaceConstraints.Key(surfaceIndex: 0, contactToKey: matrix_identity_double4x4,
        originalLocalTriangles: f.keyTriangles)
    let model = try PianoHandSurfaceConstraints(pointIndices: Array(f.geometry.points.indices),
        triangles: [[0, 1, 2]], materialVertexIDs: Array(f.geometry.points.indices),
        parts: [.init(id: "corrected-float-material", triangles: 0..<1)], keys: [key]) { values in
            try f.kinematics.positions(values: values, points: f.geometry.points).map(SIMD3<Float>.init)
        }
    let result = try S.solve(kinematics: f.kinematics, initial: initial, contacts: [],
        clearanceGeometry: f.geometry, pointTargets: f.targets, maximumIterations: 1, surfaceConstraints: model)
    let rejected = try #require(result.constraintTrials.first {
        !$0.corrections.isEmpty && $0.rejectedMaterialIndices.isEmpty
            && $0.surfaceReview?.materialStepViolations.contains { $0.vertex == 3 } == true
    })
    let rejectedEndpoint = try #require(rejected.evaluatedValues)
    let accepted = try #require(result.constraintTrials.last)
    let path = try #require(accepted.correctionPaths.first)
    #expect(accepted.accepted)
    #expect(path.sourceTrial == rejected.trial)
    #expect(path.fraction > 0 && path.fraction < 1)
    for (index, parameter) in path.parameterIndices.enumerated() {
        #expect(path.totalStep[index] == rejectedEndpoint[parameter] - initial[parameter])
        #expect(result.values[parameter] == initial[parameter] + path.fraction * path.totalStep[index])
    }
    #expect(result.values[0] != 0 && result.values[1] != 0)
    #expect(result.surfaceReview?.clear == true)
    #expect(result.constraintTrials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
    try CorrectedDirectionFixture.assertGates(f, result)
    let independent = try S.solve(kinematics: f.kinematics, initial: initial, contacts: [],
        clearanceGeometry: f.geometry, pointTargets: [f.targets[1]], maximumIterations: 1, surfaceConstraints: model)
    #expect(result.values[2] == independent.values[2])
}

@Test(arguments: [-1.0, 1.0], [1e8, 1e18])
private func unrecoveredMaterialBacktrackingKeepsTheIndependentBlockAtExtremeScales(_ sign: Double, _ canary: Double) throws {
    typealias S = PianoHandContactSolver
    let f = try CorrectedDirectionFixture.make(sign: sign, canary: canary)
    let initial = [0.0, 0.0, 0.0]
    let result = try S.solve(kinematics: f.kinematics, initial: initial, contacts: [], clearanceGeometry: f.geometry,
        pointTargets: f.targets, maximumIterations: 1)
    try CorrectedDirectionFixture.assertGates(f, result)
    let rejected = result.constraintTrials.filter { !$0.corrections.isEmpty && $0.rejectedMaterialIndices.contains(3) }
    // Preserve bounded recovery when neither extreme can reach a useful corrected step in 16 trials.
    // The original binary shrink is a lower bound, so a huge overshoot cannot jump past its intermediate checks.
    #expect(rejected.count > 1)
    #expect(result.constraintTrials.count == 16)
    #expect(result.values[0] == 0 && result.values[1] == 0)
    #expect(result.constraintTrials.last?.corrections.isEmpty == true)
    #expect(result.steps[0].constraintCorrections.isEmpty)
    let independent = try S.solve(kinematics: f.kinematics, initial: initial, contacts: [], clearanceGeometry: f.geometry,
        pointTargets: [f.targets[1]], maximumIterations: 1)
    #expect(result.values[2] == independent.values[2])
    #expect(result.values[2] != 0)
}
