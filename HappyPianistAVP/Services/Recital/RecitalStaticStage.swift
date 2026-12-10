import Foundation
import RealityKit

/// Shared authored assets for the library preview and an unanimated recital stage.
@MainActor
enum RecitalStaticStage {
    static let printedScoreSHA256 = "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085"

    static func showPaper(_ paper: Entity?, for scoreSHA256: String?) {
        guard let paper else { return }
        let visible = scoreSHA256 == printedScoreSHA256
        if paper.isEnabled != visible { paper.isEnabled = visible }
    }

    static func load() async throws -> Entity {
        guard let bundle = Bundle.main.url(forResource: "R1StageAssets", withExtension: "bundle") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let piano = try await Entity(contentsOf: bundle.appending(path: "piano.usdz"))
        try Task.checkCancellation()
        let performer = try await Entity(contentsOf: bundle.appending(path: "performer.usdz"))
        try Task.checkCancellation()
        let lighting = try await RecitalStageLighting()
        try Task.checkCancellation()
        performer.stopAllAnimations(recursive: true)
        let root = Entity()
        root.name = "RecitalStaticStage"
        root.addChild(piano)
        root.addChild(performer)
        lighting.install(on: root)
        return root
    }
}
