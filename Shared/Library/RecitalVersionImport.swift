import Foundation
import ScorePreparation

/// The score is its own file. This envelope carries the exact native plan bytes
/// and, if present, the motion bound to those bytes and the actual piano and rig.
struct RecitalPerformanceFile: Decodable, Sendable {
    static let fileExtension = "hpperformance"
    static let maximumBytes = 96 * 1_048_576
    let version: Int
    let title: String
    let planJSON: String
    let motion: RecitalResearchMotion.Document?

    struct Header: Decodable {
        let version: Int
        let title: String
    }

    static func checkedTitle(_ title: String, version: Int) throws -> String {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard version == 1, !text.isEmpty, text.utf8.count <= 500 else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        return text
    }
}

extension RecitalArchiveLoader {
    private static let performancesFolder = "RecitalPerformances"

    nonisolated func scoreDigest(_ url: URL) throws -> String {
        try RecitalStageResources.digest(limitedData(url, limit: 64 * 1_048_576))
    }

    @concurrent
    nonisolated func libraryChoices(for scoreURL: URL, songID: UUID, title: String) async throws -> [RecitalCatalog.Entry] {
        try Task.checkCancellation()
        let scoreHash = try scoreDigest(scoreURL)
        let base = sourceChoice(for: scoreURL, songID: songID, title: title, scoreHash: scoreHash)
        guard let localRootURL else { return [base] }
        let relative = Self.performancePath(songID: songID, scoreHash: scoreHash)
        let directory = try Self.containedURL(relative, relativeTo: localRootURL, root: localRootURL)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [base] }
        let files = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
        let imported = try files.compactMap { file -> RecitalCatalog.Entry? in
            try Task.checkCancellation()
            return performanceChoice(at: file, relativeDirectory: relative, for: base)
        }.sorted { a, b in
            switch a.title.localizedStandardCompare(b.title) {
            case .orderedAscending: true
            case .orderedSame: a.id < b.id
            case .orderedDescending: false
            }
        }
        return [base] + imported
    }

    /// Look up one version; restoring also requires the saved score identity.
    @concurrent
    nonisolated func preferredLibraryChoice(for scoreURL: URL, songID: UUID, title: String,
                                            previousScoreHash: String? = nil, archiveID: String?) async throws
        -> (base: RecitalCatalog.Entry, preferred: RecitalCatalog.Entry?) {
        try Task.checkCancellation()
        let scoreHash = try scoreDigest(scoreURL)
        let base = sourceChoice(for: scoreURL, songID: songID, title: title, scoreHash: scoreHash)
        guard previousScoreHash == nil || scoreHash == previousScoreHash,
              let localRootURL, let archiveID, RecitalSpatialAssets.isDigest(archiveID)
        else { return (base, nil) }
        let relative = Self.performancePath(songID: songID, scoreHash: scoreHash)
        let directory = try Self.containedURL(relative, relativeTo: localRootURL, root: localRootURL)
        let file = directory.appendingPathComponent(archiveID).appendingPathExtension(RecitalPerformanceFile.fileExtension)
        let preferred = performanceChoice(at: file, relativeDirectory: relative, for: base)
        try Task.checkCancellation()
        return (base, preferred)
    }

    private nonisolated func sourceChoice(for scoreURL: URL, songID: UUID, title: String,
                                          scoreHash: String) -> RecitalCatalog.Entry {
        .init(id: "score-" + scoreHash, title: title, composer: "", manifest: "",
              source: .init(songID: songID, scoreURL: scoreURL, scoreHash: scoreHash, performanceFile: nil))
    }

    private nonisolated func performanceChoice(at file: URL, relativeDirectory: String,
                                                for base: RecitalCatalog.Entry) -> RecitalCatalog.Entry? {
        guard let source = base.source,
              file.pathExtension == RecitalPerformanceFile.fileExtension,
              RecitalSpatialAssets.isDigest(file.deletingPathExtension().lastPathComponent),
              let metadata = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let bytes = try? limitedData(file, limit: RecitalPerformanceFile.maximumBytes),
              let header = try? JSONDecoder().decode(RecitalPerformanceFile.Header.self, from: bytes),
              let title = try? RecitalPerformanceFile.checkedTitle(header.title, version: header.version) else { return nil }
        return .init(id: file.deletingPathExtension().lastPathComponent, title: title, composer: "", manifest: "",
            source: .init(songID: source.songID, scoreURL: source.scoreURL, scoreHash: source.scoreHash,
                performanceFile: relativeDirectory + "/" + file.lastPathComponent))
    }

    /// No receipt, copied score or motion sidecar is written. Validate before the atomic write.
    func importVersion(from file: URL, for songID: UUID, ownerScoreURL: URL) async throws -> RecitalCatalog.Entry {
        guard let localRootURL else { throw RecitalArchiveError.invalidCatalog }
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let bytes = try limitedData(file, limit: RecitalPerformanceFile.maximumBytes)
        let envelope = try JSONDecoder().decode(RecitalPerformanceFile.self, from: bytes)
        let title = try RecitalPerformanceFile.checkedTitle(envelope.title, version: envelope.version)
        let scoreHash = try scoreDigest(ownerScoreURL)
        let digest = RecitalStageResources.digest(bytes)
        let relative = Self.performanceFilePath(songID: songID, scoreHash: scoreHash, versionID: digest)
        let source = RecitalCatalog.Entry.Source(songID: songID, scoreURL: ownerScoreURL,
                                                 scoreHash: scoreHash, performanceFile: relative)
        let entry = RecitalCatalog.Entry(id: digest, title: title, composer: "", manifest: "", source: source)
        _ = try await loadPerformance(envelope, for: entry, source: source, rebuild: true)
        try Task.checkCancellation()
        guard try scoreDigest(ownerScoreURL) == scoreHash else { throw RecitalArchiveError.inconsistentPerformance }
        let destination = try Self.containedURL(relative, relativeTo: localRootURL, root: localRootURL)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            guard try limitedData(destination, limit: RecitalPerformanceFile.maximumBytes) == bytes else {
                throw RecitalArchiveError.hashMismatch(destination.lastPathComponent)
            }
        } else {
            try bytes.write(to: destination, options: [.atomic])
        }
        return entry
    }

    func deleteVersion(_ version: RecitalCatalog.Entry, for songID: UUID, ownerScoreURL: URL) throws {
        guard let localRootURL, let source = version.source, let storedPath = source.performanceFile else {
            throw RecitalArchiveError.invalidCatalog
        }
        guard source.songID == songID, RecitalSpatialAssets.isDigest(version.id),
              try scoreDigest(ownerScoreURL) == source.scoreHash,
              storedPath == Self.performanceFilePath(songID: songID, scoreHash: source.scoreHash, versionID: version.id)
        else { throw RecitalArchiveError.inconsistentPerformance }

        let url = try Self.containedURL(storedPath, relativeTo: localRootURL, root: localRootURL)
        let exactURL = localRootURL.resolvingSymlinksInPath().appendingPathComponent(storedPath).standardizedFileURL
        guard url.path == exactURL.path else { throw RecitalArchiveError.unsafePath }
        let files = FileManager.default
        let attributes = try files.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        try files.removeItem(at: url)
    }

    private static func performanceFilePath(songID: UUID, scoreHash: String, versionID: String) -> String {
        performancePath(songID: songID, scoreHash: scoreHash) + "/" + versionID + "." + RecitalPerformanceFile.fileExtension
    }

    private static func performancePath(songID: UUID, scoreHash: String) -> String {
        performancesFolder + "/" + songID.uuidString.lowercased() + "/" + scoreHash
    }
}
