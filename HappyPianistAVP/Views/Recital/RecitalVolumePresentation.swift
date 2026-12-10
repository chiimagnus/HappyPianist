import RealityKit
import class UIKit.UIColor

/// Display-only controls for the existing piano.
/// Materials are captured once; changing hints never changes motion, geometry or the music clock.
@MainActor
final class RecitalVolumePresentation {
    private struct KeyMaterial {
        let entity: Entity
        let original: [any Material]
        let highlighted: [any Material]
    }

    private let paper: Entity?
    private let keys: [Int: [KeyMaterial]]
    private(set) var activeKeys: Set<Int> = []

    init(root: Entity) throws {
        let hint = UnlitMaterial(color: UIColor(red: 1, green: 0.72, blue: 0.22, alpha: 1))
        var keys: [Int: [KeyMaterial]] = [:]
        func collect(_ entity: Entity, into models: inout [KeyMaterial]) {
            if let model = entity.components[ModelComponent.self], !model.materials.isEmpty {
                models.append(.init(entity: entity, original: model.materials,
                                    highlighted: model.materials.map { _ in hint }))
            }
            for child in entity.children { collect(child, into: &models) }
        }
        for midi in 21...108 {
            guard let key = root.findEntity(named: "key_\(midi)") else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            var models: [KeyMaterial] = []
            collect(key, into: &models)
            guard !models.isEmpty else { throw RecitalArchiveError.inconsistentSpatialAssets }
            keys[midi] = models
        }
        self.keys = keys
        paper = root.findEntity(named: "reference_score_paper")
    }

    func showPaper(for scoreSHA256: String?) {
        RecitalStaticStage.showPaper(paper, for: scoreSHA256)
    }

    func apply(activeKeys: Set<Int>) {
        for midi in self.activeKeys.symmetricDifference(activeKeys) {
            for item in keys[midi] ?? [] {
                guard var model = item.entity.components[ModelComponent.self] else { continue }
                model.materials = activeKeys.contains(midi) ? item.highlighted : item.original
                item.entity.components.set(model)
            }
        }
        self.activeKeys = activeKeys
    }
}
