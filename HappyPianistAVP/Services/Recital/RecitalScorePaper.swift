import Foundation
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
    let pages: [URL]
}

@MainActor
enum RecitalScorePaper {
    static let entityName = "recital_score_paper"
    static let thickness: Float = 0.00035

    static func make(_ content: RecitalScorePaperContent) async throws -> Entity {
        try content.layout.validate(pageCount: content.pages.count)
        let layout = content.layout
        let mesh = MeshResource.generateBox(width: layout.paperWidth, height: layout.paperHeight,
                                            depth: thickness, splitFaces: true)
        var paper = PhysicallyBasedMaterial()
        paper.roughness = 0.85
        let group = Entity()
        group.name = entityName
        for (index, url) in content.pages.enumerated() {
            try Task.checkCancellation()
            let texture = try await TextureResource(contentsOf: url, options: .init(semantic: .color))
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
