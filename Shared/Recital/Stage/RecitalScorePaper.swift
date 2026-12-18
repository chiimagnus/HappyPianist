import Foundation
import MusicCore
import PianoNotation
import RealityKit

/// Placement belongs to the piano; printed content belongs to the selected score.
struct RecitalScorePaperContent: Sendable {
    struct Layout: Decodable, Sendable {
        let node: String
        let paperWidth: Float
        let paperHeight: Float
        let paperCentersLocal: [[Float]]
        let paperRotationLocal: [Float]
        let paperNormalLocal: [Float]

        func validate(pageCount: Int) throws {
            guard !node.isEmpty, paperWidth.isFinite, paperWidth > 0,
                  paperHeight.isFinite, paperHeight > 0,
                  (1...2).contains(pageCount), paperCentersLocal.count >= pageCount,
                  paperCentersLocal.allSatisfy({ $0.count == 3 && $0.allSatisfy(\.isFinite) }),
                  paperRotationLocal == [0, 0, 0], paperNormalLocal == [0, 0, 1] else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
    }

    let layout: Layout
    let projection: ScoreNotationProjection
    let measureSpans: [ScoreMeasureSpan]
    let attributeTimeline: ScoreAttributeTimeline
    let title: String
    let composer: String
}

@MainActor
enum RecitalScorePaper {
    static let entityName = "recital_score_paper"
    static let thickness: Float = 0.00035

    static func make(_ content: RecitalScorePaperContent) async throws -> Entity {
        try Task.checkCancellation()
        let layout = content.layout
        let capacity = layout.paperCentersLocal.count
        try layout.validate(pageCount: capacity)
        let width: CGFloat = 1000
        let staffSpaceMetres: CGFloat = 0.00175
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: content.projection, measureSpans: content.measureSpans,
            attributeTimeline: content.attributeTimeline, title: content.title, composer: content.composer,
            size: CGSize(width: width, height: width * CGFloat(layout.paperHeight / layout.paperWidth)),
            maximumPages: capacity, fallbackStaffSpace: width * staffSpaceMetres / CGFloat(layout.paperWidth))
        try layout.validate(pageCount: pages.count)
        let mesh = MeshResource.generateBox(width: layout.paperWidth, height: layout.paperHeight,
                                            depth: thickness, splitFaces: true)
        var paper = PhysicallyBasedMaterial()
        paper.roughness = 0.85
        let group = Entity()
        group.name = entityName
        for (index, image) in pages.enumerated() {
            try Task.checkCancellation()
            let texture = try await TextureResource(image: image, options: .init(semantic: .color))
            try Task.checkCancellation()
            var printed = paper
            printed.baseColor.texture = .init(texture)
            // Apple defines splitFaces material index 0 as the +Z face, toward the pianist.
            let page = ModelEntity(mesh: mesh, materials: [printed, paper, paper, paper, paper, paper])
            page.name = "score_page_\(index + 1)"
            page.position = SIMD3(layout.paperCentersLocal[index])
            group.addChild(page)
        }
        return group
    }
}
