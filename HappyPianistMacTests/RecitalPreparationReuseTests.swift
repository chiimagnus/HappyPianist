import Foundation
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct RecitalPreparationReuseTests {
    @Test func switchingBackReusesOnlyTheAlreadyVerifiedPlan() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "recital-plan-reuse-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try await makeRecitalArchiveFixture(parent: root)
        let second = try await makeRecitalArchiveFixture(leadInSeconds: 2, parent: root)
        let score = first.directory.appending(path: "score.musicxml")
        let preparation = PreparationCounter()
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: preparation, localRootURL: root)
        let songID = UUID()

        func importPlan(_ directory: URL, title: String) async throws -> RecitalCatalog.Entry {
            let data = try Data(contentsOf: directory.appending(path: "plan.json"))
            let url = root.appending(path: title + ".hpperformance")
            try JSONSerialization.data(withJSONObject: [
                "version": 1, "title": title, "planJSON": String(decoding: data, as: UTF8.self)
            ]).write(to: url)
            return try await loader.importVersion(from: url, for: songID, ownerScoreURL: score)
        }

        let a = try await importPlan(first.directory, title: "First")
        let b = try await importPlan(second.directory, title: "Second")
        #expect(await preparation.calls == 2)
        let scoreHash = try #require(a.source?.scoreHash)
        let preferred = try await loader.preferredLibraryChoice(for: score, songID: songID, title: "Original",
            previousScoreHash: scoreHash, archiveID: b.id)
        #expect(preferred.preferred == b)
        #expect(preferred.base.source?.performanceFile == nil)
        let changedScore = try await loader.preferredLibraryChoice(for: score, songID: songID, title: "Original",
            previousScoreHash: String(repeating: "0", count: 64), archiveID: b.id)
        #expect(changedScore.preferred == nil)
        #expect(changedScore.base == preferred.base)
        let one = try await loader.load(a)
        let two = try await loader.load(b)
        let again = try await loader.load(a)
        #expect(await preparation.calls == 2)
        #expect(one.planHash != two.planHash)
        #expect(one.planHash == again.planHash)
        #expect(one.audioSequence.midiData == again.audioSequence.midiData)
        #expect(again.duration + 1 == two.duration)

        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: preparation, localRootURL: root)
        _ = try await reopened.load(a)
        #expect(await preparation.calls == 3)

        let stored = root.appending(path: try #require(a.source?.performanceFile))
        let original = try Data(contentsOf: stored)
        try (original + Data([32])).write(to: stored)
        await #expect(throws: RecitalArchiveError.hashMismatch(stored.lastPathComponent)) {
            _ = try await loader.load(a)
        }
        try original.write(to: stored)
        let originalScore = try Data(contentsOf: score)
        try (originalScore + Data([32])).write(to: score)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) {
            _ = try await loader.load(a)
        }
        #expect(await preparation.calls == 3)
    }
}

private actor PreparationCounter: ScorePreparationServiceProtocol {
    private(set) var calls = 0

    func preparePerformanceSource(songID: UUID, from scoreURL: URL,
                                  options: ScorePreparationOptions) async throws -> ScorePreparationInput {
        calls += 1
        return try await ScorePreparationService().preparePerformanceSource(songID: songID, from: scoreURL, options: options)
    }
}
