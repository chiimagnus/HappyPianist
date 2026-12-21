import Foundation
import CoreGraphics
import MusicCore
import PianoNotation
import ScorePreparation
import RealityKit
import simd
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

@MainActor
struct RecitalScorePaperTests {
    @Test func selectedScoreProvidesIndependentNativePaper() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let fixture = try await makeRecitalLibraryFixture(at: directory, using: loader, withPedal: true)
        let program = try await loader.load(fixture.entry)
        try fixture.requireFrozenPlan(in: program)
        let content = try #require(program.scorePaper)
        #expect(content.measureSpans.count == 1)
        #expect(content.projection.performedOccurrences.count == content.projection.sourceNotes.count)
        #expect(content.projection.performedOccurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
        let stage = try await RecitalStaticStage.load()
        #expect(stage.findEntity(named: "reference_score_paper") == nil)
        #expect(stage.findEntity(named: RecitalScorePaper.entityName) == nil)
        let desk = try #require(stage.findEntity(named: content.layout.node))
        let paper = try await RecitalScorePaper.make(content)
        #expect(paper.parent == nil)
        desk.addChild(paper)
        #expect(paper.children.count == 1)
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

    @Test func differentWrittenMusicProducesDifferentNativePageInk() async throws {
        let first = try await page(pitch: "C")
        let second = try await page(pitch: "G")
        #expect(first.width == 1200)
        #expect(first.height == 1698)
        #expect(second.width == first.width)
        #expect(try pixels(first) != pixels(second))
        let bytes = try pixels(first)
        #expect(bytes.contains { $0 < 64 })
        #expect(bytes.contains { $0 > 240 })
    }

    private func page(pitch: String) async throws -> CGImage {
        let quarter = ScoreTimebase.ticksPerQuarter
        let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: quarter * 4)
        let notes = [1, 2].map { staff in
            let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
                staff: staff, voice: 1, sourceOrdinal: staff)
            return ScoreNotationProjection.SourceNote(id: id, chordID: id,
                writtenOnTick: 0, writtenDurationTicks: quarter,
                writtenPitch: .init(step: pitch, octave: staff == 1 ? 4 : 3),
                writtenRhythm: .init(noteType: .quarter), staff: staff)
        }
        let result = try await GrandStaffScorePaperRenderer.openingPages(
            projection: .init(sourceNotes: notes), measureSpans: [measure],
            attributeTimeline: .init(timeSignatureEvents: [], keySignatureEvents: [], clefEvents: []),
            title: "Test", composer: "", size: CGSize(width: 600, height: 849), maximumPages: 2)
        #expect(result.count == 1)
        return try #require(result.first)
    }

    private func pixels(_ image: CGImage) throws -> Data {
        let data = try #require(image.dataProvider?.data)
        return data as Data
    }

    @Test func cancelledPaperDoesNotAttachOrLoad() async {
        let layout = RecitalScorePaperContent.Layout(node: "music_desk", paperWidth: 0.205,
            paperHeight: 0.29, paperCentersLocal: [[0, 0.152, 0.0085]],
            paperRotationLocal: [0, 0, 0], paperNormalLocal: [0, 0, 1])
        let content = RecitalScorePaperContent(layout: layout, projection: .empty, measureSpans: [],
            attributeTimeline: .init(timeSignatureEvents: [], keySignatureEvents: [], clefEvents: []),
            title: "", composer: "")
        let task = Task { @MainActor in try await RecitalScorePaper.make(content) }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }
}
