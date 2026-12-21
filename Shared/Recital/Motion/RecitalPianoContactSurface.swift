import PianoPerformance
import RealityKit
import simd

/// Immutable search geometry copied once from the actual native piano import.
/// Coordinates are relative to the piano root, in metres, with +Y up and +Z toward the pianist.
/// Signed search margins do not certify skin penetration or a complete continuous performance.
struct RecitalPianoContactSurface: Sendable {
    typealias Triangle = PianoContactGeometry.Triangle

    enum Failure: Error, Equatable, Sendable {
        case missingOrAmbiguousKey(Int)
        case invalidRestPose(Int)
        case unreadableMesh(Int)
        case invalidCapTopology(Int)
        case unknownKey(Int)
        case invalidDepth
        case invalidFrontRail
    }

    struct Key: Sendable {
        let midi: Int
        let restTransform: simd_float4x4
        let maxAngle: Float
        let triangles: [Triangle]
        let capTriangleIndices: [Int]
    }

    struct PosedKey: Sendable {
        let midi: Int
        let depth: Float
        let triangles: [Triangle]
        let capTriangles: [Triangle]
        let surface: PianoContactGeometry.ClosedSurface
        let cap: PianoContactGeometry.KeyCap
    }

    /// Ordered MIDI 21...108. Stored triangles are in each key's undeformed local coordinates.
    let keys: [Key]
    let frontRail: FrontRail

    private struct ImportedPart: Sendable {
        let transform: simd_double4x4
        let positions: [SIMD3<Float>]
        let indices: [UInt32]
    }

    private struct ImportedKey: Sendable {
        let midi: Int
        let rest: simd_float4x4
        let maxAngle: Float
        let parts: [ImportedPart]
    }

    /// Capture before any key animation. Native reads stay on MainActor; geometry preparation does not.
    @MainActor
    init(piano: Entity, geometry: PianoGeometry) async throws {
        do {
            try geometry.validate()
        } catch PianoGeometry.Failure.invalid {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let names = Set(geometry.keys.map(\.node))
        var named: [String: [Entity]] = [:]
        var queue = [piano]
        while let entity = queue.popLast() {
            if names.contains(entity.name) { named[entity.name, default: []].append(entity) }
            queue.append(contentsOf: entity.children)
        }
        var captured: [ImportedKey] = []
        for spec in geometry.keys {
            try Task.checkCancellation()
            guard let matches = named[spec.node], matches.count == 1, let key = matches.first else {
                throw Failure.missingOrAmbiguousKey(spec.midi)
            }
            let rest = key.transformMatrix(relativeTo: piano)
            let expected = Transform(translation: SIMD3(spec.pivot)).matrix
            let local = key.transform
            let localMatrix = local.matrix
            let expectedLocal = Transform(translation: local.translation).matrix
            let scaleDifference = simd_abs(local.scale - SIMD3<Float>(repeating: 1))
            // ponytail: 播放直接覆盖键的局部 orientation；父旋转或缩放不能由子级 rest 抵消。
            // 当前源只允许局部纯平移，合成 rest 仍须匹配实际键轴心；纯父平移不受限。
            guard scaleDifference.x.isFinite, scaleDifference.y.isFinite, scaleDifference.z.isFinite,
                  simd_reduce_max(scaleDifference) <= 0.000001, (0..<4).allSatisfy({ column in
                let difference = simd_abs(rest[column] - expected[column])
                let localDifference = simd_abs(localMatrix[column] - expectedLocal[column])
                return difference.x.isFinite && difference.y.isFinite && difference.z.isFinite && difference.w.isFinite
                    && localDifference.x.isFinite && localDifference.y.isFinite
                    && localDifference.z.isFinite && localDifference.w.isFinite
                    && simd_reduce_max(difference) <= 0.000001 && simd_reduce_max(localDifference) <= 0.000001
            }) else { throw Failure.invalidRestPose(spec.midi) }
            var parts: [ImportedPart] = []
            queue = [key]
            while let entity = queue.popLast() {
                if entity !== key, names.contains(entity.name) { throw Failure.unreadableMesh(spec.midi) }
                queue.append(contentsOf: entity.children)
                guard let component = entity.components[ModelComponent.self] else { continue }
                let contents = component.mesh.contents
                let models = Array(contents.models)
                let instances = Array(contents.instances)
                guard !models.isEmpty, !instances.isEmpty,
                      Set(models.map(\.id)).count == models.count,
                      Set(instances.map(\.id)).count == instances.count else { throw Failure.unreadableMesh(spec.midi) }
                let entityTransform = Self.doubleMatrix(entity.transformMatrix(relativeTo: key))
                for instance in instances {
                    guard let model = models.first(where: { $0.id == instance.model }), !model.parts.isEmpty else {
                        throw Failure.unreadableMesh(spec.midi)
                    }
                    let transform = entityTransform * Self.doubleMatrix(instance.transform)
                    for part in model.parts {
                        guard part.skeletonID == nil, part.jointInfluences == nil,
                              component.materials.indices.contains(part.materialIndex),
                              let buffer = part.triangleIndices else { throw Failure.unreadableMesh(spec.midi) }
                        parts.append(.init(transform: transform, positions: part.positions.elements, indices: buffer.elements))
                    }
                }
            }
            captured.append(.init(midi: spec.midi, rest: rest, maxAngle: spec.maxAngle, parts: parts))
        }
        let inputs = captured
        let preparation = Task.detached(priority: .userInitiated) { try Self.prepare(inputs) }
        keys = try await withTaskCancellationHandler {
            try await preparation.value
        } onCancel: {
            preparation.cancel()
        }
        try Task.checkCancellation()
        frontRail = try FrontRail.capture(piano: piano)
    }

    private static func prepare(_ inputs: [ImportedKey]) throws -> [Key] {
        try inputs.map { key in
            try Task.checkCancellation()
            var triangles: [Triangle] = []
            for part in key.parts {
                let transform = part.transform
                let determinant = simd_determinant(simd_double3x3(
                    SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
                    SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                    SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)))
                guard determinant.isFinite, determinant != 0,
                      transform.columns.0.w == 0, transform.columns.1.w == 0,
                      transform.columns.2.w == 0, transform.columns.3.w == 1,
                      !part.positions.isEmpty, !part.indices.isEmpty, part.indices.count.isMultiple(of: 3),
                      part.indices.allSatisfy({ Int($0) < part.positions.count }) else {
                    throw Failure.unreadableMesh(key.midi)
                }
                let points = part.positions.map { point(SIMD3<Double>($0), transformedBy: transform) }
                guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
                    throw Failure.unreadableMesh(key.midi)
                }
                for offset in stride(from: 0, to: part.indices.count, by: 3) {
                    let a = points[Int(part.indices[offset])]
                    let b = points[Int(part.indices[offset + 1])]
                    let c = points[Int(part.indices[offset + 2])]
                    // A reflected instance reverses geometric winding; retain outward source orientation.
                    triangles.append(determinant > 0 ? .init(a, b, c) : .init(a, c, b))
                }
            }
            let capIndices = try capIndices(triangles, midi: key.midi)
            _ = try PianoContactGeometry.ClosedSurface(triangles: triangles)
            _ = try PianoContactGeometry.KeyCap(triangles: capIndices.map { triangles[$0] })
            return .init(midi: key.midi, restTransform: key.rest, maxAngle: key.maxAngle,
                         triangles: triangles, capTriangleIndices: capIndices)
        }
    }
    /// The fixed Key Slip below the fronts of the keys. This is not an 89th key,
    /// and it does not include the dampers, pedals, bench or rest of the cabinet.
    struct FrontRail: Sendable {
        struct SourceFace: Equatable, Sendable {
            let node: String
            let instance: String
            let model: String
            let part: String
            let triangle: Int
        }

        struct Evidence: Codable, Equatable, Sendable {
            struct Hit: Codable, Equatable, Sendable {
                let handTriangle: Int
                let railTriangle: Int
                let kind: String
            }
            struct Unresolved: Codable, Equatable, Sendable {
                let handTriangle: Int?
                let railTriangle: Int?
                let handVertex: Int?
                let reason: String
            }
            let status: String
            let intersections: [Hit]
            let issues: [Unresolved]
            let testedPairs: Int
        }

        let facets: [[SIMD3<Float>]]
        let sourceFaces: [SourceFace]
        private let boundary: PianoSkinSurfaceReview.FixedBoundary

        @MainActor
        static func capture(piano: Entity) throws -> Self {
            var queue = [piano], rails: [Entity] = []
            while let entity = queue.popLast() {
                if entity.name == "donor_Key_Slip" { rails.append(entity) }
                queue.append(contentsOf: entity.children)
            }
            guard rails.count == 1, let rail = rails.first else { throw Failure.invalidFrontRail }
            var facets: [[SIMD3<Float>]] = [], faces: [SourceFace] = []
            func collect(_ entity: Entity, node: String) throws {
                try Task.checkCancellation()
                if let component = entity.components[ModelComponent.self] {
                    let contents = component.mesh.contents
                    let models = Array(contents.models)
                    let instances = Array(contents.instances)
                    guard !models.isEmpty, !instances.isEmpty,
                          Set(models.map(\.id)).count == models.count,
                          Set(instances.map(\.id)).count == instances.count else { throw Failure.invalidFrontRail }
                    let entityToPiano = entity.transformMatrix(relativeTo: piano)
                    for instance in instances {
                        guard let model = models.first(where: { $0.id == instance.model }),
                              !model.parts.isEmpty else { throw Failure.invalidFrontRail }
                        let matrix = entityToPiano * instance.transform
                        guard [matrix.columns.0.w, matrix.columns.1.w, matrix.columns.2.w, matrix.columns.3.w]
                                == [0, 0, 0, 1] else { throw Failure.invalidFrontRail }
                        for part in model.parts {
                            guard part.skeletonID == nil, part.jointInfluences == nil, part.blendShapeNames.isEmpty,
                                  let indices = part.triangleIndices?.elements,
                                  !indices.isEmpty, indices.count.isMultiple(of: 3) else { throw Failure.invalidFrontRail }
                            let points = part.positions.elements.map {
                                let q = matrix * SIMD4($0, 1)
                                return SIMD3(q.x, q.y, q.z)
                            }
                            guard indices.allSatisfy({ points.indices.contains(Int($0)) }) else {
                                throw Failure.invalidFrontRail
                            }
                            for j in stride(from: 0, to: indices.count, by: 3) {
                                facets.append([points[Int(indices[j])], points[Int(indices[j + 1])], points[Int(indices[j + 2])]])
                                faces.append(.init(node: node, instance: instance.id, model: model.id,
                                                   part: part.id, triangle: j / 3))
                            }
                        }
                    }
                }
                for (i, child) in entity.children.enumerated() {
                    try collect(child, node: node + "/\(i):\(child.name)")
                }
            }
            try collect(rail, node: rail.name)
            return try .init(facets: facets, sourceFaces: faces, boundary: .init(facets: facets))
        }

        func review(vertices: [SIMD3<Float>], triangles: [SIMD3<Int>]) throws -> Evidence {
            let result = try boundary.review(vertices: vertices, triangles: triangles)
            return .init(status: result.status.rawValue, intersections: result.intersections.map {
                .init(handTriangle: $0.firstTriangleIndex, railTriangle: $0.secondTriangleIndex, kind: $0.kind.rawValue)
            }, issues: result.issues.map {
                .init(handTriangle: $0.firstTriangleIndex, railTriangle: $0.secondTriangleIndex,
                      handVertex: $0.vertexIndex, reason: $0.reason.rawValue)
            }, testedPairs: result.testedPairs)
        }
    }

    /// The Float angle/depth contract matches RecitalSpatialRuntime's native key rotation.
    private static func pose(_ key: Key, depth: Float) throws -> simd_double4x4 {
        guard depth.isFinite, (0...1).contains(depth) else { throw Failure.invalidDepth }
        let rotation = simd_float4x4(simd_quatf(angle: key.maxAngle * depth, axis: [1, 0, 0]))
        return doubleMatrix(key.restTransform) * doubleMatrix(rotation)
    }

    private static func posed(_ t: Triangle, by m: simd_double4x4) -> Triangle {
        Triangle(point(t.a, transformedBy: m), point(t.b, transformedBy: m), point(t.c, transformedBy: m))
    }

    private static func playingTriangles(_ key: Key, by transform: simd_double4x4) -> [Triangle] {
        key.capTriangleIndices.map { posed(key.triangles[$0], by: transform) }
    }

    static func playingCap(_ key: Key, depth: Float) throws -> PianoContactGeometry.KeyCap {
        try .init(triangles: playingTriangles(key, by: pose(key, depth: depth)))
    }

    /// Verification queries the original complete key in key-local space. Only
    /// the finite playing cap needs to move to contact space, not the search BVH.
    struct ReviewKey: Sendable {
        let depth: Float
        let body: PianoHandSurfaceConstraints.Key
        let cap: PianoContactGeometry.KeyCap
        let highest: Double
        fileprivate let source: Key
    }

    static func reviewKey(_ key: Key, depth: Float) throws -> ReviewKey {
        try reviewKey(key, depth: depth, preparedBody: nil)
    }

    static func reviewKey(_ key: ReviewKey, depth: Float) throws -> ReviewKey {
        try reviewKey(key.source, depth: depth, preparedBody: key.body)
    }

    private static func reviewKey(_ key: Key, depth: Float,
                                  preparedBody: PianoHandSurfaceConstraints.Key?) throws -> ReviewKey {
        let transform = try pose(key, depth: depth)
        let inverse = simd_inverse(transform)
        let caps = playingTriangles(key, by: transform)
        let highest = caps.reduce(-Double.infinity) { max($0, $1.a.y, $1.b.y, $1.c.y) }
        return try .init(depth: depth,
            body: preparedBody?.reposed(contactToKey: inverse)
                ?? .init(surfaceIndex: key.midi - 21, contactToKey: inverse, originalLocalTriangles: key.triangles),
            cap: .init(triangles: caps), highest: highest, source: key)
    }

    /// Reuse the returned value for all search samples at this depth. It owns no native objects.
    func posedKey(midi: Int, depth: Float) throws -> PosedKey {
        guard (21...108).contains(midi) else { throw Failure.unknownKey(midi) }
        let key = keys[midi - 21]
        let transform = try Self.pose(key, depth: depth)
        let triangles = key.triangles.map { Self.posed($0, by: transform) }
        let caps = key.capTriangleIndices.map { triangles[$0] }
        return try .init(midi: midi, depth: depth, triangles: triangles, capTriangles: caps,
                         surface: .init(triangles: triangles), cap: .init(triangles: caps))
    }

    private static func doubleMatrix(_ value: simd_float4x4) -> simd_double4x4 {
        .init(SIMD4<Double>(value.columns.0), SIMD4<Double>(value.columns.1),
              SIMD4<Double>(value.columns.2), SIMD4<Double>(value.columns.3))
    }

    private static func point(_ value: SIMD3<Double>, transformedBy matrix: simd_double4x4) -> SIMD3<Double> {
        let result = matrix * SIMD4(value, 1)
        return [result.x, result.y, result.z]
    }

    /// The current piano's finite playing plateau, using its original triangles and heights.
    /// Rolled edges can fold in vertical projection; they remain in the closed collision body.
    private static func capIndices(_ triangles: [Triangle], midi: Int) throws -> [Int] {
        guard !triangles.isEmpty else { throw Failure.unreadableMesh(midi) }
        struct Edge: Hashable { let a: Int; let b: Int }
        var parents = Array(triangles.indices)
        var vertices: [SIMD3<Double>: Int] = [:]
        var edges: [Edge: Int] = [:]
        func root(_ index: Int) -> Int {
            var value = index
            while parents[value] != value {
                parents[value] = parents[parents[value]]
                value = parents[value]
            }
            return value
        }
        for (index, triangle) in triangles.enumerated() {
            let ids = [triangle.a, triangle.b, triangle.c].map { point -> Int in
                if let id = vertices[point] { return id }
                let id = vertices.count
                vertices[point] = id
                return id
            }
            for i in 0..<3 {
                let a = ids[i], b = ids[(i + 1) % 3]
                let edge = Edge(a: min(a, b), b: max(a, b))
                if let other = edges[edge] { parents[root(index)] = root(other) }
                else { edges[edge] = index }
            }
        }
        let top = vertices.keys.map(\.y).max()!
        // ponytail: 顶平台只用原始有限面；1µm沿用原生Float顶部量化门，不改变顶点高度。
        // 倒角不作为支撑域，仍完整参与ClosedSurface碰撞。倒角触点需另做投影包络，不能据此判物理不可达。
        let caps = triangles.indices.filter { index in
            let t = triangles[index]
            return simd_cross(t.b - t.a, t.c - t.a).y > 0
                && [t.a, t.b, t.c].allSatisfy({ abs($0.y - top) < 0.000001 })
        }
        let topComponents = Set(caps.map { root($0) })
        guard !caps.isEmpty, topComponents.count == 1 else { throw Failure.invalidCapTopology(midi) }
        return caps
    }
}
