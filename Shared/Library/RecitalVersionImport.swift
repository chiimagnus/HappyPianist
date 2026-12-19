import Foundation
import MusicXML
import ScorePreparation

extension RecitalArchiveLoader {
    static let versionsFolder = "RecitalVersions"

    func scoreDigest(_ url: URL) throws -> String {
        try RecitalStageResources.digest(limitedData(url, limit: 64 * 1_048_576))
    }

    func importedVersions(for songID: UUID, scoreHash: String) throws -> [RecitalCatalog.Entry] {
        guard let localRootURL else { return [] }
        let basePath = Self.versionOwnerPath(songID: songID, scoreHash: scoreHash)
        let base = try Self.containedURL(basePath, relativeTo: localRootURL, root: localRootURL)
        guard FileManager.default.fileExists(atPath: base.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])
            .filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
            .compactMap { folder -> RecitalCatalog.Entry? in
                let relative = basePath + "/" + folder.lastPathComponent
                let receipt = try Self.containedURL(relative + "/version.json", relativeTo: localRootURL, root: base)
                    .standardizedFileURL
                let entry = try JSONDecoder().decode(RecitalCatalog.Entry.self, from: limitedData(receipt, limit: 4096))
                guard entry.manifest == relative + "/manifest.json" else { throw RecitalArchiveError.invalidCatalog }
                let manifestURL = try Self.containedURL(entry.manifest, relativeTo: localRootURL, root: base)
                struct Version: Decodable { let version: Int }
                let header = try JSONDecoder().decode(Version.self, from: limitedData(manifestURL, limit: 1_048_576))
                // Older local files remain available for explicit offline conversion, never as a playable version.
                return header.version == RecitalManifest.currentVersion ? entry : nil
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Store a validated reference archive for one imported score revision.
    /// The folder can contain a distinct MusicXML revision and performance.
    /// Motion itself is always imported separately with the chosen stage rig.
    func importVersion(from source: URL, for songID: UUID, ownerScoreURL: URL,
                       title: String? = nil) async throws -> RecitalCatalog.Entry {
        guard let localRootURL else { throw RecitalArchiveError.invalidCatalog }
        let fm = FileManager.default
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let sourceRoot = source.standardizedFileURL.resolvingSymlinksInPath()
        let manifestURL = try Self.containedURL("manifest.json", relativeTo: sourceRoot, root: sourceRoot)
        let manifestBytes = try limitedData(manifestURL, limit: 1_048_576)
        let manifest = try JSONDecoder().decode(RecitalManifest.self, from: manifestBytes)
        guard manifest.version == RecitalManifest.currentVersion, manifest.spatial == nil, !manifest.id.isEmpty,
              manifest.id.utf8.count <= 200 else { throw RecitalArchiveError.inconsistentPerformance }

        let ownerHash = try scoreDigest(ownerScoreURL)
        if manifest.score.sha256 != ownerHash {
            let associationURL = try Self.containedURL("owner-score.json", relativeTo: sourceRoot, root: sourceRoot)
            guard fm.fileExists(atPath: associationURL.path) else { throw RecitalVersionImportError.unassociatedScore }
            let association = try JSONDecoder().decode(ScoreAssociation.self, from: limitedData(associationURL, limit: 4096))
            guard association.ownerScoreSHA256 == ownerHash, association.versionScoreSHA256 == manifest.score.sha256 else {
                throw RecitalVersionImportError.unassociatedScore
            }
            let candidateURL = try validated(manifest.score, relativeTo: sourceRoot, root: sourceRoot)
            let service = ScorePreparationService()
            let owner = try await service.prepareWritten(songID: songID, from: ownerScoreURL)
            let candidate = try await service.prepareWritten(songID: songID, from: candidateURL)
            guard Self.hasSameOpening(owner.sourceScore, candidate.sourceScore) else {
                throw RecitalVersionImportError.differentWork
            }
        }

        let displayName = (title ?? source.lastPathComponent).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !displayName.isEmpty, displayName.utf8.count <= 500 else { throw RecitalArchiveError.invalidCatalog }
        let ownerPath = Self.versionOwnerPath(songID: songID, scoreHash: ownerHash)
        guard RecitalSpatialAssets.isDigest(manifest.plan.sha256) else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let relative = ownerPath + "/" + manifest.plan.sha256
        let final = try Self.containedURL(relative, relativeTo: localRootURL, root: localRootURL)
        let installed = try importedVersions(for: songID, scoreHash: ownerHash)
        if let existing = installed.first(where: { $0.manifest == relative + "/manifest.json" }) {
            _ = try await load(existing)
            return existing
        }
        guard !installed.contains(where: { $0.id == manifest.id }),
              !(try catalog().contains { $0.id == manifest.id }) else {
            throw RecitalVersionImportError.conflictingID
        }

        let stageRoot = try Self.containedURL(".recital-import-" + UUID().uuidString,
            relativeTo: localRootURL, root: localRootURL)
        let staged = try Self.containedURL(relative, relativeTo: stageRoot, root: stageRoot)
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stageRoot) }
        var filesCopied = Set<String>()
        for reference in [manifest.score, manifest.plan] {
            guard reference.file != "manifest.json", reference.file != "version.json" else {
                throw RecitalArchiveError.invalidCatalog
            }
            let url = try validated(reference, relativeTo: sourceRoot, root: sourceRoot)
            let destination = try Self.containedURL(reference.file, relativeTo: staged, root: staged)
            if filesCopied.insert(destination.path).inserted {
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: destination)
            }
        }
        try JSONEncoder().encode(manifest).write(to: staged.appending(path: "manifest.json"), options: [.atomic])
        let entry = RecitalCatalog.Entry(id: manifest.id, title: displayName, composer: "",
            manifest: relative + "/manifest.json")
        let verifier = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
            stageConfigurationURL: stageConfigurationURL, localRootURL: stageRoot)
        _ = try await verifier.load(entry)
        try Task.checkCancellation()
        guard try scoreDigest(ownerScoreURL) == ownerHash else { throw RecitalArchiveError.inconsistentPerformance }
        let fresh = try importedVersions(for: songID, scoreHash: ownerHash)
        if let existing = fresh.first(where: { $0.manifest == entry.manifest }) { return existing }
        guard !fresh.contains(where: { $0.id == entry.id }) else { throw RecitalVersionImportError.conflictingID }
        try JSONEncoder().encode(entry).write(to: staged.appending(path: "version.json"), options: [.atomic])
        try fm.createDirectory(at: final.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: staged, to: final)
        return entry
    }

    func readVersionScore(_ entry: RecitalCatalog.Entry, songID: UUID) async throws -> PreparedWrittenScore {
        let root = try archiveRoot(for: entry)
        let manifestURL = try Self.containedURL(entry.manifest, relativeTo: root, root: root)
        let manifest = try JSONDecoder().decode(RecitalManifest.self, from: limitedData(manifestURL, limit: 1_048_576))
        guard manifest.id == entry.id, manifest.version == RecitalManifest.currentVersion else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let url = try validated(manifest.score, relativeTo: manifestURL.deletingLastPathComponent(), root: root)
        return try await ScorePreparationService().prepareWritten(songID: songID, from: url)
    }

    private struct ScoreAssociation: Decodable {
        let ownerScoreSHA256: String
        let versionScoreSHA256: String
    }

    /// The caller's association is explicit. A separate musical check catches
    /// a wrong piece even when the supplied two hashes themselves are correct.
    static func hasSameOpening(_ owner: MusicXMLScore, _ candidate: MusicXMLScore) -> Bool {
        func attacks(_ score: MusicXMLScore) -> [[String]] {
            let pitches = score.notes.lazy.filter { $0.isSoundingNote && !$0.isGrace }
                .compactMap { note -> (tick: Int, pitch: String)? in
                    guard let pitch = note.writtenPitch, let step = pitch.playbackStep,
                          pitch.alter.isFinite else { return nil }
                    return (note.tick, "\(step.rawValue):\(pitch.octave):\(pitch.alter)")
                }
            let byTick = Dictionary(grouping: pitches, by: \.tick)
            return byTick.keys.sorted().prefix(8).map { tick in
                Array(Set(byTick[tick, default: []].map(\.pitch))).sorted()
            }
        }
        let left = attacks(owner), right = attacks(candidate)
        let count = min(left.count, right.count)
        return count >= 4 && left.prefix(count).elementsEqual(right.prefix(count))
    }

    private static func versionOwnerPath(songID: UUID, scoreHash: String) -> String {
        versionsFolder + "/" + songID.uuidString.lowercased() + "/" + scoreHash
    }
}

private enum RecitalVersionImportError: LocalizedError {
    case conflictingID
    case unassociatedScore
    case differentWork

    var errorDescription: String? {
        switch self {
        case .conflictingID: "这个演奏版本标识已存在，但内容不同。请在生成演奏资料时使用新的版本标识。"
        case .unassociatedScore: "不同谱文件的版本必须提供 owner-score.json，明确绑定本谱与版本的 SHA-256。"
        case .differentWork: "这份版本的开篇音符与当前曲谱不符，未导入。"
        }
    }
}
