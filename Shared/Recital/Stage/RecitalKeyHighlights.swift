import RealityKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
enum RecitalKeyCue {
    case left, right, guide

    init(leftHand: Bool) {
        self = leftHand ? .left : .right
    }

    private static let blue = UnlitMaterial(color: .init(red: 0.24, green: 0.64, blue: 1, alpha: 1))
    private static let green = UnlitMaterial(color: .init(red: 0.47, green: 0.89, blue: 0.28, alpha: 1))
    private static let amber = UnlitMaterial(color: .init(red: 1, green: 0.72, blue: 0.22, alpha: 1))

    var material: UnlitMaterial {
        switch self {
        case .left: Self.blue
        case .right: Self.green
        case .guide: Self.amber
        }
    }
}

/// Display-only controls for the existing piano.
/// Materials are captured once; changing hints never changes motion, geometry or the music clock.
@MainActor
final class RecitalKeyHighlights {
    private struct KeyMaterial {
        let entity: Entity
        let original: [any Material]
    }

    private let keys: [Int: [KeyMaterial]]
    private var cues: [Int: RecitalKeyCue] = [:]
    var activeKeys: Set<Int> { Set(cues.keys) }

    init(root: Entity) throws {
        var keys: [Int: [KeyMaterial]] = [:]
        func collect(_ entity: Entity, into models: inout [KeyMaterial]) {
            if let model = entity.components[ModelComponent.self], !model.materials.isEmpty {
                models.append(.init(entity: entity, original: model.materials))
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
    }

    func apply(activeKeys: Set<Int>) {
        apply(cues: Dictionary(uniqueKeysWithValues: activeKeys.map { ($0, .guide) }))
    }

    func apply(cues: [Int: RecitalKeyCue]) {
        for midi in self.cues.keys where cues[midi] == nil {
            setCue(nil, for: midi)
        }
        for (midi, cue) in cues where self.cues[midi] != cue {
            setCue(cue, for: midi)
        }
        self.cues = cues
    }

    private func setCue(_ cue: RecitalKeyCue?, for midi: Int) {
        let material = cue?.material
        for item in keys[midi] ?? [] {
            guard var model = item.entity.components[ModelComponent.self] else { continue }
            model.materials = material.map { tint in item.original.map { _ in tint } } ?? item.original
            item.entity.components.set(model)
        }
    }
}
