#if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
import RealityKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Points are observed in each moving key's own frame. Score membership
/// changes only their colour, never their position or existence.
@MainActor
final class RecitalTouchMarkers {
    let root = Entity()
    private let mesh = MeshResource.generateSphere(radius: 0.007)
    private var slots: [ModelEntity] = []

    init() {
        root.name = "RecitalTouchMarkers"
    }

    func apply(_ frame: RecitalTouchTrack.Frame?, program: LoadedRecital,
               keys: [(Entity, PianoGeometry.Key)]) {
        let points = frame?.points ?? []
        let planned = frame.map { program.activeKeys(at: $0.time) } ?? []
        for (index, point) in points.enumerated() {
            if index == slots.count {
                let marker = ModelEntity()
                marker.scale = [1, 0.14, 1]
                root.addChild(marker)
                slots.append(marker)
            }
            let marker = slots[index]
            let key = keys[point.midi - 21].0
            let state = point.evidence == .contact && !planned.contains(point.midi)
                ? "extra" : point.evidence.rawValue
            if marker.name != state {
                let material: UnlitMaterial
                switch point.evidence {
                case .contact: material = UnlitMaterial(color: planned.contains(point.midi) ? .systemTeal : .systemPurple)
                case .penetration: material = UnlitMaterial(color: .systemOrange)
                case .uncertain: material = UnlitMaterial(color: .systemGray)
                }
                marker.model = ModelComponent(mesh: mesh, materials: [material])
                marker.name = state
            }
            marker.position = key.convert(position: point.position + [0, 0.001, 0], to: root)
            marker.orientation = key.orientation(relativeTo: root)
            if !marker.isEnabled { marker.isEnabled = true }
        }
        for unused in slots.dropFirst(points.count) where unused.isEnabled { unused.isEnabled = false }
    }
}
#endif
