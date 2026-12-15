import Foundation
import simd

/// A conservative, single-frame upward-depth check against one complete piano key.
/// All input coordinates are in that key's unscaled local metres; the query direction is local +Y.
/// A clear report proves the original strict 0.05 mm depth gate, not absence of boundary contact,
/// hand self-collision, fixed-piano collision, or collision between successive poses.
public struct PianoSurfaceContactReview: Sendable {
    public typealias Triangle = PianoContactGeometry.Triangle
    public static let scope = "keyboard-only/single-frame/key-local-positive-Y"
    public static let penetrationLimitMillimeters = 0.05

    public enum Status: String, Sendable { case clear, violation, unresolved }
    public enum InputError: Error, Equatable, Sendable { case inwardOrAmbiguousComponent }
    public enum UnresolvedReason: String, Sendable {
        case emptySkin, invalidLimits, invalidSkinTriangle, ambiguousBoundary, workLimit
    }

    public struct Witness: Sendable {
        public let skinTriangleIndex: Int
        public let barycentric: SIMD3<Double>
        public let pointInKey: SIMD3<Double>
        public let depthLowerBoundMeters: Double
        public let depthUpperBoundMeters: Double
        /// The first possible exit facet; nil when simultaneous event ordering is unresolved.
        public let exitTriangleIndex: Int?
    }

    public struct Issue: Sendable {
        public let skinTriangleIndex: Int
        public let reason: UnresolvedReason
    }

    public struct Metrics: Sendable {
        public fileprivate(set) var originalSkinTriangles = 0
        public fileprivate(set) var originalKeyTriangles = 0
        public fileprivate(set) var reviewedTriangles = 0
        public fileprivate(set) var clearTriangles = 0
        public fileprivate(set) var violatingTriangles = 0
        public fileprivate(set) var unresolvedTriangles = 0
        public fileprivate(set) var whollySeparatedTriangles = 0
        public fileprivate(set) var depthBoundedTriangles = 0
        public fileprivate(set) var pointQueries = 0
        public fileprivate(set) var pointFacetTests = 0
        public fileprivate(set) var separationFacetTests = 0
        public fileprivate(set) var depthBoundFacetTests = 0
        public fileprivate(set) var subdividedPatches = 0
        public fileprivate(set) var pointQuerySeconds = 0.0
        public fileprivate(set) var separationSeconds = 0.0
        public fileprivate(set) var elapsedSeconds = 0.0
    }

    public struct Report: Sendable {
        public let status: Status
        public let metrics: Metrics
        /// Strongest proved witnesses up to maximumStoredResults (32 by default); not a whole-surface maximum.
        public let witnesses: [Witness]
        /// Unresolved examples up to maximumStoredResults; metrics retains the complete unresolved count.
        public let issues: [Issue]
    }

    private let faces: [Face]
    private let nodes: [Node]
    public var keyTriangleCount: Int { faces.count }

    /// Requires the complete, outward-oriented, closed source triangles of one key.
    /// Exact shared-edge closure and positive component volume are checked without welding tolerances.
    /// This is not a repair/importer for arbitrary self-intersecting meshes or cavity-shell models.
    public init(keyTriangles: [Triangle]) throws {
        _ = try PianoContactGeometry.ClosedSurface(triangles: keyTriangles)
        try Self.requirePositiveComponents(keyTriangles)
        faces = keyTriangles.map(Face.init)
        nodes = Self.makeTree(faces)
    }

    /// Source triangle order is retained in every witness. No source facet or skin triangle is dropped.
    /// Subdivision only seeks witnesses or conservative bounds; exhausted work remains unresolved.
    public func review(
        skinTriangles: [Triangle],
        maximumSubdivisionDepth: Int = 4,
        maximumFacetTests: Int = 2_000_000,
        maximumStoredResults: Int = 32
    ) -> Report {
        reviewIndexed(
            skinTriangleCount: skinTriangles.count, knownSeparated: 0,
            entries: skinTriangles.enumerated(), maximumSubdivisionDepth: maximumSubdivisionDepth,
            maximumFacetTests: maximumFacetTests, maximumStoredResults: maximumStoredResults)
    }

    func reviewIndexed<S: Sequence>(
        skinTriangleCount: Int, knownSeparated: Int, entries: S,
        maximumSubdivisionDepth: Int = 4, maximumFacetTests: Int = 2_000_000,
        maximumStoredResults: Int = Int.max
    ) -> Report where S.Element == (offset: Int, element: Triangle) {
        let start = ContinuousClock.now
        var state = Work(maximumFacetTests: maximumFacetTests)
        state.metrics.originalSkinTriangles = skinTriangleCount
        state.metrics.originalKeyTriangles = faces.count
        guard skinTriangleCount > 0 else {
            return .init(status: .unresolved, metrics: state.metrics, witnesses: [],
                         issues: [.init(skinTriangleIndex: -1, reason: .emptySkin)])
        }
        guard (0...10).contains(maximumSubdivisionDepth), maximumFacetTests > 0, maximumStoredResults > 0 else {
            return .init(status: .unresolved, metrics: state.metrics, witnesses: [],
                         issues: [.init(skinTriangleIndex: -1, reason: .invalidLimits)])
        }
        var witnesses: [Witness] = [], issues: [Issue] = []
        // Each omitted root would exit before consuming work; every retained identity stays authored.
        state.metrics.reviewedTriangles = knownSeparated
        state.metrics.clearTriangles = knownSeparated
        state.metrics.whollySeparatedTriangles = knownSeparated
        for (index, triangle) in entries {
            state.metrics.reviewedTriangles += 1
            let outcome: Outcome
            if !Self.validSkin(triangle) {
                outcome = .unresolved(.invalidSkinTriangle)
            } else {
                outcome = inspect(triangle, index: index, maximumDepth: maximumSubdivisionDepth, state: &state)
            }
            switch outcome {
            case .clear(let separated, let bounded):
                state.metrics.clearTriangles += 1
                if separated { state.metrics.whollySeparatedTriangles += 1 }
                if bounded { state.metrics.depthBoundedTriangles += 1 }
            case .violation(let witness):
                state.metrics.violatingTriangles += 1
                witnesses.append(witness)
                if maximumStoredResults != Int.max {
                    witnesses.sort { $0.depthLowerBoundMeters > $1.depthLowerBoundMeters }
                    if witnesses.count > maximumStoredResults { witnesses.removeLast() }
                }
            case .unresolved(let reason):
                state.metrics.unresolvedTriangles += 1
                if issues.count < maximumStoredResults { issues.append(.init(skinTriangleIndex: index, reason: reason)) }
            }
        }
        if maximumStoredResults == Int.max { witnesses.sort { $0.depthLowerBoundMeters > $1.depthLowerBoundMeters } }
        state.metrics.elapsedSeconds = Self.seconds(start.duration(to: .now))
        let status: Status = !witnesses.isEmpty ? .violation
            : state.metrics.unresolvedTriangles > 0 ? .unresolved : .clear
        return .init(status: status, metrics: state.metrics, witnesses: witnesses, issues: issues)
    }
    // Used only within the finite repeated-basis proof. Each local point differs
    // from its shared reference + translation by at most slack in every component.
    func separatedTranslatedBox(
        _ lo: SIMD3<Double>, _ hi: SIMD3<Double>,
        by shift: SIMD3<Double>, slack: Double
    ) -> Bool {
        let box = nodes[0].bounds
        for axis in 0..<3 {
            if ((lo[axis] + shift[axis]).nextDown - slack).nextDown > box.maximum[axis]
                || ((hi[axis] + shift[axis]).nextUp + slack).nextUp < box.minimum[axis]
            {
                return true
            }
        }
        return false
    }

    static func certifiesTranslatedTriangle(
        _ a: SIMD3<Double>, _ b: SIMD3<Double>,
        _ c: SIMD3<Double>, slack: Double
    ) -> Bool {
        // Translation cancels from deltas. Allow both vertices' errors and the
        // baseline and reference subtraction roundings before using the old cross intervals.
        let width = 4 * slack
        func edge(_ v: SIMD3<Double>) -> Point {
            func box(_ x: Double) -> Interval { .init((x - width).nextDown, (x + width).nextUp) }
            return .init(box(v.x), box(v.y), box(v.z))
        }
        let n = Point.cross(edge(b - a), edge(c - a))
        return n.finite && (!n.x.hasZero || !n.y.hasZero || !n.z.hasZero)
    }
}

private extension PianoSurfaceContactReview {
    struct Interval: Sendable {
        let low: Double
        let high: Double
        init(_ value: Double) { low = value; high = value }
        init(_ low: Double, _ high: Double) { self.low = low; self.high = high }
        var finite: Bool { low.isFinite && high.isFinite && low <= high }
        var zero: Bool { low == 0 && high == 0 }
        var hasZero: Bool { low <= 0 && high >= 0 }
        static func + (a: Self, b: Self) -> Self {
            if a.zero { return b }; if b.zero { return a }
            return .init((a.low + b.low).nextDown, (a.high + b.high).nextUp)
        }
        static func - (a: Self, b: Self) -> Self {
            if b.zero { return a }
            if a.low == a.high, b.low == b.high, a.low == b.low { return .init(0) }
            return .init((a.low - b.high).nextDown, (a.high - b.low).nextUp)
        }
        static func * (a: Self, b: Self) -> Self {
            if a.zero || b.zero { return .init(0) }
            let p0 = a.low * b.low, p1 = a.low * b.high
            let p2 = a.high * b.low, p3 = a.high * b.high
            var low = p0, high = p0
            if p1 < low { low = p1 }; if high < p1 { high = p1 }
            if p2 < low { low = p2 }; if high < p2 { high = p2 }
            if p3 < low { low = p3 }; if high < p3 { high = p3 }
            return .init(low.nextDown, high.nextUp)
        }
        static func / (a: Self, b: Self) -> Self {
            guard !b.hasZero else { return .init(-.infinity, .infinity) }
            if a.zero { return .init(0) }
            return a * .init((1 / b.high).nextDown, (1 / b.low).nextUp)
        }
    }

    struct Point: Sendable {
        let x: Interval
        let y: Interval
        let z: Interval
        init(_ value: SIMD3<Double>) { x = .init(value.x); y = .init(value.y); z = .init(value.z) }
        init(_ x: Interval, _ y: Interval, _ z: Interval) { self.x = x; self.y = y; self.z = z }
        var finite: Bool { x.finite && y.finite && z.finite }
        var lower: SIMD3<Double> { [x.low, y.low, z.low] }
        var upper: SIMD3<Double> { [x.high, y.high, z.high] }
        var middle: SIMD3<Double> { lower + (upper - lower) * 0.5 }
        static func + (a: Self, b: Self) -> Self { .init(a.x + b.x, a.y + b.y, a.z + b.z) }
        static func - (a: Self, b: Self) -> Self { .init(a.x - b.x, a.y - b.y, a.z - b.z) }
        static func * (a: Self, b: Double) -> Self {
            .init(a.x * .init(b), a.y * .init(b), a.z * .init(b))
        }
        static func cross(_ a: Self, _ b: Self) -> Self {
            .init(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        }
        static func dot(_ a: Self, _ b: Self) -> Interval { a.x * b.x + a.y * b.y + a.z * b.z }
    }

    struct Bounds: Sendable {
        var minimum: SIMD3<Double>
        var maximum: SIMD3<Double>
        init(_ points: [Point]) {
            minimum = points.reduce(SIMD3(repeating: .infinity)) { simd_min($0, $1.lower) }
            maximum = points.reduce(SIMD3(repeating: -.infinity)) { simd_max($0, $1.upper) }
        }
        init(_ triangle: Triangle) {
            minimum = simd_min(simd_min(triangle.a, triangle.b), triangle.c)
            maximum = simd_max(simd_max(triangle.a, triangle.b), triangle.c)
        }
        init(_ values: [Bounds]) {
            minimum = values.reduce(SIMD3(repeating: .infinity)) { simd_min($0, $1.minimum) }
            maximum = values.reduce(SIMD3(repeating: -.infinity)) { simd_max($0, $1.maximum) }
        }
        func separated(from b: Self) -> Bool {
            minimum.x > b.maximum.x || maximum.x < b.minimum.x
                || minimum.y > b.maximum.y || maximum.y < b.minimum.y
                || minimum.z > b.maximum.z || maximum.z < b.minimum.z
        }
        func missesUpwardRay(_ p: Point) -> Bool {
            p.x.low > maximum.x || p.x.high < minimum.x
                || p.z.low > maximum.z || p.z.high < minimum.z || p.y.low > maximum.y
        }
    }

    struct Face: Sendable {
        let points: [Point]
        let vertices: [SIMD3<Double>]
        let bounds: Bounds
        let normal: Point
        let projectedLine: Bool
        init(_ t: Triangle) {
            vertices = [t.a, t.b, t.c]
            points = vertices.map(Point.init)
            bounds = Bounds(points)
            normal = .cross(points[1] - points[0], points[2] - points[0])
            let p = vertices.map { SIMD2($0.x, $0.z) }
            projectedLine = p[0] == p[1] || p[1] == p[2] || p[2] == p[0]
                || p.allSatisfy { $0.x == p[0].x } || p.allSatisfy { $0.y == p[0].y }
        }
    }

    struct Node: Sendable {
        let bounds: Bounds
        let indices: [Int]
        let left: Int
        let right: Int
    }

    struct Patch {
        let barycentric: [SIMD3<Double>]
        let depth: Int
        func points(on t: Triangle) -> [Point] { barycentric.map { Self.point($0, on: t) } }
        static func point(_ b: SIMD3<Double>, on t: Triangle) -> Point {
            if b == [1, 0, 0] { return Point(t.a) }
            if b == [0, 1, 0] { return Point(t.b) }
            if b == [0, 0, 1] { return Point(t.c) }
            return Point(t.a) * b.x + Point(t.b) * b.y + Point(t.c) * b.z
        }
        var probes: [SIMD3<Double>] {
            let a = barycentric[0], b = barycentric[1], c = barycentric[2]
            return [a, b, c, (a + b) * 0.5, (b + c) * 0.5, (c + a) * 0.5,
                    a * 0.5 + b * 0.25 + c * 0.25, a * 0.25 + b * 0.5 + c * 0.25,
                    a * 0.25 + b * 0.25 + c * 0.5]
        }
        var children: [Patch] {
            let a = barycentric[0], b = barycentric[1], c = barycentric[2]
            let ab = (a + b) * 0.5, bc = (b + c) * 0.5, ca = (c + a) * 0.5
            return [[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]].map {
                .init(barycentric: $0, depth: depth + 1)
            }
        }
    }

    enum PointResult {
        case outside
        case inside(depth: Interval, exit: Int?)
        case unresolved
    }
    enum Outcome {
        case clear(separated: Bool, bounded: Bool)
        case violation(Witness)
        case unresolved(UnresolvedReason)
    }
    struct Work {
        let maximumFacetTests: Int
        var metrics = Metrics()
        var exhausted: Bool { metrics.pointFacetTests + metrics.separationFacetTests + metrics.depthBoundFacetTests >= maximumFacetTests }
    }
    struct Event {
        let height: Interval
        let sign: Int
        let face: Int
    }

    static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    static func validSkin(_ t: Triangle) -> Bool {
        let a = Point(t.a), b = Point(t.b), c = Point(t.c)
        guard a.finite, b.finite, c.finite else { return false }
        let n = Point.cross(b - a, c - a)
        return n.finite && (!n.x.hasZero || !n.y.hasZero || !n.z.hasZero)
    }

    static func makeTree(_ faces: [Face]) -> [Node] {
        var nodes: [Node] = []
        func build(_ ids: [Int]) -> Int {
            let bounds = Bounds(ids.map { faces[$0].bounds }), index = nodes.count
            nodes.append(.init(bounds: bounds, indices: [], left: -1, right: -1))
            if ids.count <= 8 {
                nodes[index] = .init(bounds: bounds, indices: ids, left: -1, right: -1)
            } else {
                let span = bounds.maximum - bounds.minimum
                let axis = span.x >= span.y && span.x >= span.z ? 0 : span.y >= span.z ? 1 : 2
                let sorted = ids.sorted {
                    faces[$0].bounds.minimum[axis] + faces[$0].bounds.maximum[axis]
                        < faces[$1].bounds.minimum[axis] + faces[$1].bounds.maximum[axis]
                }
                let middle = sorted.count / 2
                let left = build(Array(sorted[..<middle])), right = build(Array(sorted[middle...]))
                nodes[index] = .init(bounds: bounds, indices: [], left: left, right: right)
            }
            return index
        }
        _ = build(Array(faces.indices))
        return nodes
    }

    static func requirePositiveComponents(_ triangles: [Triangle]) throws {
        struct Edge: Hashable { let a: Int; let b: Int }
        var vertexIDs: [SIMD3<Double>: Int] = [:], edgeOwner: [Edge: Int] = [:]
        var neighbours = Array(repeating: [Int](), count: triangles.count)
        for (i, t) in triangles.enumerated() {
            let ids = [t.a, t.b, t.c].map { point -> Int in
                if let id = vertexIDs[point] { return id }
                let id = vertexIDs.count
                vertexIDs[point] = id
                return id
            }
            for j in 0..<3 {
                let a = ids[j], b = ids[(j + 1) % 3], edge = Edge(a: min(a, b), b: max(a, b))
                if let other = edgeOwner[edge] {
                    neighbours[i].append(other); neighbours[other].append(i)
                } else { edgeOwner[edge] = i }
            }
        }
        var visited = Set<Int>()
        for seed in triangles.indices where !visited.contains(seed) {
            let origin = Point(triangles[seed].a)
            var queue = [seed], volume = Interval(0)
            visited.insert(seed)
            while let i = queue.popLast() {
                let t = triangles[i]
                volume = volume + Point.dot(Point(t.a) - origin,
                    Point.cross(Point(t.b) - origin, Point(t.c) - origin))
                for neighbour in neighbours[i] where visited.insert(neighbour).inserted {
                    queue.append(neighbour)
                }
            }
            guard volume.finite, volume.low > 0 else { throw InputError.inwardOrAmbiguousComponent }
        }
    }

    func inspect(_ triangle: Triangle, index: Int, maximumDepth: Int, state: inout Work) -> Outcome {
        // The original root patch uses these exact vertices. Prove its existing fast exits
        // before allocating subdivision work; validSkin has already rejected invalid facets.
        let rootBounds = Bounds(triangle)
        if rootBounds.separated(from: nodes[0].bounds) { return .clear(separated: true, bounded: false) }
        let rootDepthMM = (Interval(nodes[0].bounds.maximum.y) - Interval(rootBounds.minimum.y)) * Interval(1000)
        if rootDepthMM.finite, rootDepthMM.high < Self.penetrationLimitMillimeters {
            return .clear(separated: false, bounded: true)
        }
        var queue = [Patch(barycentric: [[1, 0, 0], [0, 1, 0], [0, 0, 1]], depth: 0)]
        var cache: [SIMD3<Double>: PointResult] = [:]
        var unresolved = false, allSeparated = true, usedDepthBound = false
        while let patch = queue.popLast() {
            let points = patch.points(on: triangle), bounds = Bounds(points)
            guard points.allSatisfy(\.finite) else { return .unresolved(.invalidSkinTriangle) }
            if bounds.separated(from: nodes[0].bounds) { continue }
            let upperDepthMM = (Interval(nodes[0].bounds.maximum.y) - Interval(bounds.minimum.y)) * Interval(1000)
            if upperDepthMM.finite, upperDepthMM.high < Self.penetrationLimitMillimeters {
                usedDepthBound = true
                allSeparated = false
                continue
            }
            if state.exhausted { return .unresolved(.workLimit) }
            let start = ContinuousClock.now
            let separated = boundarySeparated(points, bounds: bounds, state: &state)
            state.metrics.separationSeconds += Self.seconds(start.duration(to: .now))
            var hasOutsideAnchor = false
            for barycentric in patch.probes {
                let result: PointResult
                if let saved = cache[barycentric] { result = saved }
                else {
                    let point = Patch.point(barycentric, on: triangle)
                    let start = ContinuousClock.now
                    result = upwardDepth(at: point, state: &state)
                    state.metrics.pointQuerySeconds += Self.seconds(start.duration(to: .now))
                    cache[barycentric] = result
                }
                switch result {
                case .outside:
                    hasOutsideAnchor = true
                case .inside(let depth, let exit):
                    let lowerMM = depth * Interval(1000)
                    if lowerMM.finite, lowerMM.low >= Self.penetrationLimitMillimeters {
                        return .violation(.init(skinTriangleIndex: index, barycentric: barycentric,
                            pointInKey: triangle.a * barycentric.x + triangle.b * barycentric.y + triangle.c * barycentric.z,
                            depthLowerBoundMeters: depth.low, depthUpperBoundMeters: depth.high,
                            exitTriangleIndex: exit))
                    }
                case .unresolved: break
                }
                if separated && hasOutsideAnchor { break }
                if state.exhausted { break }
            }
            if separated && hasOutsideAnchor { continue }
            allSeparated = false
            if state.exhausted { return .unresolved(.workLimit) }
            if patch.depth == maximumDepth {
                if locallyShallow(points, bounds: bounds, state: &state) { usedDepthBound = true }
                else if state.exhausted { return .unresolved(.workLimit) }
                else { unresolved = true }
            }
            else {
                state.metrics.subdividedPatches += 1
                queue.append(contentsOf: patch.children)
            }
        }
        return unresolved ? .unresolved(.ambiguousBoundary)
            : .clear(separated: allSeparated, bounded: usedDepthBound)
    }


    // Any interior point exits on an authored facet above the patch's XZ projection.
    // Bound every possible exit, including overlapping components; no winding sample is promoted to a proof.
    func locallyShallow(_ points: [Point], bounds: Bounds, state: inout Work) -> Bool {
        var queue = [0]
        func projectedMiss(_ b: Bounds) -> Bool {
            bounds.minimum.x > b.maximum.x || bounds.maximum.x < b.minimum.x
                || bounds.minimum.z > b.maximum.z || bounds.maximum.z < b.minimum.z
                || bounds.minimum.y > b.maximum.y
        }
        while let index = queue.popLast() {
            let node = nodes[index]
            if projectedMiss(node.bounds) { continue }
            if node.left >= 0 { queue.append(node.left); queue.append(node.right); continue }
            for i in node.indices {
                let face = faces[i]
                if projectedMiss(face.bounds) { continue }
                if state.exhausted { return false }
                state.metrics.depthBoundFacetTests += 1
                let box = Interval(face.bounds.maximum.y) - Interval(bounds.minimum.y)
                guard box.finite else { return false }
                var upper = box.high
                let ny = face.normal.y
                if ny.finite, !ny.hasZero {
                    let heights = points.map { Point.dot(face.normal, face.points[0] - $0) / ny }
                    guard heights.allSatisfy(\.finite) else { return false }
                    upper = min(upper, heights.map(\.high).max()!)
                    if (Interval(upper) * Interval(1000)).high >= Self.penetrationLimitMillimeters,
                       let projected = Self.projectedHeightUpper(points, face: face, heights: heights) {
                        upper = min(upper, projected)
                    }
                }
                let millimeters = Interval(upper) * Interval(1000)
                guard millimeters.finite, millimeters.high < Self.penetrationLimitMillimeters else { return false }
            }
        }
        return true
    }

    // Maximize the affine exit height on the two projected triangles' intersection.
    // In patch barycentric coordinates it is a bounded polygon. Every possible vertex is
    // an intersection of two boundary lines; interval Cramer's rule encloses its location.
    // An uncertain parallel pair falls back to the coarser whole-patch bound.
    static func projectedHeightUpper(_ points: [Point], face: Face, heights: [Interval]) -> Double? {
        struct HalfPlane {
            let a: Interval
            let b: Interval
            let c: Interval
            func at(_ u: Interval, _ v: Interval) -> Interval { a * u + b * v + c }
        }
        var rows = [
            HalfPlane(a: .init(1), b: .init(0), c: .init(0)),
            HalfPlane(a: .init(0), b: .init(1), c: .init(0)),
            HalfPlane(a: .init(-1), b: .init(-1), c: .init(1))
        ]
        let sign = Interval(face.normal.y.high < 0 ? 1 : -1)
        for i in 0..<3 {
            let side = points.map { orientation(face.points[i], face.points[(i + 1) % 3], $0) * sign }
            guard side.allSatisfy(\.finite) else { return nil }
            if side.allSatisfy({ $0.high < 0 }) { return 0 }
            if side.allSatisfy({ $0.low >= 0 }) { continue }
            rows.append(.init(a: side[1] - side[0], b: side[2] - side[0], c: side[0]))
        }
        var upper = 0.0
        for i in rows.indices {
            for j in rows.indices where j > i {
                let x = rows[i], y = rows[j], determinant = x.a * y.b - y.a * x.b
                guard determinant.finite else { return nil }
                if determinant.zero { continue }
                guard !determinant.hasZero else { return nil }
                let rawU = (x.b * y.c - y.b * x.c) / determinant
                let rawV = (x.c * y.a - y.c * x.a) / determinant
                guard rawU.finite, rawV.finite else { return nil }
                if rawU.high < 0 || rawU.low > 1 || rawV.high < 0 || rawV.low > 1 { continue }
                let u = Interval(max(0, rawU.low), min(1, rawU.high))
                let v = Interval(max(0, rawV.low), min(1, rawV.high))
                let sides = rows.map { $0.at(u, v) }
                guard sides.allSatisfy(\.finite) else { return nil }
                if sides.contains(where: { $0.high < 0 }) { continue }
                let height = heights[0] + (heights[1] - heights[0]) * u + (heights[2] - heights[0]) * v
                guard height.finite else { return nil }
                upper = max(upper, height.high)
            }
        }
        return upper
    }

    func boundarySeparated(_ points: [Point], bounds: Bounds, state: inout Work) -> Bool {
        var queue = [0]
        while let index = queue.popLast() {
            let node = nodes[index]
            if bounds.separated(from: node.bounds) { continue }
            if node.left >= 0 { queue.append(node.left); queue.append(node.right); continue }
            for i in node.indices {
                if bounds.separated(from: faces[i].bounds) { continue }
                if state.exhausted { return false }
                state.metrics.separationFacetTests += 1
                if !Self.separated(points, faces[i]) { return false }
            }
        }
        return true
    }

    static func separated(_ first: [Point], _ second: Face) -> Bool {
        let a0 = first[0].middle, a1 = first[1].middle, a2 = first[2].middle
        let b = second.vertices, p = second.points
        let aAB = a1 - a0, aBC = a2 - a1, aCA = a0 - a2
        let bAB = b[1] - b[0], bBC = b[2] - b[1], bCA = b[0] - b[2]
        let na = simd_cross(aAB, aBC), nb = simd_cross(bAB, bBC)
        func gap(_ raw: SIMD3<Double>) -> Bool {
            let scale = max(abs(raw.x), max(abs(raw.y), abs(raw.z)))
            guard scale.isFinite, scale > 0 else { return false }
            let axis = Point(raw / scale)
            let a = Point.dot(first[0], axis), b = Point.dot(first[1], axis), c = Point.dot(first[2], axis)
            let d = Point.dot(p[0], axis), e = Point.dot(p[1], axis), f = Point.dot(p[2], axis)
            guard a.finite, b.finite, c.finite, d.finite, e.finite, f.finite else { return false }
            return min(a.low, b.low, c.low) > max(d.high, e.high, f.high)
                || min(d.low, e.low, f.low) > max(a.high, b.high, c.high)
        }
        func edgeAxes(_ edge: SIMD3<Double>) -> Bool {
            gap(simd_cross(edge, bAB)) || gap(simd_cross(edge, bBC)) || gap(simd_cross(edge, bCA))
        }
        if gap(na) || gap(nb) { return true }
        if edgeAxes(aAB) || edgeAxes(aBC) || edgeAxes(aCA) { return true }
        // Coplanar triangles also need axes lying in their plane.
        return gap(simd_cross(na, aAB)) || gap(simd_cross(na, aBC)) || gap(simd_cross(na, aCA))
            || gap(simd_cross(nb, bAB)) || gap(simd_cross(nb, bBC)) || gap(simd_cross(nb, bCA))
    }

    static func orientation(_ a: Point, _ b: Point, _ p: Point) -> Interval {
        (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x)
    }

    func upwardDepth(at point: Point, state: inout Work) -> PointResult {
        state.metrics.pointQueries += 1
        guard point.finite else { return .unresolved }
        if Bounds([point]).separated(from: nodes[0].bounds) { return .outside }
        var events: [Event] = [], queue = [0], winding = 0
        while let index = queue.popLast() {
            let node = nodes[index]
            if node.bounds.missesUpwardRay(point) { continue }
            if node.left >= 0 { queue.append(node.left); queue.append(node.right); continue }
            for i in node.indices {
                let face = faces[i]
                if face.bounds.missesUpwardRay(point) { continue }
                if state.exhausted { return .unresolved }
                state.metrics.pointFacetTests += 1
                let p = face.points
                let sides = [Self.orientation(p[0], p[1], point), Self.orientation(p[1], p[2], point),
                             Self.orientation(p[2], p[0], point)]
                guard sides.allSatisfy(\.finite) else { return .unresolved }
                if face.projectedLine {
                    // A vertical facet can only be excluded when the ray is provably off its projected line.
                    if sides.contains(where: { $0.low > 0 || $0.high < 0 }) { continue }
                    return .unresolved
                }
                let ny = face.normal.y
                guard ny.finite, !ny.hasZero else {
                    if sides.contains(where: { $0.low > 0 }) && sides.contains(where: { $0.high < 0 }) { continue }
                    return .unresolved
                }
                let positiveProjection = ny.high < 0
                if sides.contains(where: { positiveProjection ? $0.high < 0 : $0.low > 0 }) { continue }
                guard sides.allSatisfy({ positiveProjection ? $0.low > 0 : $0.high < 0 }) else { return .unresolved }
                let height = Point.dot(face.normal, p[0] - point) / ny
                guard height.finite else { return .unresolved }
                if height.high < 0 { continue }
                guard height.low > 0 else { return .unresolved }
                let sign = ny.low > 0 ? 1 : -1
                winding += sign
                events.append(.init(height: height, sign: sign, face: i))
            }
        }
        if winding == 0 { return .outside }
        guard winding > 0 else { return .unresolved }
        events.sort { $0.height.low < $1.height.low }
        var index = 0, firstPossible: Double?, exitFace: Int?
        while index < events.count {
            let begin = index, low = events[index].height.low
            var high = events[index].height.high, exits = 0, change = 0
            repeat {
                high = max(high, events[index].height.high)
                exits += max(0, events[index].sign)
                change += events[index].sign
                index += 1
            } while index < events.count && events[index].height.low <= high
            if firstPossible == nil, winding - exits <= 0 {
                firstPossible = low
                if index - begin == 1 { exitFace = events[begin].face }
            }
            winding -= change
            if winding == 0, let lower = firstPossible {
                return .inside(depth: .init(max(0, lower), high), exit: exitFace)
            }
            if winding < 0 { return .unresolved }
        }
        return .unresolved
    }
}
