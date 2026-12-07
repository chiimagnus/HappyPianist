import Practice
import RealityKit
import simd

extension RecitalCompleteMotionDocument.JointTransform {
    /// Shared by candidate measurement and the actual native publisher, including Float conversion order.
    var nativeTransform: Transform {
        Transform(scale: SIMD3(scale.map(Float.init)),
                  rotation: simd_quatf(vector: SIMD4(rotation.map(Float.init))),
                  translation: SIMD3(position.map(Float.init)))
    }
}

/// One actual model's skin and the publisher's already resolved morph mapping cross the actor together.
struct RecitalPerformerSkinBinding: Sendable {
    struct Morph: Sendable {
        let row: Int
        let groupID: String
        let names: [String]
        let channels: [Int]

        /// The complete source pose is validated before this shared conversion is used.
        func weights(in rows: [[Double]]) -> [Float] {
            channels.map { Float(rows[row][$0]) }
        }
    }

    struct CMCCorrectives: Sendable {
        static let sourceNames = (0...2).flatMap { x in
            (0...2).flatMap { y in (0...2).map { "CMC_SourceDetail_\(x)\(y)\($0)" } }
        }
        let drivers: [PianoCMCCorrectiveField.Driver]
        let materialCorrections: [String: RecitalSkinSurface.CMCCorrection]
        private let binding: RecitalCompleteMotionDocument.Binding
        private let sourceJoints: [Int]
        private let rows: [(index: Int, driver: Int, channels: [Int])]

        init(performer: RecitalPerformerSkinBinding) throws {
            let binding = performer.binding, skin = performer.skin
            let paths = try binding.jointPaths()
            let nativeJoints = Dictionary(uniqueKeysWithValues: skin.joints.enumerated().map { ($0.element.name, $0.offset) })
            var drivers: [PianoCMCCorrectiveField.Driver] = []
            var sourceJoints: [Int] = []
            for (side, suffix) in [(PianoCMCCorrectiveField.Side.left, "l"), (.right, "r")] {
                guard let source = binding.joints.firstIndex(where: { $0.name == "thumb_1_\(suffix)" }),
                      let native = nativeJoints[paths[source]] else { throw RecitalCompleteMotionError.binding }
                drivers.append(.init(joint: native,
                    restLocalRotation: simd_quatd(vector: SIMD4(binding.joints[source].rest.rotation)), side: side))
                sourceJoints.append(source)
            }
            let groups = Dictionary(uniqueKeysWithValues: performer.morphs.map { ($0.groupID, $0) })
            var materialCorrections: [String: RecitalSkinSurface.CMCCorrection] = [:]
            var rowDrivers: [Int: Int] = [:]
            for part in skin.parts {
                guard let groupID = part.morphGroupID, let group = groups[groupID] else {
                    throw RecitalCompleteMotionError.binding
                }
                let names = binding.morphs[group.row].names
                guard names.count == Self.sourceNames.count, Set(names) == Set(Self.sourceNames) else {
                    throw RecitalCompleteMotionError.binding
                }
                let driver = part.hand == .left ? 0 : 1
                if let prior = rowDrivers[group.row], prior != driver { throw RecitalCompleteMotionError.binding }
                rowDrivers[group.row] = driver
                let nativeNames = try Self.sourceNames.map { name -> String in
                    guard let source = names.firstIndex(of: name),
                          let native = group.channels.firstIndex(of: source) else {
                        throw RecitalCompleteMotionError.binding
                    }
                    return group.names[native]
                }
                materialCorrections[part.id] = .init(driver: driver, morphNames: nativeNames)
            }
            guard Set(rowDrivers.values) == [0, 1] else { throw RecitalCompleteMotionError.binding }
            self.drivers = drivers
            self.sourceJoints = sourceJoints
            self.binding = binding
            self.materialCorrections = materialCorrections
            rows = try rowDrivers.keys.sorted().map { row in
                let names = binding.morphs[row].names
                let channels = try Self.sourceNames.map { name -> Int in
                    guard let index = names.firstIndex(of: name) else { throw RecitalCompleteMotionError.binding }
                    return index
                }
                return (row, rowDrivers[row]!, channels)
            }
        }

        func applying(to pose: RecitalCompleteMotionDocument.Pose) throws -> RecitalCompleteMotionDocument.Pose {
            try binding.validate(pose)
            let weights = try drivers.enumerated().map { index, driver in
                try PianoCMCCorrectiveField.evaluate(driver: driver,
                    currentLocalRotation: simd_quatd(vector: SIMD4(pose.joints[sourceJoints[index]].rotation))).weights
            }
            var morphs = pose.morphs
            for row in rows {
                for (channel, source) in row.channels.enumerated() { morphs[row.index][source] = weights[row.driver][channel] }
            }
            return .init(time: pose.time, joints: pose.joints, morphs: morphs)
        }

        func validate(_ pose: RecitalCompleteMotionDocument.Pose) throws {
            let expected = try applying(to: pose)
            for row in rows {
                guard pose.morphs[row.index].map(Float.init) == expected.morphs[row.index].map(Float.init) else {
                    throw RecitalCompleteMotionError.binding
                }
            }
        }
    }

    let skin: RecitalSkinSurface
    let binding: RecitalCompleteMotionDocument.Binding
    private let morphs: [Morph]

    init(skin: RecitalSkinSurface, binding: RecitalCompleteMotionDocument.Binding,
                     morphs: [Morph]) throws {
        guard Set(morphs.map(\.groupID)).count == morphs.count,
              Set(morphs.map(\.row)).count == morphs.count,
              morphs.allSatisfy({ morph in
                  binding.morphs.indices.contains(morph.row) && !morph.groupID.isEmpty
                      && Set(morph.names).count == morph.names.count
                      && morph.names.count == morph.channels.count
                      && morph.channels.sorted() == Array(binding.morphs[morph.row].names.indices)
              }) else { throw RecitalCompleteMotionError.binding }
        let groups = Dictionary(uniqueKeysWithValues: morphs.map { ($0.groupID, $0) })
        guard skin.parts.allSatisfy({ part in
            guard let groupID = part.morphGroupID else { return part.morphs.isEmpty }
            guard let group = groups[groupID] else { return false }
            return group.names.count == part.morphs.count && Set(group.names) == Set(part.morphs.map(\.name))
        }) else { throw RecitalCompleteMotionError.binding }
        self.skin = skin
        self.binding = binding
        self.morphs = morphs
    }

    func morphWeights(for pose: RecitalCompleteMotionDocument.Pose) throws -> [String: [String: Float]] {
        try binding.validate(pose)
        return Dictionary(uniqueKeysWithValues: morphs.map { morph in
            (morph.groupID, Dictionary(uniqueKeysWithValues: zip(morph.names, morph.weights(in: pose.morphs))))
        })
    }
}

/// Binds the reviewed full pose to the actual imported skeleton and every primitive's own weight set.
@MainActor
final class RecitalPerformerPose {
    private struct MorphTarget {
        let value: BlendShapeWeightsData
        let mapping: RecitalPerformerSkinBinding.Morph
    }
    private struct Target {
        let entity: ModelEntity
        let contract: RecitalNativeImportContract.Model
        let joints: [Int]
        let component: BlendShapeWeightsComponent
        let morphs: [MorphTarget]
    }

    private let binding: RecitalCompleteMotionDocument.Binding
    private var targets: [Target]
    let maximumRestWorldCoefficientError: Double
    let morphGroupCount: Int

    convenience init(imported: RecitalNativeImportContract.Prepared, assets: RecitalSpatialAssets, track: RecitalPerformerTrack) throws {
        try track.document.validateBinding(assets)
        try self.init(imported: imported, assets: assets, binding: track.binding)
    }

    /// The same atomic native publisher also serves measured pose preparation. This does not
    /// bypass RecitalCompleteMotion's separate identity, full-coverage and quality gates.
    init(imported: RecitalNativeImportContract.Prepared, assets: RecitalSpatialAssets,
         binding: RecitalCompleteMotionDocument.Binding) throws {
        try binding.validateAssets(assets)
        let paths = try binding.jointPaths()
        self.binding = binding
        let expectedPaths = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($0.element, $0.offset) })
        let meshSpecs = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.nativeID, $0) })
        let morphRows = Dictionary(uniqueKeysWithValues: binding.morphs.enumerated().map { ($0.element.source, $0.offset) })
        let restWorlds = binding.worldMatrices(binding.joints.map(\.rest))
        var seenMeshes = Set<String>(), seenMorphs = Set<RecitalSourcePrimitive>()
        var prepared: [Target] = []
        var maximumError = 0.0
        var groupCount = 0
        for nativeModel in imported.models {
            let model = nativeModel.entity
            guard model.jointNames.count == binding.joints.count,
                  model.jointTransforms.count == model.jointNames.count,
                  Set(model.jointNames) == Set(expectedPaths.keys),
                  model.model != nil else { throw RecitalCompleteMotionError.binding }
            let jointMap = try model.jointNames.map { name -> Int in
                guard let index = expectedPaths[name] else { throw RecitalCompleteMotionError.binding }
                return index
            }
            var actualRest = binding.joints.map(\.rest)
            for (index, transform) in model.jointTransforms.enumerated() {
                let q = transform.rotation.vector
                actualRest[jointMap[index]] = .init(position: [Double(transform.translation.x), Double(transform.translation.y), Double(transform.translation.z)],
                    rotation: [Double(q.x), Double(q.y), Double(q.z), Double(q.w)],
                    scale: [Double(transform.scale.x), Double(transform.scale.y), Double(transform.scale.z)])
                guard actualRest[jointMap[index]].isValid else { throw RecitalCompleteMotionError.binding }
            }
            for (source, actual) in zip(restWorlds, binding.worldMatrices(actualRest)) {
                maximumError = max(maximumError, RecitalCompleteMotionDocument.maximumDifference(source, actual))
            }
            guard maximumError <= 0.0001 else { throw RecitalCompleteMotionError.binding }
            let component = nativeModel.component
            let groups = Array(component.weightSet)
            var usedGroups = Set<String>()
            var mapped: [MorphTarget] = []
            for part in nativeModel.contract.parts {
                guard let spec = meshSpecs[part.modelID], seenMeshes.insert(part.modelID).inserted else {
                    throw RecitalCompleteMotionError.binding
                }
                let channels = spec.morphChannels.map(\.nativeName)
                guard !channels.isEmpty else { continue }
                guard let row = morphRows[spec.source], seenMorphs.insert(spec.source).inserted else {
                    throw RecitalCompleteMotionError.binding
                }
                // ponytail: 已实测的 USD importer 用原生 mesh ID 标识权重组；未知或歧义布局拒绝，
                // 不按全局形态名称合并，也不猜测 sanitize 后的源 primitive。
                let matches = groups.filter {
                    $0.id.hasPrefix(part.modelID + "/") && Set($0.weightNames) == Set(channels)
                        && $0.weightNames.count == channels.count && $0.weights.count == channels.count
                }
                guard matches.count == 1, let group = matches.first, usedGroups.insert(group.id).inserted else {
                    throw RecitalCompleteMotionError.binding
                }
                let channelIndexes = Dictionary(uniqueKeysWithValues: spec.morphChannels.enumerated().map { ($0.element.nativeName, $0.offset) })
                let orderedChannels = try group.weightNames.map { name -> Int in
                    guard let index = channelIndexes[name] else { throw RecitalCompleteMotionError.binding }
                    return index
                }
                mapped.append(MorphTarget(value: group, mapping: .init(row: row, groupID: group.id,
                    names: group.weightNames, channels: orderedChannels)))
            }
            guard usedGroups.count == groups.count else { throw RecitalCompleteMotionError.binding }
            groupCount += mapped.count
            prepared.append(Target(entity: model, contract: nativeModel.contract, joints: jointMap,
                                   component: component, morphs: mapped))
        }
        guard !prepared.isEmpty, seenMeshes == Set(meshSpecs.keys), seenMorphs == Set(morphRows.keys) else {
            throw RecitalCompleteMotionError.binding
        }
        targets = prepared
        maximumRestWorldCoefficientError = maximumError
        morphGroupCount = groupCount
    }

    /// A solver binding requires full geometry evidence for this owned model. Metadata-only
    /// preparation and general pose publication do not claim this stronger verification.
    func skinBinding(for model: ModelEntity) async throws -> RecitalPerformerSkinBinding {
        guard let target = targets.first(where: { $0.entity === model }) else {
            throw RecitalCompleteMotionError.binding
        }
        try target.contract.requireGeometryIdentity()
        try Task.checkCancellation()
        let capture = try RecitalSkinSurface.capture(model: model)
        let contract = target.contract
        let verification = Task.detached(priority: .userInitiated) {
            try contract.validateGeometry(capture.geometry)
            return try RecitalSkinSurface(joints: capture.joints, parts: capture.parts)
        }
        let skin = try await withTaskCancellationHandler {
            try await verification.value
        } onCancel: {
            verification.cancel()
        }
        try Task.checkCancellation()
        return try .init(skin: skin, binding: binding, morphs: target.morphs.map(\.mapping))
    }

    /// Validate the complete transaction before mutating any native joint or weight.
    func apply(_ pose: RecitalCompleteMotionDocument.Pose) throws {
        try binding.validate(pose)
        let transforms = pose.joints.map(\.nativeTransform)
        for target in targets {
            var component = target.component
            for morph in target.morphs {
                var value = morph.value
                value.weights = BlendShapeWeights(morph.mapping.weights(in: pose.morphs))
                component.weightSet.set(value)
            }
            target.entity.jointTransforms = target.joints.map { transforms[$0] }
            target.entity.components.set(component)
        }
    }
}
