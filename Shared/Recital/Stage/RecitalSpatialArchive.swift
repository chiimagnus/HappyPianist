import Foundation
import RecitalAssets

struct RecitalSpatialAssets: Codable, Sendable {
    struct Joint: Codable, Equatable, Sendable {
        let name: String
        let parent: String?
        let translation: [Float]
        let rotation: [Float]
        let scale: [Float]
        /// Imported sibling bones may follow a calibrated anatomical parent without changing their offset.
        var anatomicalParent: String? = nil
    }
    struct Mesh: Codable, Equatable, Sendable {
        struct MorphChannel: Codable, Equatable, Sendable {
            let name: String
            let nativeName: String
        }
        let name: String
        let native: RecitalNativePartID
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
        guard version == 3, units == "metres", upAxis == "Y", pianistDirection == "+Z",
              Self.isDigest(performerSourceSha256), Self.isDigest(rigSourceSha256), Self.isDigest(pianoSourceSha256),
              !meshes.isEmpty, meshes.count <= 128,
              Set(meshes.map(\.name)).count == meshes.count, Set(meshes.map(\.native)).count == meshes.count,
              Set(meshes.map(\.source)).count == meshes.count,
              meshes.allSatisfy({ mesh in
                  !mesh.name.isEmpty && mesh.native.isValid
                      && mesh.source.isValid && mesh.vertices > 0 && mesh.triangles > 0
                      && Set(mesh.morphChannels.map(\.name)).count == mesh.morphChannels.count
                      && Set(mesh.morphChannels.map(\.nativeName)).count == mesh.morphChannels.count
                      && mesh.morphChannels.allSatisfy { !$0.name.isEmpty && !$0.nativeName.isEmpty }
              }),
              let keyboardHash, Self.isDigest(keyboardHash), geometry.sha256 == keyboardHash,
              !joints.isEmpty,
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
                              rotation: joint.rotation.map(Double.init), scale: joint.scale.map(Double.init)),
                  anatomicalParent: joint.anatomicalParent)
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
        let black: Bool
        let x: Float
        let width: Float
        let top: Float
        let front: Float
        let back: Float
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
                  && $0.maxAngle < 0.5 && vector($0.pivot)
                  && $0.x.isFinite && $0.width.isFinite && $0.width > 0 && $0.top.isFinite
                  && $0.front.isFinite && $0.back.isFinite && $0.front > $0.back }),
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
    let motion: RecitalCompleteMotion
}

extension RecitalArchiveLoader {
    func loadSpatial(_ reference: RecitalManifest.File, relativeTo directory: URL, root: URL,
                     performance: RecitalPerformance, performanceHash: String, keyboardHash: String?,
                     stage: LoadedRecitalStage?) throws -> LoadedRecitalSpatial {
        guard let stage, let trustedAssets = stage.assets, let contract = stage.nativeImportContract,
              let keyboardHash else { throw RecitalArchiveError.inconsistentSpatialAssets }
        let url = try validated(reference, relativeTo: directory, root: root, limit: 1_048_576)
        let assets = try JSONDecoder().decode(RecitalSpatialAssets.self, from: limitedData(url, limit: 1_048_576))
        try assets.validate(keyboardHash: keyboardHash)
        try assets.validate(configuration: stage.configuration)
        try contract.validate(assets: assets)
        guard let reference = assets.motion else { throw RecitalArchiveError.inconsistentSpatialAssets }
        let motionURL = try validated(reference, relativeTo: url.deletingLastPathComponent(), root: root)
        // A song supplies only its motion. Model, skeleton and piano are owned by the selected stage.
        let motion = try RecitalCompleteMotion(data: limitedData(motionURL, limit: 64 * 1_048_576),
            assets: trustedAssets, performance: performance, performanceHash: performanceHash, keyboardHash: keyboardHash)
        return LoadedRecitalSpatial(motion: motion)
    }
}
