import simd
import Testing
@testable import PianoPerformance

private typealias Geometry = PianoContactGeometry
private typealias Triangle = Geometry.Triangle

@Test
func closedContactSurfaceKeepsSearchGradientsOutsideBeforeCollision() throws {
    let surface = try Geometry.ClosedSurface(triangles: contactBox())
    for point in [SIMD3(1.02, 0.13, 0.27), SIMD3(0.8, 0.13, 0.27),
                  SIMD3(1.2, 1.3, 0.27), SIMD3(1.2, 1.3, 1.4)] {
        let result = try surface.signedDistance(to: point)
        #expect(abs(simd_length(result.gradient) - 1) < 1e-12)
        #expect(abs(simd_length(result.faceNormal) - 1) < 1e-12)
        for axis in 0..<3 {
            var plus = point, minus = point
            plus[axis] += 1e-7
            minus[axis] -= 1e-7
            let slope = try (surface.signedDistance(to: plus).signedDistanceMeters
                             - surface.signedDistance(to: minus).signedDistanceMeters) / 2e-7
            #expect(abs(slope - result.gradient[axis]) < 1e-8)
        }
    }
    let outside = try surface.signedDistance(to: [1.02, 0.13, 0.27])
    #expect(abs(outside.signedDistanceMeters - 0.02) < 1e-14)
    #expect(simd_length(outside.gradient - [1, 0, 0]) < 1e-12)
    #expect(!outside.isInside)
    let inside = try surface.signedDistance(to: [0.8, 0.13, 0.27])
    #expect(abs(inside.signedDistanceMeters + 0.2) < 1e-14)
    #expect(simd_length(inside.gradient - [1, 0, 0]) < 1e-12)
    #expect(inside.isInside)
}

@Test
func closedContactSurfaceHandlesFacesEdgesVerticesAndBothWindingDirections() throws {
    let triangles = contactBox()
    for source in [triangles, triangles.map { .init($0.a, $0.c, $0.b) }] {
        let surface = try Geometry.ClosedSurface(triangles: source)
        for point: SIMD3<Double> in [[1, 0, 0], [1, 1, 0], [1, 1, 1]] {
            let result = try surface.signedDistance(to: point)
            #expect(result.signedDistanceMeters == 0)
            #expect(result.closestPoint == point)
            #expect(simd_length(result.gradient) == 1)
        }
        #expect(try surface.signedDistance(to: .zero).isInside)
        #expect(try !surface.signedDistance(to: [1.001, 0, 0]).isInside)
    }
}

@Test(arguments: [false, true])
func closedContactSurfaceKeepsAuthoredProjectionAcrossSignedZeroSeams(_ reverse: Bool) throws {
    let splitCorners = contactBox().enumerated().map { index, facet in
        func authored(_ point: SIMD3<Double>) -> SIMD3<Double> {
            let translated = point + 1
            return index.isMultiple(of: 2) ? translated
                : translated.replacing(with: -0.0, where: translated .== 0)
        }
        return Triangle(authored(facet.a), authored(facet.b), authored(facet.c))
    }
    let surface = try Geometry.ClosedSurface(triangles: reverse ? splitCorners.reversed() : splitCorners)
    let x = SIMD3(1.0, 0.0, 0.0), y = SIMD3(0.0, 1.0, 0.0)
    let cases: [(query: SIMD3<Double>, point: SIMD3<Double>, distance: Double, facet: Int, normal: SIMD3<Double>)] = [
        ([1.5, 2.25, 0.25], [1.5, 2, 0.25], 0.25, reverse ? 8 : 3, y),
        ([2.25, 2.25, 1.25], [2, 2, 1.25], 0.125.squareRoot(), reverse ? 1 : 3, reverse ? x : y),
        ([2.25, 2.25, 2.25], [2, 2, 2], 0.1875.squareRoot(), reverse ? 0 : 2, reverse ? x : y),
        ([2, 2, 1.25], [2, 2, 1.25], 0, reverse ? 1 : 3, reverse ? x : y),
        ([0.125, 0.25, 0.375], [0, 0.25, 0.375], -0.125, reverse ? 3 : 8, [-1, 0, 0]),
        ([-0.0, -0.0, -0.0], reverse ? [-0.0, -0.0, -0.0] : .zero,
         0, reverse ? 2 : 0, reverse ? [-1, 0, 0] : [0, -1, 0]),
    ]
    func bits(_ v: SIMD3<Double>) -> SIMD3<UInt64> { [v.x.bitPattern, v.y.bitPattern, v.z.bitPattern] }
    for item in cases {
        let result = try surface.signedDistance(to: item.query)
        let gradient = item.distance == 0 ? item.normal : (item.query - item.point) * (1 / item.distance)
        #expect(result.signedDistanceMeters.bitPattern == item.distance.bitPattern)
        #expect(bits(result.closestPoint) == bits(item.point))
        #expect(bits(result.gradient) == bits(gradient))
        #expect(bits(result.faceNormal) == bits(item.normal))
        #expect(result.triangleIndex == item.facet)
        #expect(result.isInside == (item.distance < 0))
    }
}

@Test
func closedContactSurfaceKeepsFacetsOfComponentsThatOnlyShareAPosition() throws {
    // Only the corner coincides; none of the authored edges or faces do.
    let second = contactBox().map { Triangle($0.a + 2, $0.b + 2, $0.c + 2) }
    let surface = try Geometry.ClosedSurface(triangles: contactBox() + second)
    let corner = try surface.signedDistance(to: [1, 1, 1])
    #expect(corner.signedDistanceMeters == 0)
    #expect(corner.triangleIndex == 2)
    let insideSecond = try surface.signedDistance(to: [1.125, 1.375, 1.5])
    #expect(insideSecond.signedDistanceMeters == -0.125)
    #expect(insideSecond.closestPoint == [1, 1.375, 1.5])
    #expect(insideSecond.triangleIndex == 20)
    #expect(insideSecond.isInside)
    let outsideBoth = try surface.signedDistance(to: [0.75, 1.125, 1.5])
    #expect(outsideBoth.signedDistanceMeters == 0.25)
    #expect(outsideBoth.closestPoint == [1, 1.125, 1.5])
    #expect(outsideBoth.triangleIndex == 20)
    #expect(!outsideBoth.isInside)
}

@Test(arguments: [1e-6, 1.0, 1e6])
func contactGeometryPreservesMetresAcrossScaleMirrorRotationAndTranslation(_ scale: Double) throws {
    let rotation = simd_quatd(angle: 0.37, axis: simd_normalize(SIMD3(1, 2, 3)))
    let translation = SIMD3(3.0, -2.0, 7.0) * scale
    func transform(_ p: SIMD3<Double>) -> SIMD3<Double> {
        rotation.act(SIMD3(-p.x, p.y, p.z) * scale) + translation
    }
    let surface = try Geometry.ClosedSurface(triangles: contactBox().map {
        .init(transform($0.a), transform($0.c), transform($0.b))
    })
    let result = try surface.signedDistance(to: transform([1.2, 0.1, 0.3]))
    #expect(abs(result.signedDistanceMeters / scale - 0.2) < 1e-12)
    #expect(simd_length(result.gradient - rotation.act([-1, 0, 0])) < 1e-12)
    #expect(simd_length(result.closestPoint - transform([1, 0.1, 0.3])) / scale < 1e-12)
}

@Test
func overlappingClosedPartsAreSearchDistanceToAuthoredFacetsNotUnionPenetration() throws {
    let second = contactBox().map { Triangle($0.a + [1.5, 0, 0], $0.b + [1.5, 0, 0], $0.c + [1.5, 0, 0]) }
    let surface = try Geometry.ClosedSurface(triangles: contactBox() + second)
    let result = try surface.signedDistance(to: [0.6, 0.1, 0.2])
    #expect(result.isInside)
    #expect(abs(result.signedDistanceMeters + 0.1) < 1e-14)
    #expect(result.closestPoint.x == 0.5)
    // The actual union extends to x=-1 and x=2.5. Its interior face at x=0.5 is not an exit.
    #expect(result.gradient.x == -1)

    // This search sign is winding, not a Boolean union of crossing components.
    let opposite = try Geometry.ClosedSurface(triangles: contactBox() + second.map { .init($0.a, $0.c, $0.b) })
    let cancelled = try opposite.signedDistance(to: [0.75, 0.125, 0.25])
    #expect(!cancelled.isInside)
    #expect(cancelled.signedDistanceMeters == 0.25)
    #expect(cancelled.closestPoint == [1, 0.125, 0.25])
    #expect(cancelled.triangleIndex == 11)
}


@Test
func closedSurfaceBoundsIncludeAllAuthoredComponentsUnderAffineTransforms() throws {
    let second = contactBox().map { Triangle($0.a + [4, 0, 0], $0.b + [4, 0, 0], $0.c + [4, 0, 0]) }
    let transforms = [matrix_identity_double4x4,
        simd_double4x4([2, 0.6, 0, 0], [0.2, 3, 0.1, 0], [0, -0.4, 0.5, 0], [0.03, 0.7, -0.02, 1]),
        simd_double4x4([-2, 0.6, 0, 0], [0.2, 3, 0.1, 0], [0, -0.4, 0.5, 0], [0.03, 0.7, -0.02, 1])]
    for transform in transforms {
        func mapped(_ point: SIMD3<Double>) -> SIMD3<Double> {
            let p = transform * SIMD4(point, 1)
            return [p.x, p.y, p.z]
        }
        let source = (contactBox() + second).map { Triangle(mapped($0.a), mapped($0.b), mapped($0.c)) }
        let surface = try Geometry.ClosedSurface(triangles: source)
        let center = mapped([2, 0, 0])
        let extent = SIMD3<Double>(3, 1, 1)
        let radius = SIMD3(
            simd_dot(simd_abs(SIMD3(transform[0].x, transform[1].x, transform[2].x)), extent),
            simd_dot(simd_abs(SIMD3(transform[0].y, transform[1].y, transform[2].y)), extent),
            simd_dot(simd_abs(SIMD3(transform[0].z, transform[1].z, transform[2].z)), extent))
        #expect(simd_distance(surface.minimum, center - radius) < 1e-14)
        #expect(simd_distance(surface.maximum, center + radius) < 1e-14)
        #expect(try surface.signedDistance(to: mapped([0, 0, 0])).isInside)
        #expect(try surface.signedDistance(to: mapped([4, 0, 0])).isInside)
        #expect(try !surface.signedDistance(to: mapped([2, 0, 0])).isInside)
    }
}

@Test
func closedSurfaceFindsTheMeasuredFiniteKeyFrontFacetOutsideACapSubset() throws {
    // Original key 58 facet 185 and material 24820 in key-local metres; a widened back closes only this control.
    // The archived actual-asset query separately validates the complete 376 original key triangles.
    let a = SIMD3(0.005063436925411224, 0.031699955463409424, 0.4000000059604645)
    let b = SIMD3(-0.005815103650093079, 0.015299975872039795, 0.4000000059604645)
    let c = SIMD3(0.005815103650093079, 0.015299975872039795, 0.4000000059604645)
    let center = (a + b + c) / 3
    let A = center + 10 * (a - center) + SIMD3(0, 0, -0.02)
    let B = center + 10 * (b - center) + SIMD3(0, 0, -0.02)
    let C = center + 10 * (c - center) + SIMD3(0, 0, -0.02)
    let surface = try Geometry.ClosedSurface(triangles: [
        .init(a, b, c), .init(A, C, B), .init(a, A, B), .init(a, B, b),
        .init(b, B, C), .init(b, C, c), .init(c, C, A), .init(c, A, a)
    ])
    let point = SIMD3(0.005509414107168542, 0.01896596645163906, 0.39983795541870437)
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -0.005...0.005, z: 0.306...0.4, y: 0.032))
    #expect(try !cap.projectedMargin(at: point).projectionInside)
    for offset in [0.0, 0.0003] {
        let query = point + SIMD3(0, 0, offset)
        let result = try surface.signedDistance(to: query)
        #expect(result.triangleIndex == 0)
        #expect(result.isInside == (offset == 0))
        #expect(abs(result.signedDistanceMeters - (query.z - a.z)) < 1e-14)
        #expect(simd_distance(result.gradient, [0, 0, 1]) < 1e-11)
        for axis in 0..<3 {
            var plus = query, minus = query
            plus[axis] += 1e-6
            minus[axis] -= 1e-6
            let slope = try (surface.signedDistance(to: plus).signedDistanceMeters
                - surface.signedDistance(to: minus).signedDistanceMeters) / 2e-6
            #expect(abs(slope - result.gradient[axis]) < 1e-9)
        }
    }
}

@Test
func keyCapProjectionIgnoresInternalTriangulationAndQueryHeight() throws {
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -1...1))
    for point: SIMD3<Double> in [[0, 0, 0], [0, 100, 0], [0, -100, 0], [-0.4, 0, -0.4]] {
        let result = try cap.projectedMargin(at: point)
        #expect(result.projectionInside)
        #expect(abs(result.signedMarginMeters - (1 - abs(point.x))) < 1e-14)
        #expect(result.gradient.y == 0)
    }
    for point: SIMD3<Double> in [[-1, 2, 0], [1, 2, 1]] {
        let result = try cap.projectedMargin(at: point)
        #expect(result.projectionInside)
        #expect(result.signedMarginMeters == 0)
        #expect(simd_length(result.gradient) == 1)
    }
}

@Test
func keyCapClosestContactUsesFiniteFacesEdgesAndCorners() throws {
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -1...1))
    let cases: [(query: SIMD3<Double>, support: SIMD3<Double>, distance: Double, gap: Double)] = [
        ([0.25, 0.4, -0.5], [0.25, 0, -0.5], 0.4, 0.4),
        ([0.25, -0.3, -0.5], [0.25, 0, -0.5], 0.3, -0.3),
        ([1.5, 0.4, 0.25], [1, 0, 0.25], 0.41.squareRoot(), 0.4),
        ([1.5, -0.4, 1.5], [1, 0, 1], 0.66.squareRoot(), -0.4),
        ([1.25, 0, 0], [1, 0, 0], 0.25, 0),
        ([0.25, 0, -0.5], [0.25, 0, -0.5], 0, 0),
        ([1, 0, 1], [1, 0, 1], 0, 0)
    ]
    for item in cases {
        let result = try cap.closestContact(to: item.query)
        #expect(simd_length(result.point - item.support) < 1e-14)
        #expect(result.geometricNormal == [0, 1, 0])
        #expect(abs(result.distanceMeters - item.distance) < 1e-14)
        #expect(abs(result.signedNormalGapMeters - item.gap) < 1e-14)
    }
    // A zero normal gap outside the outline is not contact with the finite cap.
    #expect(try !cap.projectedMargin(at: [1.25, 0, 0]).projectionInside)
}

@Test
func keyCapClosestContactFollowsTheActualSlopingSurface() throws {
    let rotation = simd_quatd(angle: 0.31, axis: [1, 0, 0])
    let translation = SIMD3(0.2, 0.74, -0.1)
    func transform(_ point: SIMD3<Double>) -> SIMD3<Double> { rotation.act(point) + translation }
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -2...2, z: -1...1).map {
        .init(transform($0.a), transform($0.b), transform($0.c))
    })
    let normal = rotation.act([0, 1, 0])
    let support = transform([0.25, 0, -0.4])
    for gap in [0.037, -0.023, 0] {
        let result = try cap.closestContact(to: support + gap * normal)
        #expect(simd_length(result.point - support) < 1e-12)
        #expect(simd_length(result.geometricNormal - normal) < 1e-12)
        #expect(abs(result.distanceMeters - abs(gap)) < 1e-12)
        #expect(abs(result.signedNormalGapMeters - gap) < 1e-12)
        #expect(result.triangleIndex == 1)
    }
    let edge = try cap.closestContact(to: transform([2.2, 0.04, 0.3]))
    #expect(simd_length(edge.point - transform([2, 0, 0.3])) < 1e-12)
    #expect(abs(edge.distanceMeters - 0.0416.squareRoot()) < 1e-12)
    #expect(abs(edge.signedNormalGapMeters - 0.04) < 1e-12)
}

@Test
func keyCapClosestContactPreservesTheSelectedTriangleAtSharedEdges() throws {
    let a = SIMD3(-1.0, 0.0, 0.0), c = SIMD3(1.0, 0.0, 0.0)
    let triangles: [Triangle] = [.init(a, c, [0, -1, -1]), .init(c, a, [0, -1, 1])]
    let cases = [(triangles, simd_normalize(SIMD3(0.0, 1.0, -1.0))),
                 (Array(triangles.reversed()), simd_normalize(SIMD3(0.0, 1.0, 1.0)))]
    for (source, normal) in cases {
        let cap = try Geometry.KeyCap(triangles: source)
        for height in [0.0, 0.25] {
            let result = try cap.closestContact(to: [0, height, 0])
            #expect(result.point == .zero)
            #expect(result.triangleIndex == 0)
            #expect(simd_length(result.geometricNormal - normal) < 1e-14)
            #expect(result.distanceMeters == height)
            #expect(abs(result.signedNormalGapMeters - height * normal.y) < 1e-14)
        }
    }
}

@Test
func keyCapVerticalContactUsesWorldHeightAndActualFiniteBounds() throws {
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -2...2, y: 0.74))
    #expect(cap.minimum == [-1, 0.74, -2])
    #expect(cap.maximum == [1, 0.74, 2])
    for point: SIMD3<Double> in [[0.2, -0.3, -0.4], [0.2, 0.74, -0.4], [0.2, 1.4, -0.4],
                                [-1, -0.3, 0], [1, 1.4, 2], [0.2, 1e100, -0.4]] {
        let result = try #require(try cap.verticalContact(at: point))
        #expect(result.point == [point.x, 0.74, point.z])
        #expect(result.geometricNormal == [0, 1, 0])
        #expect(result.signedVerticalGapMeters == point.y - 0.74)
        #expect(result.gradient == [0, 1, 0])
    }
    for point: SIMD3<Double> in [[1.000001, 0.74, 0], [0, -100, -2.000001],
                                [Double.greatestFiniteMagnitude, 0, 0]] {
        #expect(try cap.verticalContact(at: point) == nil)
    }
}

@Test(arguments: [-0.25, 0.25])
func keyCapVerticalContactMatchesSlopingFacetFiniteDifferences(_ xSlope: Double) throws {
    func height(_ point: SIMD3<Double>) -> SIMD3<Double> {
        [point.x, 0.74 + xSlope * point.x - 0.5 * point.z, point.z]
    }
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -1...1).map {
        .init(height($0.a), height($0.b), height($0.c))
    })
    let point = SIMD3(0.2, -0.03, -0.4)
    let result = try #require(try cap.verticalContact(at: point))
    let expectedGradient = SIMD3(-xSlope, 1, 0.5)
    #expect(simd_length(result.point - height(point)) < 1e-14)
    #expect(result.triangleIndex == 1)
    #expect(abs(result.signedVerticalGapMeters - (point.y - height(point).y)) < 1e-14)
    #expect(simd_length(result.geometricNormal - simd_normalize(expectedGradient)) < 1e-14)
    #expect(simd_length(result.gradient - expectedGradient) < 1e-14)
    #expect(result.gradient.y == 1)
    #expect(abs(cap.minimum.y - (0.74 - abs(xSlope) - 0.5)) < 1e-14)
    #expect(abs(cap.maximum.y - (0.74 + abs(xSlope) + 0.5)) < 1e-14)
    for axis in 0..<3 {
        var plus = point, minus = point
        plus[axis] += 1e-6
        minus[axis] -= 1e-6
        let above = try #require(try cap.verticalContact(at: plus))
        let below = try #require(try cap.verticalContact(at: minus))
        let derivative = (above.signedVerticalGapMeters - below.signedVerticalGapMeters) / 2e-6
        #expect(abs(derivative - result.gradient[axis]) < 1e-9)
    }
}

@Test
func keyCapVerticalContactDoesNotUseTheNearestBevelNormalGap() throws {
    let cap = try Geometry.KeyCap(triangles:
        contactRectangle(x: -1...0, z: -1...1, y: 1)
        + contactQuad([0, 1, -1], [1, 0.5, -1], [1, 0.5, 1], [0, 1, 1]))
    let point = SIMD3(-0.1, -1.0, 0.0)
    let nearest = try cap.closestContact(to: point)
    let vertical = try #require(try cap.verticalContact(at: point))
    #expect(nearest.triangleIndex >= 2)
    #expect(nearest.geometricNormal.y < 1)
    #expect(abs(nearest.signedNormalGapMeters) < 2)
    #expect(vertical.point == [-0.1, 1, 0])
    #expect(vertical.signedVerticalGapMeters == -2)
    #expect(vertical.gradient == [0, 1, 0])
    let bevel = try #require(try cap.verticalContact(at: [0.5, -1, 0]))
    #expect(bevel.point == [0.5, 0.75, 0])
    #expect(bevel.signedVerticalGapMeters == -1.75)
    #expect(bevel.gradient == [0.5, 1, 0])
}

@Test
func keyCapVerticalContactKeepsAuthoredFacetAtCreasesAndVertices() throws {
    let a = SIMD3(-1.0, 0.0, 0.0), c = SIMD3(1.0, 0.0, 0.0)
    let triangles: [Triangle] = [.init(a, c, [0, -1, -1]), .init(c, a, [0, -1, 1])]
    let cases = [(triangles, SIMD3(0.0, 1.0, -1.0)),
                 (Array(triangles.reversed()), SIMD3(0.0, 1.0, 1.0))]
    for (source, gradient) in cases {
        let cap = try Geometry.KeyCap(triangles: source)
        for point: SIMD3<Double> in [[0, -2, 0], [-1, 3, 0], [1, -2, 0]] {
            let result = try #require(try cap.verticalContact(at: point))
            #expect(result.point == [point.x, 0, point.z])
            #expect(result.triangleIndex == 0)
            #expect(result.signedVerticalGapMeters == point.y)
            #expect(result.gradient == gradient)
        }
    }
}

@Test
func keyCapProjectionKeepsConcaveNotchesAndHoles() throws {
    let notch = try Geometry.KeyCap(triangles:
        contactRectangle(x: 0...1, z: 0...1) + contactRectangle(x: 1...2, z: 0...1)
        + contactRectangle(x: 0...1, z: 1...2))
    #expect(try notch.projectedMargin(at: [1.5, 0, 1.5]).signedMarginMeters == -0.5)
    #expect(try notch.projectedMargin(at: [0.5, 0, 1.5]).signedMarginMeters == 0.5)
    let notchContact = try notch.closestContact(to: [1.5, 0.25, 1.5])
    #expect(notchContact.point == [1.5, 0, 1])
    #expect(notchContact.triangleIndex == 2)
    #expect(abs(notchContact.distanceMeters - 0.3125.squareRoot()) < 1e-14)
    #expect(notchContact.signedNormalGapMeters == 0.25)
    #expect(try notch.verticalContact(at: [1.5, 0.25, 1.5]) == nil)
    let notchVertical = try #require(try notch.verticalContact(at: [0.5, -2, 1.5]))
    #expect(notchVertical.point == [0.5, 0, 1.5])
    #expect(notchVertical.signedVerticalGapMeters == -2)
    let outer: [SIMD3<Double>] = [[-2, 0, -2], [2, 0, -2], [2, 0, 2], [-2, 0, 2]]
    let inner: [SIMD3<Double>] = [[-1, 0, -1], [1, 0, -1], [1, 0, 1], [-1, 0, 1]]
    let ring = (0..<4).flatMap { i in
        contactQuad(outer[i], outer[(i + 1) % 4], inner[(i + 1) % 4], inner[i])
    }
    let hole = try Geometry.KeyCap(triangles: ring)
    #expect(try hole.projectedMargin(at: [0, 0, 0]).signedMarginMeters == -1)
    #expect(try hole.projectedMargin(at: [1.5, 0, 0]).signedMarginMeters == 0.5)
    #expect(try hole.projectedMargin(at: [2.1, 0, 0]).signedMarginMeters < 0)
    let holeContact = try hole.closestContact(to: [0, 0.2, 0])
    #expect(holeContact.point == [0, 0, -1])
    #expect(holeContact.triangleIndex == 0)
    #expect(abs(holeContact.distanceMeters - 1.04.squareRoot()) < 1e-14)
    #expect(holeContact.signedNormalGapMeters == 0.2)
    #expect(try hole.verticalContact(at: [0, 0.2, 0]) == nil)
    let holeBoundary = try #require(try hole.verticalContact(at: [1, -0.3, 0]))
    #expect(holeBoundary.point == [1, 0, 0])
    #expect(holeBoundary.signedVerticalGapMeters == -0.3)
}

@Test
func pressedKeyProjectionRejectsAKeyLocalPointWhoseVerticalRayMissesTheActualCap() throws {
    let pivot = SIMD3(0.0, 0.72, -0.09)
    let rotation = simd_quatd(angle: 0.1, axis: [1, 0, 0])
    func press(_ p: SIMD3<Double>) -> SIMD3<Double> { pivot + rotation.act(p - pivot) }
    let triangles = contactRectangle(x: -0.011...0.011, z: -0.003...0.15, y: 0.74)
    let cap = try Geometry.KeyCap(triangles: triangles.map { .init(press($0.a), press($0.b), press($0.c)) })
    let localPoint = SIMD3(0.002, 0.741, 0.14995)
    #expect(localPoint.z < 0.15)
    let actual = try cap.projectedMargin(at: press(localPoint))
    #expect(!actual.projectionInside)
    #expect(actual.signedMarginMeters < 0)
    let expectedMiss = 0.001 * sin(0.1) - 0.00005 * cos(0.1)
    #expect(abs(actual.signedMarginMeters + expectedMiss) < 1e-14)
    #expect(actual.gradient == [0, 0, -1])
    #expect(try cap.verticalContact(at: press(localPoint)) == nil)
    let surface = press([0.002, 0.74, 0.07])
    let vertical = try #require(try cap.verticalContact(at: surface + [0, -0.01, 0]))
    #expect(simd_length(vertical.point - surface) < 1e-14)
    #expect(abs(vertical.signedVerticalGapMeters + 0.01) < 1e-14)
    #expect(simd_length(vertical.gradient - SIMD3(0, 1, tan(0.1))) < 1e-14)
}

@Test
func keyCapGradientMatchesActualFiniteDifferenceBeforeAndAfterItsBoundary() throws {
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -1...1))
    for point in [SIMD3(0.8, 0.37, 0.1), SIMD3(1.2, 0.37, 0.1), SIMD3(1.2, 0.37, 1.3)] {
        let result = try cap.projectedMargin(at: point)
        #expect(abs(simd_length(result.gradient) - 1) < 1e-12)
        for axis in 0..<3 {
            var plus = point, minus = point
            plus[axis] += 1e-7
            minus[axis] -= 1e-7
            let slope = try (cap.projectedMargin(at: plus).signedMarginMeters
                             - cap.projectedMargin(at: minus).signedMarginMeters) / 2e-7
            #expect(abs(slope - result.gradient[axis]) < 1e-8)
        }
    }
}

@Test
func mirroredKeyCapsKeepTheSameWorldVerticalMeaning() throws {
    let triangles = contactRectangle(x: -0.02...0.01, z: -0.003...0.15, y: 0.74)
    func mirror(_ p: SIMD3<Double>) -> SIMD3<Double> { [-p.x, p.y, p.z] }
    let left = try Geometry.KeyCap(triangles: triangles)
    let right = try Geometry.KeyCap(triangles: triangles.map { .init(mirror($0.a), mirror($0.c), mirror($0.b)) })
    for point in [SIMD3(-0.019, 0.75, 0.07), SIMD3(-0.025, 0.72, 0.17)] {
        let a = try left.projectedMargin(at: point), b = try right.projectedMargin(at: mirror(point))
        #expect(a.signedMarginMeters == b.signedMarginMeters)
        #expect(a.projectionInside == b.projectionInside)
        #expect(simd_length(b.gradient - mirror(a.gradient)) < 1e-12)
    }
}

@Test
func contactGeometryRejectsInvalidAndAmbiguousInputs() throws {
    #expect(throws: Geometry.GeometryError.emptySurface) { try Geometry.ClosedSurface(triangles: []) }
    #expect(throws: Geometry.GeometryError.emptySurface) { try Geometry.KeyCap(triangles: []) }
    #expect(throws: Geometry.GeometryError.degenerateTriangle) {
        try Geometry.KeyCap(triangles: [.init(.zero, [1, 0, 0], [2, 0, 0])])
    }
    #expect(throws: Geometry.GeometryError.nonfiniteGeometry) {
        try Geometry.ClosedSurface(triangles: [.init([.nan, 0, 0], [1, 0, 0], [0, 0, 1])])
    }
    #expect(throws: Geometry.GeometryError.inconsistentTopology) {
        try Geometry.ClosedSurface(triangles: Array(contactBox().dropLast()))
    }
    #expect(throws: Geometry.GeometryError.degenerateTriangle) {
        try Geometry.ClosedSurface(triangles: [.init(.zero, [-0.0, 0, 0], [0, 1, 0])])
    }
    var separated = contactBox()
    let first = separated[0]
    separated[0] = .init([first.a.x.nextUp, first.a.y, first.a.z], first.b, first.c)
    #expect(throws: Geometry.GeometryError.inconsistentTopology) { try Geometry.ClosedSurface(triangles: separated) }
    var reversed = contactBox()
    reversed[0] = .init(reversed[0].a, reversed[0].c, reversed[0].b)
    #expect(throws: Geometry.GeometryError.inconsistentTopology) { try Geometry.ClosedSurface(triangles: reversed) }
    let square = contactRectangle(x: -1...1, z: -1...1)
    #expect(throws: Geometry.GeometryError.inconsistentTopology) { try Geometry.KeyCap(triangles: square + square) }
    #expect(throws: Geometry.GeometryError.invalidKeyCap) {
        try Geometry.KeyCap(triangles: square.map { .init($0.a, $0.c, $0.b) })
    }
    #expect(throws: Geometry.GeometryError.invalidKeyCap) {
        try Geometry.KeyCap(triangles: square + contactRectangle(x: -0.5...1.5, z: -0.5...1.5))
    }
    #expect(throws: Geometry.GeometryError.invalidKeyCap) {
        try Geometry.KeyCap(triangles: square + contactRectangle(x: -1...1, z: -1...1, y: 1))
    }
    let surface = try Geometry.ClosedSurface(triangles: contactBox())
    let cap = try Geometry.KeyCap(triangles: square)
    #expect(throws: Geometry.GeometryError.nonfiniteGeometry) { try surface.signedDistance(to: [.infinity, 0, 0]) }
    #expect(throws: Geometry.GeometryError.nonfiniteGeometry) { try cap.projectedMargin(at: [0, .nan, 0]) }
    for axis in 0..<3 {
        for value in [Double.nan, .infinity, -.infinity] {
            var point = SIMD3<Double>.zero
            point[axis] = value
            #expect(throws: Geometry.GeometryError.nonfiniteGeometry) { try cap.verticalContact(at: point) }
        }
    }
    for point: SIMD3<Double> in [[.nan, 0, 0], [0, .infinity, 0], [0, 0, -.infinity],
                               [Double.greatestFiniteMagnitude, 0, 0]] {
        #expect(throws: Geometry.GeometryError.nonfiniteGeometry) { try cap.closestContact(to: point) }
    }
}


@Test
func keyCapTriangleContactFindsBothVertexFaceDirections() throws {
    let cap = try Geometry.KeyCap(triangles: [.init([0, 0, 0], [0, 0, 1], [1, 0, 0])])
    let vertex = Triangle([0.2, 0.1, 0.2], [0.2, 0.4, 0.3], [0.3, 0.4, 0.2])
    let a = try cap.closestContact(to: vertex)
    #expect(abs(a.distanceMeters - 0.1) < 1e-14)
    #expect(a.skinBarycentric == [1, 0, 0])
    #expect(simd_length(a.point - SIMD3(0.2, 0, 0.2)) < 1e-14)
    let covering = Triangle([-2, 0.2, -2], [3, 0.2, -2], [-2, 0.2, 3])
    let b = try cap.closestContact(to: covering)
    #expect(abs(b.distanceMeters - 0.2) < 1e-14)
    #expect(simd_length(b.skinBarycentric - SIMD3(0.2, 0.4, 0.4)) < 1e-14)
    #expect(b.point == .zero)
    for p in [covering.a, covering.b, covering.c] {
        #expect(try cap.closestContact(to: p).distanceMeters > b.distanceMeters)
    }
    try expectTriangleContactSupport(b, on: covering, cap: cap)
}

@Test
func keyCapTriangleContactFindsInteriorEdgePairAndItsMaterialDerivative() throws {
    let cap = try Geometry.KeyCap(triangles: [.init([-1, 0, 0], [1, 0, 0], [0, 0, -1])])
    let skin = Triangle([0, -0.8, 1.2], [0, 1.2, -0.8], [1, 1.2, 1.2])
    let result = try cap.closestContact(to: skin)
    #expect(abs(result.distanceMeters - 0.08.squareRoot()) < 1e-14)
    #expect(simd_length(result.skinPoint - SIMD3(0, 0.2, 0.2)) < 1e-14)
    #expect(simd_length(result.point) < 1e-14)
    #expect(simd_length(result.skinBarycentric - SIMD3(0.5, 0.5, 0)) < 1e-14)
    #expect(abs(result.signedNormalGapMeters - 0.2) < 1e-14)
    try expectTriangleContactSupport(result, on: skin, cap: cap)
    let gradient = (result.skinPoint - result.point) / result.distanceMeters
    for vertex in 0..<3 {
        for axis in 0..<3 {
            var plus = [skin.a, skin.b, skin.c], minus = plus
            plus[vertex][axis] += 1e-6
            minus[vertex][axis] -= 1e-6
            let above = try cap.closestContact(to: Triangle(plus[0], plus[1], plus[2])).distanceMeters
            let below = try cap.closestContact(to: Triangle(minus[0], minus[1], minus[2])).distanceMeters
            #expect(abs((above - below) / 2e-6 - result.skinBarycentric[vertex] * gradient[axis]) < 1e-8)
        }
    }
}

@Test
func keyCapTriangleContactFindsEdgeFaceCrossingsInBothDirections() throws {
    let cap = try Geometry.KeyCap(triangles: [.init([-1, 0, -1], [-1, 0, 1], [1, 0, -1])])
    let skins = [
        Triangle([-0.2, -1, -0.2], [-0.2, 1, -0.2], [0.2, 1, 0.2]),
        Triangle([-3, -1, 0], [3, -1, 0], [0, 3, 0])
    ]
    for skin in skins {
        let result = try cap.closestContact(to: skin)
        #expect(result.distanceMeters < 1e-14)
        #expect(abs(result.signedNormalGapMeters) < 1e-14)
        for p in [skin.a, skin.b, skin.c] {
            #expect(try cap.closestContact(to: p).distanceMeters > 0.1)
        }
        try expectTriangleContactSupport(result, on: skin, cap: cap)
        let reversed = try cap.closestContact(to: Triangle(skin.a, skin.c, skin.b))
        #expect(reversed.distanceMeters < 1e-14)
    }
}

@Test
func keyCapTriangleContactKeepsCoplanarContainmentCrossingsAndSmallPositiveGaps() throws {
    let cap = try Geometry.KeyCap(triangles: [.init([-1, 0, -1], [0, 0, 1], [1, 0, -1])])
    let skins = [
        Triangle([-0.1, 0, -0.1], [0.1, 0, -0.1], [0, 0, 0.1]),
        Triangle([-3, 0, -3], [3, 0, -3], [0, 0, 3]),
        Triangle([-1, 0, 0.5], [1, 0, 0.5], [0, 0, -1.5])
    ]
    for skin in skins {
        let result = try cap.closestContact(to: skin)
        #expect(result.distanceMeters == 0)
        try expectTriangleContactSupport(result, on: skin, cap: cap)
    }
    // Dyadic in-plane coordinates isolate the positive gap from projection roundoff.
    let above = Triangle([-0.125, 1e-12, -0.125], [0.125, 1e-12, -0.125], [0, 1e-12, 0.125])
    let result = try cap.closestContact(to: above)
    #expect(result.distanceMeters > 0)
    #expect(abs(result.distanceMeters - 1e-12) < 1e-24)
}

@Test
func keyCapTriangleContactPreservesFiniteConcaveNotchesAndHoles() throws {
    let notch = try Geometry.KeyCap(triangles:
        contactRectangle(x: 0...1, z: 0...1) + contactRectangle(x: 1...2, z: 0...1)
        + contactRectangle(x: 0...1, z: 1...2))
    let insideNotch = Triangle([1.4, 0, 1.4], [1.6, 0, 1.4], [1.5, 0, 1.6])
    let notchResult = try notch.closestContact(to: insideNotch)
    #expect(abs(notchResult.distanceMeters - 0.4) < 1e-14)
    try expectTriangleContactSupport(notchResult, on: insideNotch, cap: notch)
    let outer: [SIMD3<Double>] = [[-2, 0, -2], [2, 0, -2], [2, 0, 2], [-2, 0, 2]]
    let inner: [SIMD3<Double>] = [[-1, 0, -1], [1, 0, -1], [1, 0, 1], [-1, 0, 1]]
    let hole = try Geometry.KeyCap(triangles: (0..<4).flatMap { i in
        contactQuad(outer[i], outer[(i + 1) % 4], inner[(i + 1) % 4], inner[i])
    })
    let insideHole = Triangle([-0.2, 0.1, -0.2], [0.2, 0.1, -0.2], [0, 0.1, 0.2])
    let holeResult = try hole.closestContact(to: insideHole)
    #expect(abs(holeResult.distanceMeters - 0.65.squareRoot()) < 1e-14)
    #expect(try !hole.projectedMargin(at: holeResult.skinPoint).projectionInside)
    try expectTriangleContactSupport(holeResult, on: insideHole, cap: hole)
}

@Test(arguments: [1e-6, 1.0, 1e6])
func keyCapTriangleContactRetainsMetresBarycentricsAndNormalThroughTransforms(_ scale: Double) throws {
    let capTriangle = Triangle([-1, 0, 0], [1, 0, 0], [0, 0, -1])
    let skin = Triangle([0, -0.8, 1.2], [0, 1.2, -0.8], [1, 1.2, 1.2])
    let rotation = simd_quatd(angle: 0.31, axis: [1, 0, 0])
    for mirror in [false, true] {
        func transform(_ p: SIMD3<Double>) -> SIMD3<Double> {
            rotation.act(SIMD3(mirror ? -p.x : p.x, p.y, p.z)) * scale + SIMD3(0.2, 0.74, -0.1) * scale
        }
        let cap = try Geometry.KeyCap(triangles: [.init(transform(capTriangle.a),
            transform(mirror ? capTriangle.c : capTriangle.b), transform(mirror ? capTriangle.b : capTriangle.c))])
        let actual = Triangle(transform(skin.a), transform(skin.b), transform(skin.c))
        let result = try cap.closestContact(to: actual)
        #expect(abs(result.distanceMeters / scale - 0.08.squareRoot()) < 1e-12)
        #expect(simd_length(result.skinBarycentric - SIMD3(0.5, 0.5, 0)) < 1e-12)
        #expect(simd_length(result.geometricNormal - rotation.act([0, 1, 0])) < 1e-12)
        #expect(simd_length(result.point - transform(.zero)) / scale < 1e-12)
        #expect(simd_length(result.skinPoint - transform([0, 0.2, 0.2])) / scale < 1e-12)
    }
}

@Test(arguments: [0.0, 1e-9, 1e-5])
func keyCapTriangleContactHandlesParallelAndAlmostParallelEdges(_ skew: Double) throws {
    let cap = try Geometry.KeyCap(triangles: [.init([-1, 0, 0], [1, 0, 0], [0, 0, -1])])
    let skin = Triangle([-1, 0.2 - skew, 0.2 + skew], [1, 0.2 + skew, 0.2 - skew], [0, 1, 1])
    let result = try cap.closestContact(to: skin)
    #expect(abs(result.distanceMeters - 0.08.squareRoot()) < 1e-12)
    try expectTriangleContactSupport(result, on: skin, cap: cap)
}

@Test
func keyCapTriangleContactRetainsAuthoredFacetOnAnExactTie() throws {
    let a = SIMD3(-1.0, 0.0, 0.0), c = SIMD3(1.0, 0.0, 0.0)
    let faces: [Triangle] = [.init(a, c, [0, -1, -1]), .init(c, a, [0, -1, 1])]
    let skin = Triangle([0, 0.25, 0], [0, 0.5, 0.2], [0.1, 0.5, 0])
    for source in [faces, Array(faces.reversed())] {
        let cap = try Geometry.KeyCap(triangles: source)
        let result = try cap.closestContact(to: skin)
        #expect(result.triangleIndex == 0)
        #expect(result.distanceMeters == 0.25)
        #expect(result.point == .zero)
        #expect(result.skinBarycentric == [1, 0, 0])
        let selected = source[0]
        #expect(simd_length(result.geometricNormal - simd_normalize(simd_cross(selected.b - selected.a, selected.c - selected.a))) < 1e-14)
    }
}

@Test
func keyCapTriangleContactUsesMeasuredNativeSkinRatherThanTheFixedPadMarker() throws {
    // contact-retained-witnesses-capture.json SHA256 7fbcd65bb916d3e276065bcfe194e85370dc5e46266e5f6ee57a8f148176d69b.
    // Right P0 skin triangle 24034, vertices [26522,19309,7005], and authored MIDI 66 top facets 76/77.
    // This is a geometric counterexample to a fixed marker; it does not certify the hand or motion.
    let skin = Triangle([0.01765182428061962, 0.744096040725708, 0.046421244740486145],
                        [0.0174462478607893, 0.7440627813339233, 0.04548303782939911],
                        [0.018313197419047356, 0.7440366744995117, 0.0452239066362381])
    let a = SIMD3(0.01436999998986721, 0.743006717189198, 0.09031835159251189)
    let b = SIMD3(0.024469999596476555, 0.743006717189198, 0.09031835159251189)
    let c = SIMD3(0.024469999596476555, 0.7451063290251535, -0.0030580455399760176)
    let d = SIMD3(0.01436999998986721, 0.7451063290251535, -0.0030580455399760176)
    let cap = try Geometry.KeyCap(triangles: [.init(a, b, c), .init(a, c, d)])
    let marker = SIMD3(0.01929466240108013, 0.7445275783538818, 0.0489075630903244)
    #expect(try cap.closestContact(to: marker).distanceMeters > 0.0004)
    let result = try cap.closestContact(to: skin)
    #expect(result.distanceMeters > 0)
    #expect(result.distanceMeters < 0.00003)
    try expectTriangleContactSupport(result, on: skin, cap: cap)
}

@Test
func keyCapTriangleContactRejectsDegenerateNonfiniteAndOverflowedQueries() throws {
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -1...1))
    for t in [Triangle(.zero, .zero, [1, 0, 0]), Triangle(.zero, [1, 0, 0], [2, 0, 0])] {
        #expect(throws: Geometry.GeometryError.degenerateTriangle) { try cap.closestContact(to: t) }
    }
    for value in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
        #expect(throws: Geometry.GeometryError.nonfiniteGeometry) {
            try cap.closestContact(to: Triangle([value, 0, 0], [0, 0.1, 1], [1, 0.1, 0]))
        }
    }
}


@Test(arguments: [1e-6, 1e-8, 1e-10], [0.01, 1.0, 1e6])
func keyCapTriangleContactKeepsInteriorSupportsOnSlenderFaces(_ width: Double, _ scale: Double) throws {
    // Independent review counterexample: Gram-product cancellation formerly moved this
    // projected interior support to the long edge, overestimating the distance by up to 5.15%.
    let skin = Triangle([0, 0, 0], [scale, 0, 0], [scale, 0, width * scale])
    let gap = width * scale, x = 0.75 * scale, z = 0.375 * width * scale
    let half = 0.05 * width * scale
    let capFace = Triangle([x - half, gap, z - half], [x - half, gap, z + half], [x + half, gap, z - half])
    let cap = try Geometry.KeyCap(triangles: [capFace])
    let result = try cap.closestContact(to: skin)
    #expect(abs(result.distanceMeters / gap - 1) < 1e-12)
    #expect(result.skinBarycentric.x > 0 && result.skinBarycentric.y > 0 && result.skinBarycentric.z > 0)
    let reconstructed = result.skinBarycentric.x * skin.a + result.skinBarycentric.y * skin.b + result.skinBarycentric.z * skin.c
    #expect(simd_length(reconstructed - result.skinPoint) / scale < 1e-14)
    // The point API and triangle API share the same corrected primitive.
    let longCap = try Geometry.KeyCap(triangles: [.init(skin.a, skin.c, skin.b)])
    let point = try longCap.closestContact(to: capFace.a)
    #expect(abs(point.distanceMeters / gap - 1) < 1e-12)
    #expect(abs(point.point.x - capFace.a.x) / scale < 1e-14)
    #expect(abs(point.point.z - capFace.a.z) / scale < 1e-14)
}

@Test(arguments: [1e-160, 1e-200, 1e-300])
func keyCapContactDoesNotTurnRepresentablePositiveGapsIntoZeroBySquaring(_ gap: Double) throws {
    let cap = try Geometry.KeyCap(triangles: contactRectangle(x: -1...1, z: -1...1))
    let skin = Triangle([-0.125, gap, -0.125], [0.125, gap, -0.125], [0, gap, 0.125])
    let triangleContact = try cap.closestContact(to: skin)
    #expect(triangleContact.distanceMeters > 0)
    #expect(abs(triangleContact.distanceMeters / gap - 1) < 1e-14)
    #expect(triangleContact.signedNormalGapMeters == gap)
    let pointContact = try cap.closestContact(to: skin.a)
    #expect(pointContact.distanceMeters > 0)
    #expect(abs(pointContact.distanceMeters / gap - 1) < 1e-14)
    #expect(pointContact.signedNormalGapMeters == gap)
}

@Test(arguments: [0, 1])
func keyCapContactRetainsExactAuthorVerticesAndFirstFacetAfterTransforms(_ fixture: Int) throws {
    // Captured Double bit patterns from the reviewed rotated box: a micrometre-scale vertex
    // acquired nonzero distance; a translated unit-scale vertex changed its first authored facet.
    let bits: [[SIMD3<UInt64>]] = [
        [
            [0xbeb0c6f7a0b5ed8d, 0xbea5b80ca1a1d1e0, 0xbeb5187559fe1ef4],
            [0x3eb0c6f7a0b5ed8d, 0xbea5b80ca1a1d1e0, 0xbeb5187559fe1ef4],
            [0x3eb0c6f7a0b5ed8d, 0xbeb5187559fe1ef4, 0x3ea5b80ca1a1d1e0],
            [0xbeb0c6f7a0b5ed8d, 0xbeb5187559fe1ef4, 0x3ea5b80ca1a1d1e0],
            [0xbeb0c6f7a0b5ed8d, 0x3eb5187559fe1ef4, 0xbea5b80ca1a1d1e0],
            [0x3eb0c6f7a0b5ed8d, 0x3eb5187559fe1ef4, 0xbea5b80ca1a1d1e0],
            [0x3eb0c6f7a0b5ed8d, 0x3ea5b80ca1a1d1e0, 0x3eb5187559fe1ef4],
            [0xbeb0c6f7a0b5ed8d, 0x3ea5b80ca1a1d1e0, 0x3eb5187559fe1ef4]
        ],
        [
            [0x400115207da9aab0, 0xc009780fe3b6a5bb, 0x40184f2a8c4b4576],
            [0x401009de915572f0, 0xc004ace164581a12, 0x4016e100f100e260],
            [0x4011b36ddf2965e6, 0xc005c1f273d42556, 0x401eaf8186e39525],
            [0x4004683f1951909e, 0xc00a8d20f332b0ff, 0x40200ed59116fc1d],
            [0x3ff93248835a6866, 0xbff47c1b1857b555, 0x4019507e791c6adb],
            [0x400b97c0e6ae6f62, 0xbfe5cb7c33353c04, 0x4017e254ddd207c5],
            [0x400eeadf82565550, 0xbfea1fc071256914, 0x401fb0d573b4ba8a],
            [0x3fffd885baaa3441, 0xbff6a63d374fcbdc, 0x40208f7f877f8ed0]
        ]
    ]
    let indices: [[SIMD3<Int>]] = [
        [[4, 7, 6], [4, 6, 5], [0, 4, 5], [0, 5, 1]],
        [[4, 7, 6], [4, 6, 5], [0, 4, 5], [0, 5, 1], [1, 5, 6], [1, 6, 2]]
    ]
    let vertices = bits[fixture].map {
        SIMD3(Double(bitPattern: $0.x), Double(bitPattern: $0.y), Double(bitPattern: $0.z))
    }
    let triangles = indices[fixture].map { Triangle(vertices[$0.x], vertices[$0.y], vertices[$0.z]) }
    let cap = try Geometry.KeyCap(triangles: triangles)
    for query in vertices {
        guard let first = triangles.firstIndex(where: { $0.a == query || $0.b == query || $0.c == query }) else { continue }
        let contact = try cap.closestContact(to: query)
        #expect(contact.point == query)
        #expect(contact.distanceMeters == 0)
        #expect(contact.signedNormalGapMeters == 0)
        #expect(contact.triangleIndex == first)
    }
}

private func expectTriangleContactSupport(_ result: Geometry.KeyCapTriangleContact,
                                          on skin: Triangle, cap: Geometry.KeyCap) throws {
    let weights = result.skinBarycentric
    #expect(weights.x >= 0 && weights.y >= 0 && weights.z >= 0)
    #expect(abs(weights.x + weights.y + weights.z - 1) < 1e-14)
    #expect(simd_length(result.skinPoint - (weights.x * skin.a + weights.y * skin.b + weights.z * skin.c)) < 1e-12)
    #expect(abs(simd_length(result.skinPoint - result.point) - result.distanceMeters) < 1e-12)
    #expect(try cap.closestContact(to: result.point).distanceMeters < 1e-12)
    #expect(abs(simd_dot(result.skinPoint - result.point, result.geometricNormal) - result.signedNormalGapMeters) < 1e-12)
}

private func contactQuad(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>, _ d: SIMD3<Double>) -> [Triangle] {
    [.init(a, d, c), .init(a, c, b)]
}

private func contactRectangle(x: ClosedRange<Double>, z: ClosedRange<Double>, y: Double = 0) -> [Triangle] {
    contactQuad([x.lowerBound, y, z.lowerBound], [x.upperBound, y, z.lowerBound],
                [x.upperBound, y, z.upperBound], [x.lowerBound, y, z.upperBound])
}

private func contactBox() -> [Triangle] {
    let a = SIMD3(-1.0, -1.0, -1.0), b = SIMD3(1.0, -1.0, -1.0)
    let c = SIMD3(1.0, -1.0, 1.0), d = SIMD3(-1.0, -1.0, 1.0)
    let A = SIMD3(-1.0, 1.0, -1.0), B = SIMD3(1.0, 1.0, -1.0)
    let C = SIMD3(1.0, 1.0, 1.0), D = SIMD3(-1.0, 1.0, 1.0)
    return [.init(a, b, c), .init(a, c, d), .init(A, D, C), .init(A, C, B),
            .init(a, A, B), .init(a, B, b), .init(d, c, C), .init(d, C, D),
            .init(a, d, D), .init(a, D, A), .init(b, B, C), .init(b, C, c)]
}


@Test(arguments: [1e-18, 1e-20])
func keyCapContactKeepsDistantQueriesOnTheActualTinyFiniteCap(scale: Double) throws {
    let cap = try PianoContactGeometry.KeyCap(triangles: [
        .init(.zero, [0, 0, scale], [scale, 0, 0])
    ])
    let query = SIMD3<Double>(1, 0, 1)
    let point = try cap.closestContact(to: query)
    #expect(abs(point.distanceMeters - sqrt(2)) < 1e-14)
    #expect(point.point.x >= 0 && point.point.x <= scale)
    #expect(point.point.z >= 0 && point.point.z <= scale)
    #expect(point.point.x + point.point.z <= scale * (1 + 1e-14))

    let skin = PianoContactGeometry.Triangle(query, [1, 0, 2], [2, 0, 1])
    let contact = try cap.closestContact(to: skin)
    #expect(abs(contact.distanceMeters - sqrt(2)) < 1e-14)
    #expect(contact.skinPoint == query)
    #expect(contact.point.x >= 0 && contact.point.x <= scale)
    #expect(contact.point.z >= 0 && contact.point.z <= scale)
    #expect(contact.point.x + contact.point.z <= scale * (1 + 1e-14))
    #expect(contact.skinBarycentric == SIMD3<Double>(1, 0, 0))
}
