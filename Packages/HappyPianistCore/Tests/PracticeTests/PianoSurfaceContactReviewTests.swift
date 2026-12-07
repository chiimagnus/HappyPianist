import simd
import Testing
@testable import Practice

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
