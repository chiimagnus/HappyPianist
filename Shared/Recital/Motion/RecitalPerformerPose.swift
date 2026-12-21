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

/// Foot poses calibrated against the actual sustain-pedal surface, sampled uniformly in pedal depth.
struct RecitalSustainFoot: Decodable, Sendable {
    let joints: [String]
    let depthRotations: [[[Float]]]

    struct Bound {
        let joints: [Int]
        let frames: [[simd_quatf]]

        func compose(depth: Float, into transforms: inout [Transform]) {
            let position = min(1, max(0, depth)) * Float(frames.count - 1)
            let lower = min(Int(position), frames.count - 2)
            let fraction = position - Float(lower)
            for (i, joint) in joints.enumerated() {
                transforms[joint].rotation = simd_slerp(frames[lower][i], frames[lower + 1][i], fraction)
            }
        }
    }

    func bind(paths: [String]) throws -> Bound {
        guard !joints.isEmpty, Set(joints).count == joints.count, depthRotations.count >= 2 else {
            throw RecitalCompleteMotionError.binding
        }
        let indices = try joints.map { path in
            guard let index = paths.firstIndex(of: path) else { throw RecitalCompleteMotionError.binding }
            return index
        }
        let frames = try depthRotations.map { row in
            guard row.count == indices.count else { throw RecitalCompleteMotionError.binding }
            return try row.map { values in
                guard values.count == 4, values.allSatisfy(\.isFinite),
                      abs(values.reduce(0, { $0 + $1 * $1 }) - 1) < 0.00001 else {
                    throw RecitalCompleteMotionError.binding
                }
                return simd_quatf(vector: SIMD4(values))
            }
        }
        return .init(joints: indices, frames: frames)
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
    private let rest: [Transform]
    private let sustainFoot: RecitalSustainFoot.Bound?
    private var targets: [Target]
    let maximumRestWorldCoefficientError: Double
    let morphGroupCount: Int

    convenience init(imported: RecitalNativeImportContract.Prepared, assets: RecitalSpatialAssets,
                     track: RecitalPerformerTrack, sustainFoot: RecitalSustainFoot? = nil) throws {
        try track.document.validateBinding(assets)
        try self.init(imported: imported, assets: assets, binding: track.binding, sustainFoot: sustainFoot)
    }

    /// The same atomic native publisher also serves measured pose preparation. This does not
    /// bypass RecitalCompleteMotion's separate identity, full-coverage and quality gates.
    init(imported: RecitalNativeImportContract.Prepared, assets: RecitalSpatialAssets,
         binding: RecitalCompleteMotionDocument.Binding, sustainFoot: RecitalSustainFoot? = nil) throws {
        try binding.validateAssets(assets)
        let paths = try binding.jointPaths()
        poseValidation = try binding.poseValidation()
        self.sustainFoot = try sustainFoot?.bind(paths: paths)
        rest = binding.joints.map { $0.rest.nativeTransform }
        let expectedPaths = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($0.element, $0.offset) })
        let meshSpecs = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.native, $0) })
        let morphRows = Dictionary(uniqueKeysWithValues: binding.morphs.enumerated().map { ($0.element.source, $0.offset) })
        var seenMeshes = Set<RecitalNativePartID>(), seenMorphs = Set<RecitalSourcePrimitive>()
        var prepared: [Target] = []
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
        // The native import already captured and proved this rest pose; the live
        // entity may now hold a pedal or clip pose and is no longer the bind reference.
        maximumRestWorldCoefficientError = imported.maximumRestWorldCoefficientError
        morphGroupCount = groupCount
    }

    /// Validate the complete transaction before mutating any native joint or weight.
    func apply(_ pose: RecitalCompleteMotionDocument.Pose, sustain: Float = 0) throws {
        try poseValidation.validate(pose)
        publish(pose.joints.map(\.nativeTransform), morphs: pose.morphs, sustain: sustain)
    }

    func applyRest(sustain: Float) {
        publish(rest, morphs: nil, sustain: sustain)
    }

    private func publish(_ base: [Transform], morphs: [[Double]]?, sustain: Float) {
        var transforms = base
        sustainFoot?.compose(depth: sustain, into: &transforms)
        for target in targets {
            var component = target.component
            if let morphs {
                for morph in target.morphs {
                    var value = morph.value
                    value.weights = BlendShapeWeights(morph.channels.map { Float(morphs[morph.row][$0]) })
                    component.weightSet.set(value)
                }
            }
            target.entity.jointTransforms = target.joints.map { transforms[$0] }
            target.entity.components.set(component)
        }
    }
}
