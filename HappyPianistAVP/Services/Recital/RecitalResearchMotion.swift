#if DEBUG && targetEnvironment(simulator)
import Foundation
import simd

/// Local, explicitly installed research candidate. Never a RecitalCompleteMotion.
/// ponytail: first-pass bone tracks intentionally retain neutral morphs and unverified
/// contact/foot motion. Remove this preview when the formal track is accepted.
struct RecitalResearchMotion: Sendable {
    struct Input: Decodable, Sendable {
        let version: Int
        let performanceSHA256: String
        let planSHA256: String
        let geometrySHA256: String
        let performerSHA256: String
        let pianoSHA256: String
        let jointNames: [String]
        let times: [Double]
        let pelvis: [Float]
        let rotations: [Float]
    }

    let binding: RecitalCompleteMotionDocument.Binding
    private let input: Input
    private let neutralMorphs: [[Double]]
    private let pelvisIndex: Int

    init(input: Input, assets: RecitalSpatialAssets, duration: Double) throws {
        let joints = assets.joints.map {
            RecitalCompleteMotionDocument.Binding.Joint(name: $0.name, parent: $0.parent,
                rest: .init(position: $0.translation.map(Double.init), rotation: $0.rotation.map(Double.init),
                            scale: $0.scale.map(Double.init)))
        }
        let morphs = assets.meshes.filter { !$0.morphChannels.isEmpty }.map {
            RecitalCompleteMotionDocument.Binding.Morph(mesh: $0.name, source: $0.source, names: $0.morphChannels.map(\.name))
        }
        let binding = RecitalCompleteMotionDocument.Binding(joints: joints, morphs: morphs)
        try binding.validateAssets(assets)
        let count = input.times.count
        guard input.version == 1, input.jointNames == joints.map(\.name),
              input.performerSHA256 == assets.performer.sha256, input.pianoSHA256 == assets.piano.sha256,
              input.geometrySHA256 == assets.geometry.sha256, (2...30_000).contains(count),
              input.times.first == 0, let end = input.times.last, abs(end - duration) < 0.000001,
              input.times.allSatisfy(\.isFinite),
              zip(input.times, input.times.dropFirst()).allSatisfy({ $0 < $1 }),
              input.pelvis.count == count * 3, input.rotations.count == count * joints.count * 4,
              input.pelvis.allSatisfy(\.isFinite), input.rotations.allSatisfy(\.isFinite),
              let pelvisIndex = joints.firstIndex(where: { $0.name == "pelvis" && $0.parent == nil }) else {
            throw RecitalCompleteMotionError.shape
        }
        for start in stride(from: 0, to: input.rotations.count, by: 4) {
            if start % 4096 == 0 { try Task.checkCancellation() }
            let r = input.rotations[start..<start + 4]
            guard abs(r.reduce(Float(0)) { $0 + $1 * $1 } - 1) < 0.0001 else {
                throw RecitalCompleteMotionError.shape
            }
        }
        self.input = input
        self.binding = binding
        self.pelvisIndex = pelvisIndex
        neutralMorphs = morphs.map { Array(repeating: 0, count: $0.names.count) }
    }

    func pose(at seconds: Double) -> RecitalCompleteMotionDocument.Pose {
        let time = min(input.times.last!, max(0, seconds))
        var low = 0, high = input.times.count - 1
        while low < high {
            let mid = (low + high) / 2
            if input.times[mid] < time { low = mid + 1 } else { high = mid }
        }
        let right = low
        let left = max(0, right - 1)
        let u = left == right ? 0 : (time - input.times[left]) / (input.times[right] - input.times[left])
        let count = binding.joints.count
        func rotation(_ frame: Int, _ joint: Int) -> simd_quatd {
            let k = (frame * count + joint) * 4
            return simd_quatd(ix: Double(input.rotations[k]), iy: Double(input.rotations[k + 1]),
                             iz: Double(input.rotations[k + 2]), r: Double(input.rotations[k + 3]))
        }
        let joints = binding.joints.enumerated().map { index, joint -> RecitalCompleteMotionDocument.JointTransform in
            let q = simd_normalize(simd_slerp(rotation(left, index), rotation(right, index), u)).vector
            let position = index == pelvisIndex ? (0..<3).map { k in
                (1 - u) * Double(input.pelvis[left * 3 + k]) + u * Double(input.pelvis[right * 3 + k])
            } : joint.rest.position
            return .init(position: position, rotation: [q.x, q.y, q.z, q.w], scale: joint.rest.scale)
        }
        return .init(time: time, joints: joints, morphs: neutralMorphs)
    }
}

extension RecitalArchiveLoader {
    /// An explicitly copied simulator Documents file activates only the reference recital.
    /// The regular archive loader and production quality gate remain unchanged.
    func loadResearchSpatial(manifest: RecitalManifest, performance: RecitalPerformance,
                             keyboardURL: URL) throws -> LoadedRecitalSpatial? {
        guard manifest.id == "local-9afe4269324911fb",
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let candidate = documents.appendingPathComponent("R1ResearchMotion.json")
        guard FileManager.default.fileExists(atPath: candidate.path) else { return nil }
        let input = try JSONDecoder().decode(RecitalResearchMotion.Input.self,
                                             from: limitedData(candidate, limit: 64 * 1_048_576))
        guard input.performanceSHA256 == manifest.performance.sha256,
              input.planSHA256 == manifest.plan.sha256,
              input.geometrySHA256 == manifest.keyboard.sha256,
              let stage = Bundle.main.url(forResource: "R1StageAssets", withExtension: "bundle"),
              let source = nativeImportContractSources.first(where: { $0.performerSHA256 == input.performerSHA256 }) else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let contract = try RecitalNativeImportContract.verified(
            data: limitedData(source.url, limit: 1_048_576), expectedSHA256: source.sha256)
        let assets = RecitalSpatialAssets(version: contract.version, units: contract.units,
            upAxis: contract.upAxis, pianistDirection: contract.pianistDirection,
            performer: .init(file: "performer.usdz", sha256: contract.performerSHA256),
            piano: .init(file: "piano.usdz", sha256: contract.pianoSHA256),
            geometry: manifest.keyboard, performerSourceSha256: contract.performerSourceSha256,
            rigSourceSha256: contract.rigSourceSha256, meshes: contract.sourceMeshes,
            pianoSourceSha256: contract.pianoSourceSha256, joints: contract.sourceJoints)
        try assets.validate(keyboardHash: manifest.keyboard.sha256)
        try contract.validate(assets: assets)
        let performer = try validated(assets.performer, relativeTo: stage, root: stage, limit: 256 * 1_048_576)
        let piano = try validated(assets.piano, relativeTo: stage, root: stage, limit: 256 * 1_048_576)
        let geometry = try JSONDecoder().decode(RecitalPianoGeometry.self, from: limitedData(keyboardURL, limit: 1_048_576))
        try geometry.validate()
        let preview = try RecitalResearchMotion(input: input, assets: assets, duration: performance.duration)
        return LoadedRecitalSpatial(assets: assets, performerURL: performer, pianoURL: piano,
                                    geometry: geometry, nativeImportContract: contract, researchMotion: preview)
    }
}
#endif
