import Testing
import simd

@testable import PianoPerformance

private typealias H = PianoHandSurfaceConstraints
private typealias F = SIMD3<Float>

@Suite struct PianoHandSurfaceReviewLaneTests {
    private let left: [F] = [[0, 0, 0], [1, 0, 0], [0, 1, 0]]
    private let crossing: [F] = [[0.2, 0.2, -1], [0.2, 0.2, 1], [0.2, 0.8, 0.5]]
    private var shifted: [F] { crossing.map { $0 + F(4, 0, 0) } }
    private let pair: [SIMD3<Int>] = [[0, 1, 2], [3, 4, 5]]

    private func preparation(
        _ triangles: [SIMD3<Int>], reference: [F], split: Int,
        ids: [Int]? = nil
    ) throws -> H.Topology {
        try .init(
            pointIndices: Array(reference.indices), triangles: triangles,
            materialVertexIDs: ids ?? Array(reference.indices),
            parts: [
                .init(id: "first", triangles: 0..<split), .init(id: "second", triangles: split..<triangles.count),
            ],
            referenceVertices: reference)
    }

    private func compare(
        _ plan: H.Topology, _ vertices: [F], lane: inout H.ReviewLane,
        keys: [H.Key] = [], previous: H.Snapshot? = nil
    ) throws -> H.Snapshot {
        let review = try H(topology: plan, keys: keys) { _ in vertices }
        let original = try review.review(values: [], previous: previous)
        let cached = try review.review(values: [], previous: previous, lane: &lane)
        #expect(original.trace == cached.trace, "all trace fields, order and witnesses")
        return cached
    }

    private func cubeMesh() -> [PianoContactGeometry.Triangle] {
        let x = 0.02
        let y = -0.02
        let z = 0.02
        let p: [SIMD3<Double>] = [
            [-x, y, -z], [x, y, -z], [x, y, z], [-x, y, z], [-x, 0, -z], [x, 0, -z], [x, 0, z], [-x, 0, z],
        ]
        let f = [
            [0, 1, 2], [0, 2, 3], [4, 7, 6], [4, 6, 5], [0, 4, 5], [0, 5, 1],
            [3, 2, 6], [3, 6, 7], [0, 3, 7], [0, 7, 4], [1, 5, 6], [1, 6, 2],
        ]
        return f.map { .init(p[$0[0]], p[$0[1]], p[$0[2]]) }
    }

    private func cube() throws -> H.Key {
        try .init(surfaceIndex: 0, contactToKey: matrix_identity_double4x4,
                  originalLocalTriangles: cubeMesh())
    }

    @Test func separatedAndKeyBody() throws {
        let posed = [[0.001, -0.01, 0.001], [0.004, -0.01, 0.001], [0.001, -0.01, 0.004]] as [F]
        let v = posed + shifted
        let moved = posed + shifted.map { $0 + F(0.004, 0, 0) }
        let topology = try preparation(pair, reference: v, split: 1)
        var lane = H.ReviewLane()
        let key = try cube()
        let clear = try compare(topology, v, lane: &lane)
        #expect(clear.trace.keyWitnesses.isEmpty)
        let original = try compare(topology, v, lane: &lane, keys: [key])
        #expect(
            !original.trace.keyWitnesses.isEmpty && original.trace.reviewedKeyFaceCount == 2, "true key witness")
        let next = try compare(topology, moved, lane: &lane, keys: [key], previous: original)
        #expect(next.trace.materialStepViolations.count == 3, "previous-snapshot step diagnostics")
        _ = try compare(topology, moved, lane: &lane, keys: [key])
        let skin = try PianoSkinSurfaceReview(
            triangles: pair, materialVertexIDs: Array(v.indices), referenceVertices: v)
        let plan = try #require(try skin.disjointParts(triangleSplit: 1, referenceVertices: v))
        var local = PianoSkinSurfaceReview.DisjointParts.Lane()
        let separated = plan.evidence(vertices: v, lane: &local)
        #expect(separated != nil)
        let movedEvidence = plan.evidence(vertices: moved, lane: &local)
        #expect(movedEvidence != nil)
    }

    @Test func crossingsAndTouchingUseWhole() throws {
        let v = left + shifted
        let overlap = left + crossing
        let face = try preparation(pair, reference: v, split: 1)
        var lane = H.ReviewLane()
        _ = try compare(face, v, lane: &lane)
        let crossing = try compare(face, overlap, lane: &lane)
        #expect(
            crossing.trace.pairs.count == 1 && crossing.trace.pairs[0].kind == "crossing",
            "real cross-hand crossing")
        #expect(
            crossing.trace.pairs[0].pair.first == 0 && crossing.trace.pairs[0].pair.second == 1,
            "global pair identity")
        let touching = left + [[1, 0, 0], [1, 0, 1], [1, 1, 0]]
        _ = try compare(face, touching, lane: &lane)
        let r = try PianoSkinSurfaceReview(
            triangles: pair, materialVertexIDs: Array(v.indices), referenceVertices: v)
        let plan = try #require(try r.disjointParts(triangleSplit: 1, referenceVertices: v))
        var local = PianoSkinSurfaceReview.DisjointParts.Lane()
        let closed = plan.evidence(vertices: touching, lane: &local)
        #expect(closed == nil)
        var apart = touching
        for i in 3...5 { apart[i].x = Float(1).nextUp }
        let open = plan.evidence(vertices: apart, lane: &local)
        #expect(open != nil)
        _ = try compare(face, v, lane: &lane)
    }

    @Test func laneCannotFollowAnotherTopologyByPositions() throws {
        let triangleAway = left.map { $0 + F(-3, 0, 0) }
        let v = left + crossing + triangleAway + shifted
        let facesA: [SIMD3<Int>] = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [9, 10, 11]]
        let facesB = [facesA[0], facesA[2], facesA[1], facesA[3]]
        let a = try preparation(facesA, reference: v, split: 3)
        let b = try preparation(facesB, reference: v, split: 3)
        var lane = H.ReviewLane()
        let from = try compare(a, v, lane: &lane)
        let to = try compare(b, v, lane: &lane)
        #expect(
            from.trace.pairs.first?.pair.second == 1 && to.trace.pairs.first?.pair.second == 2,
            "identical positions, different actual witness topology")
    }

    @Test func seamsAndUnresolvedKeepOriginalEvidence() throws {
        let v = left + shifted
        let ids = [0, 1, 2, 0, 4, 5]
        let shared = try preparation(pair, reference: v, split: 1, ids: ids)
        var lane = H.ReviewLane()
        let a = try compare(shared, v, lane: &lane)
        #expect(
            a.trace.issues.map(\.reason) == ["materialPositionMismatch"],
            "cross-part repeated material is not split")
        let skin = try PianoSkinSurfaceReview(triangles: pair, materialVertexIDs: ids, referenceVertices: v)
        let refused = try skin.disjointParts(triangleSplit: 1, referenceVertices: v)
        #expect(refused == nil, "no split proof for shared materials")

        let seamPoints = left + [F(1, 0, 0), F(0, 0, 0), F(0, -1, 0)] + shifted
        let seamFaces: [SIMD3<Int>] = [[0, 1, 2], [3, 4, 5], [6, 7, 8]]
        let seamIDs = [0, 1, 2, 1, 0, 3, 4, 5, 6]
        let seam = try preparation(seamFaces, reference: seamPoints, split: 2, ids: seamIDs)
        let closedSeam = try compare(seam, seamPoints, lane: &lane)
        #expect(closedSeam.trace.skinStatus == "clear" && closedSeam.trace.pairs.isEmpty, "matching material seam")
        var cracked = seamPoints
        cracked[3].x = 1.01
        let mismatch = try compare(seam, cracked, lane: &lane)
        #expect(
            mismatch.trace.issues.first?.reason == "materialPositionMismatch"
                && mismatch.trace.issues.first?.vertex == 3, "changed local material seam retains original vertex")

        let aabb = try preparation(pair, reference: v, split: 1)
        _ = try compare(aabb, v, lane: &lane)
        var nonfinite = v
        nonfinite[4] = [.nan, 0, 0]
        var degenerate = v
        degenerate[2] = degenerate[1]
        for (bad, kind) in [
            (nonfinite, "nonfiniteVertex"), (degenerate, "degenerateTriangle"),
            (Array(v.dropLast()), "vertexCountMismatch"),
        ] {
            let s = try compare(aabb, bad, lane: &lane)
            #expect(s.trace.issues.map(\.reason) == [kind])
        }

        var twoFaults = nonfinite
        twoFaults[2] = twoFaults[1]
        let both = try compare(aabb, twoFaults, lane: &lane)
        #expect(both.trace.issues.first?.reason == "nonfiniteVertex")
        #expect(both.trace.issues.first?.vertex == 4)

        let n = Float(sign: .plus, exponent: 60, significand: 1)
        let wide: [F] = [[0, 0, 0], [n, 1, 1], [1, n, 1], [1, 1, n], [-2, 0, 0], [-2, 1, 0], [-2, 0, 1]]
        let widePlan = try preparation([[0, 1, 2], [0, 1, 3], [4, 5, 6]], reference: wide, split: 2)
        let unresolved = try compare(widePlan, wide, lane: &lane)
        #expect(unresolved.trace.issues.map(\.reason) == ["exactArithmeticCapacity"], "legacy exact capacity")
        #expect(
            unresolved.trace.issues.first?.triangle == 0 && unresolved.trace.issues.first?.secondTriangle == 1,
            "legacy issue identity and order")
    }
}

// The existing geometric witness already identifies its original exit facet
// and material. The trace carries both without changing its verdict.
extension PianoHandSurfaceReviewLaneTests {
    @Test func keyWitnessPreservesOriginalCapExitAndBarycentric() throws {
        let wide: [F] = [[-0.06,-0.01,0.004], [0.05,-0.01,0.004], [0.04,-0.01,0.018]]
        let posed = wide + shifted
        let topology = try preparation(pair, reference: posed, split: 1)
        var lane = H.ReviewLane()
        let result = try compare(topology, posed, lane: &lane, keys: [try cube()])
        #expect(!result.trace.clear)
        #expect(result.trace.pairs.isEmpty)
        let witness = try #require(result.trace.keyWitnesses.first)
        #expect(witness.triangle == 0 && witness.part == 0 && witness.surfaceIndex == 0)
        #expect(witness.exitTriangleIndex == 2 || witness.exitTriangleIndex == 3)
        let bary = witness.barycentric
        #expect(bary.x > 0 && bary.y > 0 && bary.z == 0 && bary.x + bary.y == 1)
        let interp = SIMD3<Double>(wide[0])*bary.x + SIMD3<Double>(wide[1])*bary.y + SIMD3<Double>(wide[2])*bary.z
        #expect(interp == witness.pointInKey)
        #expect(!witness.support.vertices.isEmpty && witness.support.vertices.count == witness.support.weights.count)
    }

    @Test func typedWitnessDistinguishesSideBottomAndUnknownFacet() throws {
        typealias T = PianoContactGeometry.Triangle
        let cube = cubeMesh()
        let lower = cube.map { face in
            // Rotate the same authored body; its source bottom (facets 0–1) is now highest.
            func flip(_ p: SIMD3<Double>) -> SIMD3<Double> { [p.x, -p.y - 0.01, -p.z] }
            return T(flip(face.a), flip(face.b), flip(face.c))
        }
        let side = cube.map { face in
            // Rotate the same authored body; its source side (facets 4–5) is now highest.
            func turn(_ p: SIMD3<Double>) -> SIMD3<Double> { [p.x, -p.z, p.y + 0.01] }
            return T(turn(face.a), turn(face.b), turn(face.c))
        }
        // Two distinct closed outward components whose exits have exactly equal heights.
        let tied = cube + cube.map { face in
            func wider(_ p: SIMD3<Double>) -> SIMD3<Double> { [1.2*p.x, 1.3*p.y, 1.4*p.z] }
            return T(wider(face.a), wider(face.b), wider(face.c))
        }
        let x: [F] = [[0.001,-0.005,0.002],[0.004,-0.004,0.002],[0.001,-0.004,0.004]]
        let posed = x + shifted
        let topology = try preparation(pair, reference: posed, split: 1)
        var lane = H.ReviewLane()
        for (mesh,expected) in [(lower, Set([0,1])),(side, Set([4,5])),(tied, Set<Int>())] {
            let key = try H.Key(surfaceIndex: 0, contactToKey: matrix_identity_double4x4, originalLocalTriangles: mesh)
            let result = try compare(topology, posed, lane: &lane, keys: [key])
            let actual = try #require(result.trace.keyWitnesses.first)
            let direct = try #require(try PianoSurfaceContactReview(keyTriangles: mesh).review(
                skinTriangles: [T(SIMD3<Double>(x[0]), SIMD3<Double>(x[1]), SIMD3<Double>(x[2]))]).witnesses.first)
            #expect(!result.trace.clear)
            #expect(actual.barycentric == direct.barycentric)
            #expect(actual.pointInKey == direct.pointInKey)
            #expect(actual.exitTriangleIndex == direct.exitTriangleIndex)
            if expected.isEmpty {
                #expect(actual.exitTriangleIndex == nil)
            } else {
                #expect(actual.exitTriangleIndex.map(expected.contains) == true)
            }
        }
    }
}
