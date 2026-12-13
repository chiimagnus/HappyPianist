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
        print("PianoStage consumer passed: \(piano.keys.count) keys, \(geometry.dampers.action.count) dampers, pedal reset, original entities")
    }
}
