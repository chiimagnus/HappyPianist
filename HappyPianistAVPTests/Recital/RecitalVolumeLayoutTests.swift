import Foundation
import RecitalAssets
import RealityKit
import Testing
@testable import HappyPianistAVP

struct RecitalVolumeLayoutTests {
    @MainActor @Test func realStageAssetsFitBothSizesWithoutDistortingRelativePose() async throws {
        let stage = try await RecitalStageResources.bundled()
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let performer = try await Entity(contentsOf: stage.performerURL)
        let container = Entity()
        let root = Entity()
        container.addChild(root)
        root.addChild(piano)
        root.addChild(performer)
        let pianoPose = piano.transform
        let performerPose = performer.transform
        let bounds = try RecitalVolumeLayout.measure(root, in: container)
        #expect(root.transform.matrix == matrix_identity_float4x4)
        for lifeSize in [false, true] {
            let settings = RecitalVolumeSettings(lifeSize: lifeSize)
            let desired = RecitalVolumeLayout.requestedSize(bounds: bounds, lifeSize: lifeSize)
            for maximum: Float in [1.0, 1.9853, 4.0] {
                let window = RecitalVolumeLayout.windowSize(requested: desired, maximum: maximum)
                let requestX = max(0, (desired.x - window.x) / 2)
                let requestZ = max(0, (desired.z - window.z) / 2)
                for fraction: Float in [0, 0.5, 1] {
                    let size = RecitalVolumeLayout.drawableSize(window: window, horizontal: requestX * fraction, depth: requestZ * fraction)
                    let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: size, settings: settings))
                    root.transform = placement.transform()
                    let actual = root.visualBounds(relativeTo: container)
                    for axis in 0..<3 {
                        #expect(actual.min[axis] >= -size[axis] / 2 - 0.001)
                        #expect(actual.max[axis] <= size[axis] / 2 + 0.001)
                        if axis != 1 || !lifeSize { #expect(abs(actual.center[axis]) < 0.001) }
                    }
                    if lifeSize {
                        #expect(abs(actual.min.y + size.y / 2) < 0.001)
                        #expect(placement.height?.baseplateOffset == 0)
                    }
                    #expect(root.scale.x > 0 && root.scale.x <= 1)
                    #expect(root.scale.x == root.scale.y && root.scale.y == root.scale.z)
                    if lifeSize && fraction == 1 && size.y >= desired.y {
                        #expect(abs(root.scale.x - 1) < 0.0001)
                    }
                    if !lifeSize { #expect(root.scale.x < 1) }
                    #expect(piano.transform.matrix == pianoPose.matrix)
                    #expect(performer.transform.matrix == performerPose.matrix)
                    #expect(abs(root.orientation.act([0, 1, 0]).y - 1) < 0.001)
                    #expect(simd_distance(root.orientation.act([0, 0, 1]), RecitalVolumeLayout.stageRotation.act([0, 0, 1])) < 0.000001)
                }
            }
        }
    }

    @Test func requestedSizeUsesOnlyFixedStageBounds() {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1.6, 0, -1.1], max: [1.6, 1.75, 1.1])
        #expect(RecitalVolumeLayout.requestedSize(bounds: nil, lifeSize: true) == RecitalVolumeLayout.previewSize)
        #expect(RecitalVolumeLayout.requestedSize(bounds: bounds, lifeSize: false) == RecitalVolumeLayout.previewSize)
        #expect(RecitalVolumeLayout.requestedSize(bounds: bounds, lifeSize: true) == bounds.extents + SIMD3<Float>(repeating: 0.06))
    }

    @Test func dynamicWorldScalingPreservesPhysicalSizeAndCenter() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1, 0, -1.5], max: [1, 1.8, 1.5])
        let settings = RecitalVolumeSettings(lifeSize: true)
        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: [2.1, 1.9, 3.1], settings: settings))
        #expect(placement.scale == 1)
        for worldScale: Float in [0.5, 0.8, 1, 1.4, 1.8, 2.5] {
            let transform = placement.transform(worldScale: worldScale)
            #expect(abs(transform.scale.x * worldScale - 1) < 0.000001)
            #expect(abs(transform.scale.y * worldScale - 1) < 0.000001)
            #expect(abs(transform.scale.z * worldScale - 1) < 0.000001)
            let physicalPosition = transform.translation * worldScale
            for axis in 0..<3 {
                #expect(abs(physicalPosition[axis] - placement.position[axis]) < 0.000001)
            }
        }
    }

    @Test func restrictedWindowUsesOnlyGrantedMargins() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1.5, 0, -1.1], max: [1.5, 1.7, 1.1])
        let settings = RecitalVolumeSettings(lifeSize: true)
        let desired = RecitalVolumeLayout.requestedSize(bounds: bounds, lifeSize: settings.lifeSize)
        let window = RecitalVolumeLayout.windowSize(requested: desired, maximum: 1.98)
        #expect(window.x == 1.98)
        #expect(window.z == 1.98)
        let noGrant = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: window, settings: settings))
        #expect(noGrant.scale < 1)
        let granted = RecitalVolumeLayout.drawableSize(window: window, horizontal: 0.55, depth: 0.15)
        let lifeSize = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: granted, settings: settings))
        #expect(lifeSize.scale == 1)
        #expect(abs(lifeSize.position.y + granted.y / 2 + bounds.min.y) < 0.00001)
        #expect(RecitalVolumeLayout.drawableSize(window: window, horizontal: -1, depth: -1) == window)
    }

    @Test func undersizedVolumeCannotClaimLifeSizeAndInvalidGeometryIsRejected() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1, 0, -1.5], max: [1, 1.8, 1.5])
        let settings = RecitalVolumeSettings(lifeSize: true)
        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: [1, 1, 1.5], settings: settings))
        #expect(abs(placement.scale - 0.47) < 0.0001)
        #expect(RecitalVolumeLayout.placement(bounds: bounds, available: [0, 1, 1], settings: settings) == nil)
        #expect(RecitalVolumeLayout.placement(bounds: bounds, available: [.nan, 1, 1], settings: settings) == nil)
    }

    @Test func freePlacementUsesOnlyGrantedMarginsAndKeepsTrueScale() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1, -0.02, -0.8], max: [1, 1.78, 0.8],
                                               keyboardHeight: 0.76)
        let available = bounds.extents + SIMD3<Float>(repeating: 0.06)
        let settings = RecitalVolumeSettings(lifeSize: true)
        let requested = RecitalVolumeLayout.verticalRequest(bounds: bounds, lifeSize: true, isSnapped: false)
        #expect(abs(requested.bottom - 1.06) < 0.00001)
        #expect(abs(requested.top - 0.30) < 0.00001)
        for grant: Float in [0, 0.10, 0.40, 0.76, 1.06] {
            let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: available,
                settings: settings, vertical: .init(bottom: grant)))
            let height = try #require(placement.height)
            #expect(placement.scale == 1)
            #expect(abs(height.baseplateOffset + min(grant, bounds.keyboardHeight)) < 0.00001)
            #expect(abs(placement.position.y + bounds.min.y + available.y / 2 - height.baseplateOffset) < 0.00001)
            #expect(placement.position.y + bounds.max.y <= available.y / 2 + 0.00001)
            #expect(height.range.contains(0))
        }
    }

    @Test func snappedPlacementNeverExtendsBelowSurfaceAndHeightAdjustmentDoesNotScale() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1, 0, -1], max: [1, 1.7, 1], keyboardHeight: 0.74)
        let available = bounds.extents + SIMD3<Float>(repeating: 0.06)
        let requested = RecitalVolumeLayout.verticalRequest(bounds: bounds, lifeSize: true, isSnapped: true)
        #expect(requested.bottom == 0)
        #expect(RecitalVolumeLayout.verticalRequest(bounds: bounds, lifeSize: false, isSnapped: false).bottom == 0)
        for snapped in [false, true] {
            for bottom: Float in [0, 0.25, 0.74, 1.04] {
                for top: Float in [0, 0.10, 0.30] {
                    for offset: Double in [-1, -0.3, -0.1, 0, 0.1, 0.3, 1] {
                        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: available,
                            settings: .init(lifeSize: true, heightAdjustment: offset),
                            vertical: .init(bottom: bottom, top: top, isSnapped: snapped)))
                        let height = try #require(placement.height)
                        #expect(placement.scale == 1)
                        #expect(height.isSnapped == snapped)
                        #expect(height.range.contains(height.adjustment))
                        #expect(abs(height.adjustment) <= 0.30)
                        #expect(height.baseplateOffset >= (snapped ? 0 : -bottom) - 0.00001)
                        #expect(placement.position.y + bounds.max.y <= available.y / 2 + top + 0.00001)
                        if snapped && offset <= 0 { #expect(height.baseplateOffset == 0) }
                    }
                }
            }
        }
    }

    @MainActor @Test func measuredKeyHeightDrivesNativeBarAlignmentWithoutChangingModelTransforms() async throws {
        let stage = try await RecitalStageResources.bundled()
        let root = try await RecitalStaticStage.load(stage: stage)
        let container = Entity()
        container.addChild(root)
        let middleC = try #require(root.findEntity(named: "key_60"))
        let authored = middleC.transform.matrix
        let bounds = try RecitalVolumeLayout.measure(root, in: container, presentationScale: stage.configuration.presentation.scale)
        #expect((0.65...0.85).contains(bounds.keyboardHeight))
        let available = bounds.extents + SIMD3<Float>(repeating: 0.06)
        let margins = RecitalVolumeLayout.VerticalMargins(bottom: bounds.keyboardHeight + 0.30, top: 0.30)
        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: available,
            settings: .init(lifeSize: true), presentationScale: stage.configuration.presentation.scale, vertical: margins))
        root.transform = placement.transform()
        let keyTop = middleC.visualBounds(relativeTo: container).max.y
        #expect(abs(keyTop + available.y / 2) < 0.001)
        let floor = root.visualBounds(relativeTo: container).min.y
        #expect(abs(floor + available.y / 2 + bounds.keyboardHeight) < 0.001)
        #expect(middleC.transform.matrix == authored)
        let snapped = try #require(RecitalVolumeLayout.placement(bounds: bounds, available: available,
            settings: .init(lifeSize: true), presentationScale: stage.configuration.presentation.scale,
            vertical: .init(isSnapped: true)))
        root.transform = snapped.transform()
        #expect(abs(root.visualBounds(relativeTo: container).min.y + available.y / 2) < 0.001)
        #expect(middleC.transform.matrix == authored)
    }

}
