#if !os(macOS)
import CryptoKit
#endif
import Foundation
import Library
import MusicXML
import RecitalAssets
import ScorePerformance
import ScorePreparation

/// The score is its own file. This envelope carries the exact native plan bytes
/// and, if present, the motion bound to those bytes and the actual piano and rig.
struct RecitalPerformanceFile: Decodable, Sendable {
    static let fileExtension = "hpperformance"
    static let maximumBytes = 96 * 1_048_576
    let version: Int
    let title: String
    let planJSON: String
    let damperInterpretation: PianoDamperInterpretation?
    let motion: RecitalResearchMotion.Document?

    private static let chunkBytes = 64 * 1_024
    private static let prefixLimit = 4 * 1_048_576
    private static let motionMarkers = [Data(",\n  \"motion\" : ".utf8), Data(",\"motion\":".utf8)]
    private static let markerOverlap = motionMarkers.reduce(0) { max($0, $1.count - 1) }

    struct Version {
        let id: String
        let title: String
        let motionPhysicalIdentity: String?
    }

    private struct Header: Decodable {
        #if os(macOS)
        struct Motion: Decodable {
            let identities: RecitalStageConfiguration.ResearchMotion.Identities
        }
        #endif

        let version: Int
        let title: String
        let planJSON: String
        let damperInterpretation: PianoDamperInterpretation?
        #if os(macOS)
        let motion: Motion?
        #endif

        private struct ScoreIdentity: Decodable {
            struct SourceIdentity: Decodable { let scoreRevision: String }
            struct Physical: Decodable {
                struct Planning: Decodable { let configuration: PianoPerformancePlanningConfiguration }
                let planning: Planning?
            }
            let sourceScoreIdentity: SourceIdentity
            let physicalKeyPlan: Physical?
        }

        func matchingTitle(scoreHash: String) throws -> String? {
            guard !planJSON.isEmpty, planJSON.utf8.count <= 64 * 1_048_576 else { return nil }
            let plan = try JSONDecoder().decode(ScoreIdentity.self, from: Data(planJSON.utf8))
            guard plan.sourceScoreIdentity.scoreRevision == scoreHash else { return nil }
            if let configuration = plan.physicalKeyPlan?.planning?.configuration {
                guard configuration.matchesDamperInterpretation(damperInterpretation) else { return nil }
            } else if damperInterpretation != nil {
                return nil
            }
            return try RecitalPerformanceFile.checkedTitle(title, version: version, damperInterpretation: damperInterpretation)
        }
    }

    /// Reject unrelated scores before their frame payload. For matching files, decode only version metadata.
    static func matchingVersion(scoreHash: String, read: (Int) throws -> Data) throws -> Version? {
        var bytes = Data()
        prefix: while bytes.count < prefixLimit {
            let searchStart = max(0, bytes.count - markerOverlap)
            let more = try nextChunk(after: bytes.count, upTo: min(chunkBytes, prefixLimit - bytes.count), read: read)
            guard !more.isEmpty else { return try inspectComplete(bytes, scoreHash: scoreHash) }
            bytes.append(more)
            for marker in motionMarkers {
                guard let motion = bytes.range(of: marker, in: searchStart..<bytes.count) else { continue }
                var header = Data(bytes[..<motion.lowerBound])
                header.append(125) // Close the top-level object before the optional motion.
                guard let decoded = try? JSONDecoder().decode(Header.self, from: header) else { continue }
                #if os(macOS)
                guard try decoded.matchingTitle(scoreHash: scoreHash) != nil else { return nil }
                break prefix
                #else
                guard let title = try decoded.matchingTitle(scoreHash: scoreHash) else { return nil }
                return Version(id: try finishDigest(prefix: bytes, read: read), title: title,
                               motionPhysicalIdentity: nil)
                #endif
            }
        }
        while true {
            let more = try nextChunk(after: bytes.count, upTo: 1_048_576, read: read)
            guard !more.isEmpty else { return try inspectComplete(bytes, scoreHash: scoreHash) }
            bytes.append(more)
        }
    }

    private static func nextChunk(after count: Int, upTo requested: Int = chunkBytes,
                                  read: (Int) throws -> Data) throws -> Data {
        try Task.checkCancellation()
        let bytes = try read(min(requested, maximumBytes - count + 1))
        guard bytes.count <= maximumBytes - count else { throw RecitalArchiveError.fileTooLarge }
        return bytes
    }

    private static func inspectComplete(_ bytes: Data, scoreHash: String) throws -> Version? {
        let header = try JSONDecoder().decode(Header.self, from: bytes)
        guard let title = try header.matchingTitle(scoreHash: scoreHash) else { return nil }
        #if os(macOS)
        if let motion = header.motion {
            guard header.version == 1, motion.identities.score == scoreHash,
                  !motion.identities.physicalConfiguration.isEmpty else { return nil }
        }
        return Version(id: RecitalStageResources.digest(bytes), title: title,
                       motionPhysicalIdentity: header.motion?.identities.physicalConfiguration)
        #else
        return Version(id: RecitalStageResources.digest(bytes), title: title, motionPhysicalIdentity: nil)
        #endif
    }

    #if !os(macOS)
    private static func finishDigest(prefix: Data, read: (Int) throws -> Data) throws -> String {
        var digest = SHA256()
        digest.update(data: prefix)
        var count = prefix.count
        while true {
            let bytes = try nextChunk(after: count, upTo: 1_048_576, read: read)
            guard !bytes.isEmpty else { break }
            digest.update(data: bytes)
            count += bytes.count
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
    #endif

    static func checkedTitle(_ title: String, version: Int,
                             damperInterpretation: PianoDamperInterpretation?) throws -> String {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let recognized = switch (version, damperInterpretation) {
        case (1, nil), (2, .jointFingeringV2?): true
        default: false
        }
        guard recognized, !text.isEmpty, text.utf8.count <= 500 else {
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
                                    folderURL: URL? = nil, scoreRevision: String? = nil) async throws
        -> [RecitalCatalog.Entry] {
        try withLibraryScore(scoreURL, songID: songID, title: title, folder: folderURL, scoreRevision: scoreRevision) {
            base, source in
            var ids = Set<String>()
            let matches = try nearbyPerformanceFiles(for: source).compactMap { file -> RecitalCatalog.Entry? in
                try Task.checkCancellation()
                guard let choice = try performanceChoice(at: file, for: source),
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
    }

    /// Look up one version by exact bytes. A filename can reorder candidates but cannot name a different version.
    @concurrent
    nonisolated func preferredLibraryChoice(for scoreURL: URL, songID: UUID, title: String,
                                            previousScoreHash: String? = nil, archiveID: String?,
                                            folderURL: URL? = nil, fileNameHint: String? = nil) async throws
        -> (base: RecitalCatalog.Entry, preferred: RecitalCatalog.Entry?) {
        try withLibraryScore(scoreURL, songID: songID, title: title, folder: folderURL) { base, source in
            guard previousScoreHash == nil || source.scoreHash == previousScoreHash,
                  let archiveID, RecitalSpatialAssets.isDigest(archiveID)
            else { return (base, nil) }

            var files = try nearbyPerformanceFiles(for: source)
            if let fileNameHint, let index = files.firstIndex(where: { $0.lastPathComponent == fileNameHint }), index > 0 {
                let hintedFile = files.remove(at: index)
                files.insert(hintedFile, at: 0)
            }
            for file in files {
                try Task.checkCancellation()
                if let match = try performanceChoice(at: file, for: source, expectedID: archiveID) {
                    return (base, match)
                }
            }
            return (base, nil)
        }
    }

    private nonisolated func withLibraryScore<T>(_ url: URL, songID: UUID, title: String, folder: URL?,
                                                 scoreRevision: String? = nil,
                                                 use: (RecitalCatalog.Entry, RecitalCatalog.Entry.Source) throws -> T)
        throws -> T {
        try Task.checkCancellation()
        let access = try LinkedFolderAccess(folder)
        defer { withExtendedLifetime(access) {} }
        let digest = try scoreRevision ?? Self.readLinkedFile(url, under: folder, scoreDigest)
        let source = RecitalCatalog.Entry.Source(songID: songID, scoreURL: url, scoreHash: digest,
                                                 performanceFile: nil, folderURL: folder)
        let base = RecitalCatalog.Entry(id: "score-" + digest, title: title, composer: "", manifest: "", source: source)
        return try use(base, source)
    }

    private nonisolated func nearbyPerformanceFiles(for source: RecitalCatalog.Entry.Source) throws -> [URL] {
        let directory = source.scoreURL.deletingLastPathComponent()
        if let folder = source.folderURL { try Self.verifyLinkedPath(directory, under: folder) }
        return try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            .filter { $0.pathExtension.lowercased() == RecitalPerformanceFile.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private nonisolated func performanceChoice(at file: URL, for source: RecitalCatalog.Entry.Source,
                                                expectedID: String? = nil) throws -> RecitalCatalog.Entry? {
        do {
            return try Self.readLinkedFile(file, under: source.folderURL) { url in
                guard let count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      count > 0, count <= RecitalPerformanceFile.maximumBytes else { return nil }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                guard let version = try RecitalPerformanceFile.matchingVersion(scoreHash: source.scoreHash, read: {
                    try handle.read(upToCount: $0) ?? Data()
                }), expectedID == nil || expectedID == version.id else { return nil }
                return .init(id: version.id, title: version.title, composer: "", manifest: "",
                    source: .init(songID: source.songID, scoreURL: source.scoreURL, scoreHash: source.scoreHash,
                                  performanceFile: file, folderURL: source.folderURL,
                                  motionPhysicalIdentity: version.motionPhysicalIdentity))
            }
        } catch is CancellationError { throw CancellationError() }
        catch { return nil }
    }

    private static func verifyLinkedPath(_ url: URL, under folder: URL) throws {
        let root = folder.standardizedFileURL.pathComponents
        let path = url.standardizedFileURL.pathComponents
        let resolvedRoot = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let resolvedPath = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard path.starts(with: root), resolvedPath == resolvedRoot + path.dropFirst(root.count) else {
            throw RecitalArchiveError.unsafePath
        }
    }

    static func readLinkedFile<T>(_ file: URL, under folder: URL?, _ read: (URL) throws -> T) throws -> T {
        // Check the original and the coordinated URL: an editor can replace a leaf between scans.
        func verify(_ url: URL) throws {
            if let folder { try verifyLinkedPath(url, under: folder) }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, values.isAliasFile != true else {
                throw RecitalArchiveError.unsafePath
            }
        }
        try verify(file)
        guard folder != nil else { return try read(file) }
        var coordinationError: NSError?
        var output: Result<T, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
            output = Result {
                try verify(url)
                return try read(url)
            }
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
