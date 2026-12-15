import Foundation
import CryptoKit
import HappyPianistTestFixtures
import simd
import Testing
@testable import PianoPerformance

private typealias Review = PianoSurfaceContactReview
private typealias ReviewTriangle = PianoContactGeometry.Triangle

@Test
func surfaceReviewProvesWholeTriangleSeparationWithoutVertexOnlyAcceptance() throws {
    let review = try Review(keyTriangles: reviewBox())
    let t = ReviewTriangle([0.005, 0.026, 0], [0.026, 0.005, 0], [0.026, 0.026, 0])
    let result = review.review(skinTriangles: [t])
    #expect(result.status == .clear)
    #expect(result.metrics.whollySeparatedTriangles == 1)
    #expect(result.metrics.reviewedTriangles == 1)
    #expect(result.metrics.originalKeyTriangles == 12)
    #expect(result.metrics.separationFacetTests > 0)
    #expect(result.witnesses.isEmpty)
}

@Test(arguments: [false, true])
func surfaceReviewKeepsTheUncertainDiagonalCornerSeparateFromAProvedGap(_ reversed: Bool) throws {
    let half = 0.015625, gap = 0x1p-35 * 0.015625
    let corner = 1.5 * half
    let key = try Review(keyTriangles: reviewBox(x: -half...half, y: -half...half, z: -half...half))

    // In z=0, x+y=2*half passes through the key corner. AABB still overlaps
    // for the proved exterior case, so the triangle axes must do the work.
    let cases = [corner - gap, corner.nextDown, corner, corner.nextUp, corner + gap]
    for high in cases {
        let a = SIMD3(half / 2, high, 0.0), b = SIMD3(high, half / 2, 0.0), c = SIMD3(high, high, 0.0)
        let triangle = reversed ? ReviewTriangle(c, b, a) : ReviewTriangle(a, b, c)
        let report = key.review(skinTriangles: [triangle], maximumSubdivisionDepth: 0)
        #expect(report.metrics.separationFacetTests > 0)
        #expect(report.witnesses.isEmpty)
        if high == corner + gap {
            #expect(report.status == .clear)
            #expect(report.metrics.whollySeparatedTriangles == 1)
            #expect(report.issues.isEmpty)
        } else {
            #expect(report.status == .unresolved)
            #expect(report.metrics.whollySeparatedTriangles == 0)
            let issue = try #require(report.issues.first)
            #expect(issue.skinTriangleIndex == 0)
            #expect(issue.reason == .ambiguousBoundary)
        }
    }
}

@Test
func surfaceReviewFindsAnEmbeddedFaceWithoutBoundaryCrossings() throws {
    let review = try Review(keyTriangles: reviewBox())
    let result = review.review(skinTriangles: [reviewPatch(y: 0)])
    #expect(result.status == .violation)
    let witness = try #require(result.witnesses.first)
    #expect(witness.depthLowerBoundMeters > 0.009999999)
    #expect(witness.depthUpperBoundMeters < 0.010000001)
    #expect(witness.barycentric.x + witness.barycentric.y + witness.barycentric.z == 1)
    #expect(witness.skinTriangleIndex == 0)
}

@Test
func surfaceReviewFindsBothDirectionsOfEdgeFaceIntersection() throws {
    let box = reviewBox(x: -0.006...0.006, y: 0...0.017, z: -0.05...0.05)
    let review = try Review(keyTriangles: box)
    let triangles = [
        ReviewTriangle([-0.012, 0.015, 0.007], [0.012, 0.015, 0.007], [0, 0.029, 0.027]),
        // Every vertex and every skin edge misses the box; its edges cut the skin-face interior.
        ReviewTriangle([-0.03, -0.035, 0.007], [0.03, -0.035, 0.007], [0, 0.065, 0.007])
    ]
    let search = try PianoContactGeometry.ClosedSurface(triangles: box)
    for triangle in triangles {
        for point in [triangle.a, triangle.b, triangle.c] {
            #expect(try !search.signedDistance(to: point).isInside)
        }
        let result = review.review(skinTriangles: [triangle], maximumSubdivisionDepth: 0)
        #expect(result.status == .violation)
        #expect(try #require(result.witnesses.first).depthLowerBoundMeters > 0.00199)
        #expect(result.metrics.subdividedPatches == 0)
    }
}

@Test
func surfaceReviewDoesNotConfuseAnAuthoredInternalFaceWithUnionExit() throws {
    let first = reviewBox(y: -0.015...0.005)
    let second = reviewBox(y: -0.005...0.015)
    let review = try Review(keyTriangles: first + second)
    let result = review.review(skinTriangles: [reviewPatch(y: -0.007)])
    #expect(result.status == .violation)
    let witness = try #require(result.witnesses.first)
    #expect(witness.depthLowerBoundMeters > 0.021999999)
    #expect(witness.depthUpperBoundMeters < 0.022000001)
}

@Test
func surfaceReviewKeepsTheStrictOriginalMillimeterGate() throws {
    let review = try Review(keyTriangles: reviewBox(y: -0.02...0))
    let shallow = review.review(skinTriangles: [reviewPatch(y: -0.0000499)])
    let deep = review.review(skinTriangles: [reviewPatch(y: -0.0000501)])
    let boundary = review.review(skinTriangles: [reviewPatch(y: -0.00005)], maximumSubdivisionDepth: 0)
    #expect(shallow.status == .clear)
    #expect(shallow.metrics.depthBoundedTriangles == 1)
    #expect(shallow.metrics.whollySeparatedTriangles == 0)
    #expect(deep.status == .violation)
    #expect(boundary.status != .clear)
    #expect(Review.penetrationLimitMillimeters == 0.05)
}

@Test
func surfaceReviewDistinguishesAllowedBoundaryContactFromSeparation() throws {
    let review = try Review(keyTriangles: reviewBox(y: -0.02...0))
    let result = review.review(skinTriangles: [reviewPatch(y: 0)])
    #expect(result.status == .clear)
    #expect(result.metrics.depthBoundedTriangles == 1)
    #expect(result.metrics.whollySeparatedTriangles == 0)
    #expect(result.witnesses.isEmpty)
    #expect(Review.scope == "keyboard-only/single-frame/key-local-positive-Y")
}

@Test
func surfaceReviewDoesNotSkipInternalTriangulationEdges() throws {
    let review = try Review(keyTriangles: reviewBox())
    let alongDiagonal = ReviewTriangle([0.001, 0, 0.001], [0.002, 0, 0.002], [0.001, 0.001, 0.001])
    let result = review.review(skinTriangles: [alongDiagonal], maximumSubdivisionDepth: 0)
    #expect(result.status == .unresolved)
    #expect(result.metrics.unresolvedTriangles == 1)
    #expect(result.witnesses.isEmpty)
}

@Test
func surfaceReviewPreservesMirrorAndOriginalTriangleIdentity() throws {
    func mirror(_ p: SIMD3<Double>) -> SIMD3<Double> { [-p.x, p.y, p.z] }
    let box = reviewBox()
    let left = try Review(keyTriangles: box)
    let right = try Review(keyTriangles: box.map { .init(mirror($0.a), mirror($0.c), mirror($0.b)) })
    let outside = reviewPatch(y: 0.03), inside = reviewPatch(y: -0.003)
    let a = left.review(skinTriangles: [outside, inside])
    let b = right.review(skinTriangles: [outside, inside].map { .init(mirror($0.a), mirror($0.c), mirror($0.b)) })
    #expect(a.status == .violation)
    #expect(b.status == .violation)
    let wa = try #require(a.witnesses.first), wb = try #require(b.witnesses.first)
    #expect(wa.skinTriangleIndex == 1)
    #expect(wb.skinTriangleIndex == 1)
    #expect(abs(wa.depthLowerBoundMeters - wb.depthLowerBoundMeters) < 1e-14)
    #expect(a.metrics.clearTriangles == 1)
    #expect(a.metrics.violatingTriangles == 1)
    #expect(a.metrics.reviewedTriangles == 2)
}

@Test
func surfaceReviewRejectsOpenInwardDegenerateAndNonfiniteKeys() throws {
    let box = reviewBox()
    #expect(throws: PianoContactGeometry.GeometryError.emptySurface) { try Review(keyTriangles: []) }
    #expect(throws: PianoContactGeometry.GeometryError.inconsistentTopology) {
        try Review(keyTriangles: Array(box.dropLast()))
    }
    #expect(throws: Review.InputError.inwardOrAmbiguousComponent) {
        try Review(keyTriangles: box.map { .init($0.a, $0.c, $0.b) })
    }
    #expect(throws: PianoContactGeometry.GeometryError.degenerateTriangle) {
        try Review(keyTriangles: [.init(.zero, [1, 0, 0], [2, 0, 0])])
    }
    #expect(throws: PianoContactGeometry.GeometryError.nonfiniteGeometry) {
        try Review(keyTriangles: [.init([.nan, 0, 0], [1, 0, 0], [0, 0, 1])])
    }
    let invertedOther = reviewBox(x: 0.03...0.05).map { ReviewTriangle($0.a, $0.c, $0.b) }
    let invertedTouching = reviewBox(x: 0.01...0.03, y: 0.01...0.03, z: 0.01...0.03)
        .map { ReviewTriangle($0.a, $0.c, $0.b) }
    #expect(throws: Review.InputError.inwardOrAmbiguousComponent) {
        try Review(keyTriangles: box + invertedTouching)
    }
    #expect(throws: Review.InputError.inwardOrAmbiguousComponent) {
        try Review(keyTriangles: box + invertedOther)
    }
}

@Test
func surfaceReviewNeverAcceptsMissingSkinInvalidValuesOrExhaustedWork() throws {
    let review = try Review(keyTriangles: reviewBox())
    #expect(review.review(skinTriangles: []).status == .unresolved)
    for triangle in [ReviewTriangle(.zero, .zero, .zero),
                     ReviewTriangle([.nan, 0, 0], [1, 0, 0], [0, 0, 1])] {
        let result = review.review(skinTriangles: [triangle])
        #expect(result.status == .unresolved)
        #expect(result.metrics.reviewedTriangles == 1)
        #expect(result.metrics.unresolvedTriangles == 1)
        #expect(result.issues.first?.reason == .invalidSkinTriangle)
    }
    let inside = reviewPatch(y: 0)
    #expect(review.review(skinTriangles: [inside], maximumFacetTests: 0).status == .unresolved)
    #expect(review.review(skinTriangles: [inside], maximumSubdivisionDepth: -1).status == .unresolved)
    let limited = review.review(skinTriangles: [inside], maximumFacetTests: 1)
    #expect(limited.status == .unresolved)
    #expect(limited.issues.first?.reason == .workLimit)
    #expect(limited.metrics.pointFacetTests + limited.metrics.separationFacetTests <= 1)
}

@Test
func surfaceReviewPreservesInvalidAndBudgetResultsOutsideTheKeyBounds() throws {
    let review = try Review(keyTriangles: reviewBox())
    for axis in 0..<3 { for side in [-1.0, 1.0] {
        var offset = SIMD3<Double>.zero
        offset[axis] = side
        let valid = ReviewTriangle(offset, offset + [0.001, 0, 0], offset + [0, 0.001, 0])
        let degenerate = ReviewTriangle(offset, offset, offset)
        for invalid in [degenerate,
                        ReviewTriangle(offset, offset + [1, 1, 1], offset + [2, 2, 2]),
                        ReviewTriangle([.nan, offset.y, offset.z], offset, offset + [0, 0.001, 0])] {
            let result = review.review(skinTriangles: [valid, invalid], maximumFacetTests: 1)
            #expect(result.status == .unresolved)
            #expect(result.metrics.reviewedTriangles == 2)
            #expect(result.metrics.clearTriangles == 1)
            #expect(result.metrics.whollySeparatedTriangles == 1)
            #expect(result.metrics.unresolvedTriangles == 1)
            #expect(result.issues.first?.skinTriangleIndex == 1)
            #expect(result.issues.first?.reason == .invalidSkinTriangle)
        }
        #expect(review.review(skinTriangles: [valid], maximumFacetTests: 0).status == .unresolved)
    }}
    let inside = reviewPatch(y: 0), outside = reviewPatch(y: 1)
    let result = review.review(skinTriangles: [inside, outside], maximumFacetTests: 1)
    #expect(result.status == .unresolved)
    #expect(result.metrics.reviewedTriangles == 2)
    #expect(result.metrics.unresolvedTriangles == 1)
    #expect(result.metrics.whollySeparatedTriangles == 1)
    #expect(result.issues.first?.skinTriangleIndex == 0)
    #expect(result.issues.first?.reason == .workLimit)
}

@Test
func surfaceReviewKeepsFullCountsWhenWitnessExamplesAreLimited() throws {
    let review = try Review(keyTriangles: reviewBox())
    let result = review.review(skinTriangles: Array(repeating: reviewPatch(y: 0), count: 40))
    #expect(result.status == .violation)
    #expect(result.metrics.originalSkinTriangles == 40)
    #expect(result.metrics.reviewedTriangles == 40)
    #expect(result.metrics.violatingTriangles == 40)
    #expect(result.metrics.unresolvedTriangles == 0)
    #expect(result.witnesses.count == 32)
    let mixed = review.review(skinTriangles: [reviewPatch(y: 0), .init(.zero,.zero,.zero), reviewPatch(y: 0.03)])
    #expect(mixed.metrics.reviewedTriangles == 3)
    #expect(mixed.metrics.violatingTriangles == 1)
    #expect(mixed.metrics.unresolvedTriangles == 1)
    #expect(mixed.metrics.clearTriangles == 1)
}

private func reviewPatch(y: Double) -> ReviewTriangle {
    .init([0.001, y, 0.002], [0.002, y, 0.002], [0.001, y, 0.003])
}

private func reviewBox(
    x: ClosedRange<Double> = -0.01...0.01,
    y: ClosedRange<Double> = -0.01...0.01,
    z: ClosedRange<Double> = -0.01...0.01
) -> [ReviewTriangle] {
    let a = SIMD3(x.lowerBound, y.lowerBound, z.lowerBound), b = SIMD3(x.upperBound, y.lowerBound, z.lowerBound)
    let c = SIMD3(x.upperBound, y.lowerBound, z.upperBound), d = SIMD3(x.lowerBound, y.lowerBound, z.upperBound)
    let A = SIMD3(x.lowerBound, y.upperBound, z.lowerBound), B = SIMD3(x.upperBound, y.upperBound, z.lowerBound)
    let C = SIMD3(x.upperBound, y.upperBound, z.upperBound), D = SIMD3(x.lowerBound, y.upperBound, z.upperBound)
    return [.init(a, b, c), .init(a, c, d), .init(A, D, C), .init(A, C, B),
            .init(a, A, B), .init(a, B, b), .init(d, c, C), .init(d, C, D),
            .init(a, d, D), .init(a, D, A), .init(b, B, C), .init(b, C, c)]
}

private typealias DepthReview = PianoSurfaceContactReview
private typealias DepthTriangle = PianoContactGeometry.Triangle
private func depthBox(_ top: Double = 0.01) -> [DepthTriangle] {
    let p: [SIMD3<Double>] = [[-0.01,-0.01,-0.01],[0.01,-0.01,-0.01],[0.01,-0.01,0.01],[-0.01,-0.01,0.01],
                              [-0.01,top,-0.01],[0.01,top,-0.01],[0.01,top,0.01],[-0.01,top,0.01]]
    let triangles = [[0,1,2],[0,2,3],[4,7,6],[4,6,5],[0,4,5],[0,5,1],
                     [3,2,6],[3,6,7],[0,3,7],[0,7,4],[1,5,6],[1,6,2]]
    return triangles.map { .init(p[$0[0]],p[$0[1]],p[$0[2]]) }
}
private func depthShear(_ t: DepthTriangle, mirror: Bool = false, translation: SIMD3<Double> = .zero) -> DepthTriangle {
    func p(_ v: SIMD3<Double>) -> SIMD3<Double> {
        [mirror ? -v.x+translation.x : v.x+translation.x, v.y+0.4*v.x+translation.y, v.z+translation.z]
    }
    return mirror ? .init(p(t.a),p(t.c),p(t.b)) : .init(p(t.a),p(t.b),p(t.c))
}
private func depthPatch(_ d: Double) -> DepthTriangle {
    .init([0.001,0.01-d,0.002],[0.002,0.01-d,0.002],[0.001,0.01-d,0.003])
}

@Test func localUpwardBoundCertifiesInclinedShallowInteriorWithoutExtraSubdivision() throws {
    for mirror in [false,true] {
        for translation: SIMD3<Double> in [.zero,[0.25,-0.5,0.125]] {
            let key = depthBox().map {depthShear($0,mirror:mirror,translation:translation)}
            let reviewer = try DepthReview(keyTriangles:key)
            for depth in [0.0,0.00002,0.0000499] {
                let skin=depthShear(depthPatch(depth),mirror:mirror,translation:translation)
                let result=reviewer.review(skinTriangles:[skin],maximumSubdivisionDepth:0)
                #expect(result.status == .clear)
                #expect(result.metrics.depthBoundedTriangles == 1)
                #expect(result.metrics.subdividedPatches == 0)
                #expect(result.witnesses.isEmpty)
            }
            let deep=reviewer.review(skinTriangles:[depthShear(depthPatch(0.0000501),mirror:mirror,translation:translation)],maximumSubdivisionDepth:0)
            #expect(deep.status == .violation)
        }
    }
}

@Test func localUpwardBoundDoesNotUseOneInternalFacetAsTheExit() throws {
    let first=depthBox()
    let overlapping=depthBox(0.012).map { t in
        let shift=SIMD3<Double>(0,0.001,0)
        return DepthTriangle(t.a+shift,t.b+shift,t.c+shift)
    }
    let key=(first+overlapping).map {depthShear($0)}
    let result=try DepthReview(keyTriangles:key).review(skinTriangles:[depthShear(depthPatch(0.00002))],maximumSubdivisionDepth:0)
    #expect(result.status == .violation)
    #expect(try #require(result.witnesses.first).depthLowerBoundMeters > 0.002)
}

@Test func localUpwardBoundKeepsExhaustionAndStrictDepthBoundaryUnresolved() throws {
    let key=depthBox().map {depthShear($0)}
    let reviewer=try DepthReview(keyTriangles:key)
    let skin=depthShear(depthPatch(0.00002))
    let exhausted=reviewer.review(skinTriangles:[skin],maximumSubdivisionDepth:0,maximumFacetTests:1)
    #expect(exhausted.status == .unresolved)
    #expect(exhausted.issues.first?.reason == .workLimit)
    let flat=try DepthReview(keyTriangles:depthBox(0))
    let boundary=DepthTriangle([0.001,-0.00005,0.002],[0.002,-0.00005,0.002],[0.001,-0.00005,0.003])
    #expect(flat.review(skinTriangles:[boundary],maximumSubdivisionDepth:0).status != .clear)
}

private struct DepthInput: Decodable {
    struct Source: Decodable { let captureSHA256: String; let keySourceSHA256: String; let querySHA256: String }
    struct Key: Decodable { let midi: Int; let triangles: [[[Double]]]; let keyToPiano: [Double] }
    struct Case: Decodable {
        let part: Int; let triangle: Int; let vertices: [Int]; let midi: Int
        let points: [[Double]]; let expectedStatus: String
    }
    let schemaVersion: Int; let source: Source; let keys: [Key]; let cases: [Case]
}
@Test func localUpwardBoundPreservesActualNativeViolationsAndResolvesOnlyProvedShallowFaces() throws {
    let url = HappyPianistTestFixtures.url(named: "R1KeySurfaceDepth.json")
    let data = try Data(contentsOf: url)
    #expect(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == "e1f56e7d26a3a9b82c2674ee990df1c0ed87c6e71c00ee7fee50ef1138e06eac")
    let input = try JSONDecoder().decode(DepthInput.self, from: data)
    #expect(input.schemaVersion == 1)
    #expect(input.source.captureSHA256 == "5aa22d8d4c9fe4444739da0457583fd2a67165a06a650e81b9ef97fb328e90c5")
    #expect(input.source.keySourceSHA256 == "a7803dc5f5d01f9f5e1320ac83fe9fe1bafa06f20d6a5457c987043a91762d91")
    #expect(input.source.querySHA256 == "872675929162c6d822086745e6642d6bb83ddc37c325e75f47ee577e7f268216")
    #expect(input.keys.map(\.midi) == [58, 60, 63, 70])
    #expect(input.cases.count == 14)
    func v(_ a: [Double]) -> SIMD3<Double> { [a[0], a[1], a[2]] }
    var clear = 0, violating = 0, unresolved = 0
    for q in input.cases {
        let k = try #require(input.keys.first { $0.midi == q.midi })
        // Every needed key keeps its entire closed authored body, not only a selected exit facet.
        let review = try DepthReview(keyTriangles: k.triangles.map { .init(v($0[0]), v($0[1]), v($0[2])) })
        let m = k.keyToPiano
        let matrix = simd_double4x4(columns: (.init(m[0],m[1],m[2],m[3]), .init(m[4],m[5],m[6],m[7]),
                                             .init(m[8],m[9],m[10],m[11]), .init(m[12],m[13],m[14],m[15])))
        let inv = simd_inverse(matrix)
        let points = q.points.map { p -> SIMD3<Double> in
            let a = inv * SIMD4(v(p), 1); return [a.x / a.w, a.y / a.w, a.z / a.w]
        }
        let result = review.review(skinTriangles: [.init(points[0], points[1], points[2])])
        if result.status == .clear { clear += 1 }
        else if result.status == .violation { violating += 1 }
        else { unresolved += 1 }
        #expect(result.status.rawValue == q.expectedStatus)
        #expect(result.metrics.originalSkinTriangles == 1)
    }
    #expect(clear == 11)
    #expect(violating == 3)
    #expect(unresolved == 0)
}

@Test func localUpwardBoundCannotClearWhenItsOwnFacetBudgetIsExhausted() throws {
    let review=try DepthReview(keyTriangles:depthBox().map{depthShear($0)})
    let triangle=depthShear(depthPatch(0.00002))
    let full=review.review(skinTriangles:[triangle],maximumSubdivisionDepth:0)
    #expect(full.status == .clear)
    #expect(full.metrics.depthBoundFacetTests >= 2)
    let beforeBound=full.metrics.pointFacetTests+full.metrics.separationFacetTests
    let limited=review.review(skinTriangles:[triangle],maximumSubdivisionDepth:0,maximumFacetTests:beforeBound+1)
    #expect(limited.metrics.pointFacetTests+limited.metrics.separationFacetTests == beforeBound)
    #expect(limited.metrics.depthBoundFacetTests == 1)
    #expect(limited.metrics.pointFacetTests+limited.metrics.separationFacetTests+limited.metrics.depthBoundFacetTests == beforeBound+1)
    #expect(limited.status == .unresolved)
    #expect(limited.issues.first?.reason == .workLimit)
}
