import RealityKit
import simd

@MainActor
struct RecitalHeadCamera {
    private let model: ModelEntity
    private let head: [Int]
    private let mount: simd_float4x4

    init?(performer: Entity) {
        let headPath = "RainRoot/DEF_Head"
        let foreheadPath = headPath + "/MSTR_Head_Upper/DEF_Forehead_1_M"
        guard let key = performer.parent?.findEntity(named: "key_60"),
              let model = performer.findEntity(named: "RainPreviewSkeleton") as? ModelEntity,
              let pose = model.components[SkeletalPosesComponent.self]?.poses.default,
              let rootIndex = pose.jointNames.firstIndex(of: "RainRoot"),
              let headIndex = pose.jointNames.firstIndex(of: headPath),
              let upperIndex = pose.jointNames.firstIndex(of: headPath + "/MSTR_Head_Upper"),
              let foreheadIndex = pose.jointNames.firstIndex(of: foreheadPath),
              pose.jointNames.count == pose.jointTransforms.count else { return nil }

        self.model = model
        head = [rootIndex, headIndex]
        let forehead = (pose.jointTransforms[upperIndex].matrix * pose.jointTransforms[foreheadIndex].matrix).columns.3
        let restHead = head.reduce(model.transformMatrix(relativeTo: nil)) { world, index in
            world * pose.jointTransforms[index].matrix
        }
        let position = restHead * SIMD4(forehead.x, forehead.y, forehead.z + 0.045, 1)
        let aim = Entity()
        aim.look(at: key.visualBounds(relativeTo: nil).center,
                 from: SIMD3(position.x, position.y, position.z), relativeTo: nil, forward: .negativeZ)
        mount = restHead.inverse * aim.transform.matrix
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
