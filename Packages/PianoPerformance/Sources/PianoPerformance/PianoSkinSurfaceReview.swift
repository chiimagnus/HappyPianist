import Foundation
import simd

/// Original-triangle intersections in one actually deformed native Float surface.
/// This checks all supplied parts together, including same-finger folds and coplanar overlap.
/// It does not prove solid containment, clearance, body coverage, or safety between frames.
public struct PianoSkinSurfaceReview: Sendable {
    public static let scope = "native-float-surface-intersections/single-frame"

    public enum InputError: Error, Equatable, Sendable {
        case emptyMesh, invalidMaterialIdentity, invalidTriangleIndex
        case repeatedMaterialVertex, duplicateMaterialTriangle
    }
    public enum Status: String, Sendable { case clear, violation, unresolved }
    public enum Kind: String, Sendable {
        case crossing, coplanarOverlap, boundaryContact
    }
    public enum UnresolvedReason: String, Sendable {
        case vertexCountMismatch, nonfiniteVertex, materialPositionMismatch
        case degenerateTriangle, exactArithmeticCapacity
    }
    public struct Intersection: Equatable, Sendable {
        public let firstTriangleIndex: Int
        public let secondTriangleIndex: Int
        public let kind: Kind
    }
    public struct Issue: Sendable {
        public let firstTriangleIndex: Int?
        public let secondTriangleIndex: Int?
        public let vertexIndex: Int?
        public let reason: UnresolvedReason
    }
    public struct Metrics: Sendable {
        public fileprivate(set) var originalVertices = 0
        public fileprivate(set) var originalTriangles = 0
        public fileprivate(set) var aabbCandidatePairs = 0
        public fileprivate(set) var separatedPairs = 0
        public fileprivate(set) var sharedVertexPairs = 0
        public fileprivate(set) var sharedEdgePairs = 0
        public fileprivate(set) var crossingPairs = 0
        public fileprivate(set) var coplanarOverlapPairs = 0
        public fileprivate(set) var boundaryContactPairs = 0
        public fileprivate(set) var unresolvedPairs = 0
        public fileprivate(set) var elapsedSeconds = 0.0
    }
    public struct Report: Sendable {
        public let status: Status
        public let metrics: Metrics
        /// All non-adjacent contacts and violations, in original triangle identities.
        public let intersections: [Intersection]
        public let issues: [Issue]
    }

    private let triangles: [SIMD3<Int>]
    private let materialIDs: [Int]
    private let materialRepresentatives: [Int]
    private let reference: Partition?

    /// Material identities must come from the static source binding, never from posed positions.
    /// Separate render vertices at a real material seam may share an identity.
    public init(triangles: [SIMD3<Int>], materialVertexIDs: [Int]) throws {
        try self.init(triangles: triangles, materialVertexIDs: materialVertexIDs, referenceVertices: nil)
    }

    init(triangles: [SIMD3<Int>], materialVertexIDs: [Int], referenceVertices: [SIMD3<Float>]?) throws {
        guard !triangles.isEmpty, !materialVertexIDs.isEmpty else { throw InputError.emptyMesh }
        guard materialVertexIDs.allSatisfy({ $0 >= 0 }) else { throw InputError.invalidMaterialIdentity }
        var representatives: [Int: Int] = [:]
        materialRepresentatives = materialVertexIDs.enumerated().map { index, id in
            if let existing = representatives[id] { return existing }
            representatives[id] = index
            return index
        }
        var authoredFaces = Set<[Int]>()
        for triangle in triangles {
            let indices = [triangle.x, triangle.y, triangle.z]
            guard indices.allSatisfy(materialVertexIDs.indices.contains) else {
                throw InputError.invalidTriangleIndex
            }
            let ids = indices.map { materialVertexIDs[$0] }.sorted()
            guard ids[0] != ids[1], ids[1] != ids[2] else { throw InputError.repeatedMaterialVertex }
            guard authoredFaces.insert(ids).inserted else { throw InputError.duplicateMaterialTriangle }
        }
        self.triangles = triangles
        materialIDs = materialVertexIDs
        // Reference positions only choose the partition; they never bound a posed face.
        if let vertices = referenceVertices, vertices.count == materialVertexIDs.count,
           vertices.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) {
            reference = Self.tree(triangles.map { Bounds([vertices[$0.x], vertices[$0.y], vertices[$0.z]]) }).partition
        } else {
            reference = nil
        }
    }

    /// Uses exact dyadic predicates for Float coordinates. No distance, area, or adjacency epsilon.
    /// Checked integer overflow remains unresolved; it can never certify a separated pair.
    public func review(vertices: [SIMD3<Float>]) -> Report {
        let start = ContinuousClock.now
        var metrics = Metrics()
        metrics.originalVertices = vertices.count
        metrics.originalTriangles = triangles.count
        var intersections: [Intersection] = [], issues: [Issue] = []
        func finish() -> Report {
            intersections.sort {
                $0.firstTriangleIndex == $1.firstTriangleIndex
                    ? $0.secondTriangleIndex < $1.secondTriangleIndex
                    : $0.firstTriangleIndex < $1.firstTriangleIndex
            }
            let duration = start.duration(to: .now).components
            metrics.elapsedSeconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
            let status: Status = metrics.crossingPairs > 0 || metrics.coplanarOverlapPairs > 0
                ? .violation : issues.isEmpty ? .clear : .unresolved
            return .init(status: status, metrics: metrics, intersections: intersections, issues: issues)
        }
        guard vertices.count == materialIDs.count else {
            issues.append(.init(firstTriangleIndex: nil, secondTriangleIndex: nil,
                                vertexIndex: nil, reason: .vertexCountMismatch))
            return finish()
        }
        for index in vertices.indices {
            let value = vertices[index]
            guard value.x.isFinite, value.y.isFinite, value.z.isFinite else {
                issues.append(.init(firstTriangleIndex: nil, secondTriangleIndex: nil,
                                    vertexIndex: index, reason: .nonfiniteVertex))
                return finish()
            }
            guard value == vertices[materialRepresentatives[index]] else {
                issues.append(.init(firstTriangleIndex: nil, secondTriangleIndex: nil,
                                    vertexIndex: index, reason: .materialPositionMismatch))
                return finish()
            }
        }
        let aligned = Self.alignedPoints(vertices)
        var normals: [Vector] = []
        if aligned != nil { normals.reserveCapacity(triangles.count) }
        var faces: [Face] = []
        faces.reserveCapacity(triangles.count)
        var boxes: [Bounds] = []
        boxes.reserveCapacity(triangles.count)
        for (index, indices) in triangles.enumerated() {
            let points = [vertices[indices.x], vertices[indices.y], vertices[indices.z]]
            do {
                let degenerate: Bool
                if let aligned {
                    let normal = Self.alignedNormal(aligned[indices.x], aligned[indices.y], aligned[indices.z])
                    normals.append(normal)
                    degenerate = normal.isZero
                } else {
                    degenerate = try Self.withLattice(count: 3, point: { points[$0] }) {
                        try Self.normal($0).isZero
                    }
                }
                guard !degenerate else {
                    issues.append(.init(firstTriangleIndex: index, secondTriangleIndex: nil,
                                        vertexIndex: nil, reason: .degenerateTriangle))
                    return finish()
                }
            } catch {
                issues.append(.init(firstTriangleIndex: index, secondTriangleIndex: nil,
                                    vertexIndex: nil, reason: .exactArithmeticCapacity))
                return finish()
            }
            faces.append(.init(points: points,
                materialIDs: [materialIDs[indices.x], materialIDs[indices.y], materialIDs[indices.z]]))
            boxes.append(Bounds(points))
        }
        func inspect(_ a: Int, _ b: Int, stopOnIssue: Bool) -> Bool {
            let first = min(a, b), second = max(a, b)
            guard !boxes[first].separated(from: boxes[second]) else { return true }
            metrics.aabbCandidatePairs += 1
            do {
                let fast = aligned.flatMap {
                    Self.classifyAligned(triangles[first], triangles[second], normals[first], normals[second],
                                         faces[first].materialIDs, faces[second].materialIDs, $0)
                }
                switch try fast ?? Self.classify(faces[first], faces[second]) {
                case .separated: metrics.separatedPairs += 1
                case .sharedVertex: metrics.sharedVertexPairs += 1
                case .sharedEdge: metrics.sharedEdgePairs += 1
                case .contact(let kind):
                    switch kind {
                    case .crossing: metrics.crossingPairs += 1
                    case .coplanarOverlap: metrics.coplanarOverlapPairs += 1
                    case .boundaryContact: metrics.boundaryContactPairs += 1
                    }
                    intersections.append(.init(firstTriangleIndex: first,
                                               secondTriangleIndex: second, kind: kind))
                }
            } catch {
                if stopOnIssue { return false }
                metrics.unresolvedPairs += 1
                issues.append(.init(firstTriangleIndex: first, secondTriangleIndex: second,
                                    vertexIndex: nil, reason: .exactArithmeticCapacity))
            }
            return true
        }
        func scan(_ partition: Partition, bounds: [Bounds], stopOnIssue: Bool) -> Bool {
            let nodes = partition.nodes, order = partition.order
            var pending = [(0, 0)]
            while let (first, second) = pending.popLast() {
                let a = nodes[first], b = nodes[second]
                if bounds[first].separated(from: bounds[second]) { continue }
                if first == second {
                    if a.left >= 0 {
                        pending.append((a.left, a.left))
                        pending.append((a.left, a.right))
                        pending.append((a.right, a.right))
                    } else {
                        for i in a.range {
                            for j in (i + 1)..<a.range.upperBound {
                                guard inspect(order[i], order[j], stopOnIssue: stopOnIssue) else { return false }
                            }
                        }
                    }
                } else if a.left < 0 && b.left < 0 {
                    for i in a.range {
                        for j in b.range {
                            guard inspect(order[i], order[j], stopOnIssue: stopOnIssue) else { return false }
                        }
                    }
                } else if a.left >= 0 && (b.left < 0 || a.range.count >= b.range.count) {
                    pending.append((a.left, second)); pending.append((a.right, second))
                } else {
                    pending.append((first, b.left)); pending.append((first, b.right))
                }
            }
            return true
        }
        if let reference {
            let initial = metrics
            if scan(reference, bounds: reference.refit(boxes), stopOnIssue: true) { return finish() }
            // The dynamically sorted hierarchy owns unresolved issue order.
            // Discard the partial pass, but keep its cost in the outer clock.
            metrics = initial
            intersections.removeAll(keepingCapacity: true)
        }
        let tree = Self.tree(boxes)
        _ = scan(tree.partition, bounds: tree.bounds, stopOnIssue: false)
        return finish()
    }
}

private extension PianoSkinSurfaceReview {
    struct Bounds: Sendable {
        let minimum: SIMD3<Float>
        let maximum: SIMD3<Float>
        init(_ points: [SIMD3<Float>]) {
            minimum = points.reduce(SIMD3(repeating: .infinity), simd_min)
            maximum = points.reduce(SIMD3(repeating: -.infinity), simd_max)
        }
        init(_ minimum: SIMD3<Float>, _ maximum: SIMD3<Float>) {
            self.minimum = minimum; self.maximum = maximum
        }
        init(_ first: Self, _ second: Self) {
            minimum = simd_min(first.minimum, second.minimum)
            maximum = simd_max(first.maximum, second.maximum)
        }
        static func enclosing(_ boxes: [Self], order: [Int], range: Range<Int>) -> Self {
            var result = boxes[order[range.lowerBound]]
            for i in range.dropFirst() { result = Self(result, boxes[order[i]]) }
            return result
        }
        func separated(from other: Self) -> Bool {
            minimum.x > other.maximum.x || maximum.x < other.minimum.x
                || minimum.y > other.maximum.y || maximum.y < other.minimum.y
                || minimum.z > other.maximum.z || maximum.z < other.minimum.z
        }
    }
    struct Face: Sendable {
        let points: [SIMD3<Float>]
        let materialIDs: [Int]
    }
    struct Node: Sendable {
        let range: Range<Int>
        let left: Int
        let right: Int
    }
    struct Partition: Sendable {
        let nodes: [Node]
        let order: [Int]

        func refit(_ boxes: [Bounds]) -> [Bounds] {
            var bounds = Array(repeating: boxes[order[0]], count: nodes.count)
            for (i, node) in nodes.enumerated().reversed() {
                bounds[i] = node.left >= 0 ? Bounds(bounds[node.left], bounds[node.right])
                    : Bounds.enclosing(boxes, order: order, range: node.range)
            }
            return bounds
        }
    }
    static func tree(_ boxes: [Bounds]) -> (partition: Partition, bounds: [Bounds]) {
        var nodes: [Node] = [], bounds: [Bounds] = [], order = Array(boxes.indices)
        func build(_ range: Range<Int>) -> Int {
            let box = Bounds.enclosing(boxes, order: order, range: range)
            let index = nodes.count
            nodes.append(.init(range: range, left: -1, right: -1))
            bounds.append(box)
            if range.count > 8 {
                let span = SIMD3<Double>(box.maximum) - SIMD3<Double>(box.minimum)
                let axis = span.x >= span.y && span.x >= span.z ? 0 : span.y >= span.z ? 1 : 2
                let sorted = order[range].sorted {
                    let a = boxes[$0], b = boxes[$1]
                    let x = Double(a.minimum[axis]) + Double(a.maximum[axis])
                    let y = Double(b.minimum[axis]) + Double(b.maximum[axis])
                    return x == y ? $0 < $1 : x < y
                }
                order.replaceSubrange(range, with: sorted)
                let middle = range.lowerBound + range.count / 2
                let left = build(range.lowerBound..<middle), right = build(middle..<range.upperBound)
                nodes[index] = .init(range: range, left: left, right: right)
            }
            return index
        }
        _ = build(order.indices)
        return (.init(nodes: nodes, order: order), bounds)
    }

    enum ArithmeticError: Error { case capacity }
    struct Vector {
        var x: Int128
        var y: Int128
        var z: Int128
        subscript(_ axis: Int) -> Int128 { axis == 0 ? x : axis == 1 ? y : z }
        var isZero: Bool { x == 0 && y == 0 && z == 0 }
    }
    static func add(_ a: Int128, _ b: Int128) throws -> Int128 {
        let (result, overflow) = a.addingReportingOverflow(b)
        guard !overflow, result != .min else { throw ArithmeticError.capacity }
        return result
    }
    static func subtract(_ a: Int128, _ b: Int128) throws -> Int128 {
        let (result, overflow) = a.subtractingReportingOverflow(b)
        guard !overflow, result != .min else { throw ArithmeticError.capacity }
        return result
    }
    static func multiply(_ a: Int128, _ b: Int128) throws -> Int128 {
        if let x = Int64(exactly: a), let y = Int64(exactly: b) {
            let full = x.multipliedFullWidth(by: y)
            return (Int128(full.high) << 64) | Int128(full.low)
        }
        let (result, overflow) = a.multipliedReportingOverflow(by: b)
        guard !overflow, result != .min else { throw ArithmeticError.capacity }
        return result
    }
    static func difference(_ a: Vector, _ b: Vector) throws -> Vector {
        try .init(x: subtract(a.x, b.x), y: subtract(a.y, b.y), z: subtract(a.z, b.z))
    }
    static func cross(_ a: Vector, _ b: Vector) throws -> Vector {
        try .init(x: subtract(multiply(a.y, b.z), multiply(a.z, b.y)),
                  y: subtract(multiply(a.z, b.x), multiply(a.x, b.z)),
                  z: subtract(multiply(a.x, b.y), multiply(a.y, b.x)))
    }
    static func dot(_ a: Vector, _ b: Vector) throws -> Int128 {
        try add(add(multiply(a.x, b.x), multiply(a.y, b.y)), multiply(a.z, b.z))
    }
    static func normal(_ triangle: UnsafeBufferPointer<Vector>) throws -> Vector {
        try cross(difference(triangle[1], triangle[0]), difference(triangle[2], triangle[0]))
    }

    /// Caller validates finiteness. A zero significand covers both signed zeros.
    @inline(__always)
    private static func dyadic(_ x: Float) -> (magnitude: UInt32, power: Int, negative: Bool) {
        let bits = x.bitPattern
        let exponent = Int((bits >> 23) & 255)
        let fraction = bits & 0x7fffff
        return (exponent == 0 ? fraction : fraction | 0x800000,
                exponent == 0 ? -149 : exponent - 150, bits >> 31 != 0)
    }

    /// Independent positive powers of two per axis preserve all incidence and orientation signs.
    /// Translate and remove exact common powers before predicates, keeping native mesh values small.
    /// ponytail: 极端指数跨度或整数乘积超出 Int128 时明确未决，不以浮点回退放行。
    /// Both callers use three or six points; no temporary pointer escapes this closure.
    static func withLattice<Result>(count: Int, point: (Int) -> SIMD3<Float>,
                                    _ body: (UnsafeBufferPointer<Vector>) throws -> Result) throws -> Result {
        try withUnsafeTemporaryAllocation(of: Vector.self, capacity: count) { result in
            result.initialize(repeating: Vector(x: 0, y: 0, z: 0))
            defer { result.deinitialize() }
            return try withUnsafeTemporaryAllocation(of: Int128.self, capacity: count) { values in
                values.initialize(repeating: 0)
                defer { values.deinitialize() }
                for axis in 0..<3 {
                    var exponent = Int.max
                    for index in 0..<count {
                        let value = dyadic(point(index)[axis])
                        if value.magnitude != 0 { exponent = min(exponent, value.power) }
                    }
                    if exponent == Int.max { exponent = 0 }
                    for index in 0..<count {
                        let value = dyadic(point(index)[axis])
                        if value.magnitude == 0 { values[index] = 0; continue }
                        let mantissa = Int128(value.magnitude)
                        let shift = value.power - exponent
                        guard shift >= 0, shift < 127, mantissa <= Int128.max >> shift else {
                            throw ArithmeticError.capacity
                        }
                        let magnitude = mantissa << shift
                        values[index] = value.negative ? -magnitude : magnitude
                    }
                    let origin = values[0]
                    var shift = Int.max
                    for index in values.indices {
                        values[index] = try subtract(values[index], origin)
                        if values[index] != 0 { shift = min(shift, values[index].magnitude.trailingZeroBitCount) }
                    }
                    if shift == Int.max { shift = 0 }
                    for index in values.indices {
                        let value = values[index] >> shift
                        switch axis {
                        case 0: result[index].x = value
                        case 1: result[index].y = value
                        default: result[index].z = value
                        }
                    }
                }
                return try body(UnsafeBufferPointer(result))
            }
        }
    }

    /// Exact Float dyadics expressed in one lattice per axis. The bounds below
    /// cover the old predicate as well, not just this fast evaluation.
    private static func alignedPoints(_ points: [SIMD3<Float>]) -> [SIMD3<Int64>]? {
        var result = Array(repeating: SIMD3<Int64>.zero, count: points.count)
        for axis in 0..<3 {
            var base = Int.max, high = Int.min
            for p in points {
                let x = dyadic(p[axis])
                if x.magnitude != 0 { base = min(base, x.power); high = max(high, x.power) }
            }
            if base == Int.max { continue }
            // Finite input is already checked. At most 24 mantissa bits and
            // 16 shift bits keep every signed coordinate strictly within 2^40.
            guard high - base <= 16 else { return nil }
            for i in points.indices {
                let d = dyadic(points[i][axis])
                if d.magnitude == 0 { continue }
                let v = Int64(d.magnitude) << (d.power - base)
                result[i][axis] = d.negative ? -v : v
            }
        }
        return result
    }

    /// Differences < 2^41, normal components < 2^83, and three-term dots < 2^126.
    /// The old per-pair lattice can only reduce each axis, so neither plane
    /// predicate could throw here. Positive axis scales preserve its signs.
    private static func alignedNormal(_ a: SIMD3<Int64>, _ b: SIMD3<Int64>, _ c: SIMD3<Int64>) -> Vector {
        let u = b &- a, v = c &- a
        func product(_ x: Int64, _ y: Int64) -> Int128 {
            let p = x.multipliedFullWidth(by: y)
            return (Int128(p.high) << 64) | Int128(p.low)
        }
        return .init(x: product(u.y, v.z) &- product(u.z, v.y),
                     y: product(u.z, v.x) &- product(u.x, v.z),
                     z: product(u.x, v.y) &- product(u.y, v.x))
    }

    @inline(__always)
    private static func alignedSide(_ p: SIMD3<Int64>, _ q: SIMD3<Int64>, _ n: Vector) -> Int128 {
        let d = p &- q
        return (n.x &* Int128(d.x)) &+ (n.y &* Int128(d.y)) &+ (n.z &* Int128(d.z))
    }

    /// Only returns verdicts that the old code reaches before coplanar/slicing
    /// arithmetic. In particular no mesh-scale coordinates enter those paths.
    private static func classifyAligned(_ a: SIMD3<Int>, _ b: SIMD3<Int>, _ na: Vector, _ nb: Vector,
                                        _ ai: [Int], _ bi: [Int], _ xyz: [SIMD3<Int64>]) -> PairResult? {
        let ox = xyz[a.x], oy = xyz[b.x]
        func same(_ a: Int128, _ b: Int128) -> Bool {
            a > 0 ? b > 0 : a < 0 && b < 0
        }
        var shared = 0, sharedA = 0, sharedB = 0, otherA = 0
        for i in 0..<3 {
            if let j = bi.firstIndex(of: ai[i]) {
                shared += 1; sharedA = i; sharedB = j
            } else {
                otherA = i
            }
        }
        if shared == 2 {
            return alignedSide(xyz[a[otherA]], oy, nb) == 0 ? nil : .sharedEdge
        }
        if shared == 1 {
            if same(alignedSide(xyz[a[(sharedA + 1) % 3]], oy, nb),
                    alignedSide(xyz[a[(sharedA + 2) % 3]], oy, nb)) ||
                same(alignedSide(xyz[b[(sharedB + 1) % 3]], ox, na),
                     alignedSide(xyz[b[(sharedB + 2) % 3]], ox, na)) { return .sharedVertex }
            return nil
        }
        let s = alignedSide(ox, oy, nb)
        if same(s, alignedSide(xyz[a.y], oy, nb)) && same(s, alignedSide(xyz[a.z], oy, nb)) {
            return .separated
        }
        let t = alignedSide(oy, ox, na)
        if same(t, alignedSide(xyz[b.y], ox, na)) && same(t, alignedSide(xyz[b.z], ox, na)) {
            return .separated
        }
        return nil
    }

    enum PairResult { case separated, sharedVertex, sharedEdge, contact(Kind) }
    static func straddles(_ values: UnsafeBufferPointer<Int128>) -> Bool {
        values.contains { $0 < 0 } && values.contains { $0 > 0 }
    }
    static func sameStrictSide(_ values: UnsafeBufferPointer<Int128>) -> Bool {
        values.allSatisfy { $0 < 0 } || values.allSatisfy { $0 > 0 }
    }
    static func classify(_ first: Face, _ second: Face) throws -> PairResult {
        try withLattice(count: 6, point: { index in
            index < 3 ? first.points[index] : second.points[index - 3]
        }) { exact -> PairResult in
            let a = UnsafeBufferPointer(rebasing: exact[..<3])
            let b = UnsafeBufferPointer(rebasing: exact[3...])
            let na = try normal(a), nb = try normal(b)
            return try withUnsafeTemporaryAllocation(of: Int128.self, capacity: 6) { signedDistances -> PairResult in
                signedDistances.initialize(repeating: 0)
                defer { signedDistances.deinitialize() }
                for index in 0..<3 { signedDistances[index] = try dot(nb, difference(a[index], b[0])) }
                for index in 0..<3 { signedDistances[index + 3] = try dot(na, difference(b[index], a[0])) }
                let distances = UnsafeBufferPointer(signedDistances)
                let da = UnsafeBufferPointer(rebasing: distances[..<3])
                let db = UnsafeBufferPointer(rebasing: distances[3...])
                if sameStrictSide(da) || sameStrictSide(db) { return .separated }
                var shared = (count: 0, first: 0)
                for index in first.materialIDs.indices where second.materialIDs.contains(first.materialIDs[index]) {
                    if shared.count == 0 { shared.first = index }
                    shared.count += 1
                }
                if da.allSatisfy({ $0 == 0 }) {
                    return try coplanar(a, b, normal: na, shared: shared)
                }
                if shared.count == 2 { return .sharedEdge }
                if shared.count == 1 {
                    let sharedID = first.materialIDs[shared.first]
                    for side in 0..<2 {
                        let ids = side == 0 ? first.materialIDs : second.materialIDs
                        let distances = side == 0 ? da : db
                        var zeroCount = 0, zeroIndex = 0
                        for index in distances.indices where distances[index] == 0 {
                            zeroCount += 1; zeroIndex = index
                        }
                        if zeroCount == 1, ids[zeroIndex] == sharedID, !straddles(distances) {
                            return .sharedVertex
                        }
                    }
                }
                func projected(_ axis: Int) throws -> PairResult {
                    try withUnsafeTemporaryAllocation(of: Fraction.self, capacity: 6) { slices -> PairResult in
                        slices.initialize(repeating: Fraction(0))
                        defer { slices.deinitialize() }
                        let firstSlice = UnsafeMutableBufferPointer(rebasing: slices[..<3])
                        let secondSlice = UnsafeMutableBufferPointer(rebasing: slices[3...])
                        let firstCount = try slice(a, distances: da, axis: axis, into: firstSlice)
                        let secondCount = try slice(b, distances: db, axis: axis, into: secondSlice)
                        // Construct both complete slices before comparing any fractions, preserving capacity failures.
                        let sa = UnsafeBufferPointer(rebasing: UnsafeBufferPointer(firstSlice)[..<firstCount])
                        let sb = UnsafeBufferPointer(rebasing: UnsafeBufferPointer(secondSlice)[..<secondCount])
                        guard let amin = sa.min(), let amax = sa.max(), let bmin = sb.min(), let bmax = sb.max() else {
                            return .separated
                        }
                        let lower = max(amin, bmin), upper = min(amax, bmax)
                        if lower > upper { return .separated }
                        if shared.count == 1, lower == upper, lower == Fraction(a[shared.first][axis]) {
                            return .sharedVertex
                        }
                        return .contact(lower < upper && straddles(da) && straddles(db) ? .crossing : .boundaryContact)
                    }
                }
                let preferred = (try? cross(na, nb)).flatMap { direction in
                    (0..<3).first { direction[$0] != 0 }
                }
                if let preferred, let result = try? projected(preferred) { return result }
                // Any nonzero direction component is an injective coordinate on this line.
                // Compare the exact wide products, without constructing an overflowing cross.
                for axis in 0..<3 where axis != preferred {
                    let j = (axis + 1) % 3, k = (axis + 2) % 3
                    let u = na[j].multipliedFullWidth(by: nb[k])
                    let v = na[k].multipliedFullWidth(by: nb[j])
                    if u.high != v.high || u.low != v.low,
                       let result = try? projected(axis) { return result }
                }
                throw ArithmeticError.capacity
            }
        }
    }
    static func orientation(_ a: Vector, _ b: Vector, _ p: Vector, axes: (Int, Int)) throws -> Int128 {
        let (i, j) = axes
        return try subtract(multiply(subtract(b[i], a[i]), subtract(p[j], a[j])),
                            multiply(subtract(b[j], a[j]), subtract(p[i], a[i])))
    }
    static func coplanar(_ a: UnsafeBufferPointer<Vector>, _ b: UnsafeBufferPointer<Vector>, normal: Vector,
                         shared: (count: Int, first: Int)) throws -> PairResult {
        guard let axis = (0..<3).first(where: { normal[$0] != 0 }) else { throw ArithmeticError.capacity }
        let axes = ((axis + 1) % 3, (axis + 2) % 3)
        var touchesBoundary = false
        for (first, second) in [(a, b), (b, a)] {
            let sign = try orientation(first[0], first[1], first[2], axes: axes) > 0 ? 1 : -1
            for edge in 0..<3 {
                let values = try second.map { point -> Int128 in
                    let value = try orientation(first[edge], first[(edge + 1) % 3], point, axes: axes)
                    return sign > 0 ? value : -value
                }
                let maximum = values.max()!
                if maximum < 0 { return .separated }
                if maximum == 0 { touchesBoundary = true }
            }
        }
        if !touchesBoundary { return .contact(.coplanarOverlap) }
        if shared.count == 2 { return .sharedEdge }
        if shared.count == 1 {
            let common = a[shared.first]
            func samePoint(_ p: Vector, _ q: Vector) -> Bool { p.x == q.x && p.y == q.y && p.z == q.z }
            func contains(_ p: Vector, _ triangle: UnsafeBufferPointer<Vector>) throws -> Bool {
                let sign = try orientation(triangle[0], triangle[1], triangle[2], axes: axes) > 0
                for i in 0..<3 {
                    let value = try orientation(triangle[i], triangle[(i + 1) % 3], p, axes: axes)
                    if sign ? value < 0 : value > 0 { return false }
                }
                return true
            }
            var extends = false
            for point in a where !samePoint(point, common) { if try contains(point, b) { extends = true } }
            for point in b where !samePoint(point, common) { if try contains(point, a) { extends = true } }
            if !extends { return .sharedVertex }
        }
        return .contact(.boundaryContact)
    }

    static func gcd(_ first: Int128, _ second: Int128) -> Int128 {
        // Most native dyadics fit one word; both paths are the same Euclidean algorithm.
        if var a = UInt64(exactly: first.magnitude), var b = UInt64(exactly: second.magnitude) {
            while b != 0 { let remainder = a % b; a = b; b = remainder }
            return Int128(a)
        }
        var a = abs(first), b = abs(second)
        while b != 0 { let remainder = a % b; a = b; b = remainder }
        return a
    }
    struct Fraction: Comparable {
        let numerator: Int128
        let denominator: Int128
        init(_ integer: Int128) { numerator = integer; denominator = 1 }
        init(_ numerator: Int128, _ denominator: Int128) {
            let divisor = PianoSkinSurfaceReview.gcd(numerator, denominator)
            let sign: Int128 = denominator < 0 ? -1 : 1
            self.numerator = numerator / divisor * sign
            self.denominator = denominator / divisor * sign
        }
        init(reducedNumerator: Int128, positiveDenominator: Int128) {
            numerator = reducedNumerator
            denominator = positiveDenominator
        }

        static func < (a: Self, b: Self) -> Bool {
            if a.denominator == b.denominator { return a.numerator < b.numerator }
            let x = a.numerator.multipliedFullWidth(by: b.denominator)
            let y = b.numerator.multipliedFullWidth(by: a.denominator)
            return x.high == y.high ? x.low < y.low : x.high < y.high
        }

    }
    static func slice(_ triangle: UnsafeBufferPointer<Vector>, distances: UnsafeBufferPointer<Int128>, axis: Int,
                      into points: UnsafeMutableBufferPointer<Fraction>) throws -> Int {
        // Three zero-distance vertices, or at most two plane intersections, fit the caller's three slots.
        var count = 0
        for index in triangle.indices where distances[index] == 0 {
            points[count] = Fraction(triangle[index][axis]); count += 1
        }
        for i in 0..<3 {
            let j = (i + 1) % 3, first = distances[i], second = distances[j]
            guard first < 0 && second > 0 || first > 0 && second < 0 else { continue }
            let fraction = try Fraction(first, subtract(first, second))
            let delta = try subtract(triangle[j][axis], triangle[i][axis])
            let divisor = gcd(delta, fraction.denominator)
            let denominator = fraction.denominator / divisor
            let numerator = try add(multiply(triangle[i][axis], denominator),
                                    multiply(delta / divisor, fraction.numerator))
            // After cancelling gcd(delta, denominator), the remaining delta and
            // fraction numerator are both coprime to the remaining denominator.
            points[count] = Fraction(reducedNumerator: numerator, positiveDenominator: denominator); count += 1
        }
        return count
    }
}

extension PianoSkinSurfaceReview {
    /// The stable report fields consumed by the hand/key auditor.
    struct Evidence: Sendable {
        let status: Status
        let intersections: [Intersection]
        let issues: [Issue]
    }

    struct DisjointParts: Sendable {
        fileprivate final class Identity: Sendable {}
        fileprivate struct Cached: Sendable {
            let positions: [SIMD3<Float>]
            let evidence: Evidence
        }
        struct Lane: Sendable {
            fileprivate var owner: Identity?
            fileprivate var first: Cached?
            fileprivate var second: Cached?
            init() {}
        }
        private let identity = Identity()
        private let first, second: PianoSkinSurfaceReview
        private let vertexSplit, triangleSplit, vertexCount: Int

        fileprivate init(_ first: PianoSkinSurfaceReview, _ second: PianoSkinSurfaceReview,
                         vertexSplit: Int, triangleSplit: Int, vertexCount: Int) {
            self.first = first; self.second = second
            self.vertexSplit = vertexSplit; self.triangleSplit = triangleSplit; self.vertexCount = vertexCount
        }

        /// nil delegates to the original full review, including its issue order.
        func evidence(vertices: [SIMD3<Float>], lane: inout Lane) -> Evidence? {
            if lane.owner !== identity {
                lane = Lane()
                lane.owner = identity
            }
            guard vertices.count == vertexCount else { return nil }
            let a = vertices[..<vertexSplit], b = vertices[vertexSplit...]
            guard let aBounds = Self.bounds(a), let bBounds = Self.bounds(b), aBounds.separated(from: bBounds),
                  let left = Self.part(first, a, lane.first), let right = Self.part(second, b, lane.second)
            else { return nil }
            lane.first = left; lane.second = right
            // Each side already sorts by original triangle order. Strict
            // box separation excludes cross-side pairs and touching bounds.
            let pairs = left.evidence.intersections + right.evidence.intersections.map {
                Intersection(firstTriangleIndex: triangleSplit + $0.firstTriangleIndex,
                             secondTriangleIndex: triangleSplit + $0.secondTriangleIndex, kind: $0.kind)
            }
            let violated = left.evidence.status == .violation || right.evidence.status == .violation
            return Evidence(status: violated ? .violation : .clear, intersections: pairs, issues: [])
        }

        private static func bounds(_ x: ArraySlice<SIMD3<Float>>) -> Bounds? {
            var low = x.first!, high = low
            for p in x {
                guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return nil }
                low = simd_min(low, p); high = simd_max(high, p)
            }
            return Bounds(low, high)
        }

        private static func part(_ review: PianoSkinSurfaceReview, _ x: ArraySlice<SIMD3<Float>>,
                                 _ recent: Cached?) -> Cached? {
            if let recent, x.elementsEqual(recent.positions, by: {
                $0.x.bitPattern == $1.x.bitPattern && $0.y.bitPattern == $1.y.bitPattern
                    && $0.z.bitPattern == $1.z.bitPattern
            }) { return recent }
            let positions = Array(x)
            let report = review.review(vertices: positions)
            guard report.issues.isEmpty else { return nil }
            return Cached(positions: positions, evidence: report.evidence)
        }
    }

    func disjointParts(triangleSplit: Int, referenceVertices: [SIMD3<Float>]) throws -> DisjointParts? {
        guard triangleSplit > 0, triangleSplit < triangles.count, referenceVertices.count == materialIDs.count
        else { return nil }
        // Source-ordered chunks only. No searching for a convenient split
        // at runtime, and no cross-part material seam may be factored out.
        let vertexSplit = triangles[triangleSplit...].reduce(materialIDs.count) {
            min($0, $1.x, $1.y, $1.z)
        }
        guard vertexSplit > 0, vertexSplit < materialIDs.count,
              triangles[..<triangleSplit].allSatisfy({ max($0.x, $0.y, $0.z) < vertexSplit }),
              Set(materialIDs[..<vertexSplit]).isDisjoint(with: materialIDs[vertexSplit...])
        else { return nil }
        let a = try Self(triangles: Array(triangles[..<triangleSplit]),
                         materialVertexIDs: Array(materialIDs[..<vertexSplit]),
                         referenceVertices: Array(referenceVertices[..<vertexSplit]))
        let b = try Self(triangles: triangles[triangleSplit...].map { $0 &- SIMD3(repeating: vertexSplit) },
                         materialVertexIDs: Array(materialIDs[vertexSplit...]),
                         referenceVertices: Array(referenceVertices[vertexSplit...]))
        return .init(a, b, vertexSplit: vertexSplit, triangleSplit: triangleSplit, vertexCount: materialIDs.count)
    }
}

extension PianoSkinSurfaceReview.Report {
    var evidence: PianoSkinSurfaceReview.Evidence {
        .init(status: status, intersections: intersections, issues: issues)
    }
}

extension PianoSkinSurfaceReview {
    /// One immutable boundary against a posed, unrelated mesh. Only cross-mesh pairs are
    /// classified; the original exact predicate is shared with the self-contact review.
    /// First indices identify posed faces, second indices identify fixed faces, both unoffset.
    public struct FixedBoundary: Sendable {
        public enum Failure: Error { case invalidFacet(Int) }

        public struct Result: Sendable {
            public let intersections: [Intersection]
            public let issues: [Issue]
            public let testedPairs: Int

            public var status: Status {
                if intersections.contains(where: { $0.kind != .boundaryContact }) { return .violation }
                return issues.isEmpty ? .clear : .unresolved
            }
        }

        private let faces: [Face]
        private let partition: Partition
        private let nodes: [Bounds]
        private let bounds: [Bounds]

        public init(facets: [[SIMD3<Float>]]) throws {
            guard !facets.isEmpty else { throw InputError.emptyMesh }
            for (i, face) in facets.enumerated() {
                guard face.count == 3, face.allSatisfy(Self.finite),
                      try Self.nondegenerate(face) else { throw Failure.invalidFacet(i) }
            }
            faces = facets.map { Face(points: $0, materialIDs: []) }
            bounds = facets.map(Bounds.init)
            (partition, nodes) = PianoSkinSurfaceReview.tree(bounds)
        }

        /// A separated closed box proves there is no intersection at this sample,
        /// not that a mesh is outside a closed solid or clear between samples.
        public func review(vertices: [SIMD3<Float>], triangles: [SIMD3<Int>]) throws -> Result {
            try Task.checkCancellation()
            var low = SIMD3<Float>(repeating: .infinity), high = -low
            for (i, p) in vertices.enumerated() {
                guard Self.finite(p) else {
                    return .init(intersections: [], issues: [.init(firstTriangleIndex: nil,
                        secondTriangleIndex: nil, vertexIndex: i, reason: .nonfiniteVertex)], testedPairs: 0)
                }
                low = simd_min(low, p)
                high = simd_max(high, p)
            }
            guard !triangles.isEmpty, !vertices.isEmpty else { throw InputError.emptyMesh }
            guard triangles.allSatisfy({ simd_reduce_min($0) >= 0 && simd_reduce_max($0) < vertices.count })
            else { throw InputError.invalidTriangleIndex }
            if Bounds(low, high).separated(from: nodes[0]) {
                return .init(intersections: [], issues: [], testedPairs: 0)
            }

            var intersections: [Intersection] = [], issues: [Issue] = [], testedPairs = 0
            var pending: [Int] = [], candidates: [Int] = []
            for (i, t) in triangles.enumerated() {
                if i.isMultiple(of: 256) { try Task.checkCancellation() }
                let a = vertices[t.x], b = vertices[t.y], c = vertices[t.z]
                let box = Bounds(simd_min(a, simd_min(b, c)), simd_max(a, simd_max(b, c)))
                if box.separated(from: nodes[0]) { continue }
                candidates.removeAll(keepingCapacity: true)
                pending.append(0)
                while let index = pending.popLast() {
                    guard !box.separated(from: nodes[index]) else { continue }
                    let n = partition.nodes[index]
                    if n.left >= 0 {
                        pending.append(n.left)
                        pending.append(n.right)
                    } else {
                        for j in n.range {
                            let face = partition.order[j]
                            if !box.separated(from: bounds[face]) { candidates.append(face) }
                        }
                    }
                }
                if candidates.isEmpty { continue }

                let points = [a, b, c]
                do {
                    guard try Self.nondegenerate(points) else {
                        issues.append(.init(firstTriangleIndex: i, secondTriangleIndex: nil,
                                            vertexIndex: nil, reason: .degenerateTriangle))
                        continue
                    }
                } catch {
                    issues.append(.init(firstTriangleIndex: i, secondTriangleIndex: nil,
                                        vertexIndex: nil, reason: .exactArithmeticCapacity))
                    continue
                }
                let moving = Face(points: points, materialIDs: [])
                for j in candidates.sorted() {
                    testedPairs += 1
                    do {
                        if case .contact(let kind) = try PianoSkinSurfaceReview.classify(moving, faces[j]) {
                            intersections.append(.init(firstTriangleIndex: i, secondTriangleIndex: j, kind: kind))
                        }
                    } catch {
                        issues.append(.init(firstTriangleIndex: i, secondTriangleIndex: j,
                                            vertexIndex: nil, reason: .exactArithmeticCapacity))
                    }
                }
            }
            return .init(intersections: intersections, issues: issues, testedPairs: testedPairs)
        }

        private static func finite(_ p: SIMD3<Float>) -> Bool { p.x.isFinite && p.y.isFinite && p.z.isFinite }

        private static func nondegenerate(_ points: [SIMD3<Float>]) throws -> Bool {
            try PianoSkinSurfaceReview.withLattice(count: 3, point: { points[$0] }) {
                try !PianoSkinSurfaceReview.normal($0).isZero
            }
        }
    }
}
