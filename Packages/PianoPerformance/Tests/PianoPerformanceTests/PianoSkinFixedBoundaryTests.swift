import Testing
import simd
@testable import PianoPerformance

struct PianoSkinFixedBoundaryTests {
    typealias V = SIMD3<Float>
    typealias Surface = PianoSkinSurfaceReview

    @Test func indexedScanMatchesEveryUnfilteredExactPair() throws {
        let rail: [[V]] = [
            [[0, 0, 0], [2, 0, 0], [0, 2, 0]],
            [[2, 0, 0], [2, 2, 0], [0, 2, 0]],
            [[4, 0, 0], [6, 0, 0], [4, 2, 0]],
        ] + (0..<24).map { i in
            let x = Float(8 + i * 3)
            return [[x, 0, 0], [x + 2, 0, 0], [x, 2, 0]]
        }
        let moving: [[V]] = [
            [[0.25, 0.25, -1], [0.75, 0.25, 1], [0.25, 0.75, 1]],
            [[2, 2, 0], [3, 2, 1], [2, 3, 1]],
            [[0.25, 0.25, 0], [0.75, 0.25, 0], [0.25, 0.75, 0]],
            [[5.5, 1.5, -1], [6.5, 1.5, 1], [5.5, 2.5, 1]],
            [[-20, 0, -1], [-19, 0, 1], [-20, 1, 1]],
        ]
        let pair = try Surface(triangles: [[0, 1, 2], [3, 4, 5]], materialVertexIDs: Array(0..<6))
        func verify(_ convert: (V) -> V) throws {
            let fixed = rail.map { $0.map(convert) }, mobile = moving.map { $0.map(convert) }
            let indices = mobile.indices.map { SIMD3($0 * 3, $0 * 3 + 1, $0 * 3 + 2) }
            let boundary = try Surface.FixedBoundary(facets: fixed)
            let actual = try boundary.review(vertices: mobile.flatMap { $0 }, triangles: indices)
            var expected: [Surface.Intersection] = []
            for i in mobile.indices {
                for j in fixed.indices {
                    let oracle = pair.review(vertices: mobile[i] + fixed[j])
                    #expect(oracle.issues.isEmpty)
                    expected += oracle.intersections.map { .init(firstTriangleIndex: i, secondTriangleIndex: j, kind: $0.kind) }
                }
            }
            #expect(actual.intersections == expected)
            #expect(actual.issues.isEmpty)
            #expect(actual.status == .violation)
            #expect(Set(actual.intersections.map(\.kind)) == [.crossing, .boundaryContact, .coplanarOverlap])
            #expect(actual.testedPairs < mobile.count * fixed.count)
        }
        try verify { $0 }
        try verify { p in [2 * p.z + 8, -2 * p.y + 4, 2 * p.x - 3] }
    }

    @Test func handlesSeparatedAndUnresolvedInputsWithoutClaimingAnIntersection() throws {
        let rail = try Surface.FixedBoundary(facets: [[[0, 0, 0], [2, 0, 0], [0, 2, 0]]])
        let t = [SIMD3(0, 1, 2)]
        let far = try rail.review(vertices: [[0, 0, 4], [2, 0, 4], [0, 2, 4]], triangles: t)
        #expect(far.status == .clear)
        #expect(far.testedPairs == 0)
        #expect(throws: Surface.InputError.invalidTriangleIndex) {
            try rail.review(vertices: [[0, 0, 4], [2, 0, 4], [0, 2, 4]], triangles: [[0, 1, 3]])
        }
        let invalid = try rail.review(vertices: [[0, 0, 0], [1, 0, 0], [2, 0, 0]], triangles: t)
        #expect(invalid.status == .unresolved)
        #expect(invalid.issues.map(\.reason) == [.degenerateTriangle])
        let bad = try rail.review(vertices: [[0, 0, .infinity], [1, 0, 0], [0, 2, 0]], triangles: t)
        #expect(bad.status == .unresolved)
        #expect(bad.issues.map(\.reason) == [.nonfiniteVertex])
        #expect(throws: Surface.FixedBoundary.Failure.self) {
            try Surface.FixedBoundary(facets: [[[0, 0, 0], [1, 0, 0], [2, 0, 0]]])
        }
    }
}
