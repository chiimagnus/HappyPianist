import RealityKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A short, piano-local window onto the same physical strokes that animate the keys.
@MainActor
final class RecitalNoteBeams {
    let root = Entity()
    private let keys: [(Entity, RecitalPianoGeometry.Key)]
    private let mesh = MeshResource.generateBox(size: SIMD3<Float>(0.016, 0.065, 0.007), cornerRadius: 0.003)
    private let left = UnlitMaterial(color: .init(red: 0.24, green: 0.64, blue: 1, alpha: 1))
    private let right = UnlitMaterial(color: .init(red: 0.47, green: 0.89, blue: 0.28, alpha: 1))
    private var slots: [ModelEntity] = []
    private var lastSeconds: Double?

    init(keys: [(Entity, RecitalPianoGeometry.Key)]) {
        self.keys = keys
        root.name = "RecitalNoteBeams"
    }

    func apply(_ strokes: [RecitalPianoMotion.Stroke], at seconds: Double, until end: Double) {
        guard seconds != lastSeconds else { return }
        lastSeconds = seconds
        let lookahead = 3.2
        let speed: Float = 0.11
        let horizon = min(seconds + lookahead, end)
        var count = 0
        for stroke in strokes where stroke.release > seconds && stroke.strike < horizon {
            let bottom = Float(max(0, stroke.strike - seconds)) * speed
            let top = Float(min(horizon, stroke.release) - seconds) * speed
            guard top > bottom else { continue }
            let (entity, key) = keys[stroke.midi - 21]
            let beam = slot(count, leftHand: stroke.leftHand)
            let width = key.width * (key.black ? 1 : 0.84)
            // Separate adjacent black and white lanes in depth, as on the actual keyboard.
            var landing = SIMD3<Float>(key.x, key.top, key.back + (key.black ? 0.021 : 0.011))
            // Follow this stroke's key travel, never the previous repeat on the same key.
            if seconds >= stroke.start {
                let pivot = SIMD3<Float>(key.pivot)
                landing = pivot + entity.orientation.act(landing - pivot)
            }
            beam.transform = Transform(
                scale: [width / 0.016, (top - bottom) / 0.065, 1],
                translation: landing + [0, (top + bottom) / 2, 0]
            )
            let opacity = bottom == 0 ? 1 : min(0.78, (Float(lookahead) * speed - bottom) / 0.05)
            if beam.components[OpacityComponent.self]?.opacity != opacity {
                beam.components.set(OpacityComponent(opacity: opacity))
            }
            if !beam.isEnabled { beam.isEnabled = true }
            count += 1
        }
        for beam in slots.dropFirst(count) where beam.isEnabled { beam.isEnabled = false }
    }

    /// Pool only the simultaneous notes, not one entity per note of the entire score.
    private func slot(_ index: Int, leftHand: Bool) -> ModelEntity {
        if index == slots.count {
            let beam = ModelEntity()
            let core = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
            core.scale = [0.42, 0.96, 0.48]
            beam.addChild(core)
            root.addChild(beam)
            slots.append(beam)
        }
        let beam = slots[index]
        let side = leftHand ? "left" : "right"
        if beam.name != side {
            var shell = leftHand ? left : right
            shell.blending = .transparent(opacity: .init(floatLiteral: 0.65))
            beam.model = ModelComponent(mesh: mesh, materials: [shell])
            beam.name = side
        }
        return beam
    }
}
