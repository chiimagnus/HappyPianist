import Foundation
import RealityKit
import Testing
@testable import HappyPianistAVP

struct RecitalVolumeLayoutTests {
    @MainActor @Test func realStageAssetsFitEveryViewpointAndSizeWithoutDistortingRelativePose() async throws {
        let bundle = try #require(Bundle.main.url(forResource: "R1StageAssets", withExtension: "bundle"))
        let piano = try await Entity(contentsOf: bundle.appending(path: "piano.usdz"))
        let performer = try await Entity(contentsOf: bundle.appending(path: "performer.usdz"))
        let container = Entity()
        let root = Entity()
        container.addChild(root)
        root.addChild(piano)
        root.addChild(performer)
        let pianoPose = piano.transform
        let performerPose = performer.transform
        let measured = try RecitalVolumeLayout.measure(root, in: container)
        #expect(measured.count == RecitalVolumeSettings.Viewpoint.allCases.count)
        let envelope = try #require(RecitalVolumeLayout.envelope(of: measured))
        for viewpoint in RecitalVolumeSettings.Viewpoint.allCases {
            let bounds = try #require(measured[viewpoint])
            for lifeSize in [false, true] {
                let settings = RecitalVolumeSettings(lifeSize: lifeSize, viewpoint: viewpoint)
                let desired = RecitalVolumeLayout.requestedSize(envelope: envelope, lifeSize: lifeSize)
                for maximum: Float in [1.0, 1.9853, 4.0] {
                    let window = RecitalVolumeLayout.windowSize(requested: desired, maximum: maximum)
                    let requestX = max(0, (desired.x - window.x) / 2)
                    let requestZ = max(0, (desired.z - window.z) / 2)
                    for fraction: Float in [0, 0.5, 1] {
                        let size = RecitalVolumeLayout.drawableSize(window: window, horizontal: requestX * fraction, depth: requestZ * fraction)
                        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, envelope: envelope, available: size, settings: settings))
                        root.transform = placement.transform()
                        let actual = root.visualBounds(relativeTo: container)
                        for axis in 0..<3 {
                            #expect(actual.min[axis] >= -size[axis] / 2 - 0.001)
                            #expect(actual.max[axis] <= size[axis] / 2 + 0.001)
                            #expect(abs(actual.center[axis]) < 0.001)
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
                    }
                }
            }
        }
    }

    @Test func switchingViewpointKeepsWindowSizeAndPhysicalScale() throws {
        let measured: [RecitalVolumeSettings.Viewpoint: RecitalVolumeLayout.Bounds] = [
            .audience: .init(min: [-1.6, 0, -1.1], max: [1.6, 1.75, 1.1]),
            .keyboard: .init(min: [-1.1, 0, -1.6], max: [1.1, 1.75, 1.6]),
            .opposite: .init(min: [-1.62, 0, -1.12], max: [1.62, 1.75, 1.12]),
            .tail: .init(min: [-0.8, 0, -1.5], max: [0.8, 1.75, 1.5])
        ]
        #expect(RecitalVolumeLayout.envelope(of: [:]) == nil)
        let envelope = try #require(RecitalVolumeLayout.envelope(of: measured))
        #expect(envelope == SIMD3<Float>(3.24, 1.75, 3.2))
        for lifeSize in [false, true] {
            let size = RecitalVolumeLayout.requestedSize(envelope: envelope, lifeSize: lifeSize)
            for available in [size, SIMD3<Float>(1.8, 1.6, 1.7), SIMD3<Float>(3.4, 2, 3.4)] {
                let placements = try RecitalVolumeSettings.Viewpoint.allCases.map { viewpoint in
                    let bounds = try #require(measured[viewpoint])
                    let settings = RecitalVolumeSettings(lifeSize: lifeSize, viewpoint: viewpoint)
                    return try #require(RecitalVolumeLayout.placement(bounds: bounds, envelope: envelope,
                                                                      available: available, settings: settings))
                }
                let first = try #require(placements.first)
                for placement in placements {
                    #expect(abs(placement.scale - first.scale) < 0.000001)
                }
                if lifeSize && available == size { #expect(abs(first.scale - 1) < 0.000001) }
            }
        }
    }

    @Test func dynamicWorldScalingPreservesPhysicalSizeAndCenter() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1, 0, -1.5], max: [1, 1.8, 1.5])
        let settings = RecitalVolumeSettings(lifeSize: true)
        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, envelope: bounds.extents, available: [2.1, 1.9, 3.1], settings: settings))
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
        let desired = RecitalVolumeLayout.requestedSize(envelope: bounds.extents, lifeSize: settings.lifeSize)
        let window = RecitalVolumeLayout.windowSize(requested: desired, maximum: 1.98)
        #expect(window.x == 1.98)
        #expect(window.z == 1.98)
        let noGrant = try #require(RecitalVolumeLayout.placement(bounds: bounds, envelope: bounds.extents, available: window, settings: settings))
        #expect(noGrant.scale < 1)
        let granted = RecitalVolumeLayout.drawableSize(window: window, horizontal: 0.55, depth: 0.15)
        let lifeSize = try #require(RecitalVolumeLayout.placement(bounds: bounds, envelope: bounds.extents, available: granted, settings: settings))
        #expect(lifeSize.scale == 1)
        #expect(lifeSize.position.y == -bounds.center.y)
        #expect(RecitalVolumeLayout.drawableSize(window: window, horizontal: -1, depth: -1) == window)
    }

    @Test func undersizedVolumeCannotClaimLifeSizeAndInvalidGeometryIsRejected() throws {
        let bounds = RecitalVolumeLayout.Bounds(min: [-1, 0, -1.5], max: [1, 1.8, 1.5])
        let settings = RecitalVolumeSettings(lifeSize: true)
        let placement = try #require(RecitalVolumeLayout.placement(bounds: bounds, envelope: bounds.extents, available: [1, 1, 1.5], settings: settings))
        #expect(abs(placement.scale - 0.47) < 0.0001)
        #expect(RecitalVolumeLayout.placement(bounds: bounds, envelope: bounds.extents, available: [0, 1, 1], settings: settings) == nil)
        #expect(RecitalVolumeLayout.placement(bounds: bounds, envelope: bounds.extents, available: [.nan, 1, 1], settings: settings) == nil)
    }
}
