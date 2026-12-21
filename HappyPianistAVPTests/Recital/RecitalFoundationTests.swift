import Foundation
import RecitalAssets
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalFoundationTests {
    @Test func bundledStageHasVerifiedBindingButNoPackagedMotion() async throws {
        let stage = try await RecitalStageResources.bundled()
        #expect(stage.configuration.performer.binding == .verifiedNativeBinding)
        #expect(stage.assets != nil)
        #expect(stage.nativeImportContract != nil)
        #expect(stage.configuration.researchMotions == nil)
    }

    @MainActor
    @Test func configuredScaleAndYawKeepActualPreviewAndLifeSizeMeasurementsHonest() async throws {
        let stage = try await RecitalStageResources.bundled()
        let root = try await RecitalStaticStage.load(stage: stage)
        let content = try #require(root.findEntity(named: "RecitalStageContent"))
        let container = Entity()
        container.addChild(root)
        for yaw: Float in [0, 0.6] {
            var sourceBounds: RecitalVolumeLayout.Bounds?
            for configuredScale: Float in [1, 0.5] {
                content.transform = Transform(scale: SIMD3(repeating: configuredScale),
                    rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]), translation: .zero)
                let authored = content.transform
                let bounds = try RecitalVolumeLayout.measure(root, in: container, presentationScale: configuredScale)
                if let sourceBounds {
                    #expect(simd_distance(bounds.min, sourceBounds.min) < 0.0001)
                    #expect(simd_distance(bounds.max, sourceBounds.max) < 0.0001)
                } else { sourceBounds = bounds }
                #expect(RecitalVolumeLayout.requestedSize(bounds: bounds, lifeSize: true)
                    == bounds.extents + SIMD3<Float>(repeating: 0.06))
                let preview = try #require(RecitalVolumeLayout.placement(bounds: bounds,
                    available: SIMD3(repeating: 10), settings: .init(), presentationScale: configuredScale))
                #expect(abs(preview.scale - 0.86 * configuredScale) < 0.00001)
                root.transform = preview.transform()
                #expect(simd_distance(root.visualBounds(relativeTo: container).extents,
                    bounds.extents * preview.scale) < 0.001)
                for effectiveScale: Float in [1, 0.45] {
                    let available = bounds.extents * effectiveScale + SIMD3<Float>(repeating: 0.06)
                    let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: available,
                        settings: .init(lifeSize: true), presentationScale: configuredScale))
                    #expect(abs(placement.scale - effectiveScale) < 0.00001)
                    root.transform = placement.transform()
                    let actual = root.visualBounds(relativeTo: container)
                    #expect(simd_distance(actual.extents, bounds.extents * placement.scale) < 0.001)
                    #expect(abs(actual.center.x) < 0.001 && abs(actual.center.z) < 0.001)
                    #expect(abs(actual.min.y + available.y / 2) < 0.001)
                    #expect(content.transform.matrix == authored.matrix)
                }
            }
        }
    }
}
