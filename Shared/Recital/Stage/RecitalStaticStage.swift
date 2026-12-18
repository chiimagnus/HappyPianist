import Foundation
import RecitalAssets
import RealityKit
import simd

/// Shared authored assets for the library preview and an unanimated recital stage.
@MainActor
enum RecitalStaticStage {
    static func load() async throws -> Entity {
        try await load(stage: RecitalStageResources.bundled())
    }

    static func load(stage: LoadedRecitalStage) async throws -> Entity {
        let piano = try await Entity(contentsOf: stage.pianoURL)
        try Task.checkCancellation()
        let performer = try await Entity(contentsOf: stage.performerURL)
        try Task.checkCancellation()
        try validatePerformer(performer, stage: stage)
        let root = Entity()
        root.name = "RecitalStaticStage"
        try await install(piano: piano, performer: performer, stage: stage, on: root)
        return root
    }

    static func validatePerformer(_ performer: Entity, stage: LoadedRecitalStage) throws {
        if let contract = stage.nativeImportContract, let assets = stage.assets {
            _ = try contract.prepare(performer, assets: assets)
        } else {
            let content = inspectPerformer(performer)
            guard content.modelCount > 0, content.jointCount == stage.configuration.performer.jointCount else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
        performer.stopAllAnimations(recursive: true)
    }

    static func inspectPerformer(_ performer: Entity) -> (modelCount: Int, jointCount: Int) {
        var jointNames = Set<String>()
        var modelCount = 0
        func inspect(_ entity: Entity) {
            if entity.components[ModelComponent.self] != nil { modelCount += 1 }
            if let pose = entity.components[SkeletalPosesComponent.self]?.poses.default {
                jointNames.formUnion(pose.jointNames)
            }
            for child in entity.children { inspect(child) }
        }
        inspect(performer)
        return (modelCount, jointNames.count)
    }

    @discardableResult
    static func install(piano: Entity, performer: Entity, stage: LoadedRecitalStage, on root: Entity)
    async throws -> RecitalSeatFit.Failure? {
        let lighting = try await RecitalStageLighting()
        try Task.checkCancellation()
        if let bench = stage.configuration.performer.seating {
            do {
                try GrandPiano.placeBench(in: piano, using: stage.geometry,
                    depthOffsetM: Float(bench.depthOffsetMM) / 1000,
                    seatHeightM: Float(bench.seatHeightMM) / 1000)
            } catch GrandPiano.Failure.binding {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
        let seatWarning = seatWarning(for: performer, piano: piano, stage: stage)
        performer.stopAllAnimations(recursive: true)
        let content = Entity()
        content.name = "RecitalStageContent"
        let presentation = stage.configuration.presentation
        content.transform = Transform(scale: SIMD3(repeating: presentation.scale),
            rotation: simd_quatf(angle: presentation.yawRadians, axis: [0, 1, 0]), translation: .zero)
        content.addChild(piano)
        content.addChild(performer)
        root.addChild(content)
        lighting.install(on: root)
        return seatWarning
    }

    private static func seatWarning(for performer: Entity, piano: Entity,
                                    stage: LoadedRecitalStage) -> RecitalSeatFit.Failure? {
        guard stage.isImportedPerformer else { return nil }
        guard let fit = stage.seatFit else { return .unprepared }
        guard let cushion = piano.findEntity(named: "bench_Leather") else { return .outsideCushion }
        do throws(RecitalSeatFit.Failure) {
            try fit.validate(model: stage.configuration.performer.model, on: stage)
            try fit.verify(performer: performer, cushion: cushion)
            return nil
        } catch {
            return error
        }
    }
}
