import CoreGraphics
import MusicCore
import CryptoKit
import Diagnostics
import Foundation
import ImageIO
import MusicXML
@testable import PianoNotation
import Practice
@testable import HappyPianistAVP
import SwiftUI
import Testing

@MainActor
@Test
func grandStaffNotationStandardImageRendererMatchesVisualGolden() throws {
    let model = try visualNotationModel()
    let standard = try visualSnapshot(model: model)
    let expected = try visualGoldenLines()[0]

    #expect(standard.description == expected)
    #expect(standard.sampledInkPixelCount > 100)
}

private func visualGoldenLines() throws -> [String] {
    try String(
        contentsOf: testFixtureURL("NotationFidelity/visual.golden.txt"),
        encoding: .utf8
    )
    .split(whereSeparator: \.isNewline)
    .map(String.init)
}

private struct VisualNotationModel {
    let measureSpans: [ScoreMeasureSpan]
    let projection: ScoreNotationProjection
    let overlay: ScoreNotationProjection.Overlay
    let context: GrandStaffNotationContext
}

private struct VisualSnapshot {
    let name: String
    let width: Int
    let height: Int
    let hash: String
    let sampledInkPixelCount: Int

    var description: String {
        "\(name)|\(width)x\(height)|sha256=\(hash)|sampledInk=\(sampledInkPixelCount)"
    }
}

@MainActor
private func visualSnapshot(
    model: VisualNotationModel,
    scrollTick: Double = 960,
    preparedPresentation: GrandStaffNotationPresentation? = nil,
    imageURL: URL? = nil
) throws -> VisualSnapshot {
    try PianoNotationFont.register()
    let viewport = CGSize(width: 800, height: 320)
    let presentation = preparedPresentation ?? GrandStaffNotationPresentationViewModel().makePresentation(
        size: viewport,
        lineSpacing: 14,
        projection: model.projection,
        overlay: model.overlay,
        measureSpans: model.measureSpans,
        context: model.context,
        focusedHand: nil,
        scrollTick: scrollTick
    )
    // Research exports include the complete vertical canvas, not just the initial visible crop.
    let renderSize = imageURL == nil ? viewport : CGSize(width: viewport.width, height: presentation.viewportLayout.requiredHeight)
    let content = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(
            presentation: presentation,
            in: context,
            displayScale: 2
        )
    }
    .frame(width: renderSize.width, height: renderSize.height)
    .background(.white)
    .foregroundStyle(.black)
    .environment(\.colorScheme, .light)
    .environment(\.displayScale, 2)

    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: renderSize.width, height: renderSize.height)
    let name = "standard"
    var snapshot: VisualSnapshot?
    var wroteImage = imageURL == nil
    renderer.render(rasterizationScale: 1) { size, render in
        let width = Int(ceil(size.width))
        let height = Int(ceil(size.height))
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bitmap = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else { return }
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        render(bitmap)
        snapshot = normalizedSnapshot(name: name, bitmap: bitmap, width: width, height: height)
        if let imageURL,
           let image = bitmap.makeImage(),
           let destination = CGImageDestinationCreateWithURL(imageURL as CFURL, "public.png" as CFString, 1, nil)
        {
            CGImageDestinationAddImage(destination, image, nil)
            wroteImage = CGImageDestinationFinalize(destination)
        }
    }
    try #require(wroteImage, "Research image export failed")
    return try #require(snapshot)
}

private func normalizedSnapshot(
    name: String,
    bitmap: CGContext,
    width: Int,
    height: Int
) -> VisualSnapshot? {
    let byteCount = width * height * 4
    guard let data = bitmap.data else { return nil }
    let bytes = UnsafeRawBufferPointer(start: data, count: byteCount)

    let hash = SHA256.hash(data: Data(bytes)).map {
        let value = String($0, radix: 16)
        return value.count == 1 ? "0\(value)" : value
    }.joined()
    var sampledInkPixelCount = 0
    for offset in stride(from: 0, to: byteCount, by: 64) {
        if bytes[offset] < 250 || bytes[offset + 1] < 250 || bytes[offset + 2] < 250 {
            sampledInkPixelCount += 1
        }
    }
    return VisualSnapshot(
        name: name,
        width: width,
        height: height,
        hash: hash,
        sampledInkPixelCount: sampledInkPixelCount
    )
}

private func visualNotationModel() throws -> VisualNotationModel {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes>
          <divisions>4</divisions><key><fifths>1</fifths></key>
          <time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
          <clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef>
        </attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><stem>down</stem><staff>1</staff><notations><technical><fingering>1</fingering></technical></notations></note>
        <note><chord/><pitch><step>D</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><stem>down</stem><staff>1</staff></note>
        <note><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type><stem>up</stem><staff>1</staff><beam number="1">begin</beam></note>
        <note><pitch><step>F</step><alter>1</alter><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type><stem>up</stem><staff>1</staff><beam number="1">end</beam></note>
        <note><pitch><step>G</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>breve</type><staff>1</staff></note>
        <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <backup><duration>16</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>8</duration><voice>2</voice><type>half</type><stem>up</stem><staff>2</staff></note>
        <note><rest/><duration>8</duration><voice>2</voice><type>half</type><staff>2</staff></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser().parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let highlightedUpper = try #require(plan.noteEvents.first { $0.staff == 1 })
    let highlightedLower = try #require(plan.noteEvents.first { $0.staff == 2 })
    return VisualNotationModel(
        measureSpans: score.measures,
        projection: ScoreNotationProjection(plan: plan, sourceScore: score),
        overlay: ScoreNotationProjection.Overlay(
            activeEventIDs: [highlightedUpper.id, highlightedLower.id],
            activeTickRange: nil
        ),
        context: GrandStaffNotationContext(keySignatureFifths: 1, timeSignatureText: "4/4")
    )
}

// Private inputs are intentionally not distributed with the repository.
private let frozenScoreDigests = [
    "04f98b09eb01f58e6a1c11401404a2dba7c943c9b4a21121975a8eb3a6999716",
    "387a7a9f2b5d1b05bf42ba3720cdec33bae477e4d7edcdd526887029f969ddbe",
    "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085",
    "e610f8eab451d943d218ae890ad82724da786aa9090df143ed522f7b43998839",
    "eb40e0f61405bb86f3d0f316aad4a7bc833e857103374ffa952138d7396fbd32",
]

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_BASELINE_PROBE"] == "1"))
func notationRealScoreBaseline() async throws {
    let expected = frozenScoreDigests
    let scores = try baselineScoreURLs(expected: Set(expected))
    let service = PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter())
    let songID = try #require(UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211"))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let scoreSnapshot = MusicXMLScoreSnapshot()
    let eventSnapshot = PerformanceEventSnapshot()
    for digest in expected {
        let url = try #require(scores[digest], "Required frozen score missing: \(digest)")
        for (mode, options) in [("written", PracticePreparationOptions.practice), ("reference", .referencePlayback)] {
            let prepared = try await service.prepare(
                songID: songID, from: url,
                file: ImportedMusicXMLFile(fileName: url.lastPathComponent, storedURL: url,
                    importedAt: Date(timeIntervalSince1970: 0)),
                options: options
            )
            #expect(prepared.identity.scoreRevision == digest)
            let plan = prepared.performancePlan
            let tempoMap = MusicXMLTempoMap(performanceEvents: plan.tempoEvents)
            let timeline = AutoplayPerformanceTimeline.build(
                plan: plan, guideProjection: prepared.highlightGuides,
                stepProjection: prepared.steps, tempoMap: tempoMap, practiceHandMode: .both
            )
            let builder = PracticeSequencerSequenceBuilder()
            let schedule = builder.buildPerformanceEventSchedule(timeline: timeline, tempoMap: tempoMap, startTick: 0)
            let sequence = try builder.buildSequence(from: schedule)
            let attributes = try #require(prepared.attributeTimeline)
            let end = try #require(prepared.measureSpans.map(\.endTick).max())
            #expect(!plan.noteEvents.isEmpty)
            #expect(!sequence.midiData.isEmpty)
            #expect(sequence.durationSeconds > 0)
            let planHash = baselineDigest(try encoder.encode(plan))
            let sourceHash = baselineDigest(Data(scoreSnapshot.encode(prepared.scoreContext.sourceScore).utf8))
            let notationHash = baselineDigest(Data(scoreSnapshot.encodeNotation(prepared.notationProjection).utf8))
            let timelineHash = baselineDigest(Data(eventSnapshot.encodePerformanceContract(timeline).utf8))
            let eventsHash = baselineDigest(Data(eventSnapshot.encode(sequence.events).utf8))
            let midiHash = baselineDigest(sequence.midiData)
            print("NOTATION_BASELINE|\(digest)|\(mode)|notes=\(plan.noteEvents.count)|plan=\(planHash)|source=\(sourceHash)|notation=\(notationHash)|timeline=\(timelineHash)|events=\(eventsHash)|midi=\(midiHash)")
            for tick in [0, end / 2, max(0, end - 1)] {
                let model = VisualNotationModel(
                    measureSpans: prepared.measureSpans,
                    projection: prepared.notationProjection,
                    overlay: .init(activeEventIDs: [], activeTickRange: nil),
                    context: GrandStaffNotationContext(attributeTimeline: attributes, atTick: tick)
                )
                let snapshot = try visualSnapshot(model: model, scrollTick: Double(tick))
                #expect(snapshot.sampledInkPixelCount > 100)
                print("NOTATION_BASELINE_VISUAL|\(digest)|\(mode)|\(tick)|\(snapshot.description)")
            }
        }
    }
}

private func baselineScoreURLs(expected: Set<String>) throws -> [String: URL] {
    let resources = try #require(Bundle.main.resourceURL)
    let recital = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
    let roots = [resources.appending(path: "SeedScores"), recital.appending(path: "SeedScores")]
    var scores: [String: URL] = [:]
    for root in roots {
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        for case let url as URL in files where ["xml", "musicxml", "mxl"].contains(url.pathExtension.lowercased()) {
            let digest = baselineDigest(try Data(contentsOf: url))
            if expected.contains(digest) { scores[digest] = url }
        }
    }
    return scores
}

private func baselineDigest(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}

// Opt-in baseline only: private scores and rendered images never enter the repository.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_REFERENCE_PROBE"] == "1"))
func notationProfessionalReferenceProbe() async throws {
    let frozen = try baselineScoreURLs(expected: Set(frozenScoreDigests))
    let publicFiles = [
        "bach-invention-8.mxl", "chopin-nocturne-b49.mxl",
        "chopin-fantaisie-impromptu-op66.mxl", "debussy-arabesque-1.mxl",
        "extreme.musicxml",
    ]
    let samples = try frozenScoreDigests.map { digest in
        try #require(frozen[digest], "Missing frozen reference input")
    } + publicFiles.map { testFixtureURL("NotationFidelity/ReferenceScores/\($0)") }
    let output = FileManager.default.temporaryDirectory.appending(path: "PianoNotationReference", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    print("NOTATION_REFERENCE_OUTPUT|\(output.path)")
    let service = PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter())
    let songID = try #require(UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211"))
    let viewModel = GrandStaffNotationPresentationViewModel()
    for url in samples {
        let digest = baselineDigest(try Data(contentsOf: url))
        let parserStart = DispatchTime.now().uptimeNanoseconds
        do {
            let score = try MusicXMLParser().parse(fileURL: url)
            let parseMS = elapsedMilliseconds(since: parserStart)
            print("NOTATION_REFERENCE_SOURCE|\(digest)|notes=\(score.notes.count)|wedges=\(score.wedgeEvents.count)|pedals=\(score.pedalEvents.count)|octaves=\(score.octaveShiftEvents.count)|parse_ms=\(parseMS)")
            let prepareStart = DispatchTime.now().uptimeNanoseconds
            let model: VisualNotationModel
            let timeline: ScoreAttributeTimeline
            let preparationMode: String
            do {
                let prepared = try await service.prepare(
                    songID: songID, from: url,
                    file: ImportedMusicXMLFile(fileName: url.lastPathComponent, storedURL: url,
                        importedAt: Date(timeIntervalSince1970: 0)),
                    options: .practice
                )
                timeline = try #require(prepared.attributeTimeline)
                model = VisualNotationModel(
                    measureSpans: prepared.measureSpans,
                    projection: prepared.notationProjection, overlay: .empty,
                    context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
                )
                preparationMode = "product"
            } catch {
                // Record the actual product failure, then independently examine the written-score
                // adapter. A source-only image must not be mistaken for a successful import.
                print("NOTATION_REFERENCE_PREPARATION_FAILURE|\(digest)|\(error)")
                Issue.record("Reference product preparation failed: \(digest): \(error)")
                timeline = ScoreAttributeTimeline(
                    timeSignatureEvents: score.timeSignatureEvents,
                    keySignatureEvents: score.keySignatureEvents, clefEvents: score.clefEvents
                )
                model = VisualNotationModel(
                    measureSpans: score.measures,
                    projection: ScoreNotationProjection(plan: makeTestScorePerformancePlan(from: score), sourceScore: score),
                    overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
                )
                preparationMode = "source-only"
            }
            let prepareMS = elapsedMilliseconds(since: prepareStart)
            let layoutStart = DispatchTime.now().uptimeNanoseconds
            let preparedLayout = try await viewModel.prepareOffMain(
                input: .init(projection: model.projection, measureSpans: model.measureSpans)
            )
            let layoutMS = elapsedMilliseconds(since: layoutStart)
            let fallbackCounts = Dictionary(grouping: model.projection.fallbacks, by: { $0.reason.rawValue })
                .mapValues(\.count)
            let marks = Dictionary(grouping: model.projection.marks, by: { String(describing: $0.kind) })
                .mapValues(\.count)
            let end = try #require(model.measureSpans.map(\.endTick).max())
            print("NOTATION_REFERENCE_PROJECTION|\(digest)|mode=\(preparationMode)|source_notes=\(model.projection.sourceNotes.count)|occurrences=\(model.projection.performedOccurrences.count)|marks=\(marks.sorted(by: { $0.key < $1.key }))|fallbacks=\(fallbackCounts.sorted(by: { $0.key < $1.key }))|prepare_ms=\(prepareMS)|layout_prepare_ms=\(layoutMS)")
            var anchors: Set<Int> = [0, end / 2, max(0, end - 1)]
            if let firstWedge = score.wedgeEvents.first { anchors.insert(firstWedge.tick) }
            for tick in anchors.sorted() {
                let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
                let scrollStart = DispatchTime.now().uptimeNanoseconds
                let presentation = viewModel.makePresentation(
                    size: CGSize(width: 800, height: 320), lineSpacing: 14,
                    prepared: preparedLayout, overlay: .empty, context: context,
                    focusedHand: nil, scrollTick: Double(tick)
                )
                let scrollMS = elapsedMilliseconds(since: scrollStart)
                let layout = presentation.notationLayout
                let imageURL = output.appending(path: "\(digest)-\(tick).png")
                let renderStart = DispatchTime.now().uptimeNanoseconds
                let snapshot = try visualSnapshot(model: model, scrollTick: Double(tick),
                    preparedPresentation: presentation, imageURL: imageURL)
                let renderMS = elapsedMilliseconds(since: renderStart)
                let measures = model.measureSpans.filter { $0.startTick <= tick && tick < $0.endTick }
                    .map(\.sourceMeasureNumberToken)
                print("NOTATION_REFERENCE_VISUAL|\(digest)|tick=\(tick)|measures=\(measures)|items=\(layout.items.count)|rests=\(layout.rests.count)|marks=\(layout.marks.count)|ties=\(layout.ties.count)|slurs=\(layout.slurs.count)|tuplets=\(layout.tuplets.count)|beams=\(layout.beams.count)|scroll_ms=\(scrollMS)|raster_and_write_ms=\(renderMS)|\(snapshot.description)")
                #expect(snapshot.sampledInkPixelCount > 100)
            }
        } catch {
            print("NOTATION_REFERENCE_FAILURE|\(digest)|\(error)")
            Issue.record("Reference source or rendering failed: \(digest): \(error)")
        }
    }
}

private func elapsedMilliseconds(since start: UInt64) -> Double {
    Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}
