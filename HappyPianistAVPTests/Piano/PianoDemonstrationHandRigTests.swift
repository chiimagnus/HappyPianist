@testable import HappyPianistAVP
@testable import Practice
import MusicCore
import RealityKit
import simd
import Testing

@MainActor
@Test
func handRigLoadsPackaged21JointAssetAndAppliesClipFrame() async throws {
    let rig = try await PackagedPianoDemonstrationHandRigLoader().load(hand: .right)
    let rootTransform = PianoHandMotionClip.RootTransform(
        translation: [0.12, 0.045, -0.02],
        rotation: simd_quatf(angle: 0.05, axis: [0, 1, 0]).vector
    )
    var rotations = Array(repeating: SIMD4<Float>(0, 0, 0, 1), count: 21)
    rotations[9] = simd_quatf(angle: 0.25, axis: [1, 0, 0]).vector
    let frame = PianoHandMotionClip.Frame(
        timeSeconds: 0,
        rootTransform: rootTransform,
        jointRotations: rotations
    )

    #expect(rig.jointCount == 21)
    #expect(rig.rootEntity.children.count == 1)
    let skinnedModel = try #require(rig.rootEntity.firstSkinnedModelEntity())
    let restTranslations = skinnedModel.jointTransforms.map(\.translation)
    rig.apply(frame: frame)
    #expect(rig.rootEntity.isEnabled)
    #expect(simd_distance(rig.rootEntity.position, rootTransform.translation) < 0.0001)
    #expect(abs(simd_dot(
        rig.rootEntity.transform.rotation.vector,
        rootTransform.rotation
    )) > 0.999)
    #expect(zip(restTranslations, skinnedModel.jointTransforms.map(\.translation)).allSatisfy {
        simd_distance($0, $1) < 0.000_001
    })

    rig.hide()
    #expect(rig.rootEntity.isEnabled == false)
}

@MainActor
@Test
func bothPackagedHandRigsMatchTheAuthoredSkeletonContract() async throws {
    for hand in [PianoDemonstrationHand.left, .right] {
        let rig = try await PackagedPianoDemonstrationHandRigLoader().load(hand: hand)
        #expect(rig.jointCount == 21, "hand=\(hand)")
        #expect(rig.rootEntity.children.count == 1, "hand=\(hand)")
        let model = try #require(rig.rootEntity.firstSkinnedModelEntity())
        let root = try #require(PianoDemonstrationHandRootPlanner.rootTransform(
            for: hand == .right ? .right : .left,
            targets: [.init(finger: 3, contactPositionLocal: .zero)]
        ))
        rig.apply(frame: .init(
            timeSeconds: 0,
            rootTransform: root,
            jointRotations: Array(repeating: [0, 0, 0, 1], count: rig.jointCount)
        ))
        // Check the imported transform chain, not just the clip's rotation.
        let basis = model.transformMatrix(relativeTo: nil)
        #expect(basis.columns.2.y > 0.999, "hand=\(hand): back of hand must point up")
        #expect(basis.columns.1.z < -0.999, "hand=\(hand): fingers must face the keyboard")
        let mesh = try #require(model.model?.mesh)
        let parts = mesh.contents.models.flatMap { $0.parts }
        let positions = parts.flatMap { $0.positions.elements }
        let side: Float = hand == .right ? -1 : 1
        let thumb = try #require(positions.max { $0.x * side < $1.x * side })
        #expect(thumb.x * side > 0.05 && thumb.y > 0 && thumb.z < 0, "hand=\(hand), thumb=\(thumb)")
    }
}
