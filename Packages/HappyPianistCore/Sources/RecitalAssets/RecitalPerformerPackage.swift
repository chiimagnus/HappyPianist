import CryptoKit
import Foundation

public struct RecitalPerformerPackage: Sendable {
    public struct Issue: Codable, LocalizedError, Sendable {
        public let file: String
        public let problem: String
        public var errorDescription: String? { "\(file)：\(problem)" }
    }

    private struct Profile: Decodable {
        let version: Int
        let title: String
        let license: String
        let jointCount: Int?
        let seating: RecitalStageConfiguration.Performer.Seating
    }

    public struct Rig: Codable, Sendable {
        public struct Chain: Codable, Sendable {
            public let arm: [String]
            public let digits: [[String]]
        }

        public struct Geometry: Codable, Sendable {
            public let bridges: [String: String]
            /// Load-bearing hand skin when visual materials also bind to the wrist.
            public let contactModelIDs: Set<String>?
        }
        public let geometry: Geometry?
        public let version: Int
        public let modelSHA256: String
        public let left: Chain
        public let right: Chain

        public func validate(modelSHA256: String, joints: Set<String>? = nil) throws {
            guard version == 1, self.modelSHA256 == modelSHA256 else {
                throw Issue(file: "rig.json", problem: "version 或 modelSHA256 与当前 USDZ 不一致。")
            }
            var used = Set<String>()
            for (side, chain) in [("left", left), ("right", right)] {
                guard chain.arm.count == 3, chain.digits.count == 5 else {
                    throw Issue(file: "rig.json", problem: "\(side) 需要上臂、前臂、腕和五条手指链。")
                }
                for (index, digit) in chain.digits.enumerated() where digit.count < 3 {
                    throw Issue(file: "rig.json", problem: "\(side).digits[\(index)] 至少需要三个关节。")
                }
                for joint in chain.arm + chain.digits.flatMap({ $0 }) {
                    guard !joint.isEmpty, used.insert(joint).inserted, joints?.contains(joint) != false else {
                        throw Issue(file: "rig.json", problem: "\(side) 的关节「\(joint)」为空、重复或不在绑定骨架中。")
                    }
                }
            }
        }
    }

    private struct Contract: Decodable {
        struct Joint: Decodable { let name: String }
        struct NativeModel: Decodable { let jointPaths: [String] }
        let version: Int
        let performerSHA256: String
        let performerSourceSha256: String
        let rigSourceSha256: String
        let pianoSHA256: String
        let geometrySHA256: String
        let units: String
        let upAxis: String
        let pianistDirection: String
        let sourceJoints: [Joint]
        let models: [NativeModel]
    }

    public static let bindingFiles = ["rig.json", "native-import-contract.json", "calibration.json"]
    public let performer: RecitalStageConfiguration.Performer
    public let pianoSHA256: String
    public let geometrySHA256: String

    public static func validate(directory: URL, id: String = "imported") throws -> Self {
        func read<Model: Decodable>(_ name: String, as type: Model.Type) throws -> (Model, RecitalStageConfiguration.File) {
            let file = try checkedFile(name, directory: directory, limit: 1_048_576)
            do { return (try JSONDecoder().decode(type, from: file.bytes), file.reference) }
            catch { throw Issue(file: name, problem: "JSON 字段或类型不符：\(error)") }
        }

        let (profile, _) = try read("performer.json", as: Profile.self)
        guard profile.version == 1, !profile.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              profile.title.count <= 80, !profile.license.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              profile.license.count <= 1024 else {
            throw Issue(file: "performer.json", problem: "需要 version: 1、名称及许可来源。")
        }
        do { try profile.seating.validate() }
        catch { throw Issue(file: "performer.json", problem: "琴凳前后位置须在 ±250 mm 内，座高须在 350–600 mm。") }
        let model = try modelReference(in: directory)
        let (rig, rigFile) = try read("rig.json", as: Rig.self)
        try rig.validate(modelSHA256: model.sha256)
        let (contract, contractFile) = try read("native-import-contract.json", as: Contract.self)
        guard contract.version == 3, contract.performerSHA256 == model.sha256, contract.rigSourceSha256 == rigFile.sha256,
              contract.units == "metres", contract.upAxis == "Y", contract.pianistDirection == "+Z",
              [contract.performerSourceSha256, contract.pianoSHA256, contract.geometrySHA256]
                .allSatisfy(RecitalStageConfiguration.isDigest) else {
            throw Issue(file: "native-import-contract.json", problem: "版本、舞台坐标或模型/骨架文件身份不符，需从最终 USDZ 重新生成绑定证明。")
        }
        let joints = Set(contract.sourceJoints.map(\.name))
        guard !joints.isEmpty, joints.count == contract.sourceJoints.count,
              profile.jointCount.map({ $0 == joints.count }) ?? true else {
            throw Issue(file: "native-import-contract.json", problem: "关节为空、名称重复，或数量与 performer.json 不符。")
        }
        let mappedModels = contract.models.filter { Set($0.jointPaths).count == joints.count }
        guard mappedModels.count == 1, let nativePaths = mappedModels.first?.jointPaths,
              nativePaths.count == joints.count,
              Set(nativePaths.compactMap { $0.split(separator: "/").last.map(String.init) }) == joints else {
            throw Issue(file: "native-import-contract.json", problem: "已捕获的人物须有唯一一套完整的原生骨架路径。")
        }
        try rig.validate(modelSHA256: model.sha256, joints: Set(nativePaths))
        let calibration = if FileManager.default.fileExists(atPath: directory.appending(path: "calibration.json").path) {
            try checkedFile("calibration.json", directory: directory, limit: 1_048_576).reference
        } else { nil as RecitalStageConfiguration.File? }
        return .init(performer: .init(id: id, title: profile.title, model: model,
            sourceSHA256: contract.performerSourceSha256, rig: rigFile, calibration: calibration,
            nativeImportContract: contractFile, binding: .verifiedNativeBinding, jointCount: joints.count,
            license: profile.license, seating: profile.seating), pianoSHA256: contract.pianoSHA256,
            geometrySHA256: contract.geometrySHA256)
    }

    private static func checkedFile(_ name: String, directory: URL, limit: Int) throws
        -> (bytes: Data, reference: RecitalStageConfiguration.File) {
        let (url, size) = try checkedURL(name, directory: directory, limit: limit)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: limit + 1), bytes.count == size else {
            throw Issue(file: name, problem: "文件读取不完整，或在校验期间发生变化。")
        }
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return (bytes, .init(file: name, sha256: digest))
    }

    private static func checkedURL(_ name: String, directory: URL, limit: Int) throws -> (URL, Int) {
        let url = directory.appending(path: name)
        guard let metadata = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let size = metadata.fileSize, (1...limit).contains(size) else {
            throw Issue(file: name, problem: "需要一个非空的本地普通文件，大小不得超过 \(limit) 字节。")
        }
        return (url, size)
    }

    private static func modelReference(in directory: URL) throws -> RecitalStageConfiguration.File {
        let name = "performer.usdz"
        let (url, size) = try checkedURL(name, directory: directory, limit: 256 * 1_048_576)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        var count = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            count += chunk.count
            guard count <= size else { break }
            digest.update(data: chunk)
        }
        guard count == size else {
            throw Issue(file: name, problem: "文件读取不完整，或在校验期间发生变化。")
        }
        return .init(file: name, sha256: digest.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
