import MusicCore
import RealityKit
import RealityKitContent
import simd
import Testing

@MainActor
@Test
func bothPackagedHandRigsMatchTheAuthoredSkeletonContract() async throws {
    for hand in [ScoreHand.left, .right] {
        let name = hand == .left ? "PianoDemonstrationHandLeft" : "PianoDemonstrationHandRight"
        let asset = try await Entity(named: name, in: realityKitContentBundle)
        let model = try #require(asset.firstSkinnedModelEntity())
        let names = model.jointNames.map { $0.split(separator: "/").last.map(String.init) ?? "" }
        #expect(names == HandSkeleton.names, "hand=\(hand)")
        let rest = HandSkeleton.restJoints(for: hand)
        try #require(model.jointTransforms.count == rest.count)
        for (transform, joint) in zip(model.jointTransforms, rest) {
            #expect(simd_distance(transform.translation, joint.translation) < 0.000_1)
            #expect(abs(simd_dot(transform.rotation.vector, joint.rotation)) > 0.999_9)
        }

        // Check the Z-up asset in RealityKit's Y-up space, including its imported ancestors.
        let basis = withExtendedLifetime(asset) { model.transformMatrix(relativeTo: nil) }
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

// The authored rest pose is a reference for character modeling, not a runtime motion plan.
private enum HandSkeleton {
    static let names = [
        "wrist",
        "thumb_0", "thumb_1", "thumb_2", "thumb_3",
        "index_0", "index_1", "index_2", "index_3",
        "middle_0", "middle_1", "middle_2", "middle_3",
        "ring_0", "ring_1", "ring_2", "ring_3",
        "little_0", "little_1", "little_2", "little_3",
    ]

    struct Joint: Sendable {
        let translation: SIMD3<Float>
        let rotation: SIMD4<Float>
    }

    private static let rightJoints: [Joint] = [
        .init(translation: [0, -0.045, 0], rotation: [0, 0, 0, 1]),
        .init(translation: [-0.030, 0.049, -0.004], rotation: [0.0206863, 0, 0.2896085, 0.9569216]),
        .init(translation: [0, 0.0252587, 0], rotation: [-0.0413946, 0.0095142, -0.1394095, 0.9893235]),
        .init(translation: [0, 0.0231084, 0], rotation: [-0.0027161, 0.0027249, -0.1039048, 0.9945798]),
        .init(translation: [0, 0.0201246, 0], rotation: [0, 0, 0, 1]),
        .init(translation: [-0.016, 0.072, 0], rotation: [0.0293642, 0, 0.0146821, 0.9994609]),
        .init(translation: [0, 0.0340735, 0], rotation: [-0.0501664, 0.0003057, -0.0146789, 0.9986330]),
        .init(translation: [0, 0.0240208, 0], rotation: [-0.0290090, 0, 0, 0.9995792]),
        .init(translation: [0, 0.0200997, 0], rotation: [0, 0, 0, 1]),
        .init(translation: [0, 0.076, 0.001], rotation: [0.0256158, 0, 0, 0.9996719]),
        .init(translation: [0, 0.0390512, 0], rotation: [-0.0441143, 0, 0, 0.9990265]),
        .init(translation: [0, 0.0270185, 0], rotation: [-0.0463246, 0, 0, 0.9989265]),
        .init(translation: [0, 0.0231948, 0], rotation: [0, 0, 0, 1]),
        .init(translation: [0.017, 0.073, 0], rotation: [0.0277377, 0, -0.0138688, 0.9995190]),
        .init(translation: [0, 0.0360694, 0], rotation: [-0.0476931, -0.0008311, -0.0061032, 0.9988431]),
        .init(translation: [0, 0.02504, 0], rotation: [-0.0298426, -0.0009951, 0.0199513, 0.9993550]),
        .init(translation: [0, 0.0200997, 0], rotation: [0, 0, 0, 1]),
        .init(translation: [0.033, 0.067, -0.001], rotation: [0.0354946, 0, -0.0532418, 0.9979506]),
        .init(translation: [0, 0.0282312, 0], rotation: [-0.0603746, -0.0022143, 0.0283065, 0.9977719]),
        .init(translation: [0, 0.0200499, 0], rotation: [-0.0371161, -0.0007742, -0.0061114, 0.9992920]),
        .init(translation: [0, 0.0161555, 0], rotation: [0, 0, 0, 1]),
    ]

    static func restJoints(for hand: ScoreHand) -> [Joint] {
        hand == .right ? rightJoints : rightJoints.map { joint in
            .init(
                translation: [-joint.translation.x, joint.translation.y, joint.translation.z],
                rotation: [joint.rotation.x, -joint.rotation.y, -joint.rotation.z, joint.rotation.w]
            )
        }
    }
}

private extension Entity {
    @MainActor
    func firstSkinnedModelEntity() -> ModelEntity? {
        if let modelEntity = self as? ModelEntity, modelEntity.jointNames.isEmpty == false {
            return modelEntity
        }

        for child in children {
            if let modelEntity = child.firstSkinnedModelEntity() {
                return modelEntity
            }
        }
        return nil
    }
}
