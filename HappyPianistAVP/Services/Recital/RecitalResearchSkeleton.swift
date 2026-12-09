#if DEBUG && targetEnvironment(simulator)
import CoreFoundation
import RealityKit
import simd
import UIKit

/// Draws the authored parent-child graph, not a second motion model.
@MainActor
final class RecitalResearchSkeleton {
    private struct Link {
        let child: Int
        let parent: Int
        let width: Float
        let entity: ModelEntity
    }

    private let binding: RecitalCompleteMotionDocument.Binding
    let entity = Entity()
    private var links: [Link] = []
    private var markers: [(index: Int, entity: ModelEntity)] = []
    private var footAxes: [(index: Int, entity: ModelEntity)] = []

    init(binding: RecitalCompleteMotionDocument.Binding) {
        self.binding = binding
        entity.name = "R1ResearchSkeleton"
        let rod = MeshResource.generateBox(size: 1)
        let jointMarker = MeshResource.generateSphere(radius: 0.0038)
        let neutral = UnlitMaterial(color: .init(red: 0.88, green: 0.90, blue: 0.96, alpha: 1))
        let left = UnlitMaterial(color: .init(red: 0.30, green: 0.90, blue: 0.98, alpha: 1))
        let right = UnlitMaterial(color: .init(red: 1, green: 0.66, blue: 0.24, alpha: 1))

        let arms = ["upperarm_", "forearm_", "hand_"]
        let legs = ["thigh_", "shin_", "foot_"]
        let axial = Set(["pelvis", "spine", "chest", "neck", "head"])
        let indices = Dictionary(uniqueKeysWithValues: binding.joints.enumerated().map { ($0.element.name, $0.offset) })
        for (index, joint) in binding.joints.enumerated() {
            let name = joint.name
            let material = name.hasSuffix("_l") ? left : name.hasSuffix("_r") ? right : neutral
            if let parent = joint.parent, let parentIndex = indices[parent] {
                let model = ModelEntity(mesh: rod, materials: [material])
                model.name = "bone." + name
                entity.addChild(model)
                let width: Float = axial.contains(name) || legs.contains { name.hasPrefix($0) }
                    ? 0.008 : arms.contains { name.hasPrefix($0) } ? 0.005 : 0.0028
                links.append(.init(child: index, parent: parentIndex, width: width, entity: model))
            }
            if name.hasPrefix("foot_") {
                // An axial marker shows the authored foot orientation even when the rig has no toe joint.
                let model = ModelEntity(mesh: rod, materials: [material])
                model.name = "joint." + name
                model.scale = [0.012, 0.030, 0.012]
                entity.addChild(model)
                footAxes.append((index, model))
            } else if name.contains("_tip_") || name.hasPrefix("hand_")
                        || name.hasPrefix("heel_") || name.hasPrefix("pedal_contact_") {
                let model = ModelEntity(mesh: jointMarker, materials: [material])
                model.name = "joint." + name
                entity.addChild(model)
                markers.append((index, model))
            }
        }
    }

    func apply(_ pose: RecitalCompleteMotionDocument.Pose) {
        let matrices = binding.worldMatrices(pose.joints)
        let points = matrices.map {
            let origin = $0.columns.3
            return SIMD3(Float(origin.x), Float(origin.y), Float(origin.z))
        }
        for link in links {
            let from = points[link.parent]
            let to = points[link.child]
            let offset = to - from
            let length = simd_length(offset)
            link.entity.isEnabled = length > 0
            guard length > 0 else { continue }
            link.entity.transform = Transform(
                scale: [link.width, length, link.width],
                rotation: simd_quatf(from: [0, 1, 0], to: offset / length),
                translation: (from + to) * 0.5
            )
        }
        for marker in markers {
            marker.entity.position = points[marker.index]
        }
        for marker in footAxes {
            let axis = matrices[marker.index].columns.1
            let direction = simd_normalize(SIMD3(Float(axis.x), Float(axis.y), Float(axis.z)))
            marker.entity.position = points[marker.index]
            marker.entity.orientation = simd_quatf(from: [0, 1, 0], to: direction)
        }
    }
}
#endif
