import Foundation
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct MacRecitalLibraryTests {
    @Test func AppResourcesContainOnlyTheSharedStageAndApprovedScores() async throws {
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService(),
                                          stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let entries = try await loader.catalog()
        #expect(entries.count == 4)
        #expect(entries.first?.manifest == "SeedScores/R1Reference/manifest.json")
        #expect(entries.allSatisfy { $0.manifest.hasPrefix("SeedScores/") })
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "ResearchMusic").path))
        let stage = try await loader.loadStage()
        #expect(stage.configuration.scope == .distribution)
        #expect(stage.nativeImportContract != nil)
        #expect(stage.configuration.researchMotions == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_MAC_STUDY_LIBRARY"] != nil))
    func retainedStudyReloadsFromOutsideTheApp() async throws {
        let source = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_MAC_STUDY_LIBRARY"])
        let local = URL(fileURLWithPath: source, isDirectory: true)
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL, localRootURL: local)
        let entries = try await loader.catalog()
        let stored = try JSONDecoder().decode(RecitalCatalog.self, from: Data(contentsOf: local.appending(path: "catalog.json")))
        #expect(Array(entries.dropFirst(4)) == stored.pieces)
        #expect(entries.first?.manifest == "SeedScores/R1Reference/manifest.json")
        for entry in entries {
            let loaded = try await loader.load(entry)
            #expect(loaded.entry.id == entry.id)
            #expect(loaded.duration > 0)
            #expect(!loaded.audioSequence.midiData.isEmpty)
            #expect(loaded.stage?.configuration.scope == .distribution)
        }
    }
}
