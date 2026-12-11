import Foundation
import Practice
import simd

/// One local-pose interpolation operation for both reviewed performance and
/// explicitly bounded research. Callers retain their own acceptance gates.
enum RecitalPoseSampling {
    static let interpolation = "anatomical-parent-offset/slerp-local-rotation/linear-morph"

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
        let rotations: [[Double]] = zip(a.joints, b.joints).map { left, right in
            let q = simd_slerp(simd_quatd(vector: SIMD4(left.rotation)),
                              simd_quatd(vector: SIMD4(right.rotation)), u).vector
            return [q.x, q.y, q.z, q.w]
        }
        // Interpolating sibling translations would cut across the anatomical arc.
        // Share the same pinned-channel construction with native motion generation.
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
        #if DEBUG
        return researchMotion != nil
        #else
        return false
        #endif
    }

    #if DEBUG
    var availableResearchMotions: [RecitalStageConfiguration.ResearchMotion] {
        guard spatial == nil, let stage else { return [] }
        return (stage.configuration.researchMotions ?? []).filter {
            $0.matches(score: manifest.score.sha256, plan: manifest.plan.sha256,
                       performance: manifest.performance.sha256)
        }
    }
    #endif

    var researchMotionUnavailableForScore: Bool {
        #if DEBUG
        return stage?.configuration.researchMotions?.isEmpty == false
            && availableResearchMotions.isEmpty && spatial == nil
        #else
        return false
        #endif
    }

    var researchPlaybackRange: ClosedRange<Double>? {
        #if DEBUG
        return researchMotion?.window
        #else
        return nil
        #endif
    }
}

#if DEBUG
/// Research data keeps its real coverage and missing evidence. It cannot be
/// constructed as RecitalCompleteMotion or supplied to a distribution profile.
struct RecitalResearchMotion: Sendable {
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
        let frames: [RecitalCompleteMotionDocument.Pose]
    }

    let document: Document
    let window: ClosedRange<Double>
    private let poseValidation: RecitalCompleteMotionDocument.Binding.PoseValidation
    var binding: RecitalCompleteMotionDocument.Binding { document.binding }
    var title: String { document.title }

    init(document: Document, stage: LoadedRecitalStage, program: LoadedRecital) throws {
        try self.init(document: document, stage: stage)
        guard try applies(to: program) else { throw RecitalCompleteMotionError.identity }
    }

    /// Validate the file and its physical binding before deciding which score may use it.
    init(document: Document, stage: LoadedRecitalStage) throws {
        guard stage.configuration.scope == .localResearch,
              let assets = stage.assets, stage.nativeImportContract != nil,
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
              (2...30_000).contains(document.frames.count),
              document.maximumFrameInterval.isFinite,
              document.maximumFrameInterval > 0,
              let first = document.frames.first, let last = document.frames.last,
              first.time >= 0, first.time < last.time else { throw RecitalCompleteMotionError.identity }
        try document.binding.validateAssets(assets)
        let validation = try document.binding.poseValidation()
        var previous: Double?
        for frame in document.frames {
            try Task.checkCancellation()
            try validation.validate(frame)
            if let previous {
                guard frame.time > previous,
                      frame.time - previous <= document.maximumFrameInterval else {
                    throw RecitalCompleteMotionError.coverage
                }
            }
            previous = frame.time
        }
        self.document = document
        poseValidation = validation
        window = first.time...last.time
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
        let frames = document.frames
        var low = 0, high = frames.count - 1
        while low < high {
            let mid = (low + high) / 2
            if frames[mid].time < time { low = mid + 1 } else { high = mid }
        }
        let b = frames[low]
        if time == b.time { return b }
        return try RecitalPoseSampling.interpolate(frames[low - 1], b, at: time, using: poseValidation)
    }
}

extension RecitalArchiveLoader {
    /// Load only the selected candidate. Registry metadata filters unrelated music
    /// without decoding every large trajectory, but never substitutes for the clip's checks.
    func attachingResearchMotion(to program: LoadedRecital, candidateID: String?) throws -> LoadedRecital {
        var result = program
        result.researchMotion = nil
        result.researchMotionID = nil
        guard let candidateID else { return result }
        guard let stage = program.stage,
              let candidate = program.availableResearchMotions.first(where: { $0.id == candidateID }),
              let url = stage.researchMotionURLs[candidateID] else {
            throw RecitalCompleteMotionError.identity
        }
        let data = try limitedData(url, limit: 64 * 1_048_576)
        guard RecitalStageResources.digest(data) == candidate.motion.sha256 else {
            throw RecitalArchiveError.hashMismatch(url.lastPathComponent)
        }
        let document = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: data)
        guard document.title == candidate.title else { throw RecitalCompleteMotionError.identity }
        result.researchMotion = try RecitalResearchMotion(document: document, stage: stage, program: program)
        result.researchMotionID = candidate.id
        return result
    }
}
#endif
