import Foundation
import RealityKit

/// Shared authored assets for the library preview and an unanimated recital stage.
@MainActor
enum RecitalStaticStage {
    static func load() async throws -> Entity {
        guard let bundle = Bundle.main.url(forResource: "R1StageAssets", withExtension: "bundle") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let piano = try await Entity(contentsOf: bundle.appending(path: "piano.usdz"))
        try Task.checkCancellation()
        let performer = try await Entity(contentsOf: bundle.appending(path: "performer.usdz"))
        try Task.checkCancellation()
        performer.stopAllAnimations(recursive: true)
        let root = Entity()
        root.name = "RecitalStaticStage"
        root.addChild(piano)
        root.addChild(performer)
        let light = DirectionalLight()
        light.light.intensity = 1_200
        light.look(at: [0, 0.8, -0.5], from: [-2, 4, 3], relativeTo: nil)
        root.addChild(light)
        return root
    }
}
