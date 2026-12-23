import Foundation
import simd

/// Search geometry in one world coordinate system, measured in metres.
/// These margins guide a pose solver; they do not certify skin penetration or a continuous trajectory.
public enum PianoContactGeometry {
    public enum GeometryError: Error, Equatable, Sendable {
        case emptySurface
        case nonfiniteGeometry
        case degenerateTriangle
        case inconsistentTopology
        case invalidKeyCap
    }

    public struct Triangle: Equatable, Sendable {
        public let a: SIMD3<Double>
        public let b: SIMD3<Double>
        public let c: SIMD3<Double>

        public init(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) {
            self.a = a
            self.b = b
            self.c = c
        }
    }

    public struct SurfaceDistance: Equatable, Sendable {
        /// Positive outside, negative inside. Inside overlapping parts this is distance to the
        /// nearest authored facet, which need not be the boundary of their Boolean union.
        public let signedDistanceMeters: Double
        public let closestPoint: SIMD3<Double>
        /// Derivative of signedDistanceMeters with respect to the query point, on a stable branch.
        public let gradient: SIMD3<Double>
        /// Unit normal following the input winding, which may differ from the distance gradient.
        public let faceNormal: SIMD3<Double>
        public let triangleIndex: Int
        public let isInside: Bool
    }

    public struct KeyCapContact: Equatable, Sendable {
        public let point: SIMD3<Double>
        /// Unit normal of the selected authored triangle, including at an edge or vertex.
        public let geometricNormal: SIMD3<Double>
        /// Euclidean distance to the finite cap, not to an infinite support plane.
        public let distanceMeters: Double
        public let triangleIndex: Int
        /// dot(query - point, geometricNormal). This alone proves neither finite-cap coverage
        /// nor absence of penetration; it can be zero outside the cap's outline.
        public let signedNormalGapMeters: Double
    }

    /// Closest pair between one actual skin triangle and the authored finite key cap.
    /// Zero distance means the surfaces touch or intersect; it does not certify nonpenetration.
    public struct KeyCapTriangleContact: Equatable, Sendable {
        public let skinPoint: SIMD3<Double>
        /// Paired point on the selected finite cap facet.
        public let point: SIMD3<Double>
        /// Material coordinates in the supplied skin triangle, in a/b/c order.
        public let skinBarycentric: SIMD3<Double>
        public let geometricNormal: SIMD3<Double>
        public let distanceMeters: Double
        /// Index in the cap's original authored triangle order.
        public let triangleIndex: Int
        public let signedNormalGapMeters: Double
    }

    public struct VerticalCapContact: Equatable, Sendable {
        public let point: SIMD3<Double>
        public let geometricNormal: SIMD3<Double>
        public let triangleIndex: Int
        /// query.y - point.y, measured along world +Y rather than the nearest facet normal.
        public let signedVerticalGapMeters: Double
        /// Selected-facet derivative n / n.y; Y is exactly one. It is not unique at a crease.
        public let gradient: SIMD3<Double>
    }

    public struct ProjectedMargin: Equatable, Sendable {
        /// Positive inside the finite cap projection, negative outside, zero on its boundary.
        public let signedMarginMeters: Double
        /// The actual 3D boundary point; its Y coordinate is retained but does not affect the margin.
        public let closestBoundaryPoint: SIMD3<Double>
        /// The Y derivative is zero: this is the world vertical projection, not a key-local box.
        public let gradient: SIMD3<Double>
        public let boundaryIndex: Int
        public let projectionInside: Bool
    }

    /// Closed, consistently oriented source triangles. Component winding supplies the search sign;
    /// final collision checks still own physical acceptance, especially for overlapping components.
    /// Shared vertices must match exactly. At facet ties or on the surface the derivative is not unique.
    public struct ClosedSurface: Sendable {
        /// Bounds of every authored closed component in the query coordinate system, not just the cap.
        public let minimum: SIMD3<Double>
        public let maximum: SIMD3<Double>
        private let faces: [Face]
        private let windingVertices: [SIMD3<Double>]
        private let windingFaces: [SIMD3<Int>]

        public init(triangles: [Triangle]) throws {
            let mesh = try Mesh(triangles)
            guard mesh.edges.allSatisfy({ $0.count == 2 }) else {
                throw GeometryError.inconsistentTopology
            }
            faces = mesh.faces
            var vertices = [SIMD3<Double>]()
            var indices = [SIMD3<UInt64>: Int]()
            // Topology validation allows +0 and -0 to share an edge.
            // Winding reuses only exact authored bit patterns.
            func index(_ point: SIMD3<Double>) -> Int {
                let bits = SIMD3(point.x.bitPattern, point.y.bitPattern, point.z.bitPattern)
                if let index = indices[bits] { return index }
                let index = vertices.count
                indices[bits] = index
                vertices.append(point)
                return index
            }
            windingFaces = triangles.map { SIMD3(index($0.a), index($0.b), index($0.c)) }
            windingVertices = vertices
            minimum = mesh.vertices.reduce(mesh.vertices[0]) { simd_min($0, $1) }
            maximum = mesh.vertices.reduce(mesh.vertices[0]) { simd_max($0, $1) }
        }

        public func signedDistance(to point: SIMD3<Double>) throws -> SurfaceDistance {
            try requireFinite(point)
            var closest = SIMD3<Double>.zero
            var nearest = Double.infinity
            var index = 0
            for (i, face) in faces.enumerated() {
                let candidate = try closestPoint(point, on: face.triangle, normal: face.normal)
                let squared = simd_length_squared(point - candidate)
                guard squared.isFinite else { throw GeometryError.nonfiniteGeometry }
                if squared < nearest {
                    nearest = squared
                    closest = candidate
                    index = i
                }
            }
            let distance = nearest.squareRoot()
            let normal = faces[index].normal
            // A surface point has no unique inside/outside derivative; return its authored normal.
            if distance == 0 {
                return .init(signedDistanceMeters: 0, closestPoint: closest, gradient: normal,
                             faceNormal: normal, triangleIndex: index, isInside: false)
            }
            var angle = 0.0
            var compensation = 0.0
            let rays: [SIMD3<Double>] = try windingVertices.map { vertex in
                let offset = vertex - point
                let length = simd_length(offset)
                guard length.isFinite, length > 0 else { throw GeometryError.nonfiniteGeometry }
                return offset / length
            }
            // Keep the original face order and arithmetic, including Kahan compensation.
            for face in windingFaces {
                let a = rays[face.x], b = rays[face.y], c = rays[face.z]
                let value = 2 * atan2(simd_dot(a, simd_cross(b, c)),
                                      1 + simd_dot(a, b) + simd_dot(b, c) + simd_dot(c, a))
                let adjusted = value - compensation
                let total = angle + adjusted
                compensation = (total - angle) - adjusted
                angle = total
            }
            let inside = abs(angle) > 2 * Double.pi
            let sign = inside ? -1.0 : 1.0
            return .init(signedDistanceMeters: sign * distance, closestPoint: closest,
                         gradient: (point - closest) * (sign / distance), faceNormal: normal,
                         triangleIndex: index, isInside: inside)
        }
    }

    /// Both finite material supports. Positive endpoint distance is not a non-crossing certificate.
    public struct FiniteFeature: Sendable {
        /// Stable order: first VF 0,2,4; reverse VF 1,3,5; EE 6...14.
        public let ordinal: Int
        public let firstPoint: SIMD3<Double>
        public let secondPoint: SIMD3<Double>
        public let firstBarycentric: SIMD3<Double>
        public let secondBarycentric: SIMD3<Double>
        public let distanceMeters: Double
    }

    /// Nonincident primitives only; shared materials retain their allowed common simplex.
    /// The complete original-triangle predicate must still inspect the triangle pair.
    public static func finiteFeatures(first: Triangle, second: Triangle,
                                      firstMaterialIDs: SIMD3<Int>, secondMaterialIDs: SIMD3<Int>) throws -> [FiniteFeature] {
        let a = [first.a, first.b, first.c], b = [second.a, second.b, second.c]
        let na = try validatedNormal(first), nb = try validatedNormal(second)
        let corners: [SIMD3<Double>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        var result: [FiniteFeature] = []
        func append(_ ordinal: Int, _ p: SIMD3<Double>, _ q: SIMD3<Double>,
                    _ u: SIMD3<Double>, _ v: SIMD3<Double>) throws {
            let distance = separationLength(p - q)
            guard distance.isFinite else { throw GeometryError.nonfiniteGeometry }
            result.append(.init(ordinal: ordinal, firstPoint: p, secondPoint: q,
                firstBarycentric: u, secondBarycentric: v, distanceMeters: distance))
        }
        for i in 0..<3 {
            if !(0..<3).contains(where: { secondMaterialIDs[$0] == firstMaterialIDs[i] }) {
                let q = try closestTrianglePoint(a[i], on: second, normal: nb)
                try append(2 * i, a[i], q.point, corners[i], q.barycentric)
            }
            if !(0..<3).contains(where: { firstMaterialIDs[$0] == secondMaterialIDs[i] }) {
                let p = try closestTrianglePoint(b[i], on: first, normal: na)
                try append(2 * i + 1, p.point, b[i], p.barycentric, corners[i])
            }
        }
        for i in 0..<3 { for j in 0..<3 {
            let ni = (i + 1) % 3, nj = (j + 1) % 3
            guard firstMaterialIDs[i] != secondMaterialIDs[j], firstMaterialIDs[i] != secondMaterialIDs[nj],
                  firstMaterialIDs[ni] != secondMaterialIDs[j], firstMaterialIDs[ni] != secondMaterialIDs[nj] else { continue }
            let pair = try closestSegments(a[i], a[ni], b[j], b[nj])
            try append(6 + 3 * i + j, pair.first, pair.second,
                (1 - pair.fraction) * corners[i] + pair.fraction * corners[ni],
                (1 - pair.secondFraction) * corners[j] + pair.secondFraction * corners[nj])
        } }
        return result
    }

    /// The actual upper key-cap triangles after the key transform, facing world +Y.
    /// Concave outlines and holes are retained. Shared triangulation edges are not boundaries.
    /// Requires a conforming height surface: unmatched subdivisions or overlapping projections are rejected.
    /// At nearest-boundary ties the returned gradient follows the first authored boundary branch.
    public struct KeyCap: Sendable {
        /// Bounds of the actual input vertices in the same coordinate system as queries.
        public let minimum: SIMD3<Double>
        public let maximum: SIMD3<Double>
        private let faces: [Face]
        private let boundary: [Edge]

        public init(triangles: [Triangle]) throws {
            let mesh = try Mesh(triangles)
            guard mesh.faces.allSatisfy({ $0.normal.y > 0 }) else { throw GeometryError.invalidKeyCap }
            var projectedVertices: [SIMD2<Double>: Double] = [:]
            for vertex in mesh.vertices {
                let projection = SIMD2(vertex.x, vertex.z)
                if let height = projectedVertices[projection], height != vertex.y {
                    throw GeometryError.invalidKeyCap
                }
                projectedVertices[projection] = vertex.y
            }
            let boundary = mesh.edges.filter { $0.count == 1 }
            guard !boundary.isEmpty else { throw GeometryError.invalidKeyCap }
            var incoming = Set<SIMD3<Double>>()
            var outgoing = Set<SIMD3<Double>>()
            for edge in boundary {
                guard outgoing.insert(edge.a).inserted, incoming.insert(edge.b).inserted else {
                    throw GeometryError.inconsistentTopology
                }
            }
            guard incoming == outgoing else { throw GeometryError.inconsistentTopology }
            for i in mesh.faces.indices {
                for j in mesh.faces.indices where j > i {
                    let a = mesh.faces[i], b = mesh.faces[j]
                    if a.maximum.x < b.minimum.x || b.maximum.x < a.minimum.x
                        || a.maximum.y < b.minimum.y || b.maximum.y < a.minimum.y { continue }
                    if overlaps(a.triangle, b.triangle) { throw GeometryError.invalidKeyCap }
                }
            }
            minimum = mesh.vertices.reduce(mesh.vertices[0]) { simd_min($0, $1) }
            maximum = mesh.vertices.reduce(mesh.vertices[0]) { simd_max($0, $1) }
            faces = mesh.faces
            self.boundary = boundary
        }

        /// Returns the nearest point on the actual finite cap triangles, retaining holes and notches.
        /// Equal distances select the first input triangle; its normal is not an averaged edge normal.
        public func closestContact(to point: SIMD3<Double>) throws -> KeyCapContact {
            try requireFinite(point)
            var nearest = Double.infinity
            var closest = SIMD3<Double>.zero
            var selected = 0
            for (index, face) in faces.enumerated() {
                let candidate = try closestPoint(point, on: face.triangle, normal: face.normal)
                let distance = separationLength(point - candidate)
                guard distance.isFinite else { throw GeometryError.nonfiniteGeometry }
                if distance < nearest {
                    nearest = distance
                    closest = candidate
                    selected = index
                }
            }
            let normal = faces[selected].normal
            let gap = simd_dot(point - closest, normal)
            guard gap.isFinite else { throw GeometryError.nonfiniteGeometry }
            return .init(point: closest, geometricNormal: normal, distanceMeters: nearest,
                         triangleIndex: selected, signedNormalGapMeters: gap)
        }

        /// Finds the closest pair on the complete skin triangle and the finite cap, including
        /// edge/face intersections and coplanar containment. Holes and concavities remain empty.
        /// Equal distances retain the first authored cap facet and then the first feature visited.
        /// For a unique positive-distance pair, the distance derivative of skin vertex i is
        /// skinBarycentric[i] * (skinPoint - point) / distanceMeters. At ties or zero distance the
        /// distance need not be differentiable; the selected pair is not a clearance certificate.
        public func closestContact(to skin: Triangle) throws -> KeyCapTriangleContact {
            let skinNormal = try validatedNormal(skin)
            let skinVertices = [skin.a, skin.b, skin.c]
            let corners: [SIMD3<Double>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
            var nearest = Double.infinity
            var selected = 0
            var skinPoint = SIMD3<Double>.zero
            var capPoint = SIMD3<Double>.zero
            var barycentric = SIMD3<Double>.zero
            func include(_ onSkin: SIMD3<Double>, _ onCap: SIMD3<Double>,
                         _ weights: SIMD3<Double>, _ faceIndex: Int) throws {
                try requireFinite(onSkin)
                try requireFinite(onCap)
                try requireFinite(weights)
                let distance = separationLength(onSkin - onCap)
                guard distance.isFinite else { throw GeometryError.nonfiniteGeometry }
                if distance < nearest {
                    nearest = distance
                    selected = faceIndex
                    skinPoint = onSkin
                    capPoint = onCap
                    barycentric = weights
                }
            }
            for (faceIndex, face) in faces.enumerated() {
                let capVertices = [face.triangle.a, face.triangle.b, face.triangle.c]
                for i in 0..<3 {
                    try include(skinVertices[i],
                                closestPoint(skinVertices[i], on: face.triangle, normal: face.normal),
                                corners[i], faceIndex)
                    let support = try closestTrianglePoint(capVertices[i], on: skin, normal: skinNormal)
                    try include(support.point, capVertices[i], support.barycentric, faceIndex)
                }
                for i in 0..<3 {
                    let next = (i + 1) % 3
                    if let hit = try segmentIntersection(skinVertices[i], skinVertices[next],
                                                        with: face.triangle, normal: face.normal) {
                        let weights = (1 - hit.fraction) * corners[i] + hit.fraction * corners[next]
                        try include(hit.point, hit.point, weights, faceIndex)
                    }
                    if let hit = try segmentIntersection(capVertices[i], capVertices[next],
                                                        with: skin, normal: skinNormal) {
                        try include(hit.point, hit.point, hit.barycentric, faceIndex)
                    }
                    for j in 0..<3 {
                        let pair = try closestSegments(skinVertices[i], skinVertices[next],
                                                       capVertices[j], capVertices[(j + 1) % 3])
                        let weights = (1 - pair.fraction) * corners[i] + pair.fraction * corners[next]
                        try include(pair.first, pair.second, weights, faceIndex)
                    }
                }
                if nearest == 0 { break }
            }
            let normal = faces[selected].normal
            let gap = simd_dot(skinPoint - capPoint, normal)
            guard nearest.isFinite, gap.isFinite else { throw GeometryError.nonfiniteGeometry }
            return .init(skinPoint: skinPoint, point: capPoint, skinBarycentric: barycentric,
                         geometricNormal: normal, distanceMeters: nearest,
                         triangleIndex: selected, signedNormalGapMeters: gap)
        }

        /// A real material point above the finite cap, independent of the
        /// unconstrained closest pair. Its vertical witness is conservative on a
        /// slope and does not establish nonpenetration of the surrounding skin.
        func supportWitness(on skin: Triangle, normal: SIMD3<Double>,
                            maximumDistance: Double, maximumNormalDot: Double) throws -> KeyCapTriangleContact? {
            guard normal.y <= maximumNormalDot else { return nil }
            struct Vertex {
                let point: SIMD3<Double>
                let barycentric: SIMD3<Double>
            }
            func clipped(_ polygon: [Vertex], inside: (SIMD3<Double>) -> Double) -> [Vertex] {
                guard var previous = polygon.last else { return [] }
                var result: [Vertex] = []
                var previousSide = inside(previous.point)
                for current in polygon {
                    let currentSide = inside(current.point)
                    if (previousSide < 0) != (currentSide < 0) {
                        let t = previousSide / (previousSide - currentSide)
                        result.append(Vertex(point: previous.point + t * (current.point - previous.point),
                            barycentric: previous.barycentric + t * (current.barycentric - previous.barycentric)))
                    }
                    if currentSide >= 0 { result.append(current) }
                    previous = current
                    previousSide = currentSide
                }
                return result
            }
            func edgeSide(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ point: SIMD3<Double>) -> Double {
                (b.z - a.z) * (point.x - a.x) - (b.x - a.x) * (point.z - a.z)
            }
            let material = [Vertex(point: skin.a, barycentric: [1, 0, 0]),
                            Vertex(point: skin.b, barycentric: [0, 1, 0]),
                            Vertex(point: skin.c, barycentric: [0, 0, 1])]
            var best: KeyCapTriangleContact?
            for face in faces {
                guard simd_dot(normal, face.normal) <= maximumNormalDot else { continue }
                let t = face.triangle
                var edged = clipped(material) { edgeSide(t.a, t.b, $0) }
                edged = clipped(edged) { edgeSide(t.b, t.c, $0) }
                edged = clipped(edged) { edgeSide(t.c, t.a, $0) }
                let above = clipped(edged) { simd_dot($0 - t.a, face.normal) }
                guard !above.isEmpty else { continue }
                let count = Double(above.count)
                let center = Vertex(point: above.map(\.point).reduce(.zero, +) / count,
                    barycentric: above.map(\.barycentric).reduce(.zero, +) / count)
                for vertex in above + [center] {
                    guard let cap = try verticalContact(at: vertex.point),
                          cap.signedVerticalGapMeters >= 0, cap.signedVerticalGapMeters <= maximumDistance,
                          simd_dot(normal, cap.geometricNormal) <= maximumNormalDot,
                          cap.signedVerticalGapMeters < (best?.distanceMeters ?? .infinity) else { continue }
                    best = KeyCapTriangleContact(skinPoint: vertex.point, point: cap.point,
                        skinBarycentric: vertex.barycentric, geometricNormal: cap.geometricNormal,
                        distanceMeters: cap.signedVerticalGapMeters, triangleIndex: cap.triangleIndex,
                        signedNormalGapMeters: simd_dot(vertex.point - cap.point, cap.geometricNormal))
                }
            }
            return best
        }

        /// Intersects world vertical with the finite cap, including its edges and excluding holes.
        /// Selects the highest covering facet; equal heights retain the first input triangle.
        /// The derivative belongs to that facet, not an outline or crease transition.
        /// This recovery direction does not certify closed-body penetration or continuous motion.
        public func verticalContact(at point: SIMD3<Double>) throws -> VerticalCapContact? {
            try requireFinite(point)
            guard point.x >= minimum.x, point.x <= maximum.x,
                  point.z >= minimum.z, point.z <= maximum.z else { return nil }
            var selected: VerticalCapContact?
            for (index, face) in faces.enumerated() where containsProjection(face.triangle, point) {
                let normal = face.normal
                let gradient = SIMD3(normal.x / normal.y, 1, normal.z / normal.y)
                try requireFinite(gradient)
                let origin = face.triangle.a
                let height = origin.y - gradient.x * (point.x - origin.x) - gradient.z * (point.z - origin.z)
                let gap = point.y - height
                guard height.isFinite, gap.isFinite else { throw GeometryError.nonfiniteGeometry }
                if let selected, height <= selected.point.y { continue }
                selected = .init(point: SIMD3(point.x, height, point.z), geometricNormal: normal,
                                 triangleIndex: index, signedVerticalGapMeters: gap, gradient: gradient)
            }
            return selected
        }

        public func projectedMargin(at point: SIMD3<Double>) throws -> ProjectedMargin {
            try requireFinite(point)
            var nearest = Double.infinity
            var closest = SIMD3<Double>.zero
            var selected = 0
            for (i, edge) in boundary.enumerated() {
                let direction = SIMD2(edge.b.x - edge.a.x, edge.b.z - edge.a.z)
                let offset = SIMD2(point.x - edge.a.x, point.z - edge.a.z)
                let fraction = min(1, max(0, simd_dot(offset, direction) / simd_length_squared(direction)))
                let candidate = edge.a + fraction * (edge.b - edge.a)
                let delta = SIMD2(point.x - candidate.x, point.z - candidate.z)
                let squared = simd_length_squared(delta)
                guard squared.isFinite else { throw GeometryError.nonfiniteGeometry }
                if squared < nearest {
                    nearest = squared
                    closest = candidate
                    selected = i
                }
            }
            let distance = nearest.squareRoot()
            let inside = faces.contains { containsProjection($0.triangle, point) }
            let sign = inside ? 1.0 : -1.0
            let gradient: SIMD3<Double>
            if distance == 0 {
                let edge = boundary[selected]
                let direction = SIMD3(edge.b.z - edge.a.z, 0, edge.a.x - edge.b.x)
                gradient = simd_normalize(direction)
            } else {
                gradient = SIMD3(point.x - closest.x, 0, point.z - closest.z) * (sign / distance)
            }
            return .init(signedMarginMeters: sign * distance, closestBoundaryPoint: closest,
                         gradient: gradient, boundaryIndex: selected, projectionInside: inside)
        }
    }
}

private extension PianoContactGeometry {
    struct Face: Sendable {
        let triangle: Triangle
        let normal: SIMD3<Double>
        let minimum: SIMD2<Double>
        let maximum: SIMD2<Double>
    }

    struct Edge: Sendable {
        let a: SIMD3<Double>
        let b: SIMD3<Double>
        var count: Int
    }

    struct EdgeKey: Hashable {
        let lower: Int
        let upper: Int
    }

    struct Mesh: Sendable {
        let faces: [Face]
        let edges: [Edge]
        let vertices: [SIMD3<Double>]

        init(_ triangles: [Triangle]) throws {
            guard !triangles.isEmpty else { throw GeometryError.emptySurface }
            var faces: [Face] = []
            var edges: [Edge] = []
            var vertices: [SIMD3<Double>] = []
            var vertexIDs: [SIMD3<Double>: Int] = [:]
            var edgeIDs: [EdgeKey: Int] = [:]
            for triangle in triangles {
                let points = [triangle.a, triangle.b, triangle.c]
                let normal = try validatedNormal(triangle)
                faces.append(.init(triangle: triangle, normal: normal,
                                   minimum: SIMD2(points.map(\.x).min()!, points.map(\.z).min()!),
                                   maximum: SIMD2(points.map(\.x).max()!, points.map(\.z).max()!)))
                var ids: [Int] = []
                for point in points {
                    if let id = vertexIDs[point] { ids.append(id) }
                    else {
                        let id = vertices.count
                        vertexIDs[point] = id
                        vertices.append(point)
                        ids.append(id)
                    }
                }
                for i in 0..<3 {
                    let next = (i + 1) % 3
                    let key = EdgeKey(lower: min(ids[i], ids[next]), upper: max(ids[i], ids[next]))
                    if let id = edgeIDs[key] {
                        guard edges[id].count == 1, edges[id].a == points[next], edges[id].b == points[i] else {
                            throw GeometryError.inconsistentTopology
                        }
                        edges[id].count = 2
                    } else {
                        edgeIDs[key] = edges.count
                        edges.append(.init(a: points[i], b: points[next], count: 1))
                    }
                }
            }
            self.faces = faces
            self.edges = edges
            self.vertices = vertices
        }
    }

    static func requireFinite(_ point: SIMD3<Double>) throws {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { throw GeometryError.nonfiniteGeometry }
    }

    struct TrianglePoint {
        let point: SIMD3<Double>
        let barycentric: SIMD3<Double>
    }

    static func validatedNormal(_ triangle: Triangle) throws -> SIMD3<Double> {
        for point in [triangle.a, triangle.b, triangle.c] { try requireFinite(point) }
        let cross = simd_cross(triangle.b - triangle.a, triangle.c - triangle.a)
        let length = simd_length(cross)
        guard length.isFinite else { throw GeometryError.nonfiniteGeometry }
        guard length > 0 else { throw GeometryError.degenerateTriangle }
        return cross / length
    }

    /// Keep representable positive separations even when their square is subnormal or zero.
    /// Ordinary asset distances retain the fast squared-norm path; overflow remains an error.
    static func separationLength(_ delta: SIMD3<Double>) -> Double {
        let squared = simd_length_squared(delta)
        if squared >= Double.leastNormalMagnitude { return squared.squareRoot() }
        return hypot(hypot(delta.x, delta.y), delta.z)
    }

    static func closestPoint(_ point: SIMD3<Double>, on t: Triangle,
                             normal: SIMD3<Double>) throws -> SIMD3<Double> {
        try closestTrianglePoint(point, on: t, normal: normal).point
    }

    /// Plane projection plus finite boundary segments avoids subtracting nearly equal Gram
    /// products on slender, otherwise valid triangles. The same primitive serves all callers.
    static func closestTrianglePoint(_ point: SIMD3<Double>, on t: Triangle,
                                     normal: SIMD3<Double>) throws -> TrianglePoint {
        // Exact authored endpoints already have a known support. Projecting them again can
        // introduce roundoff distance and change the first authored facet at a true tie.
        if point == t.a { return .init(point: t.a, barycentric: [1, 0, 0]) }
        if point == t.b { return .init(point: t.b, barycentric: [0, 1, 0]) }
        if point == t.c { return .init(point: t.c, barycentric: [0, 0, 1]) }
        let projection = point - simd_dot(point - t.a, normal) * normal
        try requireFinite(projection)
        let weights = try projectedBarycentric(projection, on: t, normal: normal)
        if weights.x >= 0, weights.y >= 0, weights.z >= 0 {
            let sum = weights.x + weights.y + weights.z
            guard sum.isFinite, sum > 0 else { throw GeometryError.nonfiniteGeometry }
            return .init(point: projection, barycentric: weights / sum)
        }
        let vertices = [t.a, t.b, t.c]
        let corners: [SIMD3<Double>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        var closest = TrianglePoint(point: t.a, barycentric: corners[0])
        var nearest = Double.infinity
        for i in 0..<3 {
            let next = (i + 1) % 3
            let direction = vertices[next] - vertices[i]
            let lengthSquared = simd_length_squared(direction)
            let numerator = simd_dot(point - vertices[i], direction)
            guard lengthSquared.isFinite, numerator.isFinite else { throw GeometryError.nonfiniteGeometry }
            guard lengthSquared > 0 else { throw GeometryError.degenerateTriangle }
            let fraction = min(1, max(0, numerator / lengthSquared))
            let candidate = vertices[i] + fraction * direction
            let distance = separationLength(point - candidate)
            guard distance.isFinite else { throw GeometryError.nonfiniteGeometry }
            if distance < nearest {
                nearest = distance
                closest = .init(point: candidate,
                                barycentric: (1 - fraction) * corners[i] + fraction * corners[next])
            }
        }
        return closest
    }

    /// Signed subareas on the strongest plane coordinate retain a slender triangle's width.
    /// Calculate each weight directly instead of subtracting two weights from one near an edge.
    static func projectedBarycentric(_ point: SIMD3<Double>, on triangle: Triangle,
                                     normal: SIMD3<Double>) throws -> SIMD3<Double> {
        let n = simd_abs(normal)
        let axis = n.x >= n.y && n.x >= n.z ? 0 : (n.y >= n.z ? 1 : 2)
        let i = (axis + 1) % 3, j = (axis + 2) % 3
        func area(_ u: SIMD3<Double>, _ v: SIMD3<Double>) -> Double { u[i] * v[j] - u[j] * v[i] }
        let total = area(triangle.b - triangle.a, triangle.c - triangle.a)
        guard total.isFinite, total != 0 else { throw GeometryError.nonfiniteGeometry }
        let a = triangle.a - point, b = triangle.b - point, c = triangle.c - point
        // Retain an original edge in each cross product. Two distant offsets can round to
        // the same vector, erasing all three subareas even for a nondegenerate finite face.
        let weights = SIMD3(area(b, triangle.c - triangle.b),
                            area(c, triangle.a - triangle.c),
                            area(a, triangle.b - triangle.a)) / total
        try requireFinite(weights)
        return weights
    }

    /// Segment endpoints come from validated, nondegenerate triangles.
    static func closestSegments(_ p: SIMD3<Double>, _ p1: SIMD3<Double>,
                                _ q: SIMD3<Double>, _ q1: SIMD3<Double>) throws
        -> (first: SIMD3<Double>, second: SIMD3<Double>, fraction: Double, secondFraction: Double) {
        let u = p1 - p, v = q1 - q, r = p - q
        let a = simd_dot(u, u), b = simd_dot(u, v), c = simd_dot(u, r)
        let e = simd_dot(v, v), f = simd_dot(v, r)
        let normal = simd_cross(u, v)
        let denominator = simd_length_squared(normal)
        guard [a, b, c, e, f, denominator].allSatisfy(\.isFinite) else {
            throw GeometryError.nonfiniteGeometry
        }
        guard a > 0, e > 0 else { throw GeometryError.degenerateTriangle }
        // Cross products avoid cancellation in a*e-b*b for almost parallel edges.
        var s = denominator > 0 ? simd_dot(simd_cross(v, r), normal) / denominator : 0
        guard s.isFinite else { throw GeometryError.nonfiniteGeometry }
        s = min(1, max(0, s))
        var t = (b * s + f) / e
        guard t.isFinite else { throw GeometryError.nonfiniteGeometry }
        if t < 0 { t = 0; s = min(1, max(0, -c / a)) }
        else if t > 1 { t = 1; s = min(1, max(0, (b - c) / a)) }
        return (p + s * u, q + t * v, s, t)
    }

    /// No proximity epsilon: a small positive separation must not become an intersection.
    static func segmentIntersection(_ a: SIMD3<Double>, _ b: SIMD3<Double>,
                                    with triangle: Triangle, normal: SIMD3<Double>) throws
        -> (point: SIMD3<Double>, fraction: Double, barycentric: SIMD3<Double>)? {
        let first = simd_dot(a - triangle.a, normal), second = simd_dot(b - triangle.a, normal)
        guard first.isFinite, second.isFinite else { throw GeometryError.nonfiniteGeometry }
        if first > 0 && second > 0 || first < 0 && second < 0 { return nil }
        let denominator = first - second
        guard denominator.isFinite else { throw GeometryError.nonfiniteGeometry }
        func barycentric(_ point: SIMD3<Double>) throws -> SIMD3<Double> {
            try projectedBarycentric(point, on: triangle, normal: normal)
        }
        if denominator == 0 {
            guard first == 0 else { return nil }
            // Clip the exactly coplanar segment by the three barycentric half-spaces.
            let start = try barycentric(a), end = try barycentric(b)
            var lower = 0.0, upper = 1.0
            for component in 0..<3 {
                if start[component] < 0 && end[component] < 0 { return nil }
                if start[component] >= 0 && end[component] >= 0 { continue }
                let crossing = start[component] / (start[component] - end[component])
                if start[component] < 0 { lower = max(lower, crossing) }
                else { upper = min(upper, crossing) }
            }
            guard lower <= upper else { return nil }
            // Clipping already proves inclusion. Remove only roundoff at the selected boundary,
            // without widening the triangle or classifying a noncoplanar gap as contact.
            var weights = simd_max(.zero, (1 - lower) * start + lower * end)
            let sum = weights.x + weights.y + weights.z
            guard sum.isFinite, sum > 0 else { throw GeometryError.nonfiniteGeometry }
            weights /= sum
            try requireFinite(weights)
            return (a + lower * (b - a), lower, weights)
        }
        let fraction = first / denominator
        let point = a + fraction * (b - a)
        try requireFinite(point)
        let weights = try barycentric(point)
        guard weights.x >= 0, weights.y >= 0, weights.z >= 0 else { return nil }
        let sum = weights.x + weights.y + weights.z
        guard sum.isFinite, sum > 0 else { throw GeometryError.nonfiniteGeometry }
        return (point, fraction, weights / sum)
    }

    static func orientation(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ p: SIMD3<Double>) -> Double {
        (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x)
    }

    static func containsProjection(_ triangle: Triangle, _ point: SIMD3<Double>, strictly: Bool = false) -> Bool {
        let values = [orientation(triangle.a, triangle.b, point), orientation(triangle.b, triangle.c, point),
                      orientation(triangle.c, triangle.a, point)]
        return strictly ? values.allSatisfy { $0 < 0 } : values.allSatisfy { $0 <= 0 }
    }

    static func overlaps(_ a: Triangle, _ b: Triangle) -> Bool {
        let first = [a.a, a.b, a.c], second = [b.a, b.b, b.c]
        if first.contains(where: { containsProjection(b, $0, strictly: true) })
            || second.contains(where: { containsProjection(a, $0, strictly: true) }) { return true }
        func liesInsideEdge(_ p: SIMD3<Double>, _ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool {
            let sameA = p.x == a.x && p.z == a.z, sameB = p.x == b.x && p.z == b.z
            return !sameA && !sameB && orientation(a, b, p) == 0
                && p.x >= min(a.x, b.x) && p.x <= max(a.x, b.x)
                && p.z >= min(a.z, b.z) && p.z <= max(a.z, b.z)
        }
        func opposite(_ a: Double, _ b: Double) -> Bool { a < 0 && b > 0 || a > 0 && b < 0 }
        for i in 0..<3 {
            for j in 0..<3 {
                let p = first[i], q = first[(i + 1) % 3], r = second[j], s = second[(j + 1) % 3]
                if opposite(orientation(p, q, r), orientation(p, q, s))
                    && opposite(orientation(r, s, p), orientation(r, s, q)) { return true }
                if liesInsideEdge(p, r, s) || liesInsideEdge(q, r, s)
                    || liesInsideEdge(r, p, q) || liesInsideEdge(s, p, q) { return true }
            }
        }
        return false
    }
}
