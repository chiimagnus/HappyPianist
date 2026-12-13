import simd
import Testing
@testable import PianoPerformance

@Test
func contactFeasibilityImprovesPhysicsDespiteOpposingTangentialPreference() throws {
    let kinematics = try PianoHandKinematics(joints: [
        .init(parent: nil, translation: .zero, rotation: simd_quatd(angle: 0, axis: [0, 0, 1]), scale: [1, 1, 1])
    ], rotations: [.init(joint: 0, axis: [0, 0, 1], range: 0...1.2)])
    func point(_ p: SIMD3<Double>) -> PianoHandKinematics.MaterialPoint {
        .init(influences: [.init(joint: 0, localPosition: SIMD4(p, 1), weight: 1)])
    }
    let cap = try PianoContactGeometry.KeyCap(triangles: [
        .init([-0.2, 0, -0.2], [-0.2, 0, 0.2], [0.2, 0, 0.2]),
        .init([-0.2, 0, -0.2], [0.2, 0, 0.2], [0.2, 0, -0.2])
    ])
    let contact = PianoHandContactSolver.Contact(vertices: [
        point([0.1 - 1e-6, 0, -1e-6]), point([0.1 + 1e-6, 0, -1e-6]), point([0.1, 0, 1e-6])
    ], cap: cap, tangentialPreference: .init(locationXZ: .zero, scaleMeters: 0.0002))
    let initial = try PianoHandContactSolver.solve(kinematics: kinematics, initial: [0.6],
        contacts: [contact], maximumIterations: 0)
    let result = try PianoHandContactSolver.solve(kinematics: kinematics, initial: [0.6],
        contacts: [contact], maximumIterations: 24)
    #expect(result.termination == .residualThresholdsReached)
    #expect(result.maximumContactDistanceMeters <= 0.0004)
    #expect(result.maximumNormalViolation == 0)
    #expect(result.objective > initial.objective)
}
