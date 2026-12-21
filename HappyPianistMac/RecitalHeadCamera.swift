import RealityKit
import simd

@MainActor
struct RecitalHeadCamera {
    private let model: ModelEntity
    private let head: [Int]
    private let mount: simd_float4x4

    init?(performer: Entity) {
        guard let stage = performer.parent,
              let key = stage.findEntity(named: "key_60") else { return nil }
        var candidates = [performer]
        while let entity = candidates.popLast() {
            if let model = entity as? ModelEntity,
               let pose = model.components[SkeletalPosesComponent.self]?.poses.default,
               let headName = pose.jointNames.first(where: { $0.split(separator: "/").last == "head" }),
               pose.jointNames.count == pose.jointTransforms.count {
                let components = headName.split(separator: "/")
                let chain = components.indices.compactMap { i in
                    pose.jointNames.firstIndex(of: components[...i].joined(separator: "/"))
                }
                guard chain.count == components.count else { return nil }
                self.model = model
                self.head = chain
                let restHead = chain.reduce(model.transformMatrix(relativeTo: nil)) { world, index in
                    world * pose.jointTransforms[index].matrix
                }
                // 林秋 forehead anchor: in front of the beanie and glasses in piano space.
                let delta = stage.transformMatrix(relativeTo: nil) * SIMD4<Float>(0, 0.075, -0.174, 0)
                let position = restHead.columns.3 + delta
                let aim = Entity()
                aim.look(at: key.visualBounds(relativeTo: nil).center,
                         from: SIMD3(position.x, position.y, position.z), relativeTo: nil, forward: .negativeZ)
                mount = restHead.inverse * aim.transform.matrix
                return
            }
            candidates.append(contentsOf: entity.children)
        }
        return nil
    }

    var worldTransform: Transform {
        let transforms = model.jointTransforms
        let matrix = head.reduce(model.transformMatrix(relativeTo: nil)) { world, index in
            world * transforms[index].matrix
        } * mount
        var transform = Transform(matrix: matrix)
        transform.scale = .one
        return transform
    }
}
