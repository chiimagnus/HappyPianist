import RealityKit
import simd

@MainActor
struct RecitalHeadCamera {
    private let model: ModelEntity
    private let head: [Int]
    private let mount: Transform

    init?(performer: Entity) {
        let headPath = "RainRoot/DEF_Head"
        let foreheadPath = headPath + "/MSTR_Head_Upper/DEF_Forehead_1_M"
        guard let model = performer.findEntity(named: "RainPreviewSkeleton") as? ModelEntity,
              let pose = model.components[SkeletalPosesComponent.self]?.poses.default,
              let rootIndex = pose.jointNames.firstIndex(of: "RainRoot"),
              let headIndex = pose.jointNames.firstIndex(of: headPath),
              let upperIndex = pose.jointNames.firstIndex(of: headPath + "/MSTR_Head_Upper"),
              let foreheadIndex = pose.jointNames.firstIndex(of: foreheadPath),
              pose.jointNames.count == pose.jointTransforms.count else { return nil }

        self.model = model
        head = [rootIndex, headIndex]
        let forehead = (pose.jointTransforms[upperIndex].matrix * pose.jointTransforms[foreheadIndex].matrix).columns.3
        mount = Transform(
            rotation: simd_quatf(angle: .pi, axis: [0, 1, 0]) * simd_quatf(angle: -.pi / 4, axis: [1, 0, 0]),
            translation: [forehead.x, forehead.y, forehead.z + 0.045]
        )
    }

    var worldTransform: Transform {
        let transforms = model.jointTransforms
        let matrix = head.reduce(model.transformMatrix(relativeTo: nil)) { world, index in
            world * transforms[index].matrix
        } * mount.matrix
        var transform = Transform(matrix: matrix)
        transform.scale = .one
        return transform
    }
}
