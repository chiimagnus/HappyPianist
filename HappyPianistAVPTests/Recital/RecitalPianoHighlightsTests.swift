import Foundation
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalPianoHighlightsTests {
    @MainActor @Test func actualPianoSupportsEveryHintAndRestoresMaterials() async throws {
        let stage = try await RecitalStageResources.bundled()
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let root = Entity()
        root.addChild(piano)
        func models(in entity: Entity) -> [Entity] {
            (entity.components[ModelComponent.self] != nil ? [entity] : []) + entity.children.flatMap { models(in: $0) }
        }
        let keys = try (21...108).map { try #require(piano.findEntity(named: "key_\($0)")) }
        let geometry = stage.geometry
        try geometry.validate()
        let nodes = geometry.keys.map { ($0.node, $0.pivot) }
            + [(geometry.sustain.node, geometry.sustain.pivot)]
            + geometry.dampers.action.map { ($0.node, $0.restPosition) }
        for (name, point) in nodes {
            let entity = try #require(piano.findEntity(named: name))
            #expect(!models(in: entity).isEmpty)
            #expect(simd_distance(entity.position(relativeTo: piano), SIMD3<Float>(point)) < 0.000001)
        }
        let transforms = keys.map(\.transform)
        let originalTypes = keys.map { key in models(in: key).flatMap {
            $0.components[ModelComponent.self]?.materials.map { String(reflecting: type(of: $0)) } ?? []
        }}
        let presentation = try RecitalKeyHighlights(root: root)
        #expect(piano.findEntity(named: "reference_score_paper") == nil)
        #expect(piano.findEntity(named: RecitalScorePaper.entityName) == nil)
        for active in [Set(21...108), Set([21, 60, 108]), Set<Int>()] {
            presentation.apply(activeKeys: active)
            #expect(presentation.activeKeys == active)
            for (index, key) in keys.enumerated() {
                let materials = models(in: key).flatMap { $0.components[ModelComponent.self]?.materials ?? [] }
                if active.contains(index + 21) {
                    #expect(!materials.isEmpty)
                    #expect(materials.allSatisfy { $0 is UnlitMaterial })
                } else {
                    #expect(materials.map { String(reflecting: type(of: $0)) } == originalTypes[index])
                }
                #expect(key.transform.matrix == transforms[index].matrix)
            }
        }
        for (low, high): (RecitalKeyCue, RecitalKeyCue) in [(.left, .right), (.right, .left)] {
            presentation.apply(cues: [21: low, 108: high])
            #expect(presentation.activeKeys == [21, 108])
            for (key, cue) in [(keys[0], low), (keys[87], high)] {
                let materials = models(in: key).flatMap { $0.components[ModelComponent.self]?.materials ?? [] }
                #expect(!materials.isEmpty)
                #expect(materials.allSatisfy { ($0 as? UnlitMaterial)?.color.tint == cue.material.color.tint })
            }
        }
        presentation.apply(activeKeys: [])
        #expect(presentation.activeKeys.isEmpty)
    }
}
