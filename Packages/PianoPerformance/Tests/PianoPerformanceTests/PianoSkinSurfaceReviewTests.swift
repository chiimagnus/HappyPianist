import Foundation
import simd
import Testing
@testable import PianoPerformance

@Suite struct PianoSkinSurfaceReviewTests {
    typealias Review = PianoSkinSurfaceReview
    typealias Point = SIMD3<Float>
    struct Fixture: Sendable {
        let first: [Point]
        let second: [Point]
        let shared: [Point]
        let expected: String
    }
    static let first: [Point] = [[0, 0, 0], [8, 0, 0], [0, 8, 0]]
    static let fixtures: [Fixture] = [
        .init(first: first, second: [[0, 0, 1], [8, 0, 1], [0, 8, 1]], shared: [], expected: "separated"),
        .init(first: first, second: [[2, 2, -4], [2, 2, 4], [6, 2, 0]], shared: [], expected: "crossing"),
        .init(first: first, second: [[1, 1, -2], [6, 1, 7], [1, 6, 11]], shared: [], expected: "crossing"),
        .init(first: first, second: [[1, 1, 0], [3, 1, 0], [1, 3, 0]], shared: [], expected: "coplanarOverlap"),
        .init(first: first, second: [[0, 0, 0], [8, 0, 0], [0, -8, 0]], shared: [[0, 0, 0], [8, 0, 0]], expected: "sharedEdge"),
        .init(first: first, second: [[0, 0, 0], [8, 0, 0], [4, 4, 0]], shared: [[0, 0, 0], [8, 0, 0]], expected: "coplanarOverlap"),
        .init(first: first, second: [[0, 0, 0], [8, 0, 0], [0, 0, 8]], shared: [[0, 0, 0], [8, 0, 0]], expected: "sharedEdge"),
        .init(first: first, second: [[0, 0, 0], [-4, 0, 2], [0, -4, 2]], shared: [[0, 0, 0]], expected: "sharedVertex"),
        .init(first: first, second: [[0, 0, 0], [4, 4, -4], [4, 4, 4]], shared: [[0, 0, 0]], expected: "crossing"),
        .init(first: first, second: [[0, 0, 0], [8, 0, 0], [0, 0, 8]], shared: [], expected: "boundaryContact"),
        .init(first: first, second: [[8, 0, 0], [10, 0, 2], [10, 1, 2]], shared: [], expected: "boundaryContact"),
        .init(first: first, second: [[0, 0, 0], [8, 0, 0], [0, -8, 0]], shared: [], expected: "boundaryContact"),
        .init(first: first, second: [[9, 0, 0], [12, 0, 0], [9, 4, 0]], shared: [], expected: "separated"),
        .init(first: first, second: [[0, 0, 0], [0, 0, 0], [0, 0, 0]], shared: [], expected: "degenerateTriangle")
    ]
    static let permutations = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]

    static func pair(_ first: [Point], _ second: [Point], shared: [Point] = []) throws -> Review.Report {
        let secondIDs = second.enumerated().map { index, point in
            shared.contains(point) ? first.firstIndex(of: point)! : index + 3
        }
        let review = try Review(triangles: [[0, 1, 2], [3, 4, 5]],
                                materialVertexIDs: [0, 1, 2] + secondIDs)
        return review.review(vertices: first + second)
    }
    static func classification(_ report: Review.Report) -> String {
        if let issue = report.issues.first { return issue.reason.rawValue }
        if let intersection = report.intersections.first { return intersection.kind.rawValue }
        if report.metrics.sharedEdgePairs > 0 { return "sharedEdge" }
        if report.metrics.sharedVertexPairs > 0 { return "sharedVertex" }
        return "separated"
    }

    @Test(arguments: fixtures.indices)
    func classifiesAllOriginalTriangleFeaturesUnderOrderAndScale(_ index: Int) throws {
        let fixture = Self.fixtures[index]
        for pa in Self.permutations { for pb in Self.permutations {
            for power in [-80, 0, 80] {
                let scale = Float(sign: .plus, exponent: power, significand: 1)
                let offset = Point(128, -64, 32) * scale
                let transform: (Point) -> Point = { $0 * scale + offset }
                let a = pa.map { transform(fixture.first[$0]) }
                let b = pb.map { transform(fixture.second[$0]) }
                let shared = fixture.shared.map(transform)
                for swapped in [false, true] {
                    let report = try Self.pair(swapped ? b : a, swapped ? a : b, shared: shared)
                    #expect(Self.classification(report) == fixture.expected,
                            "fixture \(index), power \(power), order \(pa)/\(pb), swapped \(swapped)")
                    if fixture.expected == "crossing" || fixture.expected == "coplanarOverlap" {
                        #expect(report.status == .violation)
                    } else if fixture.expected == "degenerateTriangle" {
                        #expect(report.status == .unresolved)
                    } else {
                        #expect(report.status == .clear)
                    }
                }
            }
        }}
    }

    @Test(arguments: [16, 17])
    func exactPlaneDecisionsAcrossRawExponentSpanBoundary(_ span: Int) throws {
        let tiny = Float(sign: .plus, exponent: -span, significand: 1)
        let a: [Point] = [[-1, 0, 0], [1, 0, 0], [tiny, 4, 0]]
        let b: [Point] = [[-1, -0.0, 0], [1, 0, -0.0], [tiny, 0, 4]]
        let edge = try Self.pair(a, b, shared: [a[0], a[1]])
        #expect(edge.status == .clear)
        #expect(edge.metrics.aabbCandidatePairs == 1)
        #expect(edge.metrics.sharedEdgePairs == 1)

        // Boxes meet at x = tiny, y = z = 0, but the planes are strictly apart.
        let separated = try Self.pair([[1, 0, 0], [0, 1, 0], [tiny, 0, 1 - tiny]],
                                      [[-1, 0, 0], [0, -1, 0], [tiny, 0, -1 - tiny]])
        #expect(separated.status == .clear)
        #expect(separated.metrics.aabbCandidatePairs == 1)
        #expect(separated.metrics.separatedPairs == 1)
    }

    @Test func commonVertexExemptsOnlyTheActualSharedPoint() throws {
        let report = try Self.pair(Self.first, [[0, 0, 0], [4, 0, 0], [0, -4, 0]], shared: [[0, 0, 0]])
        #expect(report.metrics.sharedVertexPairs == 0)
        #expect(report.metrics.boundaryContactPairs == 1)
        #expect(report.intersections.count == 1)
    }

    @Test(arguments: [Float.leastNonzeroMagnitude, Float.leastNormalMagnitude, 0.000_000_1, 1, Float.greatestFiniteMagnitude])
    func everyRepresentablePositivePlaneGapRemainsSeparated(_ gap: Float) throws {
        let report = try Self.pair(Self.first, Self.first.map { $0 + [0, 0, gap] })
        #expect(report.status == .clear)
        #expect(report.intersections.isEmpty)
        #expect(report.issues.isEmpty)
    }

    @Test(arguments: [false, true])
    func pairCapacityFailureKeepsBothOriginalFaceIdentities(_ swapped: Bool) throws {
        let tiny = Float.leastNonzeroMagnitude
        let small: [Point] = [[tiny, 0, 0], [2 * tiny, 0, 0], [tiny, tiny, 0]]
        let report = try Self.pair(swapped ? small : Self.first, swapped ? Self.first : small)
        // Each face is nondegenerate on its own lattice; their combined exponent span exceeds Int128.
        #expect(report.status == .unresolved)
        #expect(report.metrics.originalTriangles == 2)
        #expect(report.metrics.aabbCandidatePairs == 1)
        #expect(report.metrics.unresolvedPairs == 1)
        #expect(report.intersections.isEmpty)
        #expect(report.issues.count == 1)
        let issue = try #require(report.issues.first)
        #expect(issue.reason == .exactArithmeticCapacity)
        #expect(issue.firstTriangleIndex == 0 && issue.secondTriangleIndex == 1)
        #expect(issue.vertexIndex == nil)
    }

    @Test(arguments: [-1, 1])
    func equalRationalSliceEndpointsRemainBoundaryContacts(_ sign: Int) throws {
        // On the x-axis, [-7/3, -2/3] and [-2/3, 5/3] meet at exactly one point.
        let a: [Point] = [[-2, 1, 0], [2, -2, 0], [-3, -2, 0]]
        let endpoint: Float = -2
        let variants: [(Float, String)] = [
            (endpoint.nextDown, "crossing"), (endpoint, "boundaryContact"), (endpoint.nextUp, "separated"),
        ]
        for (x, expected) in variants {
            let b: [Point] = [[0, 0, 1], [x, 0, -2], [5, 0, -2]]
            for order in Self.permutations {
                let mirror = Point(Float(sign), 1, 1)
                for swapped in [false, true] {
                    let first = order.map { (swapped ? b : a)[$0] * mirror }
                    let second = order.reversed().map { (swapped ? a : b)[$0] * mirror }
                    let report = try Self.pair(first, second)
                    #expect(report.issues.isEmpty)
                    #expect(Self.classification(report) == expected)
                    #expect(report.status == (expected == "crossing" ? .violation : .clear))
                }
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func widerLinePredicatesUseAnotherExactProjection(_ index: Int) throws {
        // The cold fixture views contain a shared author and a strictly disjoint pair.
        // The third keeps the same wide coordinates but crosses in the triangle interiors.
        let bitPatterns: [[[UInt32]]] = [
            [
                [0x248744a4, 0x3f41cb9e, 0x3e39527a],
                [0x3b094c00, 0x3f42996e, 0x3e35f8ba],
                [0x3b34c500, 0x3f42af01, 0x3e36c372],
                [0x3b1ba400, 0x3f43b32c, 0x3e339dda],
                [0x3b094c00, 0x3f42996e, 0x3e35f8ba],
                [0x3b0cc980, 0x3f428ad8, 0x3e359e2e],
            ],
            [
                [0xbb68c500, 0x3f4507eb, 0x3e31da0e],
                [0xbb762c80, 0x3f43ffab, 0x3e2e677a],
                [0xbbbce280, 0x3f44e3af, 0x3e2edafe],
                [0xba63de00, 0x3f44213a, 0x3e305cd2],
                [0x2489a44f, 0x3f430797, 0x3e30b6ea],
                [0xbb70f380, 0x3f42f2a3, 0x3e2ef996],
            ],
            [
                [0xb9fff800, 0x3f41a654, 0x3e36d592],
                [0x3b0cc980, 0x3f428ad8, 0x3e359e2e],
                [0xba33a800, 0x3f41a5d3, 0x3e38a7d2],
                [0xbb6b2000, 0x3f41ffc1, 0x3e39faae],
                [0xba359600, 0x3f41c71e, 0x3e328154],
                [0x248744a4, 0x3f41cb9e, 0x3e39527a],
            ],
        ]
        let expected = ["sharedVertex", "separated", "crossing", "sharedVertex"][index]
        var points = bitPatterns[index == 3 ? 0 : index].map { b in
            Point(Float(bitPattern: b[0]), Float(bitPattern: b[1]), Float(bitPattern: b[2]))
        }
        if index == 3 {
            // This exponent shift keeps the normal cross in range but makes the
            // first projection's rational endpoint too wide, exercising the second trigger.
            points[0].x *= 0x1p79
        }
        let first = Array(points[..<3]), second = Array(points[3...])
        let shared = expected == "sharedVertex" ? [points[1]] : []
        for a in Self.permutations {
            for b in Self.permutations {
                let left = a.map { first[$0] }, right = b.map { second[$0] }
                for swap in [false, true] {
                    let report = try Self.pair(swap ? right : left, swap ? left : right, shared: shared)
                    #expect(report.issues.isEmpty)
                    #expect(Self.classification(report) == expected)
                    #expect(report.status == (expected == "crossing" ? .violation : .clear))
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func straddlingSharedVertexRemainsUnresolvedWhenEverySliceExceedsCapacity(_ swapped: Bool) throws {
        // Both planes straddle. Every nonzero projection needs a rational endpoint
        // wider than Int128; an unresolved pair is never an automatic shared-vertex pass.
        let a: [Point] = [
            .zero,
            [-1.2276837825775146, 0.00012893197708763182, -1.2031646966934204],
            [0.6276787519454956, -0.7439528703689575, -0.00019503323710523546],
        ]
        let b: [Point] = [
            .zero,
            [0.0002078191755572334, 1.480087399482727, -0.8140650391578674],
            [-1.5155766010284424, 0.44590386748313904, 1.4623903036117554],
        ]
        for order in Self.permutations {
            let first = order.map { (swapped ? b : a)[$0] }
            let second = order.reversed().map { (swapped ? a : b)[$0] }
            let report = try Self.pair(first, second, shared: [.zero])
            #expect(report.status == .unresolved)
            #expect(report.metrics.unresolvedPairs == 1)
            #expect(report.metrics.sharedVertexPairs == 0)
            #expect(report.intersections.isEmpty)
            let issue = try #require(report.issues.first)
            #expect(issue.reason == .exactArithmeticCapacity)
            #expect(issue.firstTriangleIndex == 0 && issue.secondTriangleIndex == 1)
            #expect(issue.vertexIndex == nil)
        }
    }

    @Test func treeFindsEveryPairOnceAndKeepsSourceIdentities() throws {
        var vertices: [Point] = [], triangles: [SIMD3<Int>] = []
        for i in 0..<128 {
            let base = vertices.count, offset = Point(Float(i) * 16, 0, 0)
            vertices.append(contentsOf: Self.first.map { $0 + offset })
            vertices.append(contentsOf: [Point(1, 1, 0), Point(3, 1, 0), Point(1, 3, 0)].map { $0 + offset })
            triangles.append([base, base + 1, base + 2])
            triangles.append([base + 3, base + 4, base + 5])
        }
        let review = try Review(triangles: triangles, materialVertexIDs: Array(vertices.indices))
        let report = review.review(vertices: vertices)
        #expect(report.status == .violation)
        #expect(report.metrics.originalVertices == 768)
        #expect(report.metrics.originalTriangles == 256)
        #expect(report.metrics.aabbCandidatePairs == 128)
        #expect(report.metrics.coplanarOverlapPairs == 128)
        #expect(report.intersections.count == 128)
        for (index, pair) in report.intersections.enumerated() {
            #expect(pair.firstTriangleIndex == index * 2)
            #expect(pair.secondTriangleIndex == index * 2 + 1)
        }
        #expect(report.issues.isEmpty)
    }

    private struct Snapshot: Equatable, Sendable {
        let status: Review.Status
        let counts: [Int]
        let intersections: [Review.Intersection]
        let issues: [String]

        init(_ report: Review.Report) {
            let m = report.metrics
            status = report.status
            counts = [m.originalVertices, m.originalTriangles, m.aabbCandidatePairs, m.separatedPairs,
                      m.sharedVertexPairs, m.sharedEdgePairs, m.crossingPairs, m.coplanarOverlapPairs,
                      m.boundaryContactPairs, m.unresolvedPairs]
            intersections = report.intersections
            issues = report.issues.map {
                "\($0.firstTriangleIndex ?? -1):\($0.secondTriangleIndex ?? -1):\($0.vertexIndex ?? -1):\($0.reason)"
            }
        }
    }

    @Test func refitChecksCurrentBoundsAfterLargeDisplacements() throws {
        let triangles = (0..<32).map { SIMD3<Int>(3 * $0, 3 * $0 + 1, 3 * $0 + 2) }
        let ids = Array(0..<96)
        let reference: [Point] = (0..<32).flatMap { i -> [Point] in
            let center = Point(0, Float((i * 13) % 32) * 1_024, 0)
            return Self.first.map { $0 + center }
        }
        let moved: [Point] = (0..<32).flatMap { i -> [Point] in
            let center = Point(8_192 + Float(i / 2) * 128, 0, 0)
            let points = i % 4 == 3 ? Self.fixtures[1].second : Self.first
            return points.map { $0 + center }
        }
        let dynamic = try Review(triangles: triangles, materialVertexIDs: ids)
        let prepared = try Review(triangles: triangles, materialVertexIDs: ids, referenceVertices: reference)
        let original = dynamic.review(vertices: moved)
        #expect(original.metrics.coplanarOverlapPairs == 8)
        #expect(original.metrics.crossingPairs == 8)
        #expect(Snapshot(prepared.review(vertices: moved)) == Snapshot(original))
        #expect(Snapshot(prepared.review(vertices: reference)) == Snapshot(dynamic.review(vertices: reference)))
    }

    @Test func refitRestartsInOriginalOrderAtTheFirstUnresolvedPair() throws {
        let triangles = (0..<16).map { SIMD3<Int>(3 * $0, 3 * $0 + 1, 3 * $0 + 2) }
        let ids = Array(0..<48)
        let tiny = Float.leastNonzeroMagnitude
        let small: [Point] = [[tiny, 0, 0], [2 * tiny, 0, 0], [tiny, tiny, 0]]
        let vertices: [Point] = (0..<16).flatMap { $0.isMultiple(of: 2) ? Self.first : small }
        let scrambledReference: [Point] = (0..<16).flatMap { i -> [Point] in
            let center = Point(Float((i * 11) % 16) * 8, 0, 0)
            return Self.first.map { $0 + center }
        }
        let dynamic = try Review(triangles: triangles, materialVertexIDs: ids)
        let prepared = try Review(triangles: triangles, materialVertexIDs: ids, referenceVertices: scrambledReference)
        let original = dynamic.review(vertices: vertices)
        #expect(original.issues.count == 64)
        #expect(original.metrics.coplanarOverlapPairs == 56)
        #expect(Snapshot(prepared.review(vertices: vertices)) == Snapshot(original))
    }

    @Test func aReferenceNeverChangesValidationOfThePosedInput() throws {
        let triangles: [SIMD3<Int>] = [[0, 1, 2], [3, 4, 5]]
        let ids = [0, 1, 2, 0, 1, 3]
        let reference = Self.first + [[0, 0, 0], [8, 0, 0], [0, 0, 8]]
        let dynamic = try Review(triangles: triangles, materialVertexIDs: ids)
        var nonfinite = reference, torn = reference, degenerate = reference
        nonfinite[2].y = .infinity
        torn[3].y = Float.leastNonzeroMagnitude
        degenerate[2] = degenerate[0]
        let poses = [reference, nonfinite, torn, degenerate, Array(reference.dropLast())]
        let reasons = [nil, Review.UnresolvedReason.nonfiniteVertex, .materialPositionMismatch, .degenerateTriangle, .vertexCountMismatch]
        for seed in [reference, nonfinite, Array(reference.dropLast())] {
            let prepared = try Review(triangles: triangles, materialVertexIDs: ids, referenceVertices: seed)
            for (pose, reason) in zip(poses, reasons) {
                let result = prepared.review(vertices: pose)
                #expect(result.issues.first?.reason == reason)
                #expect(Snapshot(result) == Snapshot(dynamic.review(vertices: pose)))
            }
        }
    }

    @Test func preparedPartitionIsDeterministicAcrossConcurrentSamples() async throws {
        let triangles = (0..<16).map { SIMD3<Int>(3 * $0, 3 * $0 + 1, 3 * $0 + 2) }
        let ids = Array(0..<48)
        let reference: [Point] = (0..<16).flatMap { i -> [Point] in
            let center = Point(Float(i) * 32, 0, 0)
            return Self.first.map { $0 + center }
        }
        let pose: [Point] = (0..<16).flatMap { i -> [Point] in
            let center = Point(Float(i / 2) * 32, 0, 0)
            let f = i.isMultiple(of: 2) ? Self.first : Self.fixtures[1].second
            return f.map { $0 + center }
        }
        let prepared = try Review(triangles: triangles, materialVertexIDs: ids, referenceVertices: reference)
        let dynamic = try Review(triangles: triangles, materialVertexIDs: ids)
        let poses = [reference, pose, Array(pose.dropLast())]
        let expected = poses.map { Snapshot(dynamic.review(vertices: $0)) }
        #expect(expected.map(\.status) == [.clear, .violation, .unresolved])
        await withTaskGroup(of: (Int, Snapshot).self) { group in
            for i in 0..<24 {
                group.addTask {
                    let j = i % poses.count
                    return (j, Snapshot(prepared.review(vertices: poses[j])))
                }
            }
            for await (j, value) in group { #expect(value == expected[j]) }
        }
    }


    @Test func staticMaterialSeamsRequireExactlyTheSameDeformedPosition() throws {
        let a = Self.first, b: [Point] = [[0, 0, 0], [8, 0, 0], [0, -8, 0]]
        let review = try Review(triangles: [[0, 1, 2], [3, 4, 5]], materialVertexIDs: [0, 1, 2, 0, 1, 3])
        #expect(review.review(vertices: a + b).metrics.sharedEdgePairs == 1)
        var changed = a + b
        changed[3].y = Float.leastNonzeroMagnitude
        let report = review.review(vertices: changed)
        #expect(report.status == .unresolved)
        #expect(report.issues.first?.reason == .materialPositionMismatch)
        #expect(report.issues.first?.vertexIndex == 3)
        changed[3].y = -0.0
        #expect(review.review(vertices: changed).status == .clear)
    }

    @Test func nativePIPFoldsBeyondSharedAuthorsAndInterFingerCrossingRemainViolations() throws {
        // Frozen native left P0: 4175/15231, 2625/2627, and 2211/11927.
        // The first two pairs share an author vertex; their intersection extends beyond it.
        let points: [[Point]] = [
            [[-0.089975506067276, 0.7806527614593506, 0.10623776912689209],
             [-0.08896318823099136, 0.780510425567627, 0.1066918820142746],
             [-0.08996224403381348, 0.7805744409561157, 0.10624285042285919],
             [-0.089975506067276, 0.7806527614593506, 0.10623776912689209],
             [-0.08897045999765396, 0.7803157567977905, 0.10663240402936935],
             [-0.08900481462478638, 0.7806153297424316, 0.10670630633831024]],
            [[-0.08163337409496307, 0.7818261384963989, 0.10810937732458115],
             [-0.0825430154800415, 0.7812745571136475, 0.10828287899494171],
             [-0.08267123252153397, 0.7814450263977051, 0.1081073135137558],
             [-0.08176102489233017, 0.7817710638046265, 0.10811148583889008],
             [-0.08267123252153397, 0.7814450263977051, 0.1081073135137558],
             [-0.0828084945678711, 0.7814488410949707, 0.10812339186668396]],
            [[-0.0765988677740097, 0.7905265092849731, 0.10066542029380798],
             [-0.07643970847129822, 0.7888764142990112, 0.10031694173812866],
             [-0.07667113095521927, 0.7893987894058228, 0.10123458504676819],
             [-0.07668537646532059, 0.7889336347579956, 0.09929541498422623],
             [-0.07663285732269287, 0.7896895408630371, 0.10112662613391876],
             [-0.07622508704662323, 0.7884752750396729, 0.10043950378894806]]
        ]
        let authors = [[9559, 9594, 23008, 9559, 9580, 539],
                       [22813, 5671, 15344, 8132, 15344, 2179],
                       [7752, 15292, 1989, 7706, 16540, 1966]]
        for index in points.indices {
            for a in Self.permutations { for b in Self.permutations {
                let order = a + b.map { $0 + 3 }
                let review = try Review(triangles: [[0, 1, 2], [3, 4, 5]],
                                        materialVertexIDs: order.map { authors[index][$0] })
                let report = review.review(vertices: order.map { points[index][$0] })
                #expect(report.status == .violation)
                #expect(report.metrics.crossingPairs == 1)
                #expect(report.metrics.sharedVertexPairs == 0)
                #expect(report.issues.isEmpty)
            }}
        }
    }

    @Test func invalidTopologyCannotEnterTheReview() {
        #expect(throws: Review.InputError.emptyMesh) { try Review(triangles: [], materialVertexIDs: [0, 1, 2]) }
        #expect(throws: Review.InputError.invalidMaterialIdentity) {
            try Review(triangles: [[0, 1, 2]], materialVertexIDs: [0, -1, 2])
        }
        for invalid in [SIMD3<Int>(-1, 1, 2), SIMD3<Int>(0, 1, 3), SIMD3<Int>(0, 1, .max)] {
            #expect(throws: Review.InputError.invalidTriangleIndex) {
                try Review(triangles: [invalid], materialVertexIDs: [0, 1, 2])
            }
        }
        #expect(throws: Review.InputError.repeatedMaterialVertex) {
            try Review(triangles: [[0, 1, 2]], materialVertexIDs: [0, 1, 0])
        }
        #expect(throws: Review.InputError.duplicateMaterialTriangle) {
            try Review(triangles: [[0, 1, 2], [3, 5, 4]], materialVertexIDs: [0, 1, 2, 0, 1, 2])
        }
    }

    @Test func invalidPosesStayUnresolved() throws {
        let review = try Review(triangles: [[0, 1, 2]], materialVertexIDs: [0, 1, 2])
        #expect(review.review(vertices: []).issues.first?.reason == .vertexCountMismatch)
        for invalid in [Float.nan, Float.infinity, -Float.infinity] {
            for axis in 0..<3 {
                var vertices = Self.first
                vertices[1][axis] = invalid
                let report = review.review(vertices: vertices)
                #expect(report.status == .unresolved)
                #expect(report.issues.first?.reason == .nonfiniteVertex)
                #expect(report.issues.first?.vertexIndex == 1)
                #expect(report.metrics.aabbCandidatePairs == 0)
            }
        }
        let degenerate = review.review(vertices: [[0, 0, 0], [1, 1, 1], [2, 2, 2]])
        #expect(degenerate.status == .unresolved)
        #expect(degenerate.issues.first?.reason == .degenerateTriangle)
        let extreme = review.review(vertices: [[Float.leastNonzeroMagnitude, 0, 0],
                                               [Float.greatestFiniteMagnitude, 1, 0], [1, 0, 1]])
        #expect(extreme.status == .unresolved)
        #expect(extreme.issues.first?.reason == .exactArithmeticCapacity)
    }
}
