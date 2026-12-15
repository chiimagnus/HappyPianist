import Foundation
@testable import PianoPerformance
import simd
import Testing
private typealias V = SIMD3<Double>
private typealias M = simd_double4x4
private typealias T = PianoContactGeometry.Triangle
private typealias Constraint = PianoHandSurfaceConstraints

@Suite struct PianoHandSurfaceKeyBatchTests {
    private static let keyMesh: [T] = {
        let x = 0.02, y = -0.02, z = 0.02
        let p: [V] = [
            [-x, y, -z], [x, y, -z], [x, y, z], [-x, y, z], [-x, 0, -z], [x, 0, -z], [x, 0, z], [-x, 0, z],
        ]
        let f = [
            [0, 1, 2], [0, 2, 3], [4, 7, 6], [4, 6, 5], [0, 4, 5], [0, 5, 1],
            [3, 2, 6], [3, 6, 7], [0, 3, 7], [0, 7, 4], [1, 5, 6], [1, 6, 2],
        ]
        return f.map { T(p[$0[0]], p[$0[1]], p[$0[2]]) }
    }()

    @Test func checksEveryOriginalFaceAndPreservesBoundaryAndInvalidIssues() throws {
        func scaleX(_ x: Double, shifts: [Double]) -> [M] {
            shifts.map { M([x, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [$0, 0, 0, 1]) }
        }
        func run(
            _ name: String, _ vertices: [SIMD3<Float>], _ matrices: [M], expectedInvalid: Int,
            expectedSkinIssues: Int = 0,
            minimumWitnesses: Int = 0
        ) throws {
            let faces: [SIMD3<Int>] = stride(from: 0, to: vertices.count, by: 3).map { [$0, $0 + 1, $0 + 2] }
            let k = try matrices.enumerated().map {
                try Constraint.Key(
                    surfaceIndex: $0.offset, contactToKey: $0.element, originalLocalTriangles: Self.keyMesh)
            }
            let review = try Constraint(
                pointIndices: Array(vertices.indices), triangles: faces,
                materialVertexIDs: Array(vertices.indices), parts: [.init(id: "hand", triangles: 0..<faces.count)],
                keys: k
            ) { _ in vertices }
            let a = try review.review(values: [])
            #expect(
                a.trace.issues.filter { $0.surfaceIndex == nil }.count == expectedSkinIssues, Comment(rawValue: name))
            #expect(
                a.trace.issues.filter { $0.reason == "invalidSkinTriangle" }.count == expectedInvalid,
                Comment(rawValue: name))
            #expect(a.trace.keyWitnesses.count >= minimumWitnesses, Comment(rawValue: name))
            #expect(
                a.trace.reviewedKeyFaceCount == (expectedSkinIssues > 0 ? 0 : faces.count * k.count),
                Comment(rawValue: name))
        }
        let tiny: Float = .leastNonzeroMagnitude
        let robust: [SIMD3<Float>] = [[0, 0, 0], [0, 0.003, 0], [0, 0, 0.002]]
        let degenerateAfterMap: [SIMD3<Float>] = [[0, 0, 1], [tiny, 0, 1], [0, tiny, 1]]
        try run(
            "mixed-tile-rounding-collapse", robust + degenerateAfterMap,
            scaleX(0x1p-900, shifts: [1, 1.25, 1.5, 1.75]),
            expectedInvalid: 4)
        try run(
            "subnormal-product-no-x-translation", degenerateAfterMap, scaleX(0x1p-900, shifts: [0, 0, 0, 0]),
            expectedInvalid: 4)
        let huge: Float = 0x1p126
        try run(
            "overflow-in-key-local-transform", [[huge, 0, 0], [huge, 1, 0], [huge, 0, 1]],
            scaleX(0x1p900, shifts: [0, 0, 0, 0]),
            expectedInvalid: 4)
        try run(
            "nonfinite-source-keeps-zero-key-count", [[0, 0, 0], [1, 0, 0], [.nan, 1, 0]],
            scaleX(1, shifts: [1, 2, 3, 4]),
            expectedInvalid: 0, expectedSkinIssues: 1)
        func patch(_ y: Float) -> [SIMD3<Float>] { [[0.001, y, 0.002], [0.002, y, 0.002], [0.001, y, 0.003]] }
        try run(
            "strict-depth-shallow-versus-deep", patch(-0.000049) + patch(-0.000051),
            scaleX(1, shifts: [0, 0.0001, 0.0002, 0.0003]),
            expectedInvalid: 0, minimumWitnesses: 4)
        try run(
            "shared-basis-does-not-snap-neighbor-transform", robust,
            scaleX(1, shifts: [1, 1.25, 1.5, 1.75]) + scaleX(Double(1).nextUp, shifts: [2]),
            expectedInvalid: 0)
        let edge: Float = 0.02
        try run(
            "root-boundary-near-corner-stays-in-exact-path",
            [[edge, -0.0001, 0], [edge, -0.0001, 0.001], [edge, 0, 0]],
            scaleX(1, shifts: [0, 1e-12, 2e-12, 3e-12]), expectedInvalid: 0)
    }

    @Test func sharedTopologyPreparesOnlyTheBindingNotItsPosedResult() throws {
        let points = Array(0..<6)
        let faces: [SIMD3<Int>] = [[0, 1, 2], [3, 4, 5]]
        let part = Constraint.Part(id: "two-fingers", triangles: 0..<2)
        let prepared = try Constraint.Topology(
            pointIndices: points, triangles: faces, materialVertexIDs: points, parts: [part])
        let fixed: [SIMD3<Float>] = [[0, 0, 0], [1, 0, 0], [0, 1, 0]]
        let apart: [SIMD3<Float>] = [[0.2, 0.2, 1], [0.5, 0.2, 1], [0.2, 0.2, 2]]
        let crossing: [SIMD3<Float>] = [[0.2, 0.2, -1], [0.5, 0.2, 1], [0.2, 0.2, 2]]
        let degenerate = Array(repeating: SIMD3<Float>.zero, count: 3)
        for (second, clear) in [(apart, true), (crossing, false), (degenerate, false), (apart, true)] {
            let vertices = fixed + second
            let reused = try Constraint(topology: prepared, keys: []) { _ in vertices }
            let original = try Constraint(pointIndices: points, triangles: faces, materialVertexIDs: points,
                                          parts: [part], keys: []) { _ in vertices }
            let expected = try original.review(values: []).trace
            #expect(expected.clear == clear)
            #expect(try reused.review(values: []).trace == expected)
            #expect(try reused.retaining(.init()).review(values: []).trace == expected)
        }
        let key = try Constraint.Key(surfaceIndex: 0, contactToKey: matrix_identity_double4x4,
                                     originalLocalTriangles: Self.keyMesh)
        #expect(throws: Constraint.Failure.invalidTopology) {
            try Constraint(topology: prepared, keys: [key, key]) { _ in fixed + apart }
        }
        #expect(throws: Constraint.Failure.invalidTopology) {
            try Constraint.Topology(pointIndices: points + [0], triangles: faces,
                                    materialVertexIDs: points + [6], parts: [part])
        }
    }

    @Test func separatedFacesDoNotConsumeThePerPartBudget() throws {
        let review = try PianoSurfaceContactReview(keyTriangles: Self.keyMesh)
        let outside = T([1, 0, 0], [1, 0, 0.002], [1, 0.002, 0])
        let inside = T([0, -0.001, 0], [0.001, -0.001, 0], [0, -0.001, 0.001])
        let invalid = T(.zero, .zero, .zero)
        let original = review.review(
            skinTriangles: [outside, inside, invalid, outside],
            maximumFacetTests: 1, maximumStoredResults: .max)
        let indexed = review.reviewIndexed(
            skinTriangleCount: 4, knownSeparated: 2,
            entries: [(offset: 1, element: inside), (offset: 2, element: invalid)],
            maximumFacetTests: 1)
        #expect(indexed.status == .unresolved)
        #expect(indexed.metrics.reviewedTriangles == 4)
        #expect(indexed.metrics.whollySeparatedTriangles == 2)
        #expect(indexed.metrics.separationFacetTests == original.metrics.separationFacetTests)
        #expect(indexed.metrics.depthBoundFacetTests == original.metrics.depthBoundFacetTests)
        #expect(indexed.issues.map(\.skinTriangleIndex) == [1, 2])
        #expect(indexed.issues.map(\.reason) == [.workLimit, .invalidSkinTriangle])
        #expect(indexed.issues.map(\.reason) == original.issues.map(\.reason))
    }

    @Test func reposingAKeyNeverBypassesGeometryOrTransformValidation() throws {
        let key = try Constraint.Key(surfaceIndex: 18, contactToKey: matrix_identity_double4x4,
                                     originalLocalTriangles: Self.keyMesh)
        var moved = matrix_identity_double4x4
        moved[3].y = 0.007
        let posed = try key.reposed(contactToKey: moved)
        #expect(posed.surfaceIndex == 18 && posed.contactToKey == moved)
        #expect(key.contactToKey == matrix_identity_double4x4)
        var boundary = moved
        boundary[3].w = 1 + 4 * Double.ulpOfOne
        _ = try posed.reposed(contactToKey: boundary)
        for (column, row, value) in [(0, 3, Double.leastNonzeroMagnitude), (1, 1, 0), (3, 2, .nan),
                                     (0, 2, .infinity), (3, 3, boundary[3].w.nextUp)] {
            var invalid = moved
            invalid[column][row] = value
            #expect(throws: Constraint.Failure.invalidKey) { try posed.reposed(contactToKey: invalid) }
        }
    }

    @Test func retainedWitnessesUseTheUnchangedAffineVertexTransform() throws {
        let points: [SIMD3<Float>] = [[0.001, -0.003, 0.002], [0.002, -0.003, 0.002], [0.001, -0.003, 0.003]]
        let keys = try (0..<4).map { index in
            let affine = M(
                [Double(1).nextDown, 0.001, 0, 0], [-0.02, Double(1).nextUp, 0.003, 0],
                [0.002, -0.04, 1, 0], [Double(index) * 0.0003, 0.0007, -0.0004, 1])
            let key = try Constraint.Key(surfaceIndex: index, contactToKey: matrix_identity_double4x4,
                                         originalLocalTriangles: Self.keyMesh)
            return try key.reposed(contactToKey: affine)
        }
        let constraints = try Constraint(
            pointIndices: [0, 1, 2], triangles: [[0, 1, 2]], materialVertexIDs: [0, 1, 2],
            parts: [.init(id: "hand", triangles: 0..<1)], keys: keys
        ) { _ in points }
        let batched = try constraints.review(values: []).trace
        #expect(batched.reviewedKeyFaceCount == 4)
        #expect(batched.keyWitnesses.count == 4)
        for key in keys {
            let original = points.map { p -> V in
                let q = key.contactToKey * SIMD4(SIMD3<Double>(p), 1)
                return [q.x, q.y, q.z]
            }
            let result = key.review.review(skinTriangles: [T(original[0], original[1], original[2])])
            let a = try #require(result.witnesses.first)
            let b = try #require(batched.keyWitnesses.first { $0.surfaceIndex == key.surfaceIndex })
            #expect(a.depthLowerBoundMeters.bitPattern == b.depthLowerBoundMeters.bitPattern)
            #expect(a.depthUpperBoundMeters.bitPattern == b.depthUpperBoundMeters.bitPattern)
            for axis in 0..<3 { #expect(a.pointInKey[axis].bitPattern == b.pointInKey[axis].bitPattern) }
        }
    }
}
