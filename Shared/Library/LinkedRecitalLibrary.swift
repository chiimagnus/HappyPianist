import Foundation
import Library
import MusicXML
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
        let planJSON: String

        struct ScoreIdentity: Decodable {
            struct SourceIdentity: Decodable { let scoreRevision: String }
            let sourceScoreIdentity: SourceIdentity
        }

        static func read(from bytes: Data) throws -> Self {
            // The exporter writes the small envelope header before appending motion.
            // Skip parsing that object in the library; playback always decodes the whole file.
            for marker in [",\n  \"motion\" : ", ",\"motion\":"] {
                if let motion = bytes.range(of: Data(marker.utf8)) {
                    var header = Data(bytes[..<motion.lowerBound])
                    header.append(125) // end the top-level JSON object
                    if let decoded = try? JSONDecoder().decode(Self.self, from: header) { return decoded }
                }
            }
            return try JSONDecoder().decode(Self.self, from: bytes)
        }

        func matches(scoreHash: String) throws -> Bool {
            guard !planJSON.isEmpty, planJSON.utf8.count <= 64 * 1_048_576 else { return false }
            let plan = try JSONDecoder().decode(ScoreIdentity.self, from: Data(planJSON.utf8))
            return plan.sourceScoreIdentity.scoreRevision == scoreHash
        }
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
    @concurrent
    nonisolated static func previewLinkedScore(_ source: ResolvedSongLibraryEntry) async throws -> PreparedWrittenScore {
        let access = try LinkedFolderAccess(source.folderURL)
        defer { withExtendedLifetime(access) {} }
        let service = ScorePreparationService()
        let score = try await service.readLinkedScore(from: source.scoreURL, folder: source.folderURL)
        return try await service.prepareWritten(songID: source.entry.id, parsedScore: score)
    }

    nonisolated func scoreDigest(_ url: URL) throws -> String {
        try RecitalStageResources.fileDigest(url, limit: 64 * 1_048_576)
    }

    @concurrent
    nonisolated func libraryChoices(for scoreURL: URL, songID: UUID, title: String,
                                    folderURL: URL? = nil) async throws -> [RecitalCatalog.Entry] {
        try Task.checkCancellation()
        let access = try LinkedFolderAccess(folderURL)
        defer { withExtendedLifetime(access) {} }
        let scoreHash = try Self.readLinkedFile(scoreURL, under: folderURL, scoreDigest)
        let base = sourceChoice(for: scoreURL, songID: songID, title: title, scoreHash: scoreHash, folderURL: folderURL)
        let files = try nearbyPerformanceFiles(for: scoreURL)
        var ids = Set<String>()
        let matches = try files.compactMap { file -> RecitalCatalog.Entry? in
            try Task.checkCancellation()
            guard let choice = try performanceChoice(at: file, for: base),
                  ids.insert(choice.id).inserted else { return nil }
            return choice
        }.sorted { a, b in
            switch a.title.localizedStandardCompare(b.title) {
            case .orderedAscending: true
            case .orderedSame: a.id < b.id
            case .orderedDescending: false
            }
        }
        return [base] + matches
    }

    /// Look up one version; restoring also requires the saved score identity.
    @concurrent
    nonisolated func preferredLibraryChoice(for scoreURL: URL, songID: UUID, title: String,
                                            previousScoreHash: String? = nil, archiveID: String?,
                                            folderURL: URL? = nil) async throws
        -> (base: RecitalCatalog.Entry, preferred: RecitalCatalog.Entry?) {
        try Task.checkCancellation()
        let access = try LinkedFolderAccess(folderURL)
        defer { withExtendedLifetime(access) {} }
        let scoreHash = try Self.readLinkedFile(scoreURL, under: folderURL, scoreDigest)
        let base = sourceChoice(for: scoreURL, songID: songID, title: title, scoreHash: scoreHash, folderURL: folderURL)
        guard previousScoreHash == nil || scoreHash == previousScoreHash,
              let archiveID, RecitalSpatialAssets.isDigest(archiveID)
        else { return (base, nil) }
        for file in try nearbyPerformanceFiles(for: scoreURL) {
            try Task.checkCancellation()
            if let match = try performanceChoice(at: file, for: base, expectedID: archiveID) {
                return (base, match)
            }
        }
        return (base, nil)
    }

    private nonisolated func sourceChoice(for scoreURL: URL, songID: UUID, title: String,
                                          scoreHash: String, folderURL: URL?) -> RecitalCatalog.Entry {
        .init(id: "score-" + scoreHash, title: title, composer: "", manifest: "",
              source: .init(songID: songID, scoreURL: scoreURL, scoreHash: scoreHash,
                            performanceFile: nil, folderURL: folderURL))
    }

    private nonisolated func nearbyPerformanceFiles(for scoreURL: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: scoreURL.deletingLastPathComponent(),
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            .filter { $0.pathExtension.lowercased() == RecitalPerformanceFile.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private nonisolated func performanceChoice(at file: URL, for base: RecitalCatalog.Entry,
                                                 expectedID: String? = nil) throws -> RecitalCatalog.Entry? {
        guard let source = base.source else { return nil }
        do {
            return try Self.readLinkedFile(file, under: source.folderURL) { url in
                let bytes = try limitedData(url, limit: RecitalPerformanceFile.maximumBytes)
                let digest = RecitalStageResources.digest(bytes)
                guard expectedID == nil || expectedID == digest else { return nil }
                // Only the selected score's nearby envelopes are inspected; motion is decoded only for playback.
                let header = try RecitalPerformanceFile.Header.read(from: bytes)
                guard try header.matches(scoreHash: source.scoreHash) else { return nil }
                let title = try RecitalPerformanceFile.checkedTitle(header.title, version: header.version)
                return .init(id: digest, title: title, composer: "", manifest: "",
                    source: .init(songID: source.songID, scoreURL: source.scoreURL, scoreHash: source.scoreHash,
                                  performanceFile: file, folderURL: source.folderURL))
            }
        } catch is CancellationError { throw CancellationError() }
        catch { return nil }
    }

    static func readLinkedFile<T>(_ file: URL, under folder: URL?, _ read: (URL) throws -> T) throws -> T {
        // Check the original and the coordinated URL: an editor can replace a leaf between scans.
        func verified(_ url: URL) throws -> T {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, values.isAliasFile != true else {
                throw RecitalArchiveError.unsafePath
            }
            if let folder {
                let root = folder.standardizedFileURL.pathComponents
                let file = url.standardizedFileURL.pathComponents
                let resolvedRoot = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                let resolvedFile = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                guard file.starts(with: root), file.count > root.count,
                      resolvedFile == resolvedRoot + file.dropFirst(root.count) else {
                    throw RecitalArchiveError.unsafePath
                }
            }
            return try read(url)
        }
        guard folder != nil else { return try verified(file) }
        guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw RecitalArchiveError.unsafePath
        }
        var coordinationError: NSError?
        var output: Result<T, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
            output = Result { try verified(url) }
        }
        if let coordinationError { throw coordinationError }
        guard let output else { throw RecitalArchiveError.inconsistentPerformance }
        return try output.get()
    }
}

extension ScorePreparationService {
    func readLinkedScore(from url: URL, folder: URL?) throws -> MusicXMLScore {
        try RecitalArchiveLoader.readLinkedFile(url, under: folder) { try readScore(from: $0) }
    }
}
