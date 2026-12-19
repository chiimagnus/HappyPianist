import Foundation
import ScorePerformance

/// The plan string binds the exact UTF-8 that existing reviewed motions name.
enum RecitalPerformanceFile {
    private static let maximumBytes = 64 * 1_048_576

    private struct Header: Encodable {
        let version: Int
        let title: String
        let planJSON: String
        let damperInterpretation: PianoDamperInterpretation?
    }

    private struct ResearchMotionIdentity: Decodable {
        struct Identities: Decodable {
            let score: String
            let plan: String
            let physicalConfiguration: String
        }
        let version: Int
        let kind: String
        let identities: Identities
    }

    static func readMotion(at url: URL, score: String, plan: String,
                           physicalConfiguration: String) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: maximumBytes + 1), bytes.count <= maximumBytes else {
            throw PerformancePreparation.failure("The research motion is missing or exceeds the recital file limit")
        }
        let document = try JSONDecoder().decode(ResearchMotionIdentity.self, from: bytes)
        guard document.version == 2, document.kind == "research-local-trs/v2",
              document.identities.score == score, document.identities.plan == plan,
              document.identities.physicalConfiguration == physicalConfiguration else {
            throw PerformancePreparation.failure("Motion does not match the exact version 2 score, plan and selected stage")
        }
        return bytes
    }

    static func encode(title: String, plan: Data, motion: Data?,
                       damperInterpretation: PianoDamperInterpretation?, using encoder: JSONEncoder) throws -> Data {
        guard let planJSON = String(data: plan, encoding: .utf8) else {
            throw PerformancePreparation.failure("The native plan is not UTF-8")
        }
        let header = try encoder.encode(Header(version: damperInterpretation == nil ? 1 : 2,
            title: title, planJSON: planJSON, damperInterpretation: damperInterpretation))
        var result = header
        if let motion {
            // It is an already parsed JSON object. Embedding the original bytes
            // avoids a second encoding of the reviewed timestamps and rotations.
            result.removeLast()
            result.append(Data(",\n  \"motion\" : ".utf8))
            result.append(motion)
            result.append(Data("\n}".utf8))
        }
        guard result.count <= maximumBytes else {
            throw PerformancePreparation.failure("The recital performance file exceeds 64 MiB")
        }
        return result
    }
}
