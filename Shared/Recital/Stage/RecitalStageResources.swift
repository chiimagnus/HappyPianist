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
    let geometry: PianoGeometry
    let assets: RecitalSpatialAssets?
    let nativeImportContract: RecitalNativeImportContract?
    var rigURL: URL? = nil
    var isImportedPerformer = false
    var seatFit: RecitalSeatFit? = nil
}

struct StaticRecitalPerformer: Sendable {
    let id: String
    let title: String
    let model: RecitalStageConfiguration.File
    let rootURL: URL
    let jointCount: Int
    let license: String
    let seating: RecitalStageConfiguration.Performer.Seating?
    let seatFit: RecitalSeatFit?
    var verified: RecitalPerformerPackage? = nil

    func installed(on stage: LoadedRecitalStage) throws -> LoadedRecitalStage {
        let performerURL = try RecitalStageResources.validated(model, root: rootURL, limit: 256 * 1_048_576)
        let configuration: RecitalStageConfiguration
        if let verified {
            guard verified.pianoSHA256 == stage.configuration.piano.model.sha256,
                  verified.geometrySHA256 == stage.configuration.piano.geometry.sha256,
                  verified.performer.model == model else { throw RecitalArchiveError.inconsistentSpatialAssets }
            configuration = try stage.configuration.replacingPerformer(verified.performer)
        } else {
            configuration = try stage.configuration.replacingWithStaticPerformer(
                id: id, title: title, model: model, jointCount: jointCount, license: license, seating: seating)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let binding = try RecitalStageResources.binding(configuration: configuration, performerRoot: rootURL)
        return LoadedRecitalStage(configuration: configuration,
            configurationSHA256: RecitalStageResources.digest(try encoder.encode(configuration)),
            performerURL: performerURL, pianoURL: stage.pianoURL, geometryURL: stage.geometryURL,
            geometry: stage.geometry, assets: binding.assets, nativeImportContract: binding.contract,
            rigURL: binding.rigURL, isImportedPerformer: true, seatFit: seatFit)
    }
}

enum RecitalStageResources {
    static var bundledConfigurationURL: URL? {
        Bundle.main.resourceURL?.appending(path: "R1Stage.bundle/configuration.json")
    }

    static var allowsResearch: Bool {
        #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
        true
        #else
        false
        #endif
    }

    @concurrent
    static func bundled() async throws -> LoadedRecitalStage {
        guard let url = bundledConfigurationURL else { throw RecitalArchiveError.inconsistentSpatialAssets }
        return try resolve(configurationURL: url, allowResearch: allowsResearch)
    }

    static func configuration(at url: URL, allowResearch: Bool) throws -> (RecitalStageConfiguration, Data) {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= 1_048_576 else {
            throw RecitalArchiveError.fileTooLarge
        }
        let bytes = try Data(contentsOf: url)
        let value = try JSONDecoder().decode(RecitalStageConfiguration.self, from: bytes)
        try value.validate(allowResearch: allowResearch)
        return (value, bytes)
    }

    struct Piano: Sendable {
        let modelURL: URL
        let geometryURL: URL
        let geometry: PianoGeometry
    }

    private static func resolvePiano(configuration: RecitalStageConfiguration, root: URL) throws -> Piano {
        let piano = try validated(configuration.piano.model, root: root, limit: 256 * 1_048_576)
        let geometryURL = try validated(configuration.piano.geometry, root: root, limit: 1_048_576)
        let geometry = try JSONDecoder().decode(PianoGeometry.self, from: Data(contentsOf: geometryURL))
        do {
            try geometry.validate()
        } catch PianoGeometry.Failure.invalid {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        return Piano(modelURL: piano, geometryURL: geometryURL, geometry: geometry)
    }

    static func resolve(configurationURL: URL, allowResearch: Bool) throws -> LoadedRecitalStage {
        try Task.checkCancellation()
        let (configuration, bytes) = try configuration(at: configurationURL, allowResearch: allowResearch)
        let root = configurationURL.deletingLastPathComponent()
        let performer = try validated(configuration.performer.model, root: root, limit: 256 * 1_048_576)
        let piano = try resolvePiano(configuration: configuration, root: root)
        let native = try binding(configuration: configuration, performerRoot: root)
        try Task.checkCancellation()
        return LoadedRecitalStage(configuration: configuration, configurationSHA256: digest(bytes),
            performerURL: performer, pianoURL: piano.modelURL, geometryURL: piano.geometryURL, geometry: piano.geometry,
            assets: native.assets, nativeImportContract: native.contract, rigURL: native.rigURL)
    }

    static func binding(configuration: RecitalStageConfiguration, performerRoot root: URL) throws
        -> (assets: RecitalSpatialAssets?, contract: RecitalNativeImportContract?, rigURL: URL?) {
        let rigURL = try configuration.performer.rig.map { try validated($0, root: root, limit: 1_048_576) }
        if let calibration = configuration.performer.calibration { _ = try validated(calibration, root: root, limit: 1_048_576) }
        let nativeImportContract: RecitalNativeImportContract?
        let assets: RecitalSpatialAssets?
        if let reference = configuration.performer.nativeImportContract {
            let url = try validated(reference, root: root, limit: 1_048_576)
            let contract = try RecitalNativeImportContract.verified(data: Data(contentsOf: url), expectedSHA256: reference.sha256)
            guard let rig = configuration.performer.rig,
                  contract.sourceJoints.count == configuration.performer.jointCount else {
                throw RecitalStageConfiguration.Failure.binding
            }
            let selectedAssets = RecitalSpatialAssets(version: 3, units: "metres", upAxis: "Y", pianistDirection: "+Z",
                performer: .init(file: configuration.performer.model.file, sha256: configuration.performer.model.sha256),
                piano: .init(file: configuration.piano.model.file, sha256: configuration.piano.model.sha256),
                geometry: .init(file: configuration.piano.geometry.file, sha256: configuration.piano.geometry.sha256),
                performerSourceSha256: configuration.performer.sourceSHA256, rigSourceSha256: rig.sha256,
                meshes: contract.sourceMeshes, pianoSourceSha256: configuration.piano.sourceSHA256,
                joints: contract.sourceJoints)
            try selectedAssets.validate(keyboardHash: configuration.piano.geometry.sha256)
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
        let bundled = try RecitalStageResources.resolve(configurationURL: stageConfigurationURL,
                                                     allowResearch: RecitalStageResources.allowsResearch)
        let stage = try performerOverride?.installed(on: bundled) ?? bundled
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
