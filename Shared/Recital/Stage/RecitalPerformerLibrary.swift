import Foundation
import RealityKit
import RecitalAssets

struct RecitalPerformerLibrary: Sendable {
    struct Profile: Codable, Sendable {
        let version: Int
        let title: String
        let jointCount: Int?
        let license: String
        let seating: RecitalStageConfiguration.Performer.Seating?
        let seatFit: RecitalSeatFit?

        private enum CodingKeys: String, CodingKey { case version, title, jointCount, license, seating, seatFit }

        init(title: String) {
            version = 1
            self.title = title
            jointCount = nil
            license = "用户本地导入"
            seating = nil
            seatFit = nil
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            version = try values.decode(Int.self, forKey: .version)
            title = try values.decode(String.self, forKey: .title)
            jointCount = try values.decodeIfPresent(Int.self, forKey: .jointCount)
            license = try values.decode(String.self, forKey: .license)
            seating = try values.decodeIfPresent(RecitalStageConfiguration.Performer.Seating.self, forKey: .seating)
            seatFit = try? values.decodeIfPresent(RecitalSeatFit.self, forKey: .seatFit)
        }

        func validate() throws {
            guard version == 1, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.count <= 80, jointCount.map({ $0 >= 0 }) ?? true,
                  !license.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, license.count <= 1024 else {
                throw Failure.invalidProfile
            }
            try seating?.validate()
        }
    }

    struct Role: Identifiable, Sendable {
        let id: UUID
        let profile: Profile
        let directory: URL
        let modelName: String
        let digest: String
        let jointCount: Int
        var verified: RecitalPerformerPackage? = nil

        var performer: StaticRecitalPerformer {
            StaticRecitalPerformer(id: id.uuidString.lowercased(), title: profile.title,
                model: .init(file: modelName, sha256: digest), rootURL: directory,
                jointCount: jointCount, license: profile.license, seating: profile.seating, seatFit: profile.seatFit,
                verified: verified)
        }
    }

    enum Failure: LocalizedError {
        case invalidProfile, invalidModel, damagedLibrary

        var errorDescription: String? {
            switch self {
            case .invalidProfile: "人物文件夹需要有效的 performer.json 坐姿配置。"
            case .invalidModel: "请选择不超过 256 MiB 的 USD、USDA、USDC 或 USDZ 模型。配置目录内只能有一个同名 performer 模型。"
            case .damagedLibrary: "有已导入的人物无法读取。原文件已保留。"
            }
        }
    }

    private struct Receipt: Codable {
        let profile: Profile
        let modelName: String
        let digest: String
        let jointCount: Int
        var hasVerifiedBinding: Bool? = nil
    }

    private struct StagedImport: Sendable {
        let id: UUID
        let profile: Profile
        let directory: URL
        let modelName: String
        let digest: String
        let verified: RecitalPerformerPackage?
    }

    private static let modelLimit = 256 * 1_048_576
    private static let receiptName = "role.json"
    private let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "HappyPianist/Performers")) {
        self.directory = directory
    }

    @concurrent
    func load() async throws -> (roles: [Role], hasDamage: Bool) {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let contents = try files.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        var roles: [Role] = []
        var hasDamage = false
        for folder in contents {
            try Task.checkCancellation()
            guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
            do {
                let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { throw Failure.damagedLibrary }
                let receipt = folder.appending(path: Self.receiptName)
                guard files.fileExists(atPath: receipt.path) else { continue }
                let contents = try JSONDecoder().decode(Receipt.self, from: Self.readProfile(receipt))
                try contents.profile.validate()
                guard RecitalStageConfiguration.isDigest(contents.digest), contents.jointCount >= 0,
                      Self.modelNames.contains(contents.modelName) else { throw Failure.damagedLibrary }
                let verified = if contents.hasVerifiedBinding == true {
                    try RecitalPerformerPackage.validate(directory: folder, id: id.uuidString.lowercased())
                } else { nil as RecitalPerformerPackage? }
                guard verified?.performer.model.sha256 == nil || verified?.performer.model.sha256 == contents.digest else {
                    throw Failure.damagedLibrary
                }
                roles.append(Role(id: id, profile: contents.profile, directory: folder, modelName: contents.modelName,
                                  digest: contents.digest, jointCount: contents.jointCount, verified: verified))
            } catch {
                hasDamage = true
            }
        }
        return (roles.sorted { $0.profile.title.localizedStandardCompare($1.profile.title) == .orderedAscending }, hasDamage)
    }

    @MainActor
    func prepareImport(from source: URL, requiresBinding: Bool = false) async throws -> Role {
        let staged = try await copyImport(from: source, requiresBinding: requiresBinding)
        do {
            let jointCount: Int
            if let verified = staged.verified {
                jointCount = verified.performer.jointCount
            } else if let declared = staged.profile.jointCount {
                jointCount = declared
            } else {
                let entity = try await Entity(contentsOf: staged.directory.appending(path: staged.modelName))
                try Task.checkCancellation()
                let content = RecitalStaticStage.inspectPerformer(entity)
                guard content.modelCount > 0 else { throw Failure.invalidModel }
                jointCount = content.jointCount
            }
            return Role(id: staged.id, profile: staged.profile, directory: staged.directory,
                        modelName: staged.modelName, digest: staged.digest, jointCount: jointCount, verified: staged.verified)
        } catch {
            await discardUncommitted(id: staged.id)
            throw error
        }
    }

    private static let modelNames = RecitalStageConfiguration.staticPerformerModelExtensions.map { "performer." + $0 }

    @concurrent
    private func copyImport(from source: URL, requiresBinding: Bool) async throws -> StagedImport {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let files = FileManager.default
        let profile: Profile
        let model: URL
        let kind = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard kind.isSymbolicLink != true else { throw Failure.invalidModel }
        let bindingFiles = RecitalPerformerPackage.bindingFiles
        let verified = if requiresBinding || (kind.isDirectory == true && bindingFiles.prefix(2).contains(where: {
            files.fileExists(atPath: source.appending(path: $0).path)
        })) {
            try RecitalPerformerPackage.validate(directory: source)
        } else { nil as RecitalPerformerPackage? }
        if kind.isDirectory == true {
            do {
                profile = try JSONDecoder().decode(Profile.self, from: Self.readProfile(source.appending(path: "performer.json")))
            } catch {
                throw Failure.invalidProfile
            }
            try profile.validate()
            let models = Self.modelNames.map { source.appending(path: $0) }.filter { files.fileExists(atPath: $0.path) }
            guard models.count == 1, let selected = models.first else { throw Failure.invalidModel }
            model = selected
        } else {
            model = source
            profile = Profile(title: source.deletingPathExtension().lastPathComponent)
            try profile.validate()
        }
        let modelName = "performer." + model.pathExtension.lowercased()
        let metadata = try? model.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard Self.modelNames.contains(modelName), let metadata, metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let size = metadata.fileSize, size > 0, size <= Self.modelLimit else { throw Failure.invalidModel }

        let id = UUID()
        let folder = directory.appending(path: id.uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let copy = folder.appending(path: modelName)
            try files.copyItem(at: model, to: copy)
            let digest = try RecitalStageResources.fileDigest(copy, limit: Self.modelLimit)
            let copiedBinding: RecitalPerformerPackage?
            if let verified {
                let references = [verified.performer.rig, verified.performer.nativeImportContract, verified.performer.calibration].compactMap { $0 }
                for name in ["performer.json"] + references.map(\.file) {
                    try files.copyItem(at: source.appending(path: name), to: folder.appending(path: name))
                }
                let copied = try RecitalPerformerPackage.validate(directory: folder, id: id.uuidString.lowercased())
                guard copied.performer.model.sha256 == verified.performer.model.sha256,
                      copied.performer.nativeImportContract == verified.performer.nativeImportContract else { throw Failure.invalidModel }
                copiedBinding = copied
            } else {
                copiedBinding = nil
            }
            try Task.checkCancellation()
            let savedProfile = if copiedBinding != nil {
                try JSONDecoder().decode(Profile.self, from: Self.readProfile(folder.appending(path: "performer.json")))
            } else { profile }
            return StagedImport(id: id, profile: savedProfile, directory: folder, modelName: modelName, digest: digest,
                                verified: copiedBinding)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    @concurrent
    func commit(_ role: Role) async throws {
        try Task.checkCancellation()
        try JSONEncoder().encode(Receipt(profile: role.profile, modelName: role.modelName,
                                         digest: role.digest, jointCount: role.jointCount,
                                         hasVerifiedBinding: role.verified != nil))
            .write(to: role.directory.appending(path: Self.receiptName), options: [.atomic])
    }

    @concurrent
    func discardUncommitted(_ role: Role) async {
        await discardUncommitted(id: role.id)
    }

    @concurrent
    private func discardUncommitted(id: UUID) async {
        let files = FileManager.default
        let folder = directory.appending(path: id.uuidString)
        guard !files.fileExists(atPath: folder.appending(path: Self.receiptName).path) else { return }
        try? files.removeItem(at: folder)
    }

    private static func readProfile(_ url: URL) throws -> Data {
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let size = metadata.fileSize, (1...16_384).contains(size) else { throw Failure.invalidProfile }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: 16_385), bytes.count <= 16_384 else { throw Failure.invalidProfile }
        return bytes
    }
}
