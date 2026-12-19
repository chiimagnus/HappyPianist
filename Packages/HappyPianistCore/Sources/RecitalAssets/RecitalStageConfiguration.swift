import Foundation

/// Authored asset selection shared by the native host and offline performance export.
/// All paths are relative to an explicitly supplied resource root, not to the score archive.
public struct RecitalStageConfiguration: Codable, Equatable, Sendable {
    public static let staticPerformerModelExtensions = ["usd", "usda", "usdc", "usdz"]

    public enum Scope: String, Codable, Sendable { case distribution, localResearch }
    public enum Binding: String, Codable, Sendable { case staticPreview, verifiedNativeBinding }

    public struct File: Codable, Equatable, Sendable {
        public let file: String
        public let sha256: String

        public init(file: String, sha256: String) {
            self.file = file
            self.sha256 = sha256
        }

        public func resolvedURL(relativeTo root: URL) throws -> URL {
            try validate()
            let resolvedRoot = root.standardizedFileURL.resolvingSymlinksInPath()
            let result = resolvedRoot.appendingPathComponent(file).standardizedFileURL.resolvingSymlinksInPath()
            guard result.path.hasPrefix(resolvedRoot.path + "/") else { throw Failure.path }
            return result
        }

        public func validate() throws {
            let parts = file.split(separator: "/", omittingEmptySubsequences: false)
            guard !file.isEmpty, !file.hasPrefix("/"), !file.contains("\\"), !file.contains(":"),
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw Failure.path }
            guard RecitalStageConfiguration.isDigest(sha256) else { throw Failure.identity }
        }
    }

    public struct Performer: Codable, Equatable, Sendable {
        public struct Seating: Codable, Equatable, Sendable {
            public let depthOffsetMM: Int
            public let seatHeightMM: Int

            public func validate() throws {
                guard (-250...250).contains(depthOffsetMM), (350...600).contains(seatHeightMM) else {
                    throw Failure.bench
                }
            }
        }

        public let id: String
        public let title: String
        public let model: File
        public let sourceSHA256: String
        public let rig: File?
        public let calibration: File?
        public let nativeImportContract: File?
        public let binding: Binding
        public let jointCount: Int
        public let license: String
        public let seating: Seating?
    }

    public struct Piano: Codable, Equatable, Sendable {
        public let id: String
        public let model: File
        public let sourceSHA256: String
        public let geometry: File
        public let license: String
    }

    public struct Presentation: Codable, Equatable, Sendable {
        public let scale: Float
        public let yawRadians: Float

        public init(scale: Float = 1, yawRadians: Float = 0) {
            self.scale = scale
            self.yawRadians = yawRadians
        }
    }

    public enum Failure: LocalizedError, Equatable {
        case format, path, identity, presentation, bench, binding, researchAsset

        public var errorDescription: String? {
            switch self {
            case .format: "演出资产配置无效。"
            case .path: "演出配置的资源路径无效。"
            case .identity: "演出配置的模型或标定身份无效。"
            case .presentation: "演出舞台比例或朝向无效。"
            case .bench: "琴凳的前后位置或座高无效。"
            case .binding: "演奏者的标定或原生绑定合同不完整。"
            case .researchAsset: "正式构建不能加载本地研究资产。"
            }
        }
    }

    public let version: Int
    public let id: String
    public let scope: Scope
    public let performer: Performer
    public let piano: Piano
    public let presentation: Presentation
    /// Packaged by the Debug stage installer from the per-candidate registry.
    public struct ResearchMotion: Codable, Equatable, Identifiable, Sendable {
        public struct Identities: Codable, Equatable, Sendable {
            public let score: String
            public let plan: String
            public let performance: String
            public let physicalConfiguration: String

            public init(score: String, plan: String, performance: String, physicalConfiguration: String) {
                self.score = score
                self.plan = plan
                self.performance = performance
                self.physicalConfiguration = physicalConfiguration
            }

            public func matches(score: String, plan: String, performance: String) -> Bool {
                self.score == score && self.plan == plan && self.performance == performance
            }
        }
        public let id: String
        public let title: String
        public let identities: Identities
        public let motion: File
        public let touches: File?

        public func matches(score: String, plan: String, performance: String) -> Bool {
            identities.matches(score: score, plan: plan, performance: performance)
        }
    }

    public let researchMotions: [ResearchMotion]?

    /// Asset and bench changes invalidate motion; display scale and yaw do not.
    public var physicalIdentity: String {
        let assets = [performer.model.sha256, performer.sourceSHA256,
                      performer.rig?.sha256 ?? "", performer.calibration?.sha256 ?? "",
                      performer.nativeImportContract?.sha256 ?? "", piano.model.sha256,
                      piano.sourceSHA256, piano.geometry.sha256].joined(separator: ":")
        guard let bench = performer.seating else { return assets }
        return assets + ":bench-v1:\(bench.depthOffsetMM):\(bench.seatHeightMM)"
    }

    public var files: [File] {
        [performer.model, performer.rig, performer.calibration, performer.nativeImportContract,
         piano.model, piano.geometry].compactMap { $0 } + (researchMotions ?? []).flatMap { candidate in
             [candidate.motion, candidate.touches].compactMap { $0 }
         }
    }

    public func replacingWithStaticPerformer(id: String, title: String, model: File,
        jointCount: Int, license: String, seating: Performer.Seating?) throws -> Self {
        let performer = Performer(id: id, title: title, model: model, sourceSHA256: model.sha256,
            rig: nil, calibration: nil, nativeImportContract: nil, binding: .staticPreview,
            jointCount: jointCount, license: license, seating: seating)
        return try replacingPerformer(performer)
    }

    public func replacingPerformer(_ performer: Performer) throws -> Self {
        let stage = Self(version: version, id: performer.id, scope: scope, performer: performer,
            piano: piano, presentation: presentation, researchMotions: nil)
        try stage.validate(allowResearch: true)
        return stage
    }

    public func validate(allowResearch: Bool) throws {
        guard version == 1, !id.isEmpty, !performer.id.isEmpty, !performer.title.isEmpty,
              !piano.id.isEmpty, !performer.license.isEmpty, !piano.license.isEmpty,
              performer.jointCount >= 0 else { throw Failure.format }
        guard allowResearch || scope == .distribution else { throw Failure.researchAsset }
        try performer.seating?.validate()
        let motions = researchMotions ?? []
        guard motions.isEmpty || (allowResearch && scope == .localResearch && performer.binding == .verifiedNativeBinding) else {
            throw Failure.researchAsset
        }
        guard Set(motions.map(\.id)).count == motions.count,
              motions.allSatisfy({ candidate in
                  !candidate.id.isEmpty && !candidate.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && candidate.id.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) || $0 == 45 }
                  && candidate.identities.physicalConfiguration == physicalIdentity
                  && [candidate.identities.score, candidate.identities.plan, candidate.identities.performance].allSatisfy(Self.isDigest)
              }) else { throw Failure.identity }
        guard Self.isDigest(performer.sourceSHA256), Self.isDigest(piano.sourceSHA256) else { throw Failure.identity }
        for file in files { try file.validate() }
        let modelExtension = (performer.model.file as NSString).pathExtension.lowercased()
        let supportedModel = performer.binding == .staticPreview
            ? Self.staticPerformerModelExtensions.contains(modelExtension)
            : modelExtension == "usdz"
        guard supportedModel, piano.model.file.hasSuffix(".usdz") else { throw Failure.format }
        guard presentation.scale.isFinite, presentation.scale > 0, presentation.scale <= 1,
              presentation.yawRadians.isFinite, abs(presentation.yawRadians) <= .pi else { throw Failure.presentation }
        switch performer.binding {
        case .verifiedNativeBinding:
            guard performer.jointCount > 0, performer.rig != nil, performer.nativeImportContract != nil else {
                throw Failure.binding
            }
        case .staticPreview:
            guard performer.nativeImportContract == nil else { throw Failure.binding }
        }
    }

    public static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
