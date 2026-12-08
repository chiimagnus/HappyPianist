import CryptoKit
import Foundation

public struct BundledSongLibraryProvider: BundledSongLibraryProviderProtocol {
    private static let seedSubdirectory = "SeedScores"
    private static let bundledImportedAt = Date(timeIntervalSince1970: 0)

    private let bundle: Bundle
    private let seedRootURLsOverride: [URL]?

    public init(bundle: Bundle = .main, seedRootURLs: [URL]? = nil) {
        self.bundle = bundle
        seedRootURLsOverride = seedRootURLs
    }

    public func bundledEntries() -> [SongLibraryEntry] {
        var seen = Set<String>()
        return resourceURLs(withExtension: "musicxml").compactMap { musicXMLURL in
            let relativePath = relativeResourcePath(for: musicXMLURL)
            guard seen.insert(relativePath).inserted else { return nil }
            let baseName = musicXMLURL.deletingPathExtension().lastPathComponent
            let audioURL = ["mp3", "wav", "m4a"].lazy.map {
                musicXMLURL.deletingPathExtension().appendingPathExtension($0)
            }.first { FileManager.default.fileExists(atPath: $0.path) }

            return SongLibraryEntry(
                id: DeterministicUUID.make(name: "bundled:\(relativePath)"),
                displayName: baseName,
                musicXMLFileName: relativePath,
                scoreFileVersionID: Self.scoreFileVersionID(
                    fileName: relativePath,
                    bundleIdentifier: bundle.bundleIdentifier,
                    shortVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                    buildVersion: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                ),
                importedAt: Self.bundledImportedAt,
                audioFileName: audioURL.map { relativeResourcePath(for: $0) },
                isBundled: true
            )
        }
    }

    public func musicXMLURL(fileName: String) -> URL? {
        resourceURL(relativePath: fileName, withExtension: "musicxml")
    }

    public func audioURL(fileName: String) -> URL? {
        resourceURL(
            relativePath: fileName,
            withExtension: URL(fileURLWithPath: fileName).pathExtension
        )
    }

    private func resourceURL(relativePath: String, withExtension fileExtension: String) -> URL? {
        resourceURLs(withExtension: fileExtension).first {
            relativeResourcePath(for: $0) == relativePath
        }
    }

    private func relativeResourcePath(for url: URL) -> String {
        let standardizedURL = url.standardizedFileURL
        for rootURL in seedRootURLs().sorted(by: { $0.path.count > $1.path.count }) {
            let standardizedRootURL = rootURL.standardizedFileURL
            let rootPath = standardizedRootURL.path.hasSuffix("/")
                ? standardizedRootURL.path
                : standardizedRootURL.path + "/"
            guard standardizedURL.path.hasPrefix(rootPath) else { continue }
            return String(standardizedURL.path.dropFirst(rootPath.count))
        }
        return standardizedURL.lastPathComponent
    }

    private func resourceURLs(withExtension fileExtension: String) -> [URL] {
        let normalizedExtension = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedExtension.isEmpty == false else { return [] }

        // Caller order is the library's priority order; keep each root's local ordering stable.
        var seen = Set<String>()
        return seedRootURLs().flatMap { root in
            Self.recursiveResourceURLs(in: root, withExtension: normalizedExtension)
                .sorted { relativeResourcePath(for: $0).localizedStandardCompare(relativeResourcePath(for: $1)) == .orderedAscending }
        }.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private func seedRootURLs() -> [URL] {
        if let seedRootURLsOverride {
            return seedRootURLsOverride
        }
        guard let resourceURL = bundle.resourceURL else { return [] }
        let seedDirectoryURL = resourceURL.appending(path: Self.seedSubdirectory, directoryHint: .isDirectory)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: seedDirectoryURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            return []
        }
        return [seedDirectoryURL]
    }

    static func recursiveResourceURLs(in rootURL: URL, withExtension fileExtension: String) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return enumerator.compactMap { element -> URL? in
            guard let url = element as? URL,
                  url.pathExtension.localizedCaseInsensitiveCompare(fileExtension) == .orderedSame,
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else {
                return nil
            }
            return url
        }
    }

    static func scoreFileVersionID(
        fileName: String,
        bundleIdentifier: String?,
        shortVersion: String?,
        buildVersion: String?
    ) -> UUID {
        let identity = bundleIdentifier ?? "<missing-bundle-identifier>"
        let version = shortVersion ?? "<missing-short-version>"
        let build = buildVersion ?? "<missing-build-version>"
        return DeterministicUUID.make(
            name: "bundled-version:\(identity)|\(version)|\(build)|\(fileName)"
        )
    }
}

enum DeterministicUUID {
    static func make(name: String) -> UUID {
        let digest = SHA256.hash(data: Data(name.utf8))
        let bytes = Array(digest)

        let b0 = bytes[0]
        let b1 = bytes[1]
        let b2 = bytes[2]
        let b3 = bytes[3]
        let b4 = bytes[4]
        let b5 = bytes[5]
        let b6 = (bytes[6] & 0x0F) | 0x50
        let b7 = bytes[7]
        let b8 = (bytes[8] & 0x3F) | 0x80
        let b9 = bytes[9]
        let b10 = bytes[10]
        let b11 = bytes[11]
        let b12 = bytes[12]
        let b13 = bytes[13]
        let b14 = bytes[14]
        let b15 = bytes[15]

        return UUID(uuid: (b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15))
    }
}
