import Testing
import simd
@testable import PianoPerformance

@Suite(.serialized)
struct PianoHandSurfaceAcceptanceTests {
    private typealias K = PianoHandKinematics
    private typealias S = PianoHandContactSolver
    private typealias G = PianoContactGeometry
    private func point(_ p: SIMD3<Double>, joint: Int) -> K.MaterialPoint {
        .init(influences: [.init(joint: joint, localPosition: SIMD4(p, 1), weight: 1)])
    }
    private func joint(parent: Int?, translation: SIMD3<Double> = .zero) -> K.Joint {
        .init(parent: parent, translation: translation, rotation: simd_quatd(angle: 0, axis: [0, 0, 1]), scale: .one)
    }

    /// The existing curved-clearance SOC fixture, with the complete endpoint hook enabled.
    /// The negative control deliberately supplies a degenerate Float frame only for a correction.
    @Test(arguments: [false, true])
    func correctedTrialsCannotBypassTheActualEndpointGate(invalidCorrectedFrame: Bool) throws {
        let k = try K(joints: [joint(parent: nil), joint(parent: 0), joint(parent: 0), joint(parent: 0, translation: [0, 0, 0.2])],
            rotations: [.init(joint: 1, axis: [0, 0, 1], range: -0.9...0.9),
                        .init(joint: 2, axis: [0, 0, 1], range: -0.5...0.5),
                        .init(joint: 3, axis: [0, 0, 1], range: -0.5...0.5)])
        let clearance = K.MaterialPoint(influences: [
            .init(joint: 1, localPosition: [0, 0.04, 0, 1], weight: 0.5),
            .init(joint: 2, localPosition: [0.04, 0, 0, 1], weight: 0.5)])
        let points = [clearance, point([0, 0.02, 0], joint: 1), point([0, 0.02, 0], joint: 3)]
        let top = (0.02 - S.minimumSearchClearanceMeters).nextDown
        let vertices: [SIMD3<Double>] = [[-0.1,-0.1,-0.1],[0.1,-0.1,-0.1],[0.1,-0.1,0.1],[-0.1,-0.1,0.1],
            [-0.1,top,-0.1],[0.1,top,-0.1],[0.1,top,0.1],[-0.1,top,0.1]]
        let faces = [[0,1,2],[0,2,3],[4,7,6],[4,6,5],[0,4,5],[0,5,1],[3,2,6],[3,6,7],[0,3,7],[0,7,4],[1,5,6],[1,6,2]]
        let keyTriangles = faces.map { G.Triangle(vertices[$0[0]], vertices[$0[1]], vertices[$0[2]]) }
        let body = try G.ClosedSurface(triangles: keyTriangles)
        let key = try PianoHandSurfaceConstraints.Key(surfaceIndex: 0, contactToKey: matrix_identity_double4x4,
            originalLocalTriangles: keyTriangles)
        let model = try PianoHandSurfaceConstraints(pointIndices: [0, 1, 2], triangles: [[0, 1, 2]],
            materialVertexIDs: [0, 1, 2], parts: [.init(id: "curved-clearance-control", triangles: 0..<1)], keys: [key]) { q in
                let p = try k.positions(values: q, points: points).map { SIMD3<Float>($0) }
                return invalidCorrectedFrame && q[1] > 1e-8 ? [p[0], p[0], p[0]] : p
            }
        #expect(try model.review(values: [0, 0, 0]).trace.clear)
        let result = try S.solve(kinematics: k, initial: [0, 0, 0], contacts: [],
            clearanceGeometry: .init(points: points, groups: [.init(pointIndices: [0], surfaceIndex: 0)], surfaces: [body]),
            pointTargets: [.init(point: points[1], target: [-0.001, 0.019975, 0]),
                           .init(point: points[2], target: [-0.001, 0.019975, 0.2])],
            maximumIterations: 1, surfaceConstraints: model)
        let corrected = result.constraintTrials.filter { !$0.corrections.isEmpty && $0.surfaceReview != nil }
        #expect(!corrected.isEmpty)
        if invalidCorrectedFrame {
            #expect(corrected.allSatisfy { !$0.accepted && $0.surfaceReview?.issues.isEmpty == false })
        } else {
            #expect(corrected.contains { $0.accepted && $0.surfaceReview?.clear == true })
            #expect(result.steps.contains { !$0.constraintCorrections.isEmpty && $0.surfaceReview?.clear == true })
        }
        #expect(result.steps.allSatisfy { $0.surfaceReview?.clear == true && $0.sharedBacktrackingTrials <= 16 })
        #expect(result.constraintTrials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
        #expect(result.surfaceReview?.clear == true)
    }

    @Test func finalSharedTrialKeepsAnIndependentClearEndpointWithoutInventingAPositiveGap() throws {
        let k = try K(joints: [joint(parent: nil), joint(parent: 0), joint(parent: 0)],
            rotations: [.init(joint: 1, axis: [0, 0, 1], range: 0...0.02),
                        .init(joint: 2, axis: [0, 0, 1], range: 0...0.02)])
        let points = [point([0.05, 0, 0], joint: 1), point([0.049, -0.0015, -0.001], joint: 1),
                      point([0.051, -0.0015, 0.001], joint: 1), point([0.04, 0, -0.01], joint: 0),
                      point([0.06, 0, -0.01], joint: 0), point([0.05, 0, 0.01], joint: 0),
                      point([-0.05, 0, 0.05], joint: 2), point([-0.049, 0, 0.049], joint: 2),
                      point([-0.051, 0, 0.049], joint: 2)]
        let model = try PianoHandSurfaceConstraints(pointIndices: Array(points.indices),
            triangles: [[0,1,2], [3,4,5], [6,7,8]], materialVertexIDs: Array(points.indices),
            parts: [.init(id: "touching", triangles: 0..<2), .init(id: "independent", triangles: 2..<3)], keys: []) { q in
                try k.positions(values: q, points: points).map { SIMD3<Float>($0) }
            }
        #expect(try model.review(values: [0, 0]).trace.clear)
        #expect(try !model.review(values: [0.02, 0.02]).trace.clear)
        let target = try k.positions(values: [0.02, 0.02], points: points)
        let result = try S.solve(kinematics: k, initial: [0, 0], contacts: [],
            clearanceGeometry: .init(points: points, groups: [], surfaces: []),
            pointTargets: zip(points, target).map { .init(point: $0, target: $1) },
            maximumIterations: 1, surfaceConstraints: model)
        let accepted = try #require(result.constraintTrials.first { $0.accepted })
        // The final slot parks the failing block at zero fraction and then marks that
        // unchanged endpoint admissible. The mask describes admissibility, not motion.
        #expect(accepted.trial == 16 && result.constraintTrials.count == 16)
        #expect(accepted.retainedBlocks == [true, true])
        #expect(accepted.fractions[0] == 0 && accepted.fractions[1] > 0)
        #expect(result.constraintTrials.dropLast().contains {
            !$0.accepted && $0.retainedBlocks == [false, true] && $0.fractions[0] > 0
        })
        #expect(try #require(result.steps.first).sharedBacktrackingTrials == 16)
        #expect(result.values[0] == 0 && result.values[1] > 0)
        #expect(accepted.surfaceReview?.clear == true)
        #expect(result.surfaceFeatures?.pairs.count == 1)
        #expect(result.constraintTrials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
    }

    /// Reuses the independent-block endpoint fixture. The native hook produces a real
    /// review issue; this verifies propagation and preservation of the other block,
    /// not the original pose or its ambiguous key boundary.
    @Test(arguments: [false, true])
    func knownNativeFaceIssuesPreserveIndependentProgress(hasFaceIdentity: Bool) throws {
        let k = try K(joints: [joint(parent: nil), joint(parent: 0), joint(parent: 0)],
            rotations: [.init(joint: 1, axis: [0, 0, 1], range: 0...0.02),
                        .init(joint: 2, axis: [0, 0, 1], range: 0...0.02)])
        let points = [point([0.05, 0, 0], joint: 1), point([0.049, -0.0015, -0.001], joint: 1),
                      point([0.051, -0.0015, 0.001], joint: 1), point([0.04, 0, -0.01], joint: 0),
                      point([0.06, 0, -0.01], joint: 0), point([0.05, 0, 0.01], joint: 0),
                      point([-0.05, 0, 0.05], joint: 2), point([-0.049, 0, 0.049], joint: 2),
                      point([-0.051, 0, 0.049], joint: 2)]
        let model = try PianoHandSurfaceConstraints(pointIndices: Array(points.indices),
            triangles: [[0,1,2], [3,4,5], [6,7,8]], materialVertexIDs: Array(points.indices),
            parts: [.init(id: "local-issue", triangles: 0..<2), .init(id: "independent", triangles: 2..<3)], keys: []) { q in
                var native = try k.positions(values: q, points: points).map { SIMD3<Float>($0) }
                guard q[0] > 0 else { return native }
                if !hasFaceIdentity { return Array(native.dropLast()) }
                native[1] = native[0]; native[2] = native[0]
                return native
            }
        #expect(try model.review(values: [0, 0]).trace.clear)
        let invalid = try model.review(values: [0.02, 0.02])
        #expect(!invalid.trace.clear)
        let issue = try #require(invalid.trace.issues.first)
        #expect(issue.triangle == (hasFaceIdentity ? 0 : nil))
        #expect(issue.reason == (hasFaceIdentity ? "degenerateTriangle" : "vertexCountMismatch"))

        let target = try k.positions(values: [0.02, 0.02], points: points)
        let result = try S.solve(kinematics: k, initial: [0, 0], contacts: [],
            clearanceGeometry: .init(points: points, groups: [], surfaces: []),
            pointTargets: zip(points, target).map { .init(point: $0, target: $1) },
            maximumIterations: 1, surfaceConstraints: model)
        #expect(result.constraintTrials.count == 16)
        if hasFaceIdentity {
            let accepted = try #require(result.constraintTrials.first { $0.accepted })
            #expect(accepted.trial == 16)
            #expect(accepted.fractions[0] == 0 && accepted.fractions[1] > 0)
            #expect(result.constraintTrials.dropLast().contains {
                !$0.accepted && $0.retainedBlocks == [false, true]
                    && $0.surfaceReview?.issues.contains(where: { $0.triangle == 0 }) == true
            })
            #expect(result.values[0] == 0 && result.values[1] > 0)
            #expect(accepted.surfaceReview?.clear == true)
            #expect(!result.steps.isEmpty)
        } else {
            #expect(result.steps.isEmpty && result.values == [0, 0])
            #expect(result.termination == .noEffectiveStep)
            #expect(result.constraintTrials.allSatisfy { !$0.accepted })
        }
        #expect(result.constraintTrials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
        #expect(result.surfaceReview?.clear == true)
    }
}
