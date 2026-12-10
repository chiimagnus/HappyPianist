import Diagnostics
import Foundation
import Practice
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

@MainActor
struct RecitalScorePaperTests {
    @Test func selectedScoreProvidesIndependentNativePaper() async throws {
        let archive = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: archive,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()))
        let entries = try await loader.catalog()
        let entry = try #require(entries.first)
        let program = try await loader.load(entry)
        let content = try #require(program.scorePaper)
        #expect(content.pages.count == 2)
        #expect(program.manifest.engraving?.scoreSHA256 == program.manifest.score.sha256)
        let stage = try await RecitalStaticStage.load()
        #expect(stage.findEntity(named: "reference_score_paper") == nil)
        #expect(stage.findEntity(named: RecitalScorePaper.entityName) == nil)
        let desk = try #require(stage.findEntity(named: content.layout.node))
        let paper = try await RecitalScorePaper.make(content)
        #expect(paper.parent == nil)
        desk.addChild(paper)
        #expect(paper.children.count == 2)
        for (index, child) in paper.children.enumerated() {
            let page = try #require(child as? ModelEntity)
            let model = try #require(page.model)
            #expect(model.materials.count == 6)
            let printed = try #require(model.materials[0] as? PhysicallyBasedMaterial)
            #expect(printed.baseColor.texture != nil)
            for material in model.materials.dropFirst() {
                let blank = try #require(material as? PhysicallyBasedMaterial)
                #expect(blank.baseColor.texture == nil)
            }
            let bounds = page.visualBounds(relativeTo: paper)
            #expect(simd_distance(bounds.extents, [content.layout.paperWidth,
                content.layout.paperHeight, RecitalScorePaper.thickness]) < 0.00001)
            #expect(simd_distance(page.position, SIMD3(content.layout.paperCentersLocal[index])) < 0.000001)
        }
        paper.removeFromParent()
        #expect(stage.findEntity(named: RecitalScorePaper.entityName) == nil)
        #expect(stage.findEntity(named: "key_21") != nil)
        let second = try await RecitalScorePaper.make(content)
        #expect(second !== paper)
        #expect(second.parent == nil)
    }

    @Test func engravingMustBelongToSelectedScoreAndMatchItsPageBytes() async throws {
        let archive = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let copy = FileManager.default.temporaryDirectory.appending(path: "score-paper-\(UUID())")
        try FileManager.default.copyItem(at: archive, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let loader = RecitalArchiveLoader(rootURL: copy,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()))
        let entries = try await loader.catalog()
        let entry = try #require(entries.first)
        let manifestURL = copy.appending(path: entry.manifest)
        let original = try Data(contentsOf: manifestURL)
        var manifest = try JSONDecoder().decode(RecitalManifest.self, from: original)
        let engraving = try #require(manifest.engraving)
        manifest.engraving = .init(scoreSHA256: String(repeating: "0", count: 64), pages: engraving.pages)
        try JSONEncoder().encode(manifest).write(to: manifestURL)
        await #expect(throws: RecitalArchiveError.inconsistentPerformance) { _ = try await loader.load(entry) }
        try original.write(to: manifestURL)
        let page = try #require(engraving.pages.first)
        try Data("wrong page".utf8).write(to: manifestURL.deletingLastPathComponent().appending(path: page.file))
        await #expect(throws: RecitalArchiveError.hashMismatch(page.file)) { _ = try await loader.load(entry) }
    }

    @Test func cancelledPaperDoesNotAttachOrLoad() async {
        let layout = RecitalScorePaperContent.Layout(node: "music_desk", paperWidth: 0.205,
            paperHeight: 0.29, paperCentersLocal: [[0, 0.152, 0.0085]],
            paperRotationLocal: [0, 0, 0], paperNormalLocal: [0, 0, 1])
        let content = RecitalScorePaperContent(layout: layout, pages: [URL(fileURLWithPath: "/unused.png")])
        let task = Task { @MainActor in try await RecitalScorePaper.make(content) }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }
}
