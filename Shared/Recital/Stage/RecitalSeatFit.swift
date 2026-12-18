import Foundation
import RealityKit
import RecitalAssets
import simd

struct RecitalSeatFit: Codable, Sendable {
    let performerSHA256: String
    let pianoModelSHA256: String
    let pianoGeometrySHA256: String
    let leftSupport: [Float]
    let rightSupport: [Float]

    enum Failure: LocalizedError, Equatable {
        case unprepared, pianoChanged, outsideCushion, surfaceMismatch

        var errorDescription: String? {
            switch self {
            case .unprepared: "坐姿未验证：当前显示模型原姿态。"
            case .pianoChanged: "坐姿未验证：标定使用的不是当前钢琴。"
            case .outsideCushion: "坐姿未验证：两侧落座点与当前琴凳不符。"
            case .surfaceMismatch: "坐姿未验证：模型或表面测点与标定不符。"
            }
        }
    }

    func validate(model: RecitalStageConfiguration.File, on stage: LoadedRecitalStage) throws(Failure) {
        guard performerSHA256 == model.sha256 else { throw Failure.surfaceMismatch }
        guard pianoModelSHA256 == stage.configuration.piano.model.sha256,
              pianoGeometrySHA256 == stage.configuration.piano.geometry.sha256 else { throw Failure.pianoChanged }
    }

    @MainActor
    func verify(performer: Entity, cushion: Entity) throws(Failure) {
        guard let left = Self.point(leftSupport), let right = Self.point(rightSupport),
              right.x - left.x >= 0.04 else { throw Failure.outsideCushion }
        let bounds = cushion.visualBounds(relativeTo: nil)
        let depth = bounds.max.z - bounds.min.z
        guard depth > 0, [left, right].allSatisfy({ point in
            let fraction = (point.z - bounds.min.z) / depth
            return point.x > bounds.min.x && point.x < bounds.max.x
                && fraction >= 1 / Float(3) && fraction <= 0.5
                && (-0.003...0.010).contains(point.y - bounds.max.y)
        }) else { throw Failure.outsideCushion }
        guard Self.hasSurfaceVertices(at: [left, right], in: performer) else { throw Failure.surfaceMismatch }
    }

    private static func point(_ coordinates: [Float]) -> SIMD3<Float>? {
        guard coordinates.count == 3, coordinates.allSatisfy(\.isFinite) else { return nil }
        return SIMD3(coordinates[0], coordinates[1], coordinates[2])
    }

    @MainActor
    private static func hasSurfaceVertices(at points: [SIMD3<Float>], in performer: Entity) -> Bool {
        var missing = points
        let tolerance: Float = 0.003
        func visit(_ entity: Entity) {
            guard !missing.isEmpty else { return }
            let bounds = entity.visualBounds(recursive: false, relativeTo: nil)
            if missing.contains(where: { point in
                (0..<3).allSatisfy { axis in
                    point[axis] >= bounds.min[axis] - tolerance && point[axis] <= bounds.max[axis] + tolerance
                }
            }), let mesh = entity.components[ModelComponent.self]?.mesh {
                let contents = mesh.contents
                let models = Dictionary(uniqueKeysWithValues: contents.models.map { ($0.id, $0) })
                for instance in contents.instances {
                    guard let model = models[instance.model] else { continue }
                    let transform = entity.transformMatrix(relativeTo: nil) * instance.transform
                    for part in model.parts {
                        for vertex in part.positions.elements {
                            let world = transform * SIMD4(vertex.x, vertex.y, vertex.z, 1)
                            let position = SIMD3(world.x, world.y, world.z)
                            for index in missing.indices.reversed()
                            where simd_distance_squared(missing[index], position) <= tolerance * tolerance {
                                missing.remove(at: index)
                            }
                            if missing.isEmpty { return }
                        }
                    }
                }
            }
            for child in entity.children { visit(child) }
        }
        visit(performer)
        return missing.isEmpty
    }
}
