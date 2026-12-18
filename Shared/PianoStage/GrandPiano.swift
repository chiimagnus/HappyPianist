import RealityKit
import simd

/// A bound instrument, independent of the source of key movement.
@MainActor
struct GrandPiano {
    enum Failure: Error, Equatable, Sendable { case binding }

    let entity: Entity
    let geometry: PianoGeometry
    let keys: [(Entity, PianoGeometry.Key)]
    private let dampers: [(Entity, PianoGeometry.Dampers.Action)]
    private let pedal: Entity

    init(entity piano: Entity, geometry: PianoGeometry) throws {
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

    static func placeBench(in piano: Entity, using geometry: PianoGeometry,
                           depthOffsetM: Float, seatHeightM: Float) throws {
        guard let reference = geometry.bench else { throw Failure.binding }
        let bench = try required(reference.node, in: piano)
        let bounds = bench.visualBounds(relativeTo: piano)
        let floor = bounds.min.y
        guard abs(bounds.max.y - reference.seatHeight) < 0.001,
              reference.seatHeight > floor, seatHeightM > floor else { throw Failure.binding }
        let heightRatio = (seatHeightM - floor) / (reference.seatHeight - floor)
        let adjustment = Transform(scale: [1, heightRatio, 1],
            translation: [0, floor * (1 - heightRatio), depthOffsetM])
        let target = adjustment.matrix * bench.transformMatrix(relativeTo: piano)
        bench.setTransformMatrix(target, relativeTo: piano)
        try checkMatrix(bench.transformMatrix(relativeTo: piano), expected: target)
    }

    private static func required(_ name: String, in root: Entity) throws -> Entity {
        guard let entity = root.findEntity(named: name) else { throw Failure.binding }
        return entity
    }

    private static func checkMatrix(_ actual: simd_float4x4, expected: simd_float4x4) throws {
        for column in 0..<4 {
            guard simd_reduce_max(simd_abs(actual[column] - expected[column])) < 0.0001 else {
                throw Failure.binding
            }
        }
    }
}
