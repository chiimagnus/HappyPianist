import CryptoKit
import Foundation
import RecitalAssets

/// The selected, immutable inputs. Runtime entities remain owned by their view/runtime.
struct LoadedRecitalStage: Sendable {
    let configuration: RecitalStageConfiguration
    let configurationSHA256: String
    let performerURL: URL
    let pianoURL: URL
    let geometryURL: URL
    let geometryBytes: Data
    let geometry: PianoGeometry
    let assets: RecitalSpatialAssets?
    let nativeImportContract: RecitalNativeImportContract?
    var rigURL: URL? = nil
    var sustainFoot: RecitalSustainFoot? = nil
}

enum RecitalStageResources {
    static var bundledConfigurationURL: URL? {
        Bundle.main.resourceURL?.appending(path: "R1Stage.bundle/configuration.json")
    }

    static func isBundledConfiguration(_ url: URL) -> Bool {
        guard let bundled = bundledConfigurationURL else { return false }
        let directory = bundled.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        return url.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(directory.path + "/")
    }

    @concurrent
    static func bundled() async throws -> LoadedRecitalStage {
        guard let url = bundledConfigurationURL else { throw RecitalArchiveError.inconsistentSpatialAssets }
        return try resolve(configurationURL: url, allowResearchMotions: false)
    }

    static func configuration(at url: URL, allowResearchMotions: Bool) throws -> (RecitalStageConfiguration, Data) {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= 1_048_576 else {
            throw RecitalArchiveError.fileTooLarge
        }
        let bytes = try Data(contentsOf: url)
        let value = try JSONDecoder().decode(RecitalStageConfiguration.self, from: bytes)
        try value.validate(allowResearchMotions: allowResearchMotions)
        #if !os(macOS)
        guard value.presentation.skeletonJoints == nil else { throw RecitalStageConfiguration.Failure.presentation }
        #endif
        return (value, bytes)
    }

    struct Piano: Sendable {
        let modelURL: URL
        let geometryURL: URL
        let geometryBytes: Data
        let geometry: PianoGeometry
    }

    private static func resolvePiano(configuration: RecitalStageConfiguration, root: URL) throws -> Piano {
        let piano = try validated(configuration.piano.model, root: root, limit: 256 * 1_048_576)
        let geometryReference = configuration.piano.geometry
        let geometryURL = try geometryReference.resolvedURL(relativeTo: root)
        let attributes = try geometryURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attributes.isRegularFile == true, let size = attributes.fileSize, size > 0 else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let limit = 1_048_576
        guard size <= limit else { throw RecitalArchiveError.fileTooLarge }
        let handle = try FileHandle(forReadingFrom: geometryURL)
        defer { try? handle.close() }
        let geometryBytes = try handle.read(upToCount: limit + 1) ?? Data()
        guard geometryBytes.count <= limit else { throw RecitalArchiveError.fileTooLarge }
        guard digest(geometryBytes) == geometryReference.sha256 else {
            throw RecitalArchiveError.hashMismatch(geometryURL.lastPathComponent)
        }
        let geometry = try JSONDecoder().decode(PianoGeometry.self, from: geometryBytes)
        do {
            try geometry.validate()
        } catch PianoGeometry.Failure.invalid {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        return Piano(modelURL: piano, geometryURL: geometryURL, geometryBytes: geometryBytes, geometry: geometry)
    }

    static func resolve(configurationURL: URL, allowResearchMotions: Bool) throws -> LoadedRecitalStage {
        try Task.checkCancellation()
        let (configuration, bytes) = try configuration(at: configurationURL, allowResearchMotions: allowResearchMotions)
        let root = configurationURL.deletingLastPathComponent()
        let performer = try validated(configuration.performer.model, root: root, limit: 256 * 1_048_576)
        let piano = try resolvePiano(configuration: configuration, root: root)
        let native = try binding(configuration: configuration, performerRoot: root)
        struct Calibration: Decodable { let sustainFoot: RecitalSustainFoot? }
        let calibration = try configuration.performer.calibration.map {
            let url = try validated($0, root: root, limit: 1_048_576)
            return try JSONDecoder().decode(Calibration.self, from: Data(contentsOf: url))
        }
        if let assets = native.assets {
            guard native.rigURL != nil || calibration?.sustainFoot != nil else {
                throw RecitalStageConfiguration.Failure.binding
            }
            if let sustain = calibration?.sustainFoot {
                let (_, paths) = try assets.validate(keyboardHash: configuration.piano.geometry.sha256)
                _ = try sustain.bind(paths: paths)
            }
        }
        try Task.checkCancellation()
        return LoadedRecitalStage(configuration: configuration, configurationSHA256: digest(bytes),
            performerURL: performer, pianoURL: piano.modelURL, geometryURL: piano.geometryURL,
            geometryBytes: piano.geometryBytes, geometry: piano.geometry,
            assets: native.assets, nativeImportContract: native.contract, rigURL: native.rigURL,
            sustainFoot: calibration?.sustainFoot)
    }

    static func binding(configuration: RecitalStageConfiguration, performerRoot root: URL) throws
        -> (assets: RecitalSpatialAssets?, contract: RecitalNativeImportContract?, rigURL: URL?) {
        let rigURL = try configuration.performer.rig.map { try validated($0, root: root, limit: 1_048_576) }
        let nativeImportContract: RecitalNativeImportContract?
        let assets: RecitalSpatialAssets?
        if let reference = configuration.performer.nativeImportContract {
            let url = try validated(reference, root: root, limit: 1_048_576)
            let contract = try RecitalNativeImportContract.verified(data: Data(contentsOf: url), expectedSHA256: reference.sha256)
            guard contract.sourceJoints.count == configuration.performer.jointCount else {
                throw RecitalStageConfiguration.Failure.binding
            }
            let selectedAssets = RecitalSpatialAssets(version: 3, units: "metres", upAxis: "Y", pianistDirection: "+Z",
                performer: .init(file: configuration.performer.model.file, sha256: configuration.performer.model.sha256),
                piano: .init(file: configuration.piano.model.file, sha256: configuration.piano.model.sha256),
                geometry: .init(file: configuration.piano.geometry.file, sha256: configuration.piano.geometry.sha256),
                performerSourceSha256: configuration.performer.sourceSHA256,
                rigSourceSha256: configuration.performer.rig?.sha256,
                meshes: contract.sourceMeshes, pianoSourceSha256: configuration.piano.sourceSHA256,
                joints: contract.sourceJoints)
            try contract.validate(assets: selectedAssets)
            nativeImportContract = contract
            assets = selectedAssets
        } else {
            nativeImportContract = nil
            assets = nil
        }
        return (assets, nativeImportContract, rigURL)
    }

    static func validated(_ file: RecitalStageConfiguration.File, root: URL, limit: Int) throws -> URL {
        let url = try file.resolvedURL(relativeTo: root)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        guard size <= limit else { throw RecitalArchiveError.fileTooLarge }
        guard try fileDigest(url, limit: limit) == file.sha256 else {
            throw RecitalArchiveError.hashMismatch(url.lastPathComponent)
        }
        return url
    }

    static func fileDigest(_ url: URL, limit: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var size = 0
        while let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty {
            try Task.checkCancellation()
            size += bytes.count
            guard size <= limit else { throw RecitalArchiveError.fileTooLarge }
            hash.update(data: bytes)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

extension RecitalArchiveLoader {
    func loadStage(revalidating: Bool = false) throws -> LoadedRecitalStage {
        guard let stageConfigurationURL else { throw RecitalArchiveError.inconsistentSpatialAssets }
        if let loadedStage, !revalidating { return loadedStage }
        let stage = try RecitalStageResources.resolve(configurationURL: stageConfigurationURL,
            allowResearchMotions: !RecitalStageResources.isBundledConfiguration(stageConfigurationURL))
        if revalidating {
            guard loadedStage.map({ $0.configurationSHA256 == stage.configurationSHA256 }) ?? true else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            return stage
        }
        loadedStage = stage
        return stage
    }
}
