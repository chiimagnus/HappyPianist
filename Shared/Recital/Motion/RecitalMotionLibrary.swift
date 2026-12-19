import Foundation
import RecitalAssets

struct RecitalMotionLibrary: Sendable {
    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "HappyPianist/RecitalMotions")) {
        self.directory = directory
    }

    private func destination(for program: LoadedRecital, full: Bool) throws -> URL {
        guard let physicalIdentity = program.stage?.configuration.physicalIdentity else {
            throw RecitalCompleteMotionError.identity
        }
        let identity = [RecitalNativeMotionGeneration.eventVersion, program.manifest.score.sha256, program.manifest.plan.sha256,
                        program.manifest.performance.sha256, physicalIdentity].joined(separator: ":")
        let name = RecitalStageResources.digest(Data(identity.utf8)) + (full ? "-full.json" : "-clip.json")
        return directory.appending(path: name)
    }

    private func decode(_ data: Data, for program: LoadedRecital) throws -> RecitalResearchMotion {
        guard let stage = program.stage, !data.isEmpty, data.count <= RecitalResearchMotion.maximumFileBytes else {
            throw RecitalCompleteMotionError.identity
        }
        let document = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: data)
        return try RecitalResearchMotion(document: document, stage: stage, program: program)
    }

    private func read(_ url: URL) throws -> Data {
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let size = metadata.fileSize, (1...RecitalResearchMotion.maximumFileBytes).contains(size) else {
            throw RecitalArchiveError.fileTooLarge
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: RecitalResearchMotion.maximumFileBytes + 1),
              data.count <= RecitalResearchMotion.maximumFileBytes else { throw RecitalArchiveError.fileTooLarge }
        return data
    }

    @concurrent
    func load(for program: LoadedRecital) async throws -> RecitalResearchMotion? {
        guard program.stage?.nativeImportContract != nil else { return nil }
        for full in [true, false] {
            let file = try destination(for: program, full: full)
            if FileManager.default.fileExists(atPath: file.path) { return try decode(read(file), for: program) }
        }
        return nil
    }

    @concurrent
    func importMotion(from url: URL, for program: LoadedRecital) async throws -> RecitalResearchMotion {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return try install(read(url), for: program)
    }

    @concurrent
    func save(_ data: Data, for program: LoadedRecital) async throws -> RecitalResearchMotion {
        try install(data, for: program)
    }

    private func install(_ data: Data, for program: LoadedRecital) throws -> RecitalResearchMotion {
        let motion = try decode(data, for: program)
        let file = try destination(for: program, full: motion.window == 0...program.duration)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Task.checkCancellation()
        try data.write(to: file, options: [.atomic])
        return motion
    }
}
