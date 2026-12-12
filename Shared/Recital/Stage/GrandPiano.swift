import RealityKit
import simd

/// A bound instrument, independent of the source of key movement.
@MainActor
struct GrandPiano {
    let entity: Entity
    let geometry: RecitalPianoGeometry
    let keys: [(Entity, RecitalPianoGeometry.Key)]
    private let dampers: [(Entity, RecitalPianoGeometry.Dampers.Action)]
    private let pedal: Entity

    init(entity piano: Entity, geometry: RecitalPianoGeometry) throws {
        entity = piano
        self.geometry = geometry
        keys = try geometry.keys.map { spec in
            let entity = try Self.required(spec.node, in: piano)
            try Self.checkMatrix(entity.transformMatrix(relativeTo: piano),
                                 expected: Transform(translation: SIMD3(spec.pivot)).matrix)
            return (entity, spec)
        }
        pedal = try Self.required(geometry.sustain.node, in: piano)
        try Self.checkMatrix(pedal.transformMatrix(relativeTo: piano),
                             expected: Transform(translation: SIMD3(geometry.sustain.pivot)).matrix)
        dampers = try geometry.dampers.action.map { spec in
            let entity = try Self.required(spec.node, in: piano)
            let expected = Transform(scale: .one, rotation: simd_quatf(angle: spec.rotationY, axis: [0, 1, 0]),
                                     translation: SIMD3(spec.restPosition))
            try Self.checkMatrix(entity.transformMatrix(relativeTo: piano), expected: expected.matrix)
            return (entity, spec)
        }
    }

    func applyMechanics(depths: [Float], sustain: Float) {
        for (entity, key) in keys {
            entity.orientation = simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0])
        }
        pedal.orientation = simd_quatf(angle: geometry.sustain.maxAngle * sustain, axis: [1, 0, 0])
        let mechanism = geometry.dampers
        let pedalLift = min(1, max(0, (sustain - mechanism.pedalLiftStart) / (mechanism.pedalLiftEnd - mechanism.pedalLiftStart)))
        for (entity, damper) in dampers {
            let keyLift = min(1, max(0, (depths[damper.midi - 21] - mechanism.keyLiftStart) / (1 - mechanism.keyLiftStart)))
            entity.position.y = damper.restPosition[1] + mechanism.lift * max(keyLift, pedalLift)
        }
    }

    private static func required(_ name: String, in root: Entity) throws -> Entity {
        guard let entity = root.findEntity(named: name) else { throw RecitalArchiveError.inconsistentSpatialAssets }
        return entity
    }

    private static func checkMatrix(_ actual: simd_float4x4, expected: simd_float4x4) throws {
        for column in 0..<4 {
            guard simd_reduce_max(simd_abs(actual[column] - expected[column])) < 0.0001 else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
    }
}
