#if DEBUG
import Foundation
import RecitalAssets
@testable import HappyPianistAVP

extension LoadedRecital {
    var availableResearchMotions: [RecitalStageConfiguration.ResearchMotion] {
        guard spatial == nil, let stage else { return [] }
        return (stage.configuration.researchMotions ?? []).filter {
            $0.matches(score: manifest.score.sha256, plan: manifest.plan.sha256,
                       performance: manifest.performance.sha256)
        }
    }
}

extension RecitalArchiveLoader {
    /// Load only the selected candidate. Registry metadata filters unrelated music
    /// without decoding every large trajectory, but never substitutes for the clip's checks.
    func attachingResearchMotion(to program: LoadedRecital, candidateID: String?) throws -> LoadedRecital {
        var result = program
        result.researchMotion = nil
        guard let candidateID else { return result }
        guard let stage = program.stage,
              let candidate = program.availableResearchMotions.first(where: { $0.id == candidateID }),
              let root = stageConfigurationURL?.deletingLastPathComponent() else {
            throw RecitalCompleteMotionError.identity
        }
        let url = try candidate.motion.resolvedURL(relativeTo: root)
        let data = try limitedData(url, limit: RecitalResearchMotion.maximumFileBytes)
        guard RecitalStageResources.digest(data) == candidate.motion.sha256 else {
            throw RecitalArchiveError.hashMismatch(url.lastPathComponent)
        }
        let document = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: data)
        guard document.title == candidate.title else { throw RecitalCompleteMotionError.identity }
        var clip = try RecitalResearchMotion(document: document, stage: stage, program: program)
        if let file = candidate.touches {
            let path = try file.resolvedURL(relativeTo: root)
            let bytes = try limitedData(path, limit: 16 * 1_048_576)
            guard RecitalStageResources.digest(bytes) == file.sha256 else {
                throw RecitalArchiveError.hashMismatch(path.lastPathComponent)
            }
            let touches = try JSONDecoder().decode(RecitalTouchTrack.self, from: bytes)
            try touches.validate(candidate: candidate, clip: clip, keys: stage.geometry.keys)
            clip.touches = touches
        }
        result.researchMotion = clip
        return result
    }
}
#endif
