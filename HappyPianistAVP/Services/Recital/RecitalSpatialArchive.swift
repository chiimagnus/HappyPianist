import Foundation
import Practice

struct RecitalSpatialAssets: Codable, Sendable {
    struct Joint: Codable, Equatable, Sendable {
        let name: String
        let parent: String?
        let translation: [Float]
        let rotation: [Float]
        let scale: [Float]
    }
    struct Mesh: Codable, Equatable, Sendable {
        struct MorphChannel: Codable, Equatable, Sendable {
            let name: String
            let nativeName: String
        }
        let name: String
        let nativeID: String
        let source: RecitalSourcePrimitive
        let vertices: Int
        let triangles: Int
        let morphChannels: [MorphChannel]
        var hand: RecitalSkinSurface.Hand? = nil
    }
    let version: Int
    let units: String
    let upAxis: String
    let pianistDirection: String
    let performer: RecitalManifest.File
    let piano: RecitalManifest.File
    let geometry: RecitalManifest.File
    let performerSourceSha256: String
    let rigSourceSha256: String
    let meshes: [Mesh]
    let pianoSourceSha256: String
    let joints: [Joint]
    var motion: RecitalManifest.File? = nil
    var stagePhysicalIdentity: String? = nil

    func validate(keyboardHash: String?) throws {
        guard version == 2, units == "metres", upAxis == "Y", pianistDirection == "+Z",
              Self.isDigest(performerSourceSha256), Self.isDigest(rigSourceSha256), Self.isDigest(pianoSourceSha256),
              !meshes.isEmpty, meshes.count <= 128,
              Set(meshes.map(\.name)).count == meshes.count, Set(meshes.map(\.nativeID)).count == meshes.count,
              Set(meshes.map(\.source)).count == meshes.count,
              meshes.allSatisfy({ mesh in
                  !mesh.name.isEmpty && !mesh.nativeID.isEmpty && !mesh.nativeID.contains("/")
                      && mesh.source.isValid && mesh.vertices > 0 && mesh.triangles > 0
                      && Set(mesh.morphChannels.map(\.name)).count == mesh.morphChannels.count
                      && Set(mesh.morphChannels.map(\.nativeName)).count == mesh.morphChannels.count
                      && mesh.morphChannels.allSatisfy { !$0.name.isEmpty && !$0.nativeName.isEmpty }
              }),
              let keyboardHash, Self.isDigest(keyboardHash), geometry.sha256 == keyboardHash,
              !joints.isEmpty, joints.count <= 256,
              Set(joints.map(\.name)).count == joints.count,
              joints.allSatisfy({ joint in
                  !joint.name.isEmpty && joint.translation.count == 3 && joint.rotation.count == 4
                      && joint.scale.count == 3
                      && (joint.translation + joint.rotation + joint.scale).allSatisfy(\.isFinite)
                      && joint.scale.allSatisfy { $0 > 0 }
                      && abs(joint.rotation.reduce(0) { $0 + $1 * $1 } - 1) < 0.0001
              }) else { throw RecitalArchiveError.inconsistentSpatialAssets }
        _ = try RecitalCompleteMotionDocument.Binding(joints: joints.map { joint in
            .init(name: joint.name, parent: joint.parent,
                  rest: .init(position: joint.translation.map(Double.init),
                              rotation: joint.rotation.map(Double.init), scale: joint.scale.map(Double.init)))
        }, morphs: []).jointPaths()
        if let motion {
            guard !motion.file.isEmpty, Self.isDigest(motion.sha256) else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
    }

    func validate(configuration: RecitalStageConfiguration) throws {
        guard performer.sha256 == configuration.performer.model.sha256,
              piano.sha256 == configuration.piano.model.sha256,
              geometry.sha256 == configuration.piano.geometry.sha256,
              performerSourceSha256 == configuration.performer.sourceSHA256,
              rigSourceSha256 == configuration.performer.rig?.sha256,
              pianoSourceSha256 == configuration.piano.sourceSHA256,
              motion == nil || stagePhysicalIdentity == configuration.physicalIdentity else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
    }

    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

struct RecitalPianoGeometry: Codable, Sendable {
    struct Key: Codable, Sendable {
        let midi: Int
        let node: String
        let maxAngle: Float
        let pivot: [Float]
    }
    struct Pedal: Codable, Sendable {
        let node: String
        let axis: [Float]
        let maxAngle: Float
        let pivot: [Float]
    }
    struct Dampers: Codable, Sendable {
        struct Action: Codable, Sendable {
            let midi: Int
            let node: String
            let restPosition: [Float]
            let rotationY: Float
        }
        let node: String
        let lift: Float
        let keyLiftStart: Float
        let pedalLiftStart: Float
        let pedalLiftEnd: Float
        let action: [Action]
    }
    let version: Int
    let units: String
    let upAxis: String
    let pianistDirection: String
    let keys: [Key]
    let sustain: Pedal
    let dampers: Dampers

    func validate() throws {
        func vector(_ value: [Float]) -> Bool { value.count == 3 && value.allSatisfy(\.isFinite) }
        guard version == 1, units == "metres", upAxis == "Y", pianistDirection == "+Z",
              keys.count == 88, keys.map(\.midi) == Array(21...108),
              Set(keys.map(\.node)).count == 88,
              keys.allSatisfy({ !$0.node.isEmpty && $0.maxAngle.isFinite && $0.maxAngle > 0
                  && $0.maxAngle < 0.5 && vector($0.pivot) }),
              !sustain.node.isEmpty, sustain.axis == [1, 0, 0], vector(sustain.pivot),
              sustain.maxAngle.isFinite, sustain.maxAngle > 0, sustain.maxAngle < 0.5,
              !dampers.node.isEmpty, dampers.lift.isFinite, dampers.lift > 0, dampers.lift <= 0.02,
              dampers.keyLiftStart.isFinite, (0..<1).contains(dampers.keyLiftStart),
              dampers.pedalLiftStart.isFinite, dampers.pedalLiftEnd.isFinite,
              dampers.pedalLiftStart >= 0, dampers.pedalLiftStart < dampers.pedalLiftEnd,
              dampers.pedalLiftEnd <= 1, dampers.action.count == 69,
              dampers.action.map(\.midi) == Array(21...89),
              Set(dampers.action.map(\.node)).count == 69,
              dampers.action.allSatisfy({ !$0.node.isEmpty && vector($0.restPosition) && $0.rotationY.isFinite })
        else { throw RecitalArchiveError.inconsistentSpatialAssets }
    }
}

struct LoadedRecitalSpatial: Sendable {
    let assets: RecitalSpatialAssets
    let performerURL: URL
    let pianoURL: URL
    let geometry: RecitalPianoGeometry
    var motion: RecitalCompleteMotion? = nil
    var nativeImportContract: RecitalNativeImportContract? = nil
}

extension RecitalArchiveLoader {
    func loadSpatial(_ reference: RecitalManifest.File, relativeTo directory: URL, root: URL,
                     performance: RecitalPerformance, performanceHash: String, keyboardHash: String?,
                     stage: LoadedRecitalStage? = nil) throws -> LoadedRecitalSpatial {
        let url = try validated(reference, relativeTo: directory, root: root, limit: 1_048_576)
        let assets = try JSONDecoder().decode(RecitalSpatialAssets.self, from: limitedData(url, limit: 1_048_576))
        try assets.validate(keyboardHash: keyboardHash)
        let nativeImportContract: RecitalNativeImportContract
        if let stage {
            try assets.validate(configuration: stage.configuration)
            guard let contract = stage.nativeImportContract else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            nativeImportContract = contract
        } else {
            let sources = nativeImportContractSources.filter { $0.performerSHA256 == assets.performer.sha256 }
            guard sources.count == 1, let source = sources.first else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            nativeImportContract = try RecitalNativeImportContract.verified(
                data: limitedData(source.url, limit: 1_048_576), expectedSHA256: source.sha256)
        }
        try nativeImportContract.validate(assets: assets)
        let assetDirectory = url.deletingLastPathComponent()
        // ponytail: 资源是离线冻结的 USDZ；每个上限为 256 MiB，不能在运行时解包任意引用。
        let performer = try validated(assets.performer, relativeTo: assetDirectory, root: root, limit: 256 * 1_048_576)
        let piano = try validated(assets.piano, relativeTo: assetDirectory, root: root, limit: 256 * 1_048_576)
        guard performer.pathExtension == "usdz", piano.pathExtension == "usdz" else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let geometryURL = try validated(assets.geometry, relativeTo: assetDirectory, root: root, limit: 1_048_576)
        let geometry = try JSONDecoder().decode(RecitalPianoGeometry.self, from: limitedData(geometryURL, limit: 1_048_576))
        try geometry.validate()
        let motion: RecitalCompleteMotion?
        if let reference = assets.motion {
            let motionURL = try validated(reference, relativeTo: assetDirectory, root: root)
            guard let keyboardHash else { throw RecitalArchiveError.inconsistentSpatialAssets }
            motion = try RecitalCompleteMotion(data: limitedData(motionURL, limit: 64 * 1_048_576), assets: assets, performance: performance,
                                               performanceHash: performanceHash, keyboardHash: keyboardHash)
        } else {
            motion = nil
        }


        return LoadedRecitalSpatial(assets: assets, performerURL: performer, pianoURL: piano,
                                    geometry: geometry, motion: motion,
                                    nativeImportContract: nativeImportContract)
    }
}
