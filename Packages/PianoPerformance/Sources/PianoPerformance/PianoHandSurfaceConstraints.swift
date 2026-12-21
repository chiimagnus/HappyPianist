import Foundation
import simd

/// Complete original endpoint geometry, driven by the caller's verified native Float deformation.
/// It does not certify the path between endpoints, solid containment, or hand/body coverage.
public struct PianoHandSurfaceConstraints: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case invalidTopology, invalidKey, invalidMaterialMapping, inconsistentMaterialIdentity
    }
    public struct Part: Sendable {
        public enum Hand: Sendable { case left, right }
        public let id: String
        public let triangles: Range<Int>
        let hand: Hand?
        let isOverlay: Bool

        public init(id: String, triangles: Range<Int>, hand: Hand? = nil, isOverlay: Bool = false) {
            self.id = id; self.triangles = triangles; self.hand = hand; self.isOverlay = isOverlay
        }
    }
    public struct Key: Sendable {
        public let surfaceIndex: Int
        public let contactToKey: simd_double4x4
        let review: PianoSurfaceContactReview
        public init(surfaceIndex: Int, contactToKey: simd_double4x4,
                    originalLocalTriangles: [PianoContactGeometry.Triangle]) throws {
            try self.init(surfaceIndex: surfaceIndex, contactToKey: contactToKey,
                          review: PianoSurfaceContactReview(keyTriangles: originalLocalTriangles))
        }

        /// The closed shape and its search index stay in the original key-local space.
        public func reposed(contactToKey: simd_double4x4) throws -> Self {
            try .init(surfaceIndex: surfaceIndex, contactToKey: contactToKey, review: review)
        }

        private init(surfaceIndex: Int, contactToKey: simd_double4x4,
                     review: @autoclosure () throws -> PianoSurfaceContactReview) throws {
            guard surfaceIndex >= 0, (0..<4).allSatisfy({ i in (0..<4).allSatisfy { contactToKey[i][$0].isFinite } }),
                  contactToKey[0].w == 0, contactToKey[1].w == 0, contactToKey[2].w == 0,
                  // The queried XYZ uses affine multiplication without dividing by w. Inversion may
                  // round its unused homogeneous constant; perspective entries still require exact zero.
                  abs(contactToKey[3].w - 1) <= 4 * Double.ulpOfOne, simd_determinant(contactToKey).isFinite,
                  simd_determinant(contactToKey) != 0 else { throw Failure.invalidKey }
            self.surfaceIndex = surfaceIndex; self.contactToKey = contactToKey
            self.review = try review()
        }
    }
    public struct Support: Hashable, Sendable {
        /// Indices in the complete native vertex order, not skeletal joint indices.
        public let vertices: [Int]
        public let weights: [Double]
    }
    public struct Pair: Hashable, Sendable {
        public let first: Int
        public let second: Int
    }
    public struct PairEvent: Equatable, Sendable {
        public let pair: Pair
        public let kind: String
    }
    public struct KeyWitness: Equatable, Sendable {
        public let surfaceIndex: Int
        public let part: Int
        public let triangle: Int
        public let support: Support
        /// Weights in the original skin triangle's a/b/c order, not the folded solver support.
        public let barycentric: SIMD3<Double>
        public let pointInKey: SIMD3<Double>
        /// Authored key-local exit triangle, or nil if the geometric order is ambiguous.
        public let exitTriangleIndex: Int?
        public let depthLowerBoundMeters: Double
        public let depthUpperBoundMeters: Double
    }
    public struct Issue: Equatable, Sendable {
        public let surfaceIndex: Int?
        public let part: Int?
        public let triangle: Int?
        public let secondTriangle: Int?
        public let vertex: Int?
        public let reason: String
    }
    public struct MaterialStep: Equatable, Sendable {
        public let vertex: Int
        public let distanceMeters: Double
    }
    public struct Trace: Equatable, Sendable {
        public let vertexCount: Int
        public let triangleCount: Int
        public let skinStatus: String
        public let pairs: [PairEvent]
        public let restOverlayPairs: [PairEvent]
        public let keyWitnesses: [KeyWitness]
        public let issues: [Issue]
        public let reviewedKeyFaceCount: Int
        public let depthBoundFacetTests: Int
        public let maximumMaterialStep: MaterialStep?
        public let materialStepViolations: [MaterialStep]
        public var clear: Bool {
            skinStatus == "clear" && keyWitnesses.isEmpty && issues.isEmpty && materialStepViolations.isEmpty
        }
    }
    public struct Snapshot: Sendable {
        public let vertices: [SIMD3<Float>]
        public let trace: Trace
    }
    public struct KeyFeature: Sendable {
        public let surfaceIndex: Int
        public let support: Support
        public var sourceTriangles: [Int]
    }
    public struct Learned: Sendable {
        public var pairs: [Pair] = []
        public var keys: [KeyFeature] = []
        public init() {}
    }
    public enum RowID: Hashable, Sendable {
        case pair(Pair, feature: Int)
        case key(surface: Int, support: Support)
    }
    struct RowDefinition: Sendable {
        enum Kind: Sendable {
            case relative(Support, Support, SIMD3<Double>)
            case key(Support, Int)
        }
        let id: RowID
        let kind: Kind
        var vertices: [Int] {
            switch kind {
            case .relative(let a, let b, _): return Array(Set(a.vertices + b.vertices)).sorted()
            case .key(let support, _): return support.vertices
            }
        }
    }

    /// Validated source order and material identities for one immutable hand binding.
    /// Posed vertices, spatial bounds and all intersections remain per-audit inputs.
    public struct Topology: Sendable {
        public let pointIndices: [Int]
        public let triangles: [SIMD3<Int>]
        public let materialVertexIDs: [Int]
        public let parts: [Part]
        fileprivate let skinReview: PianoSkinSurfaceReview
        fileprivate let disjointParts: PianoSkinSurfaceReview.DisjointParts?
        fileprivate let representatives: [Int]
        fileprivate let restOverlayPairs: Set<Pair>

        /// Source positions support spatial partitioning and identify authored same-hand layer junctions.
        public init(pointIndices: [Int], triangles: [SIMD3<Int>], materialVertexIDs: [Int], parts: [Part],
                    referenceVertices: [SIMD3<Float>]? = nil) throws {
            guard pointIndices.count == materialVertexIDs.count, !parts.isEmpty,
                  pointIndices.allSatisfy({ $0 >= 0 }), Set(pointIndices).count == pointIndices.count,
                  Set(parts.map(\.id)).count == parts.count, parts.allSatisfy({ !$0.id.isEmpty })
            else { throw Failure.invalidTopology }
            var offset = 0
            for part in parts {
                guard part.triangles.lowerBound == offset, !part.triangles.isEmpty else { throw Failure.invalidTopology }
                offset = part.triangles.upperBound
            }
            guard offset == triangles.count else { throw Failure.invalidTopology }
            skinReview = try .init(triangles: triangles, materialVertexIDs: materialVertexIDs,
                                   referenceVertices: referenceVertices)
            // Decorations may deliberately join skin at import. Only exact, already
            // intersecting same-hand faces qualify; new crossings still fail.
            if let referenceVertices, parts.contains(where: \.isOverlay) {
                let byFace = parts.flatMap { part in
                    Array(repeating: (part.hand, part.isOverlay), count: part.triangles.count)
                }
                let reference = skinReview.review(vertices: referenceVertices).evidence
                restOverlayPairs = Set(reference.intersections.compactMap { incident -> Pair? in
                    let i = incident.firstTriangleIndex, j = incident.secondTriangleIndex
                    let (hand, overlay) = byFace[i], (otherHand, otherOverlay) = byFace[j]
                    guard let hand, hand == otherHand, overlay || otherOverlay else { return nil }
                    return .init(first: i, second: j)
                })
            } else {
                restOverlayPairs = []
            }
            if let referenceVertices, parts.count == 2 {
                disjointParts = try skinReview.disjointParts(triangleSplit: parts[0].triangles.upperBound,
                                                             referenceVertices: referenceVertices)
            } else {
                disjointParts = nil
            }
            var first: [Int: Int] = [:]
            representatives = materialVertexIDs.enumerated().map { i, id in
                if let old = first[id] { return old }; first[id] = i; return i
            }
            self.pointIndices = pointIndices
            self.triangles = triangles
            self.materialVertexIDs = materialVertexIDs
            self.parts = parts
        }
    }

    private let topology: Topology
    public var pointIndices: [Int] { topology.pointIndices }
    public var triangles: [SIMD3<Int>] { topology.triangles }
    public var materialVertexIDs: [Int] { topology.materialVertexIDs }
    public var parts: [Part] { topology.parts }
    public let keys: [Key]
    public let learned: Learned
    private let nativeVertices: @Sendable ([Double]) throws -> [SIMD3<Float>]

    public init(pointIndices: [Int], triangles: [SIMD3<Int>], materialVertexIDs: [Int],
                parts: [Part], keys: [Key], learned: Learned = .init(),
                nativeVertices: @escaping @Sendable ([Double]) throws -> [SIMD3<Float>]) throws {
        try self.init(preparing: Topology(pointIndices: pointIndices, triangles: triangles,
                                        materialVertexIDs: materialVertexIDs, parts: parts),
                      keys: keys, learned: learned, nativeVertices: nativeVertices)
    }

    public init(topology: Topology, keys: [Key], learned: Learned = .init(),
                nativeVertices: @escaping @Sendable ([Double]) throws -> [SIMD3<Float>]) throws {
        try self.init(preparing: topology, keys: keys, learned: learned, nativeVertices: nativeVertices)
    }

    private init(preparing topology: @autoclosure () throws -> Topology, keys: [Key], learned: Learned,
                 nativeVertices: @escaping @Sendable ([Double]) throws -> [SIMD3<Float>]) throws {
        guard Set(keys.map(\.surfaceIndex)).count == keys.count else { throw Failure.invalidTopology }
        self.topology = try topology()
        self.keys = keys
        self.learned = learned
        self.nativeVertices = nativeVertices
        guard Set(learned.pairs).count == learned.pairs.count,
              learned.pairs.allSatisfy({ triangles.indices.contains($0.first) && triangles.indices.contains($0.second) && $0.first < $0.second }),
              Set(learned.keys.map { RowID.key(surface: $0.surfaceIndex, support: $0.support) }).count == learned.keys.count,
              learned.keys.allSatisfy({ k in keys.contains { $0.surfaceIndex == k.surfaceIndex } && valid(k.support) &&
                  k.sourceTriangles.allSatisfy(triangles.indices.contains) }) else { throw Failure.invalidTopology }
    }

    public func retaining(_ learned: Learned) throws -> Self {
        try .init(topology: topology, keys: keys, learned: learned, nativeVertices: nativeVertices)
    }

    func validate(points: [PianoHandKinematics.MaterialPoint], surfaceCount: Int) throws {
        guard surfaceCount >= 0, pointIndices.allSatisfy(points.indices.contains),
              Set(keys.map(\.surfaceIndex)) == Set(0..<surfaceCount) else {
            throw Failure.invalidMaterialMapping
        }
        for vertex in pointIndices.indices {
            if vertex % 1024 == 0 { try Task.checkCancellation() }
            let a = points[pointIndices[vertex]], b = points[pointIndices[topology.representatives[vertex]]]
            guard Self.same(a, b) else { throw Failure.inconsistentMaterialIdentity }
        }
    }
    private static func same(_ a: PianoHandKinematics.MaterialPoint, _ b: PianoHandKinematics.MaterialPoint) -> Bool {
        guard a.influences.count == b.influences.count else { return false }
        for (x, y) in zip(a.influences, b.influences) {
            guard x.joint == y.joint, x.weight == y.weight, x.localPosition == y.localPosition else { return false }
        }
        switch (a.cmcCorrection, b.cmcCorrection) {
        case (nil, nil): return true
        case let (x?, y?): return x.driver == y.driver && x.influenceOffsets == y.influenceOffsets
        default: return false
        }
    }
    private func valid(_ support: Support) -> Bool {
        support.vertices.count == support.weights.count && !support.vertices.isEmpty &&
            support.vertices.allSatisfy(pointIndices.indices.contains) &&
            support.weights.allSatisfy({ $0.isFinite && $0 > 0 }) &&
            abs(support.weights.reduce(0, +) - 1) <= 1e-12
    }
    private func support(_ indices: SIMD3<Int>, _ weights: SIMD3<Double>) -> Support {
        var joined: [Int: Double] = [:]
        for i in 0..<3 where weights[i] != 0 { joined[topology.representatives[indices[i]], default: 0] += weights[i] }
        let ids = joined.keys.sorted()
        return .init(vertices: ids, weights: ids.map { joined[$0]! })
    }

    /// A single serial worker can reuse unchanged, provably disjoint skin.
    /// Key geometry and inter-sample motion are always measured afresh.
    public struct ReviewLane: Sendable {
        fileprivate var skin = PianoSkinSurfaceReview.DisjointParts.Lane()
        public init() {}
    }

    public func review(values: [Double], previous: Snapshot? = nil, lane: inout ReviewLane) throws -> Snapshot {
        try review(values: values, previous: previous) { vertices in
            if let result = topology.disjointParts?.evidence(vertices: vertices, lane: &lane.skin) {
                return result
            }
            lane = .init()
            try Task.checkCancellation()
            return topology.skinReview.review(vertices: vertices).evidence
        }
    }

    /// Same source deformation for every potentially accepted original or corrected trial.
    public func review(values: [Double], previous: Snapshot? = nil) throws -> Snapshot {
        try review(values: values, previous: previous) { topology.skinReview.review(vertices: $0).evidence }
    }

    private func review(values: [Double], previous: Snapshot?,
                        audit: ([SIMD3<Float>]) throws -> PianoSkinSurfaceReview.Evidence) throws -> Snapshot {
        try Task.checkCancellation()
        let vertices = try nativeVertices(values)
        try Task.checkCancellation()
        let report = try audit(vertices)
        try Task.checkCancellation()
        var pairs: [PairEvent] = [], overlayPairs: [PairEvent] = []
        for intersection in report.intersections {
            let pair = Pair(first: intersection.firstTriangleIndex, second: intersection.secondTriangleIndex)
            let record = PairEvent(pair: pair, kind: intersection.kind.rawValue)
            if topology.restOverlayPairs.contains(pair) {
                overlayPairs.append(record)
            } else {
                pairs.append(record)
            }
        }
        let skinStatus: PianoSkinSurfaceReview.Status =
            report.status == .violation && pairs.isEmpty && !overlayPairs.isEmpty && report.issues.isEmpty
            ? .clear : report.status
        var issues = report.issues.map {
            Issue(surfaceIndex: nil, part: nil, triangle: $0.firstTriangleIndex,
                secondTriangle: $0.secondTriangleIndex, vertex: $0.vertexIndex, reason: $0.reason.rawValue)
        }
        var witnesses: [KeyWitness] = [], reviewed = 0, boundTests = 0
        var maximumStep: MaterialStep?, rejectedSteps: [MaterialStep] = []
        if let previous, issues.isEmpty {
            guard previous.vertices.count == vertices.count else { throw Failure.invalidMaterialMapping }
            for vertex in vertices.indices {
                if vertex % 1024 == 0 { try Task.checkCancellation() }
                let distance = simd_distance(SIMD3<Double>(vertices[vertex]), SIMD3<Double>(previous.vertices[vertex]))
                let step = MaterialStep(vertex: vertex, distanceMeters: distance)
                if distance > (maximumStep?.distanceMeters ?? -1) { maximumStep = step }
                if distance > PianoHandContactSolver.maximumMaterialStepMeters { rejectedSteps.append(step) }
            }
        }
        // Invalid native input cannot be passed to the independent key classifier.
        if issues.isEmpty {
            let batch = try RepeatedKeyBatch(vertices: vertices, keys: keys, triangles: triangles, parts: parts)
            var lazyMap = batch == nil ? [] : [SIMD3<Double>](repeating: .zero, count: vertices.count)
            var mappedAt = batch == nil ? [] : [Int](repeating: -1, count: vertices.count)
            for (keyIndex, key) in keys.enumerated() {
                func keyPoint(_ p: SIMD3<Float>) -> SIMD3<Double> {
                    let q = key.contactToKey * SIMD4(SIMD3<Double>(p), 1)
                    return [q.x, q.y, q.z]
                }
                let useBatch = batch?.eligible[keyIndex] ?? false
                let mapped = useBatch ? [] : vertices.map(keyPoint)
                for (partIndex, part) in parts.enumerated() {
                    try Task.checkCancellation()
                    let result: PianoSurfaceContactReview.Report
                    if useBatch, let batch {
                        var retained: [(offset: Int, element: PianoContactGeometry.Triangle)] = []
                        var proved = 0
                        let c = key.contactToKey[3], shift = SIMD3(c.x, c.y, c.z)
                        func point(_ i: Int) -> SIMD3<Double> {
                            if mappedAt[i] != keyIndex {
                                mappedAt[i] = keyIndex; lazyMap[i] = keyPoint(vertices[i])
                            }
                            return lazyMap[i]
                        }
                        for tile in batch.tiles[partIndex] {
                            let outside =
                                tile.certified != 0
                                && key.review.separatedTranslatedBox(
                                    tile.lo, tile.hi, by: shift, slack: RepeatedKeyBatch.slack)
                            if outside && tile.certified == tile.all {
                                proved += tile.range.count
                                continue
                            }
                            for index in tile.range {
                                if outside && tile.certified & (1 << (index - tile.range.lowerBound)) != 0 {
                                    proved += 1
                                    continue
                                }
                                let ids = triangles[index]
                                retained.append(
                                    (index - part.triangles.lowerBound, .init(point(ids.x), point(ids.y), point(ids.z)))
                                )
                            }
                        }
                        result = key.review.reviewIndexed(
                            skinTriangleCount: part.triangles.count, knownSeparated: proved, entries: retained)
                    } else {
                        let faces = part.triangles.map { index -> PianoContactGeometry.Triangle in
                            let ids = triangles[index]
                            return .init(mapped[ids.x], mapped[ids.y], mapped[ids.z])
                        }
                        result = key.review.review(skinTriangles: faces, maximumStoredResults: Int.max)
                    }
                    reviewed += result.metrics.reviewedTriangles
                    boundTests += result.metrics.depthBoundFacetTests
                    witnesses += result.witnesses.map {
                        let global = part.triangles.lowerBound + $0.skinTriangleIndex
                        return .init(surfaceIndex: key.surfaceIndex, part: partIndex, triangle: global,
                            support: support(triangles[global], $0.barycentric), barycentric: $0.barycentric,
                            pointInKey: $0.pointInKey, exitTriangleIndex: $0.exitTriangleIndex,
                            depthLowerBoundMeters: $0.depthLowerBoundMeters, depthUpperBoundMeters: $0.depthUpperBoundMeters)
                    }
                    issues += result.issues.map {
                        .init(surfaceIndex: key.surfaceIndex, part: partIndex,
                            triangle: $0.skinTriangleIndex < 0 ? nil : part.triangles.lowerBound + $0.skinTriangleIndex,
                            secondTriangle: nil, vertex: nil, reason: $0.reason.rawValue)
                    }
                    try Task.checkCancellation()
                }
            }
        }
        return .init(vertices: vertices, trace: .init(vertexCount: vertices.count, triangleCount: triangles.count,
            skinStatus: skinStatus.rawValue, pairs: pairs, restOverlayPairs: overlayPairs, keyWitnesses: witnesses, issues: issues,
            reviewedKeyFaceCount: reviewed, depthBoundFacetTests: boundTests,
            maximumMaterialStep: maximumStep, materialStepViolations: rejectedSteps))
    }

    struct Runtime {
        let geometry: PianoHandSurfaceConstraints
        var learned: Learned
        var definitions: [RowDefinition] = []
        init(_ geometry: PianoHandSurfaceConstraints) { self.geometry = geometry; learned = geometry.learned }

        /// Returns the original vertices whose constraints changed, for structural coupling and relinearization.
        mutating func learn(_ trace: Trace) -> [Int] {
            var changed = Set<Int>()
            var known = Set(learned.pairs)
            for event in trace.pairs where event.kind == "crossing" || event.kind == "coplanarOverlap" {
                if known.insert(event.pair).inserted {
                    learned.pairs.append(event.pair)
                    for face in [event.pair.first, event.pair.second] {
                        let t = geometry.triangles[face];changed.formUnion([t.x, t.y, t.z])
                    }
                }
            }
            for witness in trace.keyWitnesses {
                if let i = learned.keys.firstIndex(where: { $0.surfaceIndex == witness.surfaceIndex && $0.support == witness.support }) {
                    if !learned.keys[i].sourceTriangles.contains(witness.triangle) {
                        learned.keys[i].sourceTriangles.append(witness.triangle)
                        learned.keys[i].sourceTriangles.sort()
                    }
                } else {
                    learned.keys.append(.init(surfaceIndex: witness.surfaceIndex, support: witness.support,
                        sourceTriangles: [witness.triangle]))
                    changed.formUnion(witness.support.vertices)
                }
            }
            learned.pairs.sort { $0.first == $1.first ? $0.second < $1.second : $0.first < $1.first }
            return changed.sorted()
        }

        mutating func refresh(reference: Snapshot, corePositions: [SIMD3<Double>], offset: Int) throws {
            guard reference.trace.clear else { throw Failure.invalidTopology }
            var rows: [RowDefinition] = []
            func triangle(_ index: Int) -> PianoContactGeometry.Triangle {
                let t = geometry.triangles[index]
                return .init(SIMD3(reference.vertices[t.x]), SIMD3(reference.vertices[t.y]), SIMD3(reference.vertices[t.z]))
            }
            func coreTriangle(_ t: SIMD3<Int>) throws -> PianoContactGeometry.Triangle {
                func point(_ vertex: Int) throws -> SIMD3<Double> {
                    let (index, overflow) = offset.addingReportingOverflow(geometry.pointIndices[vertex])
                    guard !overflow, corePositions.indices.contains(index) else { throw Failure.invalidMaterialMapping }
                    return corePositions[index]
                }
                return try .init(point(t.x), point(t.y), point(t.z))
            }
            for pair in learned.pairs {
                try Task.checkCancellation()
                let a = geometry.triangles[pair.first], b = geometry.triangles[pair.second]
                let firstIDs = [geometry.materialVertexIDs[a.x], geometry.materialVertexIDs[a.y], geometry.materialVertexIDs[a.z]]
                let secondIDs = [geometry.materialVertexIDs[b.x], geometry.materialVertexIDs[b.y], geometry.materialVertexIDs[b.z]]
                // Shared material has no strict separating gap; a frozen plane can lock legal rigid motion.
                guard !firstIDs.contains(where: { secondIDs.contains($0) }) else { continue }
                let first = triangle(pair.first), second = triangle(pair.second)
                let features = try PianoContactGeometry.finiteFeatures(first: first, second: second,
                    firstMaterialIDs: .init(firstIDs), secondMaterialIDs: .init(secondIDs))
                // Only the globally shortest enumerated feature is considered, with a stable original ordinal.
                // Do not substitute a farther feature when its normal cannot be certified for the whole pair.
                guard let feature = features.min(by: {
                    $0.distanceMeters == $1.distanceMeters ? $0.ordinal < $1.ordinal : $0.distanceMeters < $1.distanceMeters
                }), feature.distanceMeters.isFinite, feature.distanceMeters > 0 else { continue }
                let normal = (feature.firstPoint - feature.secondPoint) / feature.distanceMeters
                guard Self.certifiesStrictSeparation(first: first, second: second, normal: normal),
                      try Self.certifiesStrictSeparation(first: coreTriangle(a), second: coreTriangle(b), normal: normal)
                else { continue }
                let firstSupport = geometry.support(a, feature.firstBarycentric)
                let secondSupport = geometry.support(b, feature.secondBarycentric)
                let firstPosition = try materialPosition(firstSupport, positions: corePositions, offset: offset)
                let secondPosition = try materialPosition(secondSupport, positions: corePositions, offset: offset)
                let freshGap = simd_dot(normal, firstPosition - secondPosition)
                guard freshGap.isFinite, freshGap > 0 else { continue }
                rows.append(.init(id: .pair(pair, feature: feature.ordinal),
                    kind: .relative(firstSupport, secondSupport, normal)))
                // The nine vertex differences certify this reference normal, not nine frozen hard constraints.
                // This single row remains a local search model; the complete Float face gate is authoritative.
            }
            // Zero gap, adjacency or an uncertified normal creates no invented proxy. Learned pair identity
            // and all six structural dependencies remain intact, including when this list has no pair row.
            for key in learned.keys {
                guard geometry.valid(key.support) else { throw Failure.invalidMaterialMapping }
                rows.append(.init(id: .key(surface: key.surfaceIndex, support: key.support), kind: .key(key.support, key.surfaceIndex)))
            }
            definitions = rows
        }

        /// A fixed Double normal strictly separates both convex triangles only if every vertex difference
        /// has a positive lower bound. Round each subtraction, product and addition outward; no gap epsilon.
        static func certifiesStrictSeparation(first: PianoContactGeometry.Triangle,
                                             second: PianoContactGeometry.Triangle, normal: SIMD3<Double>) -> Bool {
            guard normal.x.isFinite, normal.y.isFinite, normal.z.isFinite else { return false }
            for a in [first.a, first.b, first.c] {
                for b in [second.a, second.b, second.c] {
                    guard a.x.isFinite, a.y.isFinite, a.z.isFinite,
                          b.x.isFinite, b.y.isFinite, b.z.isFinite else { return false }
                    var lower = 0.0
                    for axis in 0..<3 {
                        if normal[axis] == 0 || a[axis] == b[axis] { continue }
                        let difference = a[axis] - b[axis]
                        guard difference.isFinite else { return false }
                        let bound = normal[axis] > 0 ? difference.nextDown : difference.nextUp
                        let product = (normal[axis] * bound).nextDown
                        lower = (lower + product).nextDown
                        guard product.isFinite, lower.isFinite else { return false }
                    }
                    guard lower > 0 else { return false }
                }
            }
            return true
        }

        /// The same summation order supplies the reference guard and every later physical row evaluation.
        private func materialPosition(_ support: Support, positions: [SIMD3<Double>], offset: Int) throws -> SIMD3<Double> {
            var position = SIMD3<Double>.zero
            for (vertex, weight) in zip(support.vertices, support.weights) {
                let (index, overflow) = offset.addingReportingOverflow(geometry.pointIndices[vertex])
                guard !overflow, positions.indices.contains(index) else { throw Failure.invalidMaterialMapping }
                position += weight * positions[index]
            }
            return position
        }

        /// Original Core material derivatives on both sides, including their CMC field terms.
        func evaluate(_ row: RowDefinition, positions: [SIMD3<Double>],
                      jacobians: [Int: [SIMD3<Double>]], offset: Int,
                      surfaces: [PianoContactGeometry.ClosedSurface], parameterCount: Int) throws
            -> (value: Double, gradient: [Double]) {
            func material(_ support: Support) throws -> (SIMD3<Double>, [SIMD3<Double>]) {
                let p = try materialPosition(support, positions: positions, offset: offset)
                var j = Array(repeating: SIMD3<Double>.zero, count: parameterCount)
                for (vertex, weight) in zip(support.vertices, support.weights) {
                    let index = offset + geometry.pointIndices[vertex]
                    guard let derivatives = jacobians[index],
                          derivatives.count == parameterCount else { throw Failure.invalidMaterialMapping }
                    for k in 0..<parameterCount { j[k] += weight * derivatives[k] }
                }
                return (p, j)
            }
            let scale = PianoHandContactSolver.clearanceDeficitScaleMeters
            switch row.kind {
            case .relative(let first, let second, let normal):
                let (a, da) = try material(first), (b, db) = try material(second)
                return (-simd_dot(normal, a - b) / scale,
                    zip(da, db).map { -simd_dot(normal, $0 - $1) / scale })
            case .key(let support, let surface):
                guard surfaces.indices.contains(surface) else { throw Failure.invalidKey }
                let (p, dp) = try material(support), distance = try surfaces[surface].signedDistance(to: p)
                return ((PianoHandContactSolver.minimumSearchClearanceMeters - distance.signedDistanceMeters) / scale,
                    dp.map { -simd_dot(distance.gradient, $0) / scale })
            }
        }

        func affectedVertices(_ trace: Trace) -> [Int] {
            var ids = Set(trace.keyWitnesses.flatMap { $0.support.vertices })
            for issue in trace.issues {
                // review() already maps part-local key faces into global triangle indices.
                // Localizing an issue only selects blocks to retry; the complete native
                // review must still be clear before any endpoint can be accepted.
                guard let first = issue.triangle, geometry.triangles.indices.contains(first),
                      issue.vertex == nil else { return Array(geometry.pointIndices.indices) }
                if let part = issue.part {
                    guard geometry.parts.indices.contains(part),
                          geometry.parts[part].triangles.contains(first) else {
                        return Array(geometry.pointIndices.indices)
                    }
                }
                if let surface = issue.surfaceIndex {
                    guard issue.part != nil, geometry.keys.contains(where: { $0.surfaceIndex == surface }) else {
                        return Array(geometry.pointIndices.indices)
                    }
                }
                var faces = [first]
                if let second = issue.secondTriangle {
                    guard geometry.triangles.indices.contains(second) else {
                        return Array(geometry.pointIndices.indices)
                    }
                    faces.append(second)
                }
                for face in faces {
                    let t = geometry.triangles[face]
                    ids.formUnion([t.x, t.y, t.z])
                }
            }
            ids.formUnion(trace.materialStepViolations.map(\.vertex))
            for event in trace.pairs where event.kind == "crossing" || event.kind == "coplanarOverlap" {
                for face in [event.pair.first, event.pair.second] {
                    let t = geometry.triangles[face]; ids.formUnion([t.x, t.y, t.z])
                }
            }
            return ids.sorted()
        }
    }
}

private struct RepeatedKeyBatch {
    struct Basis: Hashable {
        let x, y, z: SIMD4<UInt64>
        init(_ matrix: simd_double4x4) {
            func bits(_ x: SIMD4<Double>) -> SIMD4<UInt64> {
                .init(x.x.bitPattern, x.y.bitPattern, x.z.bitPattern, x.w.bitPattern)
            }
            (x, y, z) = (bits(matrix[0]), bits(matrix[1]), bits(matrix[2]))
        }
    }
    struct Tile {
        let range: Range<Int>
        let lo, hi: SIMD3<Double>
        let certified, all: UInt64
    }
    // For |p| <= 2, |A| <= 4, |t| <= 4, each product is <=8 and the
    // magnitude of any partial sum <=28. Seven binary64 ops (fewer with
    // FMA), including outward rounding, cost much less than this margin.
    static let slack = 0x1p-38
    let tiles: [[Tile]]
    let eligible: [Bool]

    init?(
        vertices: [SIMD3<Float>], keys: [PianoHandSurfaceConstraints.Key], triangles: [SIMD3<Int>],
        parts: [PianoHandSurfaceConstraints.Part]
    ) throws {
        let bases: [Basis?] = keys.map {
            let m = $0.contactToKey
            guard
                (0..<4).allSatisfy({ j in
                    (0..<3).allSatisfy { m[j][$0].isFinite && abs(m[j][$0]) <= 4 }
                })
            else { return nil }
            return Basis(m)
        }
        let counts = bases.compactMap { $0 }.reduce(into: [Basis: Int]()) { $0[$1, default: 0] += 1 }
        let maximum = counts.values.max() ?? 0
        guard maximum >= 4, let index = bases.firstIndex(where: { $0.flatMap { counts[$0] } == maximum }),
            let basis = bases[index],
            vertices.allSatisfy({
                $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && simd_reduce_max(simd_abs($0)) <= 2
            })
        else { return nil }
        var matrix = keys[index].contactToKey
        matrix[3] = SIMD4(0, 0, 0, 1)
        let reference = try vertices.enumerated().map { i, p -> SIMD3<Double> in
            if i % 1024 == 0 { try Task.checkCancellation() }
            let q = matrix * SIMD4(SIMD3<Double>(p), 1)
            return .init(q.x, q.y, q.z)
        }
        tiles = try parts.map { part in
            try stride(from: part.triangles.lowerBound, to: part.triangles.upperBound, by: 64).map { i in
                try Task.checkCancellation()
                let range = i..<min(i + 64, part.triangles.upperBound)
                var lo = SIMD3<Double>(repeating: .infinity), hi = -lo, mask: UInt64 = 0
                for index in range {
                    let f = triangles[index], a = reference[f.x], b = reference[f.y], c = reference[f.z]
                    lo = simd_min(lo, simd_min(a, simd_min(b, c)))
                    hi = simd_max(hi, simd_max(a, simd_max(b, c)))
                    if PianoSurfaceContactReview.certifiesTranslatedTriangle(a, b, c, slack: Self.slack) {
                        mask |= 1 << (index - i)
                    }
                }
                return Tile(range: range, lo: lo, hi: hi, certified: mask, all: UInt64.max >> (64 - range.count))
            }
        }
        eligible = bases.map { $0 == basis }
    }
}
