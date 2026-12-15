import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import MusicCore
import MusicXML
import NotationRasterTestSupport
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@Suite(.serialized) @MainActor
struct GrandStaffUnpitchedIntegrationTests {
    struct Snapshot {
        let source: MusicXMLScore
        let written: PreparedWrittenScore
        let prepared: GrandStaffNotationLayoutService.Prepared
        let layout: GrandStaffNotationLayout
        let presentation: GrandStaffNotationPresentation
        let scroll: NotationRasterInk
        let paperRed: Int
        let paperHash: String
    }

    func snapshot(_ xml: String, name: String, tick: Int = 0) async throws -> Snapshot {
        let directory: URL
        let ownsTemporaryDirectory: Bool
        if let output = ProcessInfo.processInfo.environment["HAPPYPIANIST_UNPITCHED_EVIDENCE"] {
            directory = URL(fileURLWithPath: output)
            ownsTemporaryDirectory = false
        } else {
            directory = notationTestTemporaryDirectory.appendingPathComponent("Unpitched-\(UUID())")
            ownsTemporaryDirectory = true
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            if ownsTemporaryDirectory { try? FileManager.default.removeItem(at: directory) }
        }
        let url = directory.appendingPathComponent(name + ".musicxml")
        let bytes = Data(xml.utf8)
        try bytes.write(to: url)
        let service = ScorePreparationService()
        let source = try await service.readScore(from: url)
        let written = try await service.prepareWritten(
            songID: UUID(uuidString: "36F52316-3196-4FA6-8EBB-E1F8C734A5DC")!, parsedScore: source)
        #expect(source.source?.originalData == bytes)
        #expect(written.sourceScore.source?.originalData == bytes)
        let timeline = try #require(written.attributeTimeline)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: written.notationProjection, measureSpans: written.measureSpans))
        let layout = GrandStaffNotationLayoutService().makeLayout(prepared: prepared,
            viewportWidthStaffSpaces: 120, scrollTick: Double(tick))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 800), lineSpacing: 16, prepared: prepared,
            overlay: .empty, context: .init(attributeTimeline: timeline, atTick: tick),
            focusedHand: nil, scrollTick: Double(tick))
        let scroll = try notationRasterInk(presentation,
            exportURL: !ownsTemporaryDirectory ? directory.appendingPathComponent(name + "-canvas.png") : nil)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: written.notationProjection, measureSpans: written.measureSpans,
            attributeTimeline: timeline, title: "Original unpitched piano study",
            composer: "", size: .init(width: 1200, height: 1400), maximumPages: 1)
        let paper = try #require(pages.first)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let bitmap = try #require(CGContext(data: nil, width: paper.width, height: paper.height,
            bitsPerComponent: 8, bytesPerRow: paper.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
        bitmap.draw(paper, in: CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
        let raw = UnsafeRawBufferPointer(start: try #require(bitmap.data), count: paper.width * paper.height * 4)
        let paperRed = notationPixelMatches(raw, width: paper.width, height: paper.height,
            predicate: VectorPixelRedDominant).count
        let paperHash = notationRasterSHA256(raw)
        if !ownsTemporaryDirectory {
            let destination = try #require(CGImageDestinationCreateWithURL(
                directory.appendingPathComponent(name + "-paper.png") as CFURL,
                "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, paper, nil)
            #expect(CGImageDestinationFinalize(destination))
            let record: [String: Any] = [
                "sourceIDs": written.notationProjection.sourceNotes.map { $0.id.description },
                "writtenPitches": written.notationProjection.sourceNotes.map { String(describing: $0.writtenPitch) },
                "unpitched": written.notationProjection.sourceNotes.map { String(describing: $0.unpitched) },
                "unpitchedSources": source.notes.map { String(describing: $0.unpitched?.sourceReference) },
                "occurrenceEventCounts": written.notationProjection.performedOccurrences.map { $0.performanceEventIDs.count },
                "itemIDs": layout.items.map(\.id), "staffSteps": layout.items.map(\.staffStep),
                "scrollRed": scroll.red, "paperRed": paperRed, "paperRGBA": paperHash,
                "fallbacks": written.notationProjection.fallbacks.map { String(describing: $0) }
            ]
            try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
                .write(to: directory.appendingPathComponent(name + ".json"))
        }
        return .init(source: source, written: written, prepared: prepared, layout: layout, presentation: presentation,
            scroll: scroll, paperRed: paperRed, paperHash: paperHash)
    }

    @Test(arguments: [false, true])
    func unpitchedWrittenOnlyUsesActualPaperWithoutInventingPlayback(timewise: Bool) async throws {
        let root = timewise ? "timewise" : "partwise"
        let hidden = try await snapshot(UnpitchedNotationFixtures.pure(timewise: timewise, hidden: true),
            name: "pure-\(root)-hidden")
        let actual = try await snapshot(UnpitchedNotationFixtures.pure(timewise: timewise),
            name: "pure-\(root)-actual")
        #expect(hidden.scroll.red == 0)
        #expect(hidden.paperRed == 0)
        #expect(actual.source.notes.count == 2)
        #expect(actual.source.notes.allSatisfy { !$0.isRest && $0.writtenPitch == nil && $0.pianoMIDINote == nil })
        #expect(actual.written.notationProjection.sourceNotes.count == 2)
        #expect(actual.written.notationProjection.sourceNotes.allSatisfy { !$0.isRest && $0.writtenPitch == nil })
        #expect(actual.written.notationProjection.performedOccurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
        #expect(actual.written.notationProjection.fallbacks.isEmpty)
        await #expect(throws: ScorePreparationError.noPlayableNotes) {
            _ = try await ScorePreparationService().preparePerformanceSource(
                songID: UUID(), parsedScore: actual.source, options: .referencePlayback)
        }
        #expect(actual.layout.items.count == 2)
        #expect(actual.layout.items.map(\.staffStep) == [4, 4])
        #expect(actual.scroll.red > 0)
        #expect(actual.paperRed > 0)
    }
}

extension GrandStaffUnpitchedIntegrationTests {
    func performance(_ source: MusicXMLScore) async throws -> PreparedScorePerformance {
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "36F52316-3196-4FA6-8EBB-E1F8C734A5DC")!,
            parsedScore: source, options: .referencePlayback)
        let facts = try input.preparePerformance(
            handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        return try facts.project(performancePlan: facts.performancePlan)
    }

    @Test(arguments: [false, true])
    func unpitchedExplicitSymbolsKeepAccidentalDotsBeamAndTechnicalWithoutPitchState(timewise: Bool) async throws {
        let root = timewise ? "timewise" : "partwise"
        let actual = try await snapshot(UnpitchedNotationFixtures.components(timewise: timewise),
            name: "components-\(root)-actual", tick: ScoreTimebase.ticksPerQuarter)
        let omitted = try await snapshot(UnpitchedNotationFixtures.components(timewise: timewise, accidental: false),
            name: "components-\(root)-omitted", tick: ScoreTimebase.ticksPerQuarter)
        let items = actual.layout.items.sorted { $0.tick < $1.tick }
        #expect(items.count == 4)
        let target = try #require(items.first { $0.tick == ScoreTimebase.ticksPerQuarter })
        #expect(target.displayedAccidental?.written == ScoreWrittenAccidental(kind: .sharp))
        #expect(target.augmentationDots.count == 1)
        #expect(actual.layout.beams.count == 1)
        #expect(actual.layout.marks.contains { $0.attachedItemID == target.id })
        #expect(items.last?.displayedAccidental?.written == ScoreWrittenAccidental(kind: .natural))
        #expect(actual.source.notes[1].writtenPitch == nil)
        #expect(actual.source.notes[2].writtenPitch == nil)
        let performed = try await performance(actual.source)
        let control = try await performance(omitted.source)
        #expect(performed.performancePlan.noteEvents.map(\.midiNote) == [66, 65])
        #expect(performed.performancePlan.noteEvents == control.performancePlan.noteEvents)
        #expect(performed.performancePlan.controllerEvents == control.performancePlan.controllerEvents)
        #expect(performed.performancePlan.tempoEvents == control.performancePlan.tempoEvents)
        #expect(performed.performancePlan.annotations == control.performancePlan.annotations)
        #expect(performed.performancePlan.approximations == control.performancePlan.approximations)
        #expect(performed.performancePlan.physicalKeyPlan == control.performancePlan.physicalKeyPlan)
        #expect(performed.notationProjection.performedOccurrences.filter {
            $0.sourceNoteID.sourceOrdinal == 1 || $0.sourceNoteID.sourceOrdinal == 2
        }.allSatisfy { $0.performanceEventIDs.isEmpty })
        #expect(actual.scroll.hash != omitted.scroll.hash)
        #expect(actual.paperHash != omitted.paperHash)
    }
}
