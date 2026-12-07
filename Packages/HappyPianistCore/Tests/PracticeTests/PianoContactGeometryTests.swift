import simd
import Testing
@testable import Practice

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
