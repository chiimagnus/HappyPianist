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
        private let mesh: Mesh

        public init(triangles: [Triangle]) throws {
            let mesh = try Mesh(triangles)
            guard mesh.edges.allSatisfy({ $0.count == 2 }) else {
                throw GeometryError.inconsistentTopology
            }
            self.mesh = mesh
            minimum = mesh.vertices.reduce(mesh.vertices[0]) { simd_min($0, $1) }
            maximum = mesh.vertices.reduce(mesh.vertices[0]) { simd_max($0, $1) }
        }

        public func signedDistance(to point: SIMD3<Double>) throws -> SurfaceDistance {
            try requireFinite(point)
            var closest = SIMD3<Double>.zero
            var nearest = Double.infinity
            var index = 0
            for (i, face) in mesh.faces.enumerated() {
                let candidate = closestPoint(point, on: face.triangle)
                let squared = simd_length_squared(point - candidate)
                guard squared.isFinite else { throw GeometryError.nonfiniteGeometry }
                if squared < nearest {
                    nearest = squared
                    closest = candidate
                    index = i
                }
            }
            let distance = nearest.squareRoot()
            let normal = mesh.faces[index].normal
            // A surface point has no unique inside/outside derivative; return its authored normal.
            if distance == 0 {
                return .init(signedDistanceMeters: 0, closestPoint: closest, gradient: normal,
                             faceNormal: normal, triangleIndex: index, isInside: false)
            }
            var angle = 0.0
            var compensation = 0.0
            for face in mesh.faces {
                let offsets = [face.triangle.a - point, face.triangle.b - point, face.triangle.c - point]
                let lengths = offsets.map(simd_length)
                guard lengths.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                    throw GeometryError.nonfiniteGeometry
                }
                let a = offsets[0] / lengths[0], b = offsets[1] / lengths[1], c = offsets[2] / lengths[2]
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
                let candidate = closestPoint(point, on: face.triangle)
                let squared = simd_length_squared(point - candidate)
                guard squared.isFinite else { throw GeometryError.nonfiniteGeometry }
                if squared < nearest {
                    nearest = squared
                    closest = candidate
                    selected = index
                }
            }
            let normal = faces[selected].normal
            let gap = simd_dot(point - closest, normal)
            guard gap.isFinite else { throw GeometryError.nonfiniteGeometry }
            return .init(point: closest, geometricNormal: normal, distanceMeters: nearest.squareRoot(),
                         triangleIndex: selected, signedNormalGapMeters: gap)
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
                for point in points { try requireFinite(point) }
                let cross = simd_cross(triangle.b - triangle.a, triangle.c - triangle.a)
                let length = simd_length(cross)
                guard length.isFinite else { throw GeometryError.nonfiniteGeometry }
                guard length > 0 else { throw GeometryError.degenerateTriangle }
                faces.append(.init(triangle: triangle, normal: cross / length,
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

    static func closestPoint(_ point: SIMD3<Double>, on t: Triangle) -> SIMD3<Double> {
        let ab = t.b - t.a, ac = t.c - t.a, ap = point - t.a
        let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
        if d1 <= 0, d2 <= 0 { return t.a }
        let bp = point - t.b, d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
        if d3 >= 0, d4 <= d3 { return t.b }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0, d1 >= 0, d3 <= 0 { return t.a + (d1 / (d1 - d3)) * ab }
        let cp = point - t.c, d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
        if d6 >= 0, d5 <= d6 { return t.c }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0, d2 >= 0, d6 <= 0 { return t.a + (d2 / (d2 - d6)) * ac }
        let va = d3 * d6 - d5 * d4
        if va <= 0, d4 - d3 >= 0, d5 - d6 >= 0 {
            return t.b + ((d4 - d3) / ((d4 - d3) + (d5 - d6))) * (t.c - t.b)
        }
        let denominator = 1 / (va + vb + vc)
        return t.a + (vb * denominator) * ab + (vc * denominator) * ac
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
