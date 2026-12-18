import Foundation
import RealityKit

/// Compile this consumer with only the two Shared/PianoStage production files.
@main
enum PianoStageConsumer {
    @MainActor
    static func main() async throws {
        precondition(CommandLine.arguments.count == 3, "Expected piano.usdz and piano-geometry.json paths")
        let modelURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let geometryURL = URL(fileURLWithPath: CommandLine.arguments[2])
        let geometry = try JSONDecoder().decode(PianoGeometry.self, from: Data(contentsOf: geometryURL))
        try geometry.validate()
        let entity = try await Entity(contentsOf: modelURL)
        let piano = try GrandPiano(entity: entity, geometry: geometry)
        let identities = piano.keys.map { ObjectIdentifier($0.0) }

        piano.applyMechanics(depths: [Float](repeating: 0.5, count: 88), sustain: 0.5)
        precondition(piano.keys.allSatisfy { $0.0.orientation.angle > 0 && $0.0.orientation.angle < $0.1.maxAngle })
        piano.applyMechanics(depths: [Float](repeating: 1, count: 88), sustain: 1)
        precondition(piano.keys.allSatisfy { abs($0.0.orientation.angle - $0.1.maxAngle) < 0.00001 })
        piano.applyMechanics(depths: [Float](repeating: 0, count: 88), sustain: 0)
        precondition(piano.keys.allSatisfy { abs($0.0.orientation.angle) < 0.000001 })
        precondition(piano.keys.map { ObjectIdentifier($0.0) } == identities)
        precondition(piano.entity === entity)
        let pedal = entity.findEntity(named: geometry.sustain.node)!
        precondition(abs(pedal.orientation.angle) < 0.000001)
        for spec in geometry.dampers.action {
            let damper = entity.findEntity(named: spec.node)!
            precondition(abs(damper.position.y - spec.restPosition[1]) < 0.000001)
        }
        let benchName = geometry.bench!.node
        let bench = entity.findEntity(named: benchName)!
        let original = bench.visualBounds(relativeTo: entity)
        let mechanics = geometry.keys.map(\.node) + geometry.dampers.action.map(\.node) + [geometry.sustain.node]
        for (offset, height) in [(Float(-0.25), Float(0.35)), (0.25, 0.60), (-0.08, 0.48), (0, 0.55), (0.05, 0.48)] {
            let candidate = entity.clone(recursive: true)
            let before = mechanics.map { candidate.findEntity(named: $0)!.transformMatrix(relativeTo: candidate) }
            try GrandPiano.placeBench(in: candidate, using: geometry, depthOffsetM: offset, seatHeightM: height)
            let moved = candidate.findEntity(named: benchName)!.visualBounds(relativeTo: candidate)
            precondition(abs(moved.min.y - original.min.y) < 0.0001)
            precondition(abs(moved.max.y - height) < 0.0001)
            precondition(abs(moved.min.z - original.min.z - offset) < 0.0001)
            precondition(abs(moved.max.z - original.max.z - offset) < 0.0001)
            precondition(abs(moved.min.x - original.min.x) < 0.0001)
            precondition(abs(moved.max.x - original.max.x) < 0.0001)
            for (name, transform) in zip(mechanics, before) {
                precondition(candidate.findEntity(named: name)!.transformMatrix(relativeTo: candidate) == transform)
            }
        }
        print("PianoStage consumer passed: \(piano.keys.count) keys, \(geometry.dampers.action.count) dampers, pedal reset, independent bench depth and height")
    }
}
