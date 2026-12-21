import Foundation
import RealityKit
import RecitalAssets
import simd

@MainActor
struct RecitalPerformerPreview {
    enum Choice: String, CaseIterable {
        case linQiu = "林秋"
        case skeleton = "骨架（静态预览）"
    }

    private let performer: Entity
    private let skeleton: Entity
    private let bench: Entity
    private let linQiuBench: Transform
    private let skeletonBench: Transform

    static func load(for stage: RecitalSpatialRuntime) async throws -> Self? {
        guard let bench = stage.performerPreviewBench else { return nil }
        guard let performer = stage.performer, let content = performer.parent,
              let resource = Bundle.main.url(forResource: "PianoSkeletonPreview", withExtension: "usdz") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let skeleton = try await Entity(contentsOf: resource)
        try Task.checkCancellation()
        skeleton.name = "PianoSkeletonPreview"
        skeleton.isEnabled = false
        content.addChild(skeleton)
        return Self(performer: performer, skeleton: skeleton, bench: bench, content: content)
    }

    private init(performer: Entity, skeleton: Entity, bench: Entity, content: Entity) {
        self.performer = performer
        self.skeleton = skeleton
        self.bench = bench
        linQiuBench = bench.transform
        let bounds = bench.visualBounds(relativeTo: content)
        let seatHeight: Float = 0.503
        let seatCenterDepth: Float = 0.678
        let heightRatio = (seatHeight - bounds.min.y) / bounds.extents.y
        let adjustment = Transform(scale: [1, heightRatio, 1],
            translation: [0, bounds.min.y * (1 - heightRatio), seatCenterDepth - bounds.center.z])
        let target = adjustment.matrix * bench.transformMatrix(relativeTo: content)
        let parent = bench.parent?.transformMatrix(relativeTo: content) ?? matrix_identity_float4x4
        skeletonBench = Transform(matrix: parent.inverse * target)
    }

    func select(_ choice: Choice) {
        let showsSkeleton = choice == .skeleton
        skeleton.isEnabled = showsSkeleton
        performer.isEnabled = !showsSkeleton
        bench.transform = showsSkeleton ? skeletonBench : linQiuBench
    }
}
