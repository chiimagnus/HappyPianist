import Foundation
import RecitalAssets
import simd

/// One local-pose interpolation operation for both reviewed performance and
/// explicitly bounded research. Callers retain their own acceptance gates.
enum RecitalPoseSampling {
    static let interpolation = "anatomical-parent-offset/slerp-anatomical-local-rotation/linear-morph"

    static func interpolate(_ a: RecitalCompleteMotionDocument.Pose,
                            _ b: RecitalCompleteMotionDocument.Pose,
                            at time: Double,
                            using validation: RecitalCompleteMotionDocument.Binding.PoseValidation) throws -> RecitalCompleteMotionDocument.Pose {
        try validation.validate(a)
        try validation.validate(b)
        guard time.isFinite, a.time < b.time, (a.time...b.time).contains(time) else {
            throw RecitalCompleteMotionError.coverage
        }
        if time == a.time { return a }
        if time == b.time { return b }
        let u = (time - a.time) / (b.time - a.time)
        let rotations = validation.rotations(from: a.joints.map(\.rotation), to: b.joints.map(\.rotation), at: u)
        let joints = try validation.jointTransforms(rotations: rotations)
        let morphs = zip(a.morphs, b.morphs).map { left, right in
            zip(left, right).map { (1 - u) * $0 + u * $1 }
        }
        let sample = RecitalCompleteMotionDocument.Pose(time: time, joints: joints, morphs: morphs)
        try validation.validate(sample)
        return sample
    }
}

extension LoadedRecital {
    var hasPerformerMotion: Bool {
        if spatial != nil { return true }
        return researchMotion != nil
    }

    var researchPlaybackRange: ClosedRange<Double>? {
        return researchMotion?.window
    }
}

/// Research data keeps its real coverage and missing evidence. It cannot be
/// constructed as RecitalCompleteMotion or supplied to a distribution profile.
struct RecitalResearchMotion: Sendable {
    static let maximumFileBytes = 64 * 1_048_576

    struct Document: Decodable, Sendable {
        struct Identities: Decodable, Sendable {
            let score: String
            let plan: String
            let performance: String
            let physicalConfiguration: String
        }
        struct Provenance: Decodable, Sendable {
            let sourceMotionSHA256: String
            let method: String
            let morphs: String
            let limitations: [String]
        }
        let version: Int
        let kind: String
        let interpolation: String
        let title: String
        let identities: Identities
        let provenance: Provenance
        let maximumFrameInterval: Double
        let binding: RecitalCompleteMotionDocument.Binding
        typealias RotationFrame = RecitalRotationMotion.Frame
        let frames: [RecitalCompleteMotionDocument.Pose]?
        // A full-length research track may store only changing rotations.
        // The same captured binding reconstructs fixed and compensated channels.
        let animatedJoints: [String]?
        let rotationFrames: [RotationFrame]?
    }

    let document: Document
    let window: ClosedRange<Double>
    var touches: RecitalTouchTrack?
    private let poseValidation: RecitalCompleteMotionDocument.Binding.PoseValidation
    private let times: [Double]
    private let rotationMotion: RecitalRotationMotion?
    var binding: RecitalCompleteMotionDocument.Binding { document.binding }
    var title: String { document.title }

    init(document: Document, stage: LoadedRecitalStage, program: LoadedRecital) throws {
        try self.init(document: document, stage: stage)
        guard try applies(to: program) else { throw RecitalCompleteMotionError.identity }
    }

    /// Validate the file and its physical binding before deciding which score may use it.
    init(document: Document, stage: LoadedRecitalStage) throws {
        guard let assets = stage.assets, stage.nativeImportContract != nil,
              document.version == 1, document.kind == "research-local-trs/v1",
              document.interpolation == RecitalPoseSampling.interpolation,
              !document.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              RecitalSpatialAssets.isDigest(document.identities.score),
              RecitalSpatialAssets.isDigest(document.identities.plan),
              RecitalSpatialAssets.isDigest(document.identities.performance),
              document.identities.physicalConfiguration == stage.configuration.physicalIdentity,
              RecitalSpatialAssets.isDigest(document.provenance.sourceMotionSHA256),
              !document.provenance.method.isEmpty, !document.provenance.morphs.isEmpty,
              !document.provenance.limitations.isEmpty,
              document.provenance.limitations.allSatisfy({ !$0.isEmpty }),
              document.maximumFrameInterval.isFinite,
              document.maximumFrameInterval > 0 else { throw RecitalCompleteMotionError.identity }
        try document.binding.validateAssets(assets)
        let validation = try document.binding.poseValidation()
        let times: [Double]
        let rotationMotion: RecitalRotationMotion?
        if let frames = document.frames {
            guard document.rotationFrames == nil, document.animatedJoints == nil else {
                throw RecitalCompleteMotionError.shape
            }
            times = frames.map(\.time)
            rotationMotion = nil
            for frame in frames {
                try Task.checkCancellation()
                try validation.validate(frame)
            }
        } else if let frames = document.rotationFrames, let names = document.animatedJoints {
            rotationMotion = try RecitalRotationMotion(binding: document.binding, validation: validation,
                                                       animatedJoints: names, frames: frames)
            times = frames.map(\.time)
        } else {
            throw RecitalCompleteMotionError.shape
        }
        guard (2...30_000).contains(times.count), let first = times.first, let last = times.last,
              first >= 0, first < last, times.allSatisfy(\.isFinite) else { throw RecitalCompleteMotionError.coverage }
        for (previous, current) in zip(times, times.dropFirst()) {
            guard current > previous, current - previous <= document.maximumFrameInterval else {
                throw RecitalCompleteMotionError.coverage
            }
        }
        self.document = document
        poseValidation = validation
        self.times = times
        self.rotationMotion = rotationMotion
        window = first...last
    }

    /// An otherwise valid clip for another score leaves that score's complete music playable.
    /// A matching score still requires its exact plan, performance and authored time coverage.
    func applies(to program: LoadedRecital) throws -> Bool {
        guard document.identities.score == program.manifest.score.sha256 else { return false }
        guard document.identities.plan == program.manifest.plan.sha256,
              document.identities.performance == program.manifest.performance.sha256,
              document.maximumFrameInterval <= program.duration,
              window.upperBound <= program.duration else { throw RecitalCompleteMotionError.identity }
        return true
    }

    /// Outside the authored window there is no pose, including after natural end.
    func pose(at time: Double) throws -> RecitalCompleteMotionDocument.Pose? {
        guard time.isFinite, window.contains(time) else { return nil }
        try Task.checkCancellation()
        var low = 0, high = times.count - 1
        while low < high {
            let mid = (low + high) / 2
            if times[mid] < time { low = mid + 1 } else { high = mid }
        }
        if let frames = document.frames {
            let b = frames[low]
            if time == b.time { return b }
            return try RecitalPoseSampling.interpolate(frames[low - 1], b, at: time, using: poseValidation)
        }
        guard let rotationMotion else { throw RecitalCompleteMotionError.shape }
        return try rotationMotion.pose(at: time, upperIndex: low)
    }
}

/// Geometry-only rotating pose data. The owning playback contract validates identity and time coverage.
struct RecitalRotationMotion: Sendable {
    struct Frame: Codable, Sendable {
        let time: Double
        let rotations: [[Double]]
    }

    let binding: RecitalCompleteMotionDocument.Binding
    let frames: [Frame]
    private let validation: RecitalCompleteMotionDocument.Binding.PoseValidation
    private let animatedIndexes: [Int]

    init(binding: RecitalCompleteMotionDocument.Binding,
         validation: RecitalCompleteMotionDocument.Binding.PoseValidation,
         animatedJoints: [String], frames: [Frame]) throws {
        let indexes = Dictionary(uniqueKeysWithValues: binding.joints.enumerated().map { ($0.element.name, $0.offset) })
        guard binding.morphs.isEmpty, !animatedJoints.isEmpty, Set(animatedJoints).count == animatedJoints.count,
              animatedJoints.allSatisfy({ indexes[$0] != nil }) else { throw RecitalCompleteMotionError.binding }
        let animatedIndexes = animatedJoints.compactMap { indexes[$0] }
        for frame in frames {
            try Task.checkCancellation()
            guard frame.rotations.count == animatedIndexes.count,
                  frame.rotations.allSatisfy({
                      RecitalCompleteMotionDocument.JointTransform.vector($0, count: 4)
                          && abs($0.reduce(0) { $0 + $1 * $1 } - 1) < 0.00001
                  }) else { throw RecitalCompleteMotionError.binding }
        }
        self.binding = binding
        self.frames = frames
        self.validation = validation
        self.animatedIndexes = animatedIndexes
    }

    func pose(at time: Double, upperIndex: Int) throws -> RecitalCompleteMotionDocument.Pose {
        let b = frames[upperIndex]
        func nativeRotations(_ frame: Frame) -> [[Double]] {
            var rotations = binding.joints.map(\.rest.rotation)
            for (index, value) in zip(animatedIndexes, frame.rotations) { rotations[index] = value }
            return rotations
        }
        let right = nativeRotations(b)
        let rotations: [[Double]]
        if time == b.time {
            rotations = right
        } else {
            let a = frames[upperIndex - 1]
            let u = (time - a.time) / (b.time - a.time)
            rotations = validation.rotations(from: nativeRotations(a), to: right, at: u)
        }
        let pose = RecitalCompleteMotionDocument.Pose(
            time: time, joints: try validation.jointTransforms(rotations: rotations), morphs: [])
        try validation.validate(pose)
        return pose
    }
}
