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

/// Binds the reviewed full pose to the actual imported skeleton and every primitive's own weight set.
@MainActor
final class RecitalPerformerPose {
    private struct MorphTarget {
        let value: BlendShapeWeightsData
        let row: Int
        let channels: [Int]
    }
    private struct Target {
        let entity: ModelEntity
        let joints: [Int]
        let component: BlendShapeWeightsComponent
        let morphs: [MorphTarget]
    }

    private let poseValidation: RecitalCompleteMotionDocument.Binding.PoseValidation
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
        poseValidation = try binding.poseValidation()
        let expectedPaths = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($0.element, $0.offset) })
        let meshSpecs = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.native, $0) })
        let morphRows = Dictionary(uniqueKeysWithValues: binding.morphs.enumerated().map { ($0.element.source, $0.offset) })
        let restWorlds = binding.worldMatrices(binding.joints.map(\.rest))
        var seenMeshes = Set<RecitalNativePartID>(), seenMorphs = Set<RecitalSourcePrimitive>()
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
                guard let spec = meshSpecs[part.identity], seenMeshes.insert(part.identity).inserted else {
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
                mapped.append(MorphTarget(value: group, row: row, channels: orderedChannels))
            }
            guard usedGroups.count == groups.count else { throw RecitalCompleteMotionError.binding }
            groupCount += mapped.count
            prepared.append(Target(entity: model, joints: jointMap,
                                   component: component, morphs: mapped))
        }
        guard !prepared.isEmpty, seenMeshes == Set(meshSpecs.keys), seenMorphs == Set(morphRows.keys) else {
            throw RecitalCompleteMotionError.binding
        }
        targets = prepared
        maximumRestWorldCoefficientError = maximumError
        morphGroupCount = groupCount
    }

    /// Validate the complete transaction before mutating any native joint or weight.
    func apply(_ pose: RecitalCompleteMotionDocument.Pose) throws {
        try poseValidation.validate(pose)
        let transforms = pose.joints.map(\.nativeTransform)
        for target in targets {
            var component = target.component
            for morph in target.morphs {
                var value = morph.value
                value.weights = BlendShapeWeights(morph.channels.map { Float(pose.morphs[morph.row][$0]) })
                component.weightSet.set(value)
            }
            target.entity.jointTransforms = target.joints.map { transforms[$0] }
            target.entity.components.set(component)
        }
    }
}
