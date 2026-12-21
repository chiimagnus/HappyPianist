import CryptoKit
import Foundation
import RecitalAssets

/// Selects and verifies the same authored assets as the native host.
/// This is provenance for reference planning, not anatomical or motion acceptance.
struct StageSelection {
    let configuration: RecitalStageConfiguration
    let keyboardURL: URL
    private let configurationURL: URL
    private let configurationBytes: Data
    private let rootURL: URL

    static func archive(options: [String: String]) throws -> Self? {
        if options["--stage-configuration"] != nil { return try load(options: options) }
        return try load(options: [
            "--stage-configuration": exportRepositoryRoot.appendingPathComponent("Resources/Performer/LinQiu/stage.json").path,
            "--stage-asset-root": exportRepositoryRoot.path,
        ])
    }

    static func load(options: [String: String]) throws -> Self? {
        guard let path = options["--stage-configuration"] else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let bytes = try Data(contentsOf: url)
        let configuration = try JSONDecoder().decode(RecitalStageConfiguration.self, from: bytes)
        try configuration.validate(allowResearchMotions: true)
        let root = URL(fileURLWithPath: options["--stage-asset-root"]
            ?? FileManager.default.currentDirectoryPath).standardizedFileURL.resolvingSymlinksInPath()
        let value = try Self(configuration: configuration,
            keyboardURL: configuration.piano.geometry.resolvedURL(relativeTo: root),
            configurationURL: url, configurationBytes: bytes, rootURL: root)
        try value.verifyUnchanged()
        return value
    }

    func verifyUnchanged() throws {
        guard try Data(contentsOf: configurationURL) == configurationBytes else {
            throw PerformancePreparation.failure("Stage configuration changed during preparation")
        }
        for reference in configuration.files {
            let url = try reference.resolvedURL(relativeTo: rootURL)
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hash = SHA256()
            while let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty {
                try Task.checkCancellation()
                hash.update(data: bytes)
            }
            let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == reference.sha256 else {
                throw PerformancePreparation.failure("Stage resource identity differs: \(reference.file)")
            }
        }
    }

    func printReceipt() {
        print("Stage configuration: \(configuration.id); physicalIdentity: \(configuration.physicalIdentity)")
        print("Reference discrete planning only; this selection does not verify character reachability or motion.")
    }
}
