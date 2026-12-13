import CoreGraphics
import MusicCore
import ScorePerformance
import CryptoKit
import Foundation
import ImageIO
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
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

private struct ChromaticInk {
    var red = 0
    var green = 0
    var blue = 0
    var blueOverGreen = 0
    var yellow = 0
    var cyan = 0

    mutating func add(red r: Int, green g: Int, blue b: Int) {
        red += max(0, r - max(g, b))
        green += max(0, g - max(r, b))
        blue += max(0, b - max(r, g))
        // Blue ink blended with red can remain red-dominant; red and gray have equal green and blue.
        blueOverGreen += max(0, b - g)
        yellow += max(0, min(r, g) - b)
        cyan += max(0, min(g, b) - r)
    }
}

private struct VisualSnapshot {
    let name: String
    let width: Int
    let height: Int
    let hash: String
    let sampledInkPixelCount: Int
    let chromaticInk: ChromaticInk?
    let pixels: Data?
    let contentTranslation: CGPoint?

    var description: String {
        "\(name)|\(width)x\(height)|sha256=\(hash)|sampledInk=\(sampledInkPixelCount)"
    }
}

@MainActor
private func visualSnapshot(
    model: VisualNotationModel,
    scrollTick: Double = 960,
    preparedPresentation: GrandStaffNotationPresentation? = nil,
    imageURL: URL? = nil,
    viewport: CGSize = CGSize(width: 800, height: 320),
    fullCanvas: Bool = false,
    inspectColors: Bool = false,
    capturePixels: Bool = false,
    colorScheme: ColorScheme = .light
) throws -> VisualSnapshot {
    try PianoNotationFont.register()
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
    let renderSize = (fullCanvas || imageURL != nil)
        ? CGSize(width: viewport.width, height: presentation.viewportLayout.requiredHeight)
        : viewport
    var contentTranslation: CGPoint?
    let content = Canvas { context, _ in
        contentTranslation = GrandStaffNotationRenderer().draw(
            presentation: presentation,
            in: context,
            displayScale: 2
        )
    }
    .frame(width: renderSize.width, height: renderSize.height)
    .background(colorScheme == .dark ? Color.black : Color.white)
    .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
    .environment(\.colorScheme, colorScheme)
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
        bitmap.setFillColor(CGColor(gray: colorScheme == .dark ? 0 : 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        render(bitmap)
        snapshot = normalizedSnapshot(name: name, bitmap: bitmap, width: width, height: height,
            inspectColors: inspectColors, capturePixels: capturePixels, contentTranslation: contentTranslation)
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
    height: Int,
    inspectColors: Bool,
    capturePixels: Bool,
    contentTranslation: CGPoint?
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
    var ink: ChromaticInk?
    if inspectColors {
        var measured = ChromaticInk()
        for offset in stride(from: 0, to: byteCount, by: 4) {
            measured.add(red: Int(bytes[offset]), green: Int(bytes[offset + 1]), blue: Int(bytes[offset + 2]))
        }
        ink = measured
    }
    return VisualSnapshot(
        name: name,
        width: width,
        height: height,
        hash: hash,
        sampledInkPixelCount: sampledInkPixelCount,
        chromaticInk: ink,
        pixels: capturePixels ? Data(bytes) : nil,
        contentTranslation: contentTranslation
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
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let highlightedUpper = try #require(plan.noteEvents.first { $0.staff == 1 })
    let highlightedLower = try #require(plan.noteEvents.first { $0.staff == 2 })
    return VisualNotationModel(
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
            plan: plan, sourceScore: score, performedScore: score),
        overlay: ScoreNotationProjection.Overlay(
            activeEventIDs: [highlightedUpper.id, highlightedLower.id],
            activeTickRange: nil
        ),
        context: GrandStaffNotationContext(keySignatures: [1: .init(fifths: 1), 2: .init(fifths: 1)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)])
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
    let service = ScorePreparationService()
    let songID = try #require(UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211"))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let scoreSnapshot = MusicXMLScoreSnapshot()
    let eventSnapshot = PerformanceEventSnapshot()
    for digest in expected {
        let url = try #require(scores[digest], "Required frozen score missing: \(digest)")
        for (mode, options) in [("written", ScorePreparationOptions.written), ("reference", .referencePlayback)] {
            let prepared = try await prepareTestScorePerformance(
                songID: songID, from: url, options: options, preparation: service
            )
            #expect(prepared.identity.scoreRevision == digest)
            let plan = prepared.performancePlan
            let tempoMap = ScoreTempoMap(performanceEvents: plan.tempoEvents)
            let timeline = ScorePerformanceTimeline.build(
                plan: plan, tempoMap: tempoMap, handSelection: .both
            )
            let builder = RecitalMIDISequenceBuilder()
            let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: tempoMap.timeSeconds(atTick:), startTick: 0).channelEvents(tickToSeconds: tempoMap.timeSeconds(atTick:))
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

private final class NotationReferenceBundleAnchor: NSObject {}

// Opt-in baseline: research scores are local LFS inputs; rendered images are not tracked.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_REFERENCE_PROBE"] == "1"))
func notationProfessionalReferenceProbe() async throws {
    let frozen = try baselineScoreURLs(expected: Set(frozenScoreDigests))
    let originalSatie = try #require(Bundle(for: NotationReferenceBundleAnchor.self)
        .url(forResource: "satie-gymnopedie-1.original", withExtension: "musicxml"))
    #expect(baselineDigest(try Data(contentsOf: originalSatie)) ==
        "d589f95df335932a9e2db54d7ca9cd68110c60beaaa4a55aa23b0745bd6a6f60")
    let publicFiles = [
        "bach-invention-8.mxl", "chopin-nocturne-b49.mxl",
        "chopin-fantaisie-impromptu-op66.mxl", "debussy-arabesque-1.mxl",
        "extreme.musicxml", "note-semantics.musicxml", "direction-semantics.musicxml",
    ]
    let samples = try frozenScoreDigests.map { digest in
        try #require(frozen[digest], "Missing frozen reference input")
    } + [originalSatie] + publicFiles.map { testFixtureURL("NotationFidelity/ReferenceScores/\($0)") }
    let output = FileManager.default.temporaryDirectory.appending(path: "PianoNotationReference", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    print("NOTATION_REFERENCE_OUTPUT|\(output.path)")
    let service = ScorePreparationService()
    let songID = try #require(UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211"))
    let viewModel = GrandStaffNotationPresentationViewModel()
    for url in samples {
        let digest = baselineDigest(try Data(contentsOf: url))
        let parserStart = DispatchTime.now().uptimeNanoseconds
        do {
            let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: url)
            let parseMS = elapsedMilliseconds(since: parserStart)
            if digest == "d589f95df335932a9e2db54d7ca9cd68110c60beaaa4a55aa23b0745bd6a6f60" {
                verifySatieWedgeIdentity(score, original: true)
            } else if digest == "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085" {
                verifySatieWedgeIdentity(score, original: false)
            }
            print("NOTATION_REFERENCE_SOURCE|\(digest)|notes=\(score.notes.count)|wedges=\(score.wedgeEvents.count)|pedals=\(score.pedalEvents.count)|octaves=\(score.octaveShiftEvents.count)|parse_ms=\(parseMS)")
            let prepareStart = DispatchTime.now().uptimeNanoseconds
            let model: VisualNotationModel
            let timeline: ScoreAttributeTimeline
            let preparationMode: String
            do {
                let prepared = try await prepareTestScorePerformance(
                    songID: songID, from: url, options: .written, preparation: service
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
                timeline = MusicXMLCoreMapping.attributeTimeline(score)
                model = VisualNotationModel(
                    measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
                    projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
            plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score),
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
            if ProcessInfo.processInfo.environment["NOTATION_REFERENCE_SWEEP"] == "1" {
                referenceScrollSweep(digest: digest, model: model, timeline: timeline,
                    prepared: preparedLayout, viewModel: viewModel)
            }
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

// Independently transcribed from the two frozen MusicXML documents: source
// measure, direction ordinal, and kind, in document order.
private func verifySatieWedgeIdentity(_ score: MusicXMLScore, original: Bool) {
    let measures = [5, 7, 7, 9, 13, 15, 16, 19, 22, 24, 25, 26,
                    26, 28, 29, 30, 32, 33, 36, 38, 40, 41, 44, 47]
    let ordinals = original
        ? [1, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        : [3, 3, 4, 4, 4, 3, 2, 3, 2, 3, 2, 3, 4, 3, 2, 3, 3, 3, 2, 4, 3, 3, 2, 5]
    let starts: [MusicXMLWedgeKind] = [.crescendoStart, .diminuendoStart,
        .crescendoStart, .diminuendoStart, .crescendoStart, .diminuendoStart,
        .crescendoStart, .diminuendoStart, .crescendoStart, .diminuendoStart,
        .crescendoStart, .diminuendoStart]
    #expect(score.wedgeEvents.count == measures.count)
    for (index, event) in score.wedgeEvents.enumerated() where index < measures.count {
        #expect(event.sourceID?.sourceMeasureNumberToken == String(measures[index]))
        #expect(event.sourceID?.sourceMeasureIndex == measures[index])
        #expect(event.sourceID?.sourceOrdinal == ordinals[index])
        #expect(event.kind == (index.isMultiple(of: 2) ? starts[index / 2] : .stop))
        #expect(event.scope.staff == 1)
        #expect(event.normalizedNumberToken == "1")
        #expect(event.performedID?.sourceID == event.sourceID)
    }
    #expect(Set(score.wedgeEvents.compactMap(\.sourceID)).count == measures.count)
}

private struct NotationVisualRuleProbe: Sendable, CustomStringConvertible {
    let rule: String
    let file: String
    let source: String
    let control: String
    var additionalRemovals: [String] = []
    var secondMeasure = false
    var expectsDifference = true
    var description: String { rule }
}

private let wedgeVisualRuleProbe = NotationVisualRuleProbe(rule: "T2 wedge span and clipping", file: "extreme", source: "<direction placement=\"above\"><direction-type><wedge type=\"crescendo\" number=\"1\" spread=\"0\" niente=\"yes\" line-type=\"solid\" default-y=\"18\"/></direction-type><voice>1</voice><staff>1</staff></direction>", control: "", additionalRemovals: ["<direction placement=\"above\"><direction-type><wedge type=\"continue\" number=\"1\" spread=\"12\"/></direction-type><voice>1</voice><staff>1</staff></direction>", "<direction placement=\"above\"><direction-type><wedge type=\"stop\" number=\"1\" spread=\"15\"/></direction-type><voice>1</voice><staff>1</staff></direction>"])

private let cautionaryAccidentalProbe = NotationVisualRuleProbe(rule: "T3 cautionary parentheses", file: "note-semantics", source: "cautionary=\"yes\" parentheses=\"yes\"", control: "cautionary=\"no\" parentheses=\"no\"")

private let fermataVisualRuleProbes: [NotationVisualRuleProbe] = [
    .init(rule: "T4 hidden notation", file: "direction-semantics", source: "<notations print-object=\"no\"><fermata>normal</fermata></notations>", control: "", secondMeasure: true, expectsDifference: false),
    .init(rule: "T3 square fermata", file: "note-semantics", source: "type=\"inverted\">square</fermata>", control: "type=\"inverted\">normal</fermata>"),
    .init(rule: "T3 inverted fermata", file: "note-semantics", source: "type=\"inverted\">square</fermata>", control: "type=\"upright\">square</fermata>"),
]

private let trillVisualRuleProbe: NotationVisualRuleProbe = .init(rule: "T3 trill", file: "note-semantics", source: "<ornaments><trill-mark placement=\"above\"/></ornaments>", control: "")

private let restPositionVisualRuleProbe: NotationVisualRuleProbe = .init(rule: "T3 rest position", file: "note-semantics", source: "<rest><display-step>A</display-step><display-octave>5</display-octave></rest>", control: "<rest/>", secondMeasure: true)

private let graceSlashVisualRuleProbe: NotationVisualRuleProbe = .init(rule: "T3 grace slash", file: "note-semantics", source: "slash=\"yes\"", control: "slash=\"no\"", secondMeasure: true)

private let notationVisualRuleProbes: [NotationVisualRuleProbe] = [
    .init(rule: "T4 sfz", file: "direction-semantics", source: "<direction placement=\"below\"><direction-type><dynamics><sfz/></dynamics></direction-type><staff>1</staff></direction>", control: ""),
    .init(rule: "T4 metronome parentheses", file: "direction-semantics", source: "parentheses=\"yes\"", control: "parentheses=\"no\""),
    .init(rule: "T4 octave line", file: "direction-semantics", source: "<direction placement=\"above\"><direction-type><octave-shift type=\"down\" size=\"8\" number=\"2\"/></direction-type><staff>1</staff></direction>", control: "", additionalRemovals: ["<direction placement=\"above\"><direction-type><octave-shift type=\"stop\" size=\"8\" number=\"2\"/></direction-type><staff>1</staff></direction>"]),
    .init(rule: "T4 sostenuto", file: "direction-semantics", source: "<direction placement=\"below\"><direction-type><pedal type=\"sostenuto\" number=\"2\" line=\"yes\" sign=\"yes\"/></direction-type><staff>2</staff></direction>", control: "", additionalRemovals: ["<direction placement=\"below\"><direction-type><pedal type=\"stop\" number=\"2\" line=\"yes\" sign=\"no\"/></direction-type><staff>2</staff></direction>"]),
    .init(rule: "T4 pedal line and sign", file: "direction-semantics", source: "line=\"yes\" sign=\"no\"", control: "line=\"no\" sign=\"yes\"", secondMeasure: true),
    .init(rule: "T4 double barline", file: "direction-semantics", source: "<bar-style>light-light</bar-style>", control: "<bar-style>regular</bar-style>"),
    .init(rule: "T4 common time sign", file: "direction-semantics", source: " symbol=\"common\"", control: ""),
]

// Explicit Red gate until the corresponding implementation tasks repair each
// rule. Source and control are schema-checked outside the simulator; the only
// changed token must result in a different picture (or no picture for hidden
// notation). A different hash alone is not the final semantic acceptance test.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1"),
      arguments: notationVisualRuleProbes)
private func notationSourceRuleChangesPixels(_ probe: NotationVisualRuleProbe) throws {
    try compareNotationSourceRulePixels(probe)
}

@MainActor
private func compareNotationSourceRulePixels(_ probe: NotationVisualRuleProbe) throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/\(probe.file).musicxml")
    let source = try String(contentsOf: url, encoding: .utf8)
    try #require(source.contains(probe.source), "Probe source token missing")
    var control = source.replacingOccurrences(of: probe.source, with: probe.control)
    for token in probe.additionalRemovals {
        try #require(control.contains(token), "Paired source token missing")
        control = control.replacingOccurrences(of: token, with: "")
    }
    #expect(source != control)
    let tick = (probe.secondMeasure ? 5 : 2) * ScoreTimebase.ticksPerQuarter
    let sourceModel = try ruleVisualModel(xml: source, tick: tick)
    let controlModel = try ruleVisualModel(xml: control, tick: tick)
    let viewport = CGSize(width: 1600, height: 320)
    let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
    let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
    print("NOTATION_RULE_PROBE|\(probe.rule)|source=\(actual.hash)|control=\(comparison.hash)")
    #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
    #expect((actual.hash != comparison.hash) == probe.expectsDifference, Comment(rawValue: probe.rule))
}

@MainActor
@Test(arguments: fermataVisualRuleProbes)
private func notationFermataSourceRuleChangesPixels(_ probe: NotationVisualRuleProbe) throws {
    try compareNotationSourceRulePixels(probe)
}

@MainActor
@Test
func notationExtremeWedgesRetainSourceIdentityAndVisibleInk() throws {
    let extreme = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/extreme.musicxml"))
    #expect(extreme.wedgeEvents.count == 5)
    #expect(Set(extreme.wedgeEvents.compactMap(\.endpointID)).count == 5)
    #expect(Set(extreme.wedgeEvents.compactMap { $0.scope.voice }) == Set([1, 2]))
    let pairing = MusicXMLWedgePairing(events: extreme.wedgeEvents)
    #expect(pairing.issues.isEmpty)
    #expect(pairing.spans.count == 2)
    #expect(pairing.spans.flatMap(\.continuationIndices).count == 1)
    try compareNotationSourceRulePixels(wedgeVisualRuleProbe)
}

@MainActor
@Test
func notationFeatheredBeamsPreserveWrittenFanAndTiming() throws {
    // The historical probe has only one beam level, hence no secondary line to fan.
    try compareNotationSourceRulePixels(.init(rule: "T3 single beam must not invent secondary ink",
        file: "note-semantics", source: " fan=\"accel\"", control: "", expectsDifference: false))
    let url = testFixtureURL("NotationFidelity/ReferenceScores/feathered-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let names = ["accel", "rit", "mixed", "parallel", "stop", "secondary"]
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationFeatheredBeam")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_FEATHERED_BEAM_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    for (index, name) in names.enumerated() {
        let start = try #require(xml.range(of: "<measure number=\"\(index + 1)\">"))
        let end = try #require(xml.range(of: "</measure>", range: start.upperBound..<xml.endIndex))
        let range = start.lowerBound..<end.upperBound
        let measure = String(xml[range])
        let stripped = measure.replacingOccurrences(of: " fan=\"[^\"]+\"", with: "", options: .regularExpression)
        #expect(stripped != measure)
        var control = xml
        control.replaceSubrange(range, with: stripped)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        #expect(makeTestScorePerformancePlan(from: controlScore).noteEvents == plan.noteEvents)
        let tick = index * ScoreTimebase.ticksPerQuarter + ScoreTimebase.ticksPerQuarter / 2
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let sourceURL = width == 800 ? output?.appending(path: "\(name)-source.png") : nil
            let controlURL = width == 800 ? output?.appending(path: "\(name)-control.png") : nil
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick),
                imageURL: sourceURL, viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick),
                imageURL: controlURL, viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect((actual.hash != comparison.hash) == (name != "parallel"), Comment(rawValue: "\(name) \(width)"))
            print("NOTATION_FEATHERED_BEAM_PROBE|\(name)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationCrossMeasureBeamOccurrencesKeepHiddenFanAndContinuousInk() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/cross-measure-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let parallel = xml.replacingOccurrences(of: " fan=\"accel\"", with: "")
    let barline = try #require(xml.range(of: "</measure>"))
    let continuation = "<beam number=\"1\">continue</beam><beam number=\"2\">continue</beam>"
    let end = continuation.replacingOccurrences(of: "continue", with: "end")
    let begin = continuation.replacingOccurrences(of: "continue", with: "begin")
    var first = String(xml[..<barline.lowerBound])
    var second = String(xml[barline.lowerBound...])
    let previous = try #require(first.range(of: continuation, options: .backwards))
    let following = try #require(second.range(of: continuation))
    first.replaceSubrange(previous, with: end)
    second.replaceSubrange(following, with: begin)
    let split = first + second

    func model(_ input: String, tick: Int) throws -> (VisualNotationModel, ScorePerformancePlan) {
        let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(input.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
        let timeline = MusicXMLCoreMapping.attributeTimeline(expanded)
        return (VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection,
            overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)), plan)
    }

    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationBeamOccurrences")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_BEAM_OCCURRENCE_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    for pass in 0..<2 {
        let tick = (pass * 2 + 1) * ScoreTimebase.ticksPerQuarter
        let (source, plan) = try model(xml, tick: tick)
        let (withoutFan, parallelPlan) = try model(parallel, tick: tick)
        let (withoutContinuousGroup, splitPlan) = try model(split, tick: tick)
        #expect(plan.noteEvents == parallelPlan.noteEvents)
        #expect(plan.noteEvents == splitPlan.noteEvents)
        let geometry = GrandStaffNotationLayoutService().makeLayout(projection: source.projection,
            measureSpans: source.measureSpans, viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        #expect(geometry.beams.count == 2)
        #expect(geometry.beams.allSatisfy { $0.chordIDs.count == 7 && $0.fanSpacingByChordID.count == 7 })
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let prefix = "pass-\(pass)"
            let actual = try visualSnapshot(model: source, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "\(prefix)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let flat = try visualSnapshot(model: withoutFan, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "\(prefix)-parallel.png") : nil,
                viewport: viewport, fullCanvas: true)
            let disconnected = try visualSnapshot(model: withoutContinuousGroup, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "\(prefix)-split.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && flat.sampledInkPixelCount > 100 && disconnected.sampledInkPixelCount > 100)
            #expect(actual.hash != flat.hash)
            #expect(actual.hash != disconnected.hash)
            print("NOTATION_BEAM_OCCURRENCE_PROBE|pass=\(pass)|width=\(width)|source=\(actual.hash)|parallel=\(flat.hash)|split=\(disconnected.hash)")
        }
    }
}

@MainActor
@Test
func notationFingeringSubstitutionAndAlternateMarksUseVisibleInk() throws {
    try compareNotationSourceRulePixels(.init(rule: "T3 finger substitution", file: "note-semantics",
        source: "substitution=\"yes\"", control: "substitution=\"no\""))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/fingering-notation.musicxml"), encoding: .utf8)
    let controls = [
        ("substitution", xml.replacingOccurrences(of: "substitution=\"yes\"", with: "substitution=\"no\"")),
        ("alternate", xml.replacingOccurrences(of: "alternate=\"yes\"", with: "alternate=\"no\"")),
        ("hidden", xml.replacingOccurrences(of: " print-object=\"no\"", with: ""))
    ]
    for (rule, control) in controls {
        let tick = rule == "hidden" ? 2 * ScoreTimebase.ticksPerQuarter : 0
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash, "\(rule) \(width)")
            print("NOTATION_FINGERING_PROBE|\(rule)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationNonArpeggiateBracketsPreserveWrittenEndpoints() throws {
    try compareNotationSourceRulePixels(.init(
        rule: "T3 non-arpeggiate", file: "note-semantics",
        source: "<notations><non-arpeggiate type=\"bottom\" number=\"1\"/></notations>",
        control: "", additionalRemovals: ["<notations><non-arpeggiate type=\"top\" number=\"1\"/></notations>"],
        secondMeasure: true
    ))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/non-arpeggiate-notation.musicxml"), encoding: .utf8)
    let control = xml.replacingOccurrences(of: "<non-arpeggiate[^>]*/>", with: "", options: .regularExpression)
    for tick in [0, ScoreTimebase.ticksPerQuarter] {
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash)
            print("NOTATION_NONARPEGGIATE_PROBE|tick=\(tick)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationDoubleTremolosPreserveDetachedStrokesAcrossWrittenOccurrences() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationDoubleTremolos")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_DOUBLE_TREMOLO_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let widths = [480.0, 800.0, 1600.0]
    func xml(type: String, duration: Int, stem: String, strokes: Int, hidden: Bool) -> String {
        let attrs = hidden ? " print-object=\"no\"" : ""
        func note(_ step: String, role: String) -> String {
            """
            <note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>\(duration)</duration><voice>1</voice>
            <type>\(type)</type><time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>
            <stem>\(stem)</stem><staff>1</staff><notations\(attrs)><ornaments><tremolo type="\(role)">\(strokes)</tremolo></ornaments></notations></note>
            """
        }
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1" implicit="yes"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        \(note("C", role: "start"))\(note("G", role: "stop"))</measure></part></score-partwise>
        """
    }
    let variants = [("half", 4, "up"), ("half", 4, "down"), ("whole", 8, "none"), ("eighth", 1, "up"), ("eighth", 1, "down")]
    for (type, duration, stem) in variants {
        let tick = duration * ScoreTimebase.ticksPerQuarter / 8
        var hashes: [Double: Set<String>] = [:]
        for strokes in 0...8 {
            let source = try ruleVisualModel(xml: xml(type: type, duration: duration, stem: stem, strokes: strokes, hidden: false), tick: tick)
            let control = try ruleVisualModel(xml: xml(type: type, duration: duration, stem: stem, strokes: strokes, hidden: true), tick: tick)
            for width in widths {
                let viewport = CGSize(width: width, height: 320)
                let prefix = "\(type)-\(stem)-\(strokes)"
                let actual = try visualSnapshot(model: source, scrollTick: Double(tick),
                    imageURL: width == 800 ? output?.appending(path: "\(prefix).png") : nil,
                    viewport: viewport, fullCanvas: true)
                let hidden = try visualSnapshot(model: control, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
                #expect(actual.sampledInkPixelCount > 100 && hidden.sampledInkPixelCount > 100)
                #expect((actual.hash == hidden.hash) == (strokes == 0))
                #expect(hashes[width, default: []].insert(actual.hash).inserted)
                print("NOTATION_DOUBLE_TREMOLO_PROBE|type=\(type)|stem=\(stem)|count=\(strokes)|width=\(width)|source=\(actual.hash)|hidden=\(hidden.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 9 })
    }
    let fixture = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/double-tremolo-notation.musicxml"), encoding: .utf8)
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let comparison = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: comparison)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: control).associatingPerformance(
        plan: controlPlan, sourceScore: control, performedScore: comparison)
    let timeline = MusicXMLCoreMapping.attributeTimeline(expanded)
    try #require(expanded.measures.count == 4)
    for (index, measure) in expanded.measures.enumerated() {
        let range = measure.startTick..<measure.endTick
        let tick = measure.startTick + (measure.endTick - measure.startTick) / 2
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let model = VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection, overlay: overlay, context: context)
        let hidden = VisualNotationModel(measureSpans: comparison.measures.map(MusicXMLCoreMapping.measure), projection: controlProjection, overlay: overlay, context: context)
        for width in widths {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let stripped = try visualSnapshot(model: hidden, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-control.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && stripped.sampledInkPixelCount > 100)
            #expect(actual.hash != stripped.hash)
            print("NOTATION_DOUBLE_TREMOLO_PROBE|measure=\(index)|width=\(width)|source=\(actual.hash)|hidden=\(stripped.hash)")
        }
    }
}

@MainActor
@Test
func notationSingleTremolosRetainStrokeCountAndUnmeasuredGlyphs() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationSingleTremolos")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_SINGLE_TREMOLO_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    let widths = [480.0, 800.0, 1600.0]
    func xml(stem: String, mark: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(stem)</stem><staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(mark)</ornaments></notations></note>
        <note><rest/><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note></measure></part></score-partwise>
        """
    }
    for stem in ["up", "down"] {
        let absent = try ruleVisualModel(xml: xml(stem: stem, mark: ""), tick: 0)
        var hashes: [Double: Set<String>] = [:]
        for count in 0...8 {
            let mark = "<tremolo type=\"single\">\(count)</tremolo>"
            let model = try ruleVisualModel(xml: xml(stem: stem, mark: mark), tick: 0)
            let hidden = try ruleVisualModel(xml: xml(stem: stem, mark: mark, hidden: true), tick: 0)
            for width in widths {
                let viewport = CGSize(width: width, height: 320)
                let actual = try visualSnapshot(model: model, scrollTick: 0,
                    imageURL: width == 800 ? output?.appending(path: "\(stem)-\(count).png") : nil,
                    viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hidden, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let control = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(actual.sampledInkPixelCount > 100 && control.sampledInkPixelCount > 100)
                #expect(invisible.hash == control.hash)
                #expect((actual.hash == control.hash) == (count == 0))
                #expect(hashes[width, default: []].insert(actual.hash).inserted)
                print("NOTATION_SINGLE_TREMOLO_PROBE|stem=\(stem)|count=\(count)|width=\(width)|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 9 })
    }

    let fixture = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/single-tremolo-notation.musicxml"), encoding: .utf8)
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.utf8))
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let comparison = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: comparison)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: hidden).associatingPerformance(
        plan: controlPlan, sourceScore: hidden, performedScore: comparison)
    let timeline = MusicXMLCoreMapping.attributeTimeline(expanded)
    try #require(expanded.measures.count == 10)
    for (index, measure) in expanded.measures.enumerated() {
        let range = measure.startTick..<measure.endTick
        let tick = measure.startTick + (measure.endTick - measure.startTick) / 2
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let model = VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection, overlay: overlay, context: context)
        let control = VisualNotationModel(measureSpans: comparison.measures.map(MusicXMLCoreMapping.measure), projection: controlProjection, overlay: overlay, context: context)
        for width in widths {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let stripped = try visualSnapshot(model: control, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-control.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && stripped.sampledInkPixelCount > 100)
            #expect(actual.hash != stripped.hash)
            print("NOTATION_SINGLE_TREMOLO_PROBE|measure=\(index)|width=\(width)|source=\(actual.hash)|control=\(stripped.hash)")
        }
    }
}

@MainActor
@Test
func notationNestedTupletsPreserveOuterAndInnerLayersAcrossOccurrences() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/nested-tuplet-notation.musicxml"),
        encoding: .utf8)
    let control = xml.replacingOccurrences(
        of: "<tuplet\\s[^>]*number=\"7\"[^>]*?/>|<tuplet\\s[^>]*number=\"7\"[^>]*>[\\s\\S]*?</tuplet>",
        with: "", options: .regularExpression)
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let withoutOuter = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
    #expect(written.notes.count == 27 && withoutOuter.notes.count == 27)
    #expect(written.measures.count == 3 && withoutOuter.measures.count == 3)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let comparison = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: withoutOuter)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: comparison)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: plan, sourceScore: written, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: withoutOuter).associatingPerformance(
        plan: controlPlan, sourceScore: withoutOuter, performedScore: comparison)
    let timeline = MusicXMLCoreMapping.attributeTimeline(expanded)
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationNestedTuplets")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NESTED_TUPLET_OUTPUT|\(directory.path)")
        output = directory
    } else {
        output = nil
    }
    let measures = expanded.measures.map(MusicXMLCoreMapping.measure)
    try #require(measures.count == 6)
    for (index, measure) in measures.enumerated() {
        let range = measure.startTick..<measure.endTick
        let tick = measure.startTick + (measure.endTick - measure.startTick) / 2
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let model = VisualNotationModel(measureSpans: measures, projection: projection, overlay: overlay, context: context)
        let controlModel = VisualNotationModel(measureSpans: comparison.measures.map(MusicXMLCoreMapping.measure), projection: controlProjection,
            overlay: overlay, context: context)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, overlay: overlay,
            measureSpans: measures, viewportWidthStaffSpaces: 2_000, scrollTick: Double(tick))
        #expect(layout.tuplets.count == (index % 3 == 2 ? 2 : 3))
        #expect(layout.tuplets.filter { $0.numberToken != "7" }.allSatisfy { $0.nestingLevel == 0 })
        if index % 3 != 2 {
            #expect(layout.tuplets.first { $0.numberToken == "7" }?.nestingLevel == (index % 3 == 0 ? 1 : 0))
        }
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-source.png") : nil,
                viewport: viewport, fullCanvas: true)
            let stripped = try visualSnapshot(model: controlModel, scrollTick: Double(tick),
                imageURL: width == 800 ? output?.appending(path: "measure-\(index)-control.png") : nil,
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && stripped.sampledInkPixelCount > 100)
            #expect((actual.hash == stripped.hash) == (index % 3 == 2))
            print("NOTATION_NESTED_TUPLET_PROBE|measure=\(index)|width=\(width)|source=\(actual.hash)|control=\(stripped.hash)")
        }
    }
}

@MainActor
@Test
func notationTupletDisplayIsIndependentOfPerformedRatio() throws {
    try compareNotationSourceRulePixels(.init(
        rule: "T3 tuplet ratio", file: "note-semantics",
        source: "show-number=\"both\"", control: "show-number=\"actual\""
    ))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/tuplet-notation.musicxml"), encoding: .utf8)
    let probes: [(String, String, String)] = [
        ("hidden-number", "show-number=\"none\"", "show-number=\"actual\""),
        ("ratio", "show-number=\"both\"", "show-number=\"actual\""),
        ("unit-types", "show-type=\"both\"", "show-type=\"none\""),
        ("explicit-count", "<tuplet-number>5</tuplet-number>", "<tuplet-number>7</tuplet-number>"),
        ("dot", "<tuplet-dot/>", ""),
        ("curved", "bracket=\"yes\" show-number=\"both\"", "bracket=\"yes\" line-shape=\"curved\" show-number=\"both\""),
        ("bracket", "bracket=\"yes\" show-number=\"both\"", "bracket=\"no\" show-number=\"both\"")
    ]
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let tick = ScoreTimebase.ticksPerQuarter
    let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
    for (name, token, replacement) in probes {
        try #require(xml.components(separatedBy: token).count == 2)
        let control = xml.replacingOccurrences(of: token, with: replacement)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        #expect(makeTestScorePerformancePlan(from: controlScore).noteEvents == plan.noteEvents)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash, Comment(rawValue: name))
            print("NOTATION_TUPLET_PROBE|\(name)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationPrintoutControlsMatchIndependentInkControls() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/printout-notation.musicxml"), encoding: .utf8)
    let positive = xml.replacingOccurrences(of: "print-dot=\"no\"", with: "print-dot=\"yes\"")
        .replacingOccurrences(of: "print-leger=\"no\"", with: "print-leger=\"yes\"")
    let dotsOnly = xml.replacingOccurrences(of: "print-leger=\"no\"", with: "print-leger=\"yes\"")
    let ledgerOnly = xml.replacingOccurrences(of: "print-dot=\"no\"", with: "print-dot=\"yes\"")
    let omittedDots = dotsOnly.replacingOccurrences(of: "<dot/><dot/>", with: "")
    let defaultPrint = positive.replacingOccurrences(of: " print-dot=\"yes\"", with: "")
        .replacingOccurrences(of: " print-leger=\"yes\"", with: "")
    for tick in [0, 2 * ScoreTimebase.ticksPerQuarter, 4 * ScoreTimebase.ticksPerQuarter] {
        let variants = try [xml, positive, dotsOnly, ledgerOnly, omittedDots, defaultPrint].map {
            try ruleVisualModel(xml: $0, tick: tick)
        }
        for width in [480.0, 800.0, 1600.0] {
            for theme: ColorScheme in [.light, .dark] {
                let snapshots = try variants.map {
                    try visualSnapshot(model: $0, scrollTick: Double(tick),
                        viewport: CGSize(width: width, height: 320), fullCanvas: true, colorScheme: theme)
                }
                #expect(snapshots.allSatisfy { $0.sampledInkPixelCount > 100 })
                #expect(snapshots[1].hash == snapshots[5].hash)
                #expect(snapshots[2].hash == snapshots[4].hash)
                if tick == 0 {
                    #expect(snapshots[0].hash != snapshots[1].hash)
                    #expect(snapshots[2].hash != snapshots[1].hash)
                    #expect(snapshots[3].hash != snapshots[1].hash)
                    #expect(snapshots[0].hash != snapshots[2].hash)
                    #expect(snapshots[0].hash != snapshots[3].hash)
                }
                print("NOTATION_PRINTOUT|tick=\(tick)|width=\(width)|theme=\(theme)|hashes=\(snapshots.map(\.hash).joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationHiddenPrintoutComponentsDrawOnlyIndependentInk() throws {
    for isRest in [false, true] {
        let content = isRest
            ? "<rest><display-step>C</display-step><display-octave>6</display-octave></rest>"
            : "<pitch><step>C</step><alter>1</alter><octave>6</octave></pitch>"
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>4</divisions>
        <time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
        <note print-object="no" print-dot="yes" print-leger="yes">\(content)<duration>6</duration>
        <voice>1</voice><type>quarter</type><dot/>\(isRest ? "" : "<accidental>sharp</accidental>")</note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>8</duration><voice>1</voice><type>half</type></note>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type></note>
        </measure></part></score-partwise>
        """
        let model = try ruleVisualModel(xml: xml, tick: 0)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: viewport, lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0
            )
            let source = presentation.notationLayout
            let viewportLayout = presentation.viewportLayout
            func control(dots: Bool, ledger: Bool) -> GrandStaffNotationPresentation {
                let layout = GrandStaffNotationLayout(
                    items: source.items.filter { dots || $0.tick != 0 },
                    chords: source.chords,
                    rests: source.rests.filter { dots || $0.tick != 0 },
                    ties: source.ties, slurs: source.slurs, tuplets: source.tuplets,
                    barlines: source.barlines, beams: source.beams,
                    ledgerLines: source.ledgerLines.filter { ledger || $0.tick != 0 },
                    marks: source.marks, wedges: source.wedges, attributeChanges: source.attributeChanges,
                    context: source.context, doubleTremolos: source.doubleTremolos, noteLines: source.noteLines
                )
                return GrandStaffNotationPresentation(
                    notationLayout: layout, viewportLayout: viewportLayout,
                    focusedHand: presentation.focusedHand, chordsByID: presentation.chordsByID,
                    itemsByChordID: Dictionary(grouping: layout.items, by: { $0.chordID ?? "" }),
                    beamedChordIDs: presentation.beamedChordIDs,
                    defaultScrollAnchorY: presentation.defaultScrollAnchorY
                )
            }
            #expect(source.chords.allSatisfy { $0.tick != 0 })
            for theme: ColorScheme in [.light, .dark] {
                let snapshots = try [control(dots: false, ledger: false),
                    control(dots: true, ledger: false), control(dots: false, ledger: true),
                    presentation].map {
                    try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: $0,
                        viewport: viewport, fullCanvas: true, capturePixels: true, colorScheme: theme)
                }
                let blank = try #require(snapshots[0].pixels)
                let dots = try #require(snapshots[1].pixels)
                let ledger = try #require(snapshots[2].pixels)
                let combined = try #require(snapshots[3].pixels)
                let pixelWidth = snapshots[0].width
                var dotBounds = CGRect.null
                var ledgerRows = Set<Int>()
                var dotCount = 0
                var ledgerCount = 0
                var unexpectedPixels = 0
                for offset in stride(from: 0, to: blank.count, by: 4) {
                    let range = offset ..< offset + 4
                    let background = blank[range]
                    let dotChanged = dots[range] != background
                    let ledgerChanged = ledger[range] != background
                    let x = (offset / 4) % pixelWidth
                    let y = (offset / 4) / pixelWidth
                    if dotChanged {
                        dotCount += 1
                        dotBounds = dotBounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                    }
                    if ledgerChanged {
                        ledgerCount += 1
                        ledgerRows.insert(y)
                    }
                    if dotChanged && ledgerChanged
                        || combined[range] != (dotChanged ? dots[range] : ledger[range]) {
                        unexpectedPixels += 1
                    }
                }
                #expect(dotCount > 0)
                #expect(dotBounds.width < viewportLayout.lineSpacing && dotBounds.height < viewportLayout.lineSpacing)
                if isRest {
                    #expect(ledgerCount == 0)
                } else {
                    let rowGroups = ledgerRows.filter { !ledgerRows.contains($0 - 1) }.count
                    #expect(ledgerCount > 0)
                    #expect(rowGroups == 2)
                }
                #expect(unexpectedPixels == 0)
                print("NOTATION_HIDDEN_PRINTOUT|rest=\(isRest)|width=\(width)|theme=\(theme)|dot=\(dotCount)|dotBounds=\(dotBounds.size)|ledger=\(ledgerCount)|rows=\(ledgerRows.count)|unexpected=\(unexpectedPixels)|hashes=\(snapshots.map(\.hash).joined(separator: ","))")
            }
        }
    }
}



@MainActor
@Test
func notationWrittenBeamStylesUseIndependentLevelAndHookInk() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/cross-measure-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    func styled(_ primary: String, _ secondary: String) -> String {
        xml.replacingOccurrences(of: "<beam number=\"1\" fan=\"accel\">begin</beam>",
            with: "<beam number=\"1\" fan=\"accel\" color=\"\(primary)\" id=\"primary-beam\">begin</beam>")
            .replacingOccurrences(of: "<beam number=\"2\">begin</beam>",
            with: "<beam number=\"2\" color=\"\(secondary)\" id=\"secondary-beam\">begin</beam>")
    }
    let full = styled("#FF0000", "#0000FF")
    let halfPrimary = styled("#80FF0000", "#0000FF")
    let halfSecondary = styled("#FF0000", "#800000FF")
    let clearPrimary = styled("#00FF0000", "#0000FF")
    let clearSecondary = styled("#FF0000", "#000000FF")
    let idsOnly = full.replacingOccurrences(of: #" color="[^"]+""#, with: "", options: .regularExpression)
    for pass in 0..<2 {
        let tick = (pass * 2 + 1) * ScoreTimebase.ticksPerQuarter
        for (width, theme) in [(480, ColorScheme.light), (800, .dark), (1600, .light),
                               (480, .dark), (800, .light), (1600, .dark)] {
            func render(_ input: String) throws -> VisualSnapshot {
                let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(input.utf8))
                let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: expanded)
                let projection = try ScoreNotationProjection(sourceScore: source).associatingPerformance(
                    plan: plan, sourceScore: source, performedScore: expanded)
                let timeline = MusicXMLCoreMapping.attributeTimeline(expanded)
                let model = VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection,
                    overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick))
                return try visualSnapshot(model: model, scrollTick: Double(tick),
                    viewport: CGSize(width: width, height: 320), fullCanvas: true,
                    inspectColors: true, colorScheme: theme)
            }
            let base = try render(full)
            let halfRed = try render(halfPrimary)
            let halfBlue = try render(halfSecondary)
            let noRed = try render(clearPrimary)
            let noBlue = try render(clearSecondary)
            let onlyIDs = try render(idsOnly)
            let plain = try render(xml)
            let red = try #require(base.chromaticInk?.red)
            let blue = try #require(base.chromaticInk?.blueOverGreen)
            let reducedRed = try #require(halfRed.chromaticInk?.red)
            let reducedBlue = try #require(halfBlue.chromaticInk?.blueOverGreen)
            #expect(red > reducedRed && reducedRed > 0)
            #expect(blue > reducedBlue && reducedBlue > 0)
            #expect(noRed.chromaticInk?.red == 0)
            #expect(noBlue.chromaticInk?.blueOverGreen == 0)
            #expect((noRed.chromaticInk?.blueOverGreen ?? 0) > 0)
            #expect((noBlue.chromaticInk?.red ?? 0) > 0)
            #expect(onlyIDs.hash == plain.hash)
            print("NOTATION_BEAM_STYLE|pass=\(pass)|width=\(width)|theme=\(theme)|red=\(red),\(reducedRed)|blue=\(blue),\(reducedBlue)|hashes=\([base,halfRed,halfBlue,noRed,noBlue,onlyIDs,plain].map(\.hash).joined(separator: ","))")
        }
    }

    let hookURL = testFixtureURL("NotationFidelity/ReferenceScores/written-beam-notation.musicxml")
    let hookXML = try String(contentsOf: hookURL, encoding: .utf8)
    let neutral = hookXML.replacingOccurrences(of: #" color="[^"]+""#, with: "", options: .regularExpression)
    let forward = neutral.replacingOccurrences(of: #"id="beam-0-8">forward hook"#,
        with: ##"id="beam-0-8" color="#FF0000">forward hook"##)
    let backward = forward.replacingOccurrences(of: #"id="beam-3-8">backward hook"#,
        with: ##"id="beam-3-8" color="#0000FF">backward hook"##)
    for width in [480.0, 800.0, 1600.0] {
        func renderHook(_ input: String) throws -> VisualSnapshot {
            try visualSnapshot(model: ruleVisualModel(xml: input, tick: 0), scrollTick: 0,
                viewport: CGSize(width: width, height: 320), fullCanvas: true, inspectColors: true)
        }
        let plain = try renderHook(neutral)
        let redOnly = try renderHook(forward)
        let both = try renderHook(backward)
        #expect(plain.chromaticInk?.red == 0 && plain.chromaticInk?.blueOverGreen == 0)
        #expect((redOnly.chromaticInk?.red ?? 0) > 0 && redOnly.chromaticInk?.blueOverGreen == 0)
        #expect((both.chromaticInk?.red ?? 0) > 0 && (both.chromaticInk?.blueOverGreen ?? 0) > 0)
        #expect(both.hash != redOnly.hash && redOnly.hash != plain.hash)
        print("NOTATION_BEAM_HOOK_STYLE|width=\(width)|hashes=\([plain,redOnly,both].map(\.hash).joined(separator: ","))")
    }
}

@MainActor
@Test
func notationAugmentationDotsUseIndependentWrittenInk() throws {
    let metrics = GrandStaffEngravingMetrics()
    for isRest in [false, true] {
        for onLine in [false, true] {
            for hidden in [false, true] {
                for (width, staff, theme) in [(480, 1, ColorScheme.light), (480, 2, .dark),
                    (800, 1, .dark), (800, 2, .light), (1600, 1, .light), (1600, 2, .dark)] {
                    let pitch = staff == 1 ? (onLine ? ("B", 4) : ("C", 5)) : (onLine ? ("D", 3) : ("E", 3))
                    let content = isRest
                        ? "<rest><display-step>\(pitch.0)</display-step><display-octave>\(pitch.1)</display-octave></rest>"
                        : "<pitch><step>\(pitch.0)</step><octave>\(pitch.1)</octave></pitch>"
                    let viewport = CGSize(width: width, height: 320)
                    func render(_ first: String, _ second: String, suppressed: Bool = false) throws -> VisualSnapshot {
                        let body = hidden ? "print-object=\"no\"" : ""
                        let xml = """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1"><attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
                        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                        <note \(body) print-dot="\(suppressed ? "no" : "yes")">\(content)<duration>14</duration><voice>1</voice><type>quarter</type>
                        <dot \(first)/><dot \(second)/><staff>\(staff)</staff></note>
                        <note><pitch><step>G</step><octave>4</octave></pitch><duration>16</duration><voice>1</voice><type>half</type><staff>1</staff></note>
                        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>16th</type><staff>1</staff></note>
                        </measure></part></score-partwise>
                        """
                        let model = try ruleVisualModel(xml: xml, tick: 0)
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                            size: viewport, lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                            measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                        let layout = presentation.notationLayout
                        let dots = isRest ? layout.rests.first(where: { $0.tick == 0 })?.augmentationDots
                            : layout.items.first(where: { $0.tick == 0 })?.augmentationDots
                        #expect((dots?.count ?? 0) == (suppressed ? 0 : 2))
                        if !suppressed {
                            #expect(dots?.first?.argb == 0xffff0000)
                            #expect(dots?.allSatisfy { $0.inkBounds(metrics: metrics) != nil } == true)
                        }
                        return try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                    }
                    let first = ##"color="#FF0000" default-x="30" placement="above""##
                    let second = ##"color="#0000FF" default-x="75" placement="below""##
                    let base = try render(first, second)
                    let moved = try render(first + #" relative-x="10" relative-y="10""#, second)
                    let placement = try render(first.replacingOccurrences(of: "above", with: "below"), second)
                    let larger = try render(first, second + #" font-size="18""#)
                    let half = try render(first, second.replacingOccurrences(of: "#0000FF", with: "#800000FF"))
                    let transparent = try render(first, second.replacingOccurrences(of: "#0000FF", with: "#000000FF"))
                    let suppressed = try render(first, second, suppressed: true)

                    func coloredBounds(_ image: VisualSnapshot, red: Bool) throws -> CGRect {
                        let bytes = try #require(image.pixels)
                        return bytes.withUnsafeBytes { raw -> CGRect in
                            let pixels = raw.bindMemory(to: UInt8.self)
                            var bounds = CGRect.null
                            for index in stride(from: 0, to: pixels.count, by: 4) {
                                let r = Int(pixels[index]), g = Int(pixels[index + 1]), b = Int(pixels[index + 2])
                                if (red ? r - max(g, b) : b - max(r, g)) > 8 {
                                    bounds = bounds.union(CGRect(x: index / 4 % image.width,
                                        y: index / 4 / image.width, width: 1, height: 1))
                                }
                            }
                            return bounds
                        }
                    }
                    let red = try coloredBounds(base, red: true)
                    let blue = try coloredBounds(base, red: false)
                    let movedRed = try coloredBounds(moved, red: true)
                    let placedRed = try coloredBounds(placement, red: true)
                    let largerBlue = try coloredBounds(larger, red: false)
                    #expect(!red.isNull && !blue.isNull)
                    #expect(abs(movedRed.midX - red.midX - 14) <= 1)
                    #expect(abs(abs(movedRed.midY - red.midY) - 14) <= 1)
                    #expect(try coloredBounds(moved, red: false) == blue)
                    if onLine {
                        #expect(abs(abs(placedRed.midY - red.midY) - 14) <= 1)
                    } else {
                        #expect(base.hash == placement.hash)
                    }
                    #expect(abs(largerBlue.width - blue.width * 2) <= 2)
                    #expect(abs(largerBlue.height - blue.height * 2) <= 2)
                    #expect(try coloredBounds(larger, red: true) == red)
                    let baseBlue = try #require(base.chromaticInk?.blue)
                    let halfBlue = try #require(half.chromaticInk?.blue)
                    #expect(baseBlue > halfBlue && halfBlue > 0)
                    #expect((transparent.chromaticInk?.blue ?? -1) == 0)
                    #expect(transparent.chromaticInk?.red == base.chromaticInk?.red)
                    #expect((suppressed.chromaticInk?.red ?? -1) == 0 && (suppressed.chromaticInk?.blue ?? -1) == 0)
                    print("NOTATION_DOT_STYLE|rest=\(isRest)|line=\(onLine)|hidden=\(hidden)|staff=\(staff)|width=\(width)|theme=\(theme)|red=\(red)|blue=\(blue)|moved=\(movedRed)|large=\(largerBlue)|alpha=\(baseBlue),\(halfBlue)|hashes=\([base,moved,placement,larger,half,transparent,suppressed].map(\.hash).joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationWrittenStemsUseIndependentColorAndEndpoints() throws {
    for direction in ["up", "down"] {
        for staff in [1, 2] {
            for beamed in [false, true] {
                for (width, theme) in [(480, ColorScheme.light), (800, .dark), (1600, .light)] {
                    func render(_ attrs: String, hidden: Bool = false) throws -> VisualSnapshot {
                        let pitch = "<pitch><step>C</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
                        let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                        let beam = beamed ? "<beam number=\"1\">begin</beam>" : ""
                        let following = beamed
                            ? "<note>\(pitch)<duration>2</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff><beam number=\"1\">end</beam></note>" : ""
                        let xml = """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
                        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                        <note\(visibility)>\(pitch)<duration>\(beamed ? 2 : 4)</duration><voice>1</voice><type>\(beamed ? "eighth" : "quarter")</type><stem \(attrs)>\(direction)</stem><staff>\(staff)</staff>\(beam)</note>\(following)
                        <note><rest/><duration>12</duration><voice>1</voice><type>half</type><dot/><staff>\(staff)</staff></note>
                        </measure></part></score-partwise>
                        """
                        let model = try ruleVisualModel(xml: xml, tick: 0)
                        return try visualSnapshot(model: model, scrollTick: 0,
                            viewport: CGSize(width: width, height: 320), fullCanvas: true,
                            inspectColors: true, capturePixels: true, colorScheme: theme)
                    }
                    let opaque = ##"color="#FF0000""##
                    let base = try render(opaque)
                    let half = try render(##"color="#80FF0000""##)
                    let transparent = try render(##"color="#00FF0000""##)
                    let extended = try render(opaque + #" relative-y="15""#)
                    let shortened = try render(opaque + #" relative-y="-15""#)
                    let reversed = try render(opaque + #" relative-y="-100""#)
                    let slanted = try render(opaque + #" relative-x="10""#)
                    let hidden = try render(opaque, hidden: true)
                    let hiddenPlain = try render("", hidden: true)
                    func redBounds(_ image: VisualSnapshot) throws -> CGRect {
                        let bytes = try #require(image.pixels)
                        return bytes.withUnsafeBytes { raw -> CGRect in
                            let pixels = raw.bindMemory(to: UInt8.self)
                            var bounds = CGRect.null
                            for index in stride(from: 0, to: pixels.count, by: 4) {
                                if Int(pixels[index]) - max(Int(pixels[index + 1]), Int(pixels[index + 2])) > 8 {
                                    bounds = bounds.union(CGRect(x: index / 4 % image.width,
                                        y: index / 4 / image.width, width: 1, height: 1))
                                }
                            }
                            return bounds
                        }
                    }
                    let red = try #require(base.chromaticInk?.red)
                    let halfRed = try #require(half.chromaticInk?.red)
                    #expect(red > halfRed && halfRed > 0)
                    #expect(transparent.chromaticInk?.red == 0)
                    #expect(hidden.chromaticInk?.red == 0)
                    #expect(hidden.hash == hiddenPlain.hash)
                    let baseBounds = try redBounds(base)
                    let extendedBounds = try redBounds(extended)
                    let shortenedBounds = try redBounds(shortened)
                    let slantedBounds = try redBounds(slanted)
                    #expect(!baseBounds.isNull)
                    #expect(extendedBounds.height > baseBounds.height)
                    if !beamed {
                        #expect(abs(extendedBounds.height - baseBounds.height - 21) <= 2)
                        #expect(abs(baseBounds.height - shortenedBounds.height - 21) <= 2)
                    }
                    #expect(try redBounds(reversed).size == baseBounds.size)
                    #expect(slantedBounds.width > baseBounds.width)
                    print("NOTATION_STEM_STYLE|direction=\(direction)|staff=\(staff)|beam=\(beamed)|width=\(width)|theme=\(theme)|base=\(baseBounds)|extended=\(extendedBounds)|shortened=\(shortenedBounds)|slanted=\(slantedBounds)|alpha=\(red),\(halfRed)|hashes=\([base,half,transparent,extended,shortened,reversed,slanted,hidden,hiddenPlain].map(\.hash).joined(separator: ","))")
                }
            }
        }
    }
}


@MainActor
@Test
func notationNoteColorInheritsIntoNativeInkWithIndependentOverrides() throws {
    for staff in [1, 2] {
        for rest in [false, true] {
            for width in [480.0, 800.0, 1600.0] {
                for theme: ColorScheme in [.light, .dark] {
                    func render(parent: String? = nil, component: String? = nil,
                                hidden: Bool = false, printDots: Bool = true,
                                explicitStem: Bool = true) throws -> VisualSnapshot {
                        let parentAttr = parent.map { " color=\"\($0)\"" } ?? ""
                        let componentAttr = component.map { " color=\"\($0)\"" } ?? ""
                        let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                        let pitch = "<pitch><step>F</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
                        let body = rest ? "<rest/>" : pitch
                        let accidental = rest ? "" : "<accidental\(componentAttr)>sharp</accidental>"
                        let stem = rest || !explicitStem ? "" : "<stem\(componentAttr)>up</stem>"
                        let head = rest ? "" : "<notehead\(componentAttr)>normal</notehead>"
                        let xml = """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1" implicit="yes">
                        <attributes><divisions>8</divisions><time><beats>3</beats><beat-type>8</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                        <note\(parentAttr)\(visibility) print-dot="\(printDots ? "yes" : "no")">\(body)<duration>6</duration><voice>1</voice><type>eighth</type><dot\(componentAttr)/>\(accidental)\(stem)\(head)<staff>\(staff)</staff></note>
                        </measure></part></score-partwise>
                        """
                        return try visualSnapshot(model: ruleVisualModel(xml: xml, tick: 0), scrollTick: 0,
                            viewport: CGSize(width: width, height: 320), fullCanvas: true,
                            inspectColors: true, colorScheme: theme)
                    }
                    let plain = try render()
                    let red = try render(parent: "#FF0000")
                    let half = try render(parent: "#80FF0000")
                    let clear = try render(parent: "#00FF0000")
                    let blueChild = try render(parent: "#FF0000", component: "#0000FF")
                    let clearChild = try render(parent: "#FF0000", component: "#00000000")
                    let blueOnly = try render(parent: "#00FF0000", component: "#0000FF")
                    let invalidChild = try render(parent: "#FF0000", component: "#invalid")
                    let invalidParent = try render(parent: "#invalid")
                    let hidden = try render(parent: "#FF0000", hidden: true)
                    let hiddenComponent = try render(component: "#FF0000", hidden: true)
                    let hiddenNoDots = try render(parent: "#FF0000", hidden: true, printDots: false)
                    let hiddenPlain = try render(hidden: true, printDots: false)
                    let redInk = try #require(red.chromaticInk?.red)
                    let halfInk = try #require(half.chromaticInk?.red)
                    let partialRed = try #require(blueChild.chromaticInk?.red)
                    let partialBlue = try #require(blueChild.chromaticInk?.blue)
                    #expect(plain.chromaticInk?.red == 0 && plain.chromaticInk?.blue == 0)
                    #expect(redInk > halfInk && halfInk > 0)
                    #expect(clear.chromaticInk?.red == 0)
                    #expect(clear.hash != plain.hash)
                    #expect(partialRed > 0 && partialRed < redInk && partialBlue > 0)
                    #expect((clearChild.chromaticInk?.red ?? 0) > 0 && clearChild.chromaticInk?.blue == 0)
                    #expect(blueOnly.chromaticInk?.red == 0 && (blueOnly.chromaticInk?.blue ?? 0) > 0)
                    #expect(invalidChild.hash == red.hash)
                    #expect(invalidParent.hash == plain.hash)
                    #expect(hidden.hash == hiddenComponent.hash)
                    #expect((hidden.chromaticInk?.red ?? 0) > 0)
                    #expect(hiddenNoDots.hash == hiddenPlain.hash && hiddenNoDots.chromaticInk?.red == 0)
                    if !rest {
                        let automatic = try render(parent: "#FF0000", explicitStem: false)
                        #expect((automatic.chromaticInk?.red ?? 0) > 0)
                        print("NOTATION_NOTE_COLOR_AUTO|staff=\(staff)|width=\(width)|theme=\(theme)|hash=\(automatic.hash)")
                    }
                    print("NOTATION_NOTE_COLOR|staff=\(staff)|rest=\(rest)|width=\(width)|theme=\(theme)|red=\(redInk),\(halfInk)|override=\(partialRed),\(partialBlue)|hashes=\([plain,red,half,clear,blueChild,clearChild,blueOnly,invalidChild,invalidParent,hidden,hiddenComponent,hiddenNoDots,hiddenPlain].map(\.hash).joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationOrdinaryAccidentalsUseIndependentSizeAndPositionInk() throws {
    let metrics = GrandStaffEngravingMetrics()
    func redBounds(_ snapshot: VisualSnapshot) throws -> CGRect {
        let data = try #require(snapshot.pixels)
        return data.withUnsafeBytes { raw in
            let pixels = raw.bindMemory(to: UInt8.self)
            var bounds = CGRect.null
            for index in stride(from: 0, to: pixels.count, by: 4) {
                if Int(pixels[index]) - max(Int(pixels[index + 1]), Int(pixels[index + 2])) > 8 {
                    bounds = bounds.union(CGRect(x: index / 4 % snapshot.width, y: index / 4 / snapshot.width,
                        width: 1, height: 1))
                }
            }
            return bounds
        }
    }
    let fixed = #" default-x="-25" default-y="20""#
    let controls: [(String, String, Bool)] = [
        ("automatic", "", false),
        ("relative", #" relative-x="-10" relative-y="10""#, false),
        ("absolute", fixed, false),
        ("equivalent", #" default-x="-30" relative-x="5" default-y="10" relative-y="10""#, false),
        ("full", fixed + #" size="full""#, false),
        ("cue", fixed + #" size="cue""#, false),
        ("grace-cue", fixed + #" size="grace-cue""#, false),
        ("large", fixed + #" size="large""#, false),
        ("half", fixed + #" size="full" font-size="4.5""#, false),
        ("double", fixed + #" size="full" font-size="18""#, false),
        ("css", fixed + #" size="full" font-size="x-large""#, false),
        ("far", #" default-x="-25" default-y="90""#, false),
        ("invalid", #" size="invalid" font-size="0" relative-x="nan" default-y="inf""#, false),
        ("hidden", fixed + #" size="large" font-size="18""#, true),
        ("hidden-plain", "", true)
    ]
    for staff in [1, 2] {
        for noteSize in [ScoreNoteSize.full, .cue, .graceCue, .large] {
            let models = try controls.map { name, attributes, hidden in
                let visibility = hidden ? #" print-object="no" print-spacing="no""# : ""
                return (name, try ruleVisualModel(xml: """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <note\(visibility)><pitch><step>F</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>4</duration><voice>1</voice><type size="\(noteSize.rawValue)">quarter</type><accidental parentheses="yes" bracket="yes" color="#FF0000"\(attributes)>sharp</accidental><staff>\(staff)</staff></note>
                    </measure></part></score-partwise>
                    """, tick: 0), hidden)
            }
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let viewport = CGSize(width: width, height: 320)
                    var hashes: [String: String] = [:]
                    var boxes: [String: CGRect] = [:]
                    var staffRelativeY: [String: CGFloat] = [:]
                    var scales: [String: Double] = [:]
                    for (name, model, hidden) in models {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                            lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                            measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                        let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                        hashes[name] = snapshot.hash
                        let box = try redBounds(snapshot)
                        if hidden {
                            #expect(box.isNull && snapshot.chromaticInk?.red == 0)
                            continue
                        }
                        let item = try #require(presentation.notationLayout.items.first)
                        let placement = try #require(item.accidentalLayout)
                        let layout = presentation.viewportLayout
                        let bottom = layout.yPosition(staffStep: 0, staffNumber: staff) + layout.canvasYOffset
                        #expect(!box.isNull, "\(name) / \(staff) / \(noteSize) / \(width) / \(theme)")
                        #expect(abs(box.width - placement.bounds.width * layout.lineSpacing) <= 3)
                        #expect(abs(box.height - placement.bounds.height * layout.lineSpacing) <= 3)
                        #expect(abs(box.minY - (bottom - placement.bounds.maxY * layout.lineSpacing)) <= 3)
                        #expect(bottom - placement.bounds.maxY * layout.lineSpacing >= 0)
                        #expect(bottom - placement.bounds.minY * layout.lineSpacing <= layout.requiredHeight)
                        boxes[name] = box
                        staffRelativeY[name] = box.minY - bottom
                        scales[name] = placement.scale
                    }
                    let automatic = try #require(boxes["automatic"])
                    let relative = try #require(boxes["relative"])
                    #expect(abs(relative.minX - automatic.minX + 14) <= 2)
                    #expect(abs((staffRelativeY["relative"] ?? 0) - (staffRelativeY["automatic"] ?? 0) + 14) <= 2)
                    #expect(hashes["absolute"] == hashes["equivalent"])
                    #expect(hashes["automatic"] == hashes["invalid"])
                    #expect(hashes["hidden"] == hashes["hidden-plain"])
                    #expect(scales["automatic"] == metrics.glyphScale(size: noteSize))
                    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] { #expect(scales[size.rawValue] == metrics.glyphScale(size: size)) }
                    #expect(scales["half"] == 0.5 && scales["double"] == 2 && scales["css"] == 1.44)
                    #expect((boxes["double"]?.width ?? 0) > (boxes["full"]?.width ?? 0))
                    #expect((boxes["half"]?.height ?? 0) < (boxes["full"]?.height ?? 0))
                    print("NOTATION_ACCIDENTAL_STYLE|staff=\(staff)|size=\(noteSize.rawValue)|width=\(width)|theme=\(theme)|automatic=\(automatic)|relative=\(relative)|full=\(boxes["full"] ?? .null)|double=\(boxes["double"] ?? .null)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationDoubleStemsAndRestStemletsUseConnectedNativeInk() throws {
    func chromaticPixels(_ snapshot: VisualSnapshot, red: Bool) throws -> Set<Int> {
        let bytes = try #require(snapshot.pixels)
        return bytes.withUnsafeBytes { raw in
            let pixels = raw.bindMemory(to: UInt8.self)
            return Set(stride(from: 0, to: pixels.count, by: 4).compactMap { index in
                let a = Int(pixels[index + (red ? 0 : 2)])
                let b = Int(pixels[index + (red ? 2 : 0)])
                return a - max(Int(pixels[index + 1]), b) > 8 ? index / 4 : nil
            })
        }
    }
    for staff in [1, 2] {
        for (width, theme) in [(480, ColorScheme.light), (800, .dark), (1600, .light)] {
            let pitch = "<pitch><step>C</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
            let attrs = "<attributes><divisions>8</divisions><time><beats>3</beats><beat-type>8</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
            func render(notes: String, tick: Int = 0) throws -> VisualSnapshot {
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1" implicit="yes">\(attrs)\(notes)</measure></part></score-partwise>
                """
                return try visualSnapshot(model: ruleVisualModel(xml: xml, tick: tick),
                    scrollTick: Double(tick), viewport: CGSize(width: width, height: 320), fullCanvas: true,
                    inspectColors: true, capturePixels: true, colorScheme: theme)
            }
            func double(_ direction: String, color: String, kind: String, hidden: Bool = false) throws -> VisualSnapshot {
                let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                return try render(notes: """
                <note\(visibility)>\(pitch)<duration>\(kind == "quarter" ? 8 : 4)</duration><voice>1</voice><type>\(kind)</type>
                <stem color="\(color)">\(direction)</stem><staff>\(staff)</staff></note>
                """)
            }
            for kind in ["quarter", "eighth"] {
                let up = try double("up", color: "#FF0000", kind: kind)
                let down = try double("down", color: "#FF0000", kind: kind)
                let both = try double("double", color: "#FF0000", kind: kind)
                let half = try double("double", color: "#80FF0000", kind: kind)
                let clear = try double("double", color: "#00FF0000", kind: kind)
                let hidden = try double("double", color: "#FF0000", kind: kind, hidden: true)
                let none = try double("none", color: "#FF0000", kind: kind, hidden: true)
                let red = try #require(both.chromaticInk?.red)
                let redHalf = try #require(half.chromaticInk?.red)
                let upInk = try #require(up.chromaticInk?.red)
                let downInk = try #require(down.chromaticInk?.red)
                #expect(upInk > 0 && downInk > 0)
                #expect(red > max(upInk, downInk) * 3 / 2)
                #expect(redHalf > 0 && redHalf < red)
                #expect(clear.chromaticInk?.red == 0)
                #expect(hidden.chromaticInk?.red == 0 && hidden.hash == none.hash)
                let pixels = try chromaticPixels(both, red: true)
                // The two shafts occupy distinct horizontal attachment sides.
                let columns = Set(pixels.map { $0 % both.width })
                let left = try #require(columns.min())
                let right = try #require(columns.max())
                #expect(right - left >= 8)
                print("NOTATION_DOUBLE_STEM|staff=\(staff)|kind=\(kind)|width=\(width)|theme=\(theme)|red=\(red)|half=\(redHalf)|hashes=\([up,down,both,half,clear,hidden,none].map(\.hash).joined(separator: ","))")
            }
            for direction in ["up", "down"] {
                func stemlet(_ stem: String, hidden: Bool = false) throws -> VisualSnapshot {
                    let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                    let note = "<note>\(pitch)<duration>4</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff>"
                    return try render(notes: """
                    \(note)<beam number="1" color="#0000FF">begin</beam></note>
                    <note\(visibility)><rest/><duration>4</duration><voice>1</voice><type>eighth</type>\(stem)<staff>\(staff)</staff><beam number="1">continue</beam></note>
                    \(note)<beam number="1">end</beam></note>
                    """, tick: ScoreTimebase.ticksPerQuarter / 2)
                }
                let absent = try stemlet("")
                let none = try stemlet("<stem>none</stem>")
                let short = try stemlet("<stem color=\"#FF0000\">\(direction)</stem>")
                let half = try stemlet("<stem color=\"#80FF0000\">\(direction)</stem>")
                let clear = try stemlet("<stem color=\"#00FF0000\">\(direction)</stem>")
                let hidden = try stemlet("<stem color=\"#FF0000\">\(direction)</stem>", hidden: true)
                let hiddenAbsent = try stemlet("", hidden: true)
                #expect(absent.hash == none.hash)
                #expect(hidden.hash == hiddenAbsent.hash && hidden.chromaticInk?.red == 0)
                #expect(clear.chromaticInk?.red == 0)
                let red = try #require(short.chromaticInk?.red)
                let redHalf = try #require(half.chromaticInk?.red)
                #expect(red > redHalf && redHalf > 0)
                let redPixels = try chromaticPixels(short, red: true)
                let bluePixels = try chromaticPixels(short, red: false)
                let rows = Set(redPixels.map { $0 / short.width })
                let span = (rows.max() ?? 0) - (rows.min() ?? 0)
                #expect(span >= 8 && span <= 22)
                // A genuinely attached short stem touches primary beam ink.
                let touches = redPixels.contains { index in
                    (-2...2).contains { dy in
                        (-2...2).contains { dx in bluePixels.contains(index + dy * short.width + dx) }
                    }
                }
                #expect(touches)
                print("NOTATION_REST_STEMLET|staff=\(staff)|direction=\(direction)|width=\(width)|theme=\(theme)|red=\(red)|half=\(redHalf)|span=\(span)|connected=\(touches)|hashes=\([absent,none,short,half,clear,hidden,hiddenAbsent].map(\.hash).joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationInvisibleSpacingChangesOnlyRhythmicPlacement() throws {
    for isRest in [false, true] {
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            for theme: ColorScheme in [.light, .dark] {
                func snapshot(_ spacing: String) throws -> (VisualSnapshot, Double) {
                    let body = isRest ? "<rest/>" : "<pitch><step>B</step><octave>4</octave></pitch>"
                    let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
                    <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type></note>
                    <note print-object="no" \(spacing)>\(body)<duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
                    <note><pitch><step>A</step><octave>4</octave></pitch><duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
                    </measure></part></score-partwise>
                    """
                    let model = try ruleVisualModel(xml: xml, tick: 0)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: viewport, lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                        measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                    let layout = presentation.notationLayout
                    #expect(layout.items.count == 2 && layout.rests.isEmpty)
                    let first = try #require(layout.items.first)
                    let last = try #require(layout.items.last)
                    return (try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, colorScheme: theme),
                        last.xPosition - first.xPosition)
                }
                let automatic = try snapshot("")
                let reserve = try snapshot("print-spacing=\"yes\"")
                let collapse = try snapshot("print-spacing=\"no\"")
                #expect(automatic.0.hash == reserve.0.hash)
                #expect(automatic.1 == reserve.1 && reserve.1 > collapse.1)
                #expect(reserve.0.hash != collapse.0.hash)
                print("NOTATION_INVISIBLE_SPACING|rest=\(isRest)|width=\(width)|theme=\(theme)|reserved=\(reserve.1)|collapsed=\(collapse.1)|hashes=\([automatic.0.hash,reserve.0.hash,collapse.0.hash].joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationOmittedTypesMatchExplicitRhythmInk() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/omitted-type-notation.musicxml"), encoding: .utf8)
    let omitted = xml.replacingOccurrences(of: "<type>[^<]+</type>", with: "", options: .regularExpression)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let omission = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(omitted.utf8))
    #expect(makeTestScorePerformancePlan(from: score).noteEvents == makeTestScorePerformancePlan(from: omission).noteEvents)
    for tick in [0, ScoreTimebase.ticksPerQuarter, 3 * ScoreTimebase.ticksPerQuarter] {
        let explicit = try ruleVisualModel(xml: xml, tick: tick)
        let inferred = try ruleVisualModel(xml: omitted, tick: tick)
        #expect(inferred.projection.fallbacks.isEmpty)
        for width in [480.0, 800.0, 1600.0] {
            for theme: ColorScheme in [.light, .dark] {
                let viewport = CGSize(width: width, height: 320)
                let actual = try visualSnapshot(model: inferred, scrollTick: Double(tick), viewport: viewport, fullCanvas: true, colorScheme: theme)
                let control = try visualSnapshot(model: explicit, scrollTick: Double(tick), viewport: viewport, fullCanvas: true, colorScheme: theme)
                #expect(actual.sampledInkPixelCount > 100 && actual.hash == control.hash)
                print("NOTATION_OMITTED_TYPE|tick=\(tick)|width=\(width)|theme=\(theme)|source=\(actual.hash)|control=\(control.hash)")
            }
        }
    }
}

@MainActor
@Test
func notationCueSizeIsIndependentOfCueSilence() throws {
    // A cue note already defaults to cue size; only an explicit full override changes ink.
    try compareNotationSourceRulePixels(.init(
        rule: "T3 cue size explicit vs full", file: "note-semantics",
        source: " size=\"cue\"", control: " size=\"full\"", secondMeasure: true
    ))
    try compareNotationSourceRulePixels(.init(
        rule: "T3 cue size explicit vs implicit", file: "note-semantics",
        source: " size=\"cue\"", control: "", secondMeasure: true, expectsDifference: false
    ))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/cue-notation.musicxml"), encoding: .utf8)
    let probes: [(String, Int, String, String)] = [
        ("cue-full", 1, "size=\"full\">quarter", "size=\"cue\">quarter"),
        ("sounding-small", 2, "<step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type size=\"cue\">",
            "<step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type size=\"full\">"),
        ("large", 3, "size=\"large\">quarter", "size=\"full\">quarter"),
        ("grace-cue", 4, "<voice>1</voice><type>eighth</type></note>", "<voice>1</voice><type size=\"full\">eighth</type></note>"),
        ("grace-full", 5, "size=\"full\">eighth", "size=\"cue\">eighth"),
        ("rest", 7, "<rest/><duration>4</duration><voice>1</voice><type size=\"cue\">",
            "<rest/><duration>4</duration><voice>1</voice><type size=\"full\">")
    ]
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true,
        arpeggiateEnabled: true, wordsSemanticsEnabled: true))
    for (name, beat, token, replacement) in probes {
        try #require(xml.components(separatedBy: token).count == 2)
        let control = xml.replacingOccurrences(of: token, with: replacement)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        let controlPlan = makeTestScorePerformancePlan(from: controlScore, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true,
        arpeggiateEnabled: true, wordsSemanticsEnabled: true))
        #expect(plan.noteEvents == controlPlan.noteEvents)
        let tick = beat * ScoreTimebase.ticksPerQuarter
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash, Comment(rawValue: name))
            print("NOTATION_CUE_SIZE_PROBE|\(name)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationLegalNoteSymbolsAreNotOmitted() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/note-semantics.musicxml"), encoding: .utf8)
    let model = try ruleVisualModel(xml: xml, tick: 0)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: model.projection, measureSpans: model.measureSpans,
        context: model.context, viewportWidthStaffSpaces: 240
    )
    let diamond = try #require(model.projection.sourceNotes.first { $0.appearance.notehead == .shape(.diamond) })
    let occurrence = try #require(model.projection.performedOccurrences.first { $0.sourceNoteID == diamond.id })
    let diamondItem = try #require(layout.items.first { $0.occurrenceID == occurrence.id.description })
    #expect(diamondItem.noteheadGlyphToken == .noteheadDiamondBlack)
    let microtone = try #require(model.projection.sourceNotes.first { $0.writtenPitch?.alter == 0.5 })
    let microtoneOccurrence = try #require(model.projection.performedOccurrences.first { $0.sourceNoteID == microtone.id })
    let quarterSharp = try #require(layout.items.first { $0.occurrenceID == microtoneOccurrence.id.description })
    #expect(quarterSharp.displayedAccidental?.ink.glyphName == GrandStaffGlyphToken.accidentalQuarterToneSharpStein.rawValue)
    let sourceScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let cautionarySourceID = try #require(sourceScore.notes.first { $0.appearance.accidental.cautionary == true }?.sourceID)
    let cautionary = try #require(model.projection.sourceNotes.first { $0.id == MusicXMLCoreMapping.noteID(cautionarySourceID) })
    let cautionaryOccurrence = try #require(model.projection.performedOccurrences.first { $0.sourceNoteID == cautionary.id })
    let cautionaryItem = try #require(layout.items.first { $0.occurrenceID == cautionaryOccurrence.id.description })
    #expect(cautionaryItem.displayedAccidental?.ink.enclosures == [.accidentalParentheses])
    try compareNotationSourceRulePixels(cautionaryAccidentalProbe)
    try compareNotationSourceRulePixels(.init(
        rule: "T3 diamond notehead", file: "note-semantics",
        source: "<notehead>diamond</notehead>", control: "<notehead>normal</notehead>"
    ))
    try compareNotationSourceRulePixels(.init(
        rule: "T3 quarter-tone accidental", file: "note-semantics",
        source: ">quarter-sharp</accidental>", control: ">sharp</accidental>"
    ))

    let source = xml.replacingOccurrences(of: "<notehead>diamond</notehead>",
                                           with: "<notehead filled=\"no\" parentheses=\"yes\">diamond</notehead>")
        .replacingOccurrences(of: "cautionary=\"yes\" parentheses=\"yes\"",
                              with: "cautionary=\"yes\" parentheses=\"yes\" bracket=\"yes\"")
    let styled = try ruleVisualModel(xml: source, tick: 0)
    let styledLayout = GrandStaffNotationLayoutService().makeLayout(
        projection: styled.projection, measureSpans: styled.measureSpans,
        context: styled.context, viewportWidthStaffSpaces: 240
    )
    let styledDiamond = try #require(styledLayout.items.first { $0.occurrenceID == diamondItem.occurrenceID })
    #expect(styledDiamond.noteheadGlyphToken == .noteheadDiamondHalf)
    #expect(styledDiamond.noteheadParenthesized)
    let styledAccidental = try #require(styledLayout.items.first { $0.occurrenceID == cautionaryItem.occurrenceID })
    #expect(styledAccidental.displayedAccidental?.ink.enclosures == [.accidentalParentheses, .accidentalBrackets])
    #expect(styled.projection.performedOccurrences == model.projection.performedOccurrences)
    #expect(styled.projection.sourceNotes.map(\.writtenPitch) == model.projection.sourceNotes.map(\.writtenPitch))
    #expect(styled.projection.sourceNotes.map(\.writtenDurationTicks) == model.projection.sourceNotes.map(\.writtenDurationTicks))

    let tick = Double(ScoreTimebase.ticksPerQuarter * 2)
    for width in [480.0, 800.0, 1600.0] {
        let viewport = CGSize(width: width, height: 320)
        let normalInk = try visualSnapshot(model: model, scrollTick: tick, viewport: viewport, fullCanvas: true)
        let styledInk = try visualSnapshot(model: styled, scrollTick: tick, viewport: viewport, fullCanvas: true)
        #expect(normalInk.hash != styledInk.hash)
        #expect(normalInk.sampledInkPixelCount > 100 && styledInk.sampledInkPixelCount > 100)
    }
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1"))
func notationLegalSostenutoFactsAreNotOmitted() throws {
    let directions = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/direction-semantics.musicxml"))
    let sostenuto = directions.pedalEvents.filter { $0.controller == .sostenuto }
    #expect(sostenuto.map(\.kind) == [.start, .stop])
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1"))
func notationSatieWedgeSpansChangePixels() throws {
    let performedDigest = "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085"
    let frozen = try baselineScoreURLs(expected: [performedDigest])
    let performed = try #require(frozen[performedDigest])
    let original = try #require(Bundle(for: NotationReferenceBundleAnchor.self)
        .url(forResource: "satie-gymnopedie-1.original", withExtension: "musicxml"))
    let pattern = #"<direction\b[^>]*>\s*<direction-type>\s*<wedge\b[^>]*/>\s*</direction-type>\s*(?:<staff>\s*\d+\s*</staff>\s*)?</direction>"#
    let regex = try NSRegularExpression(pattern: pattern)
    for (url, isOriginal) in [(original, true), (performed, false)] {
        let bytes = try Data(contentsOf: url)
        let digest = baselineDigest(bytes)
        let source = try #require(String(data: bytes, encoding: .utf8))
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        try #require(regex.numberOfMatches(in: source, range: range) == 24)
        let control = regex.stringByReplacingMatches(in: source, range: range, withTemplate: "")
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: bytes)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        verifySatieWedgeIdentity(score, original: isOriginal)
        try #require(score.wedgeEvents.count == 24)
        #expect(controlScore.wedgeEvents.isEmpty)
        #expect(score.notes == controlScore.notes)
        let pairing = MusicXMLWedgePairing(events: score.wedgeEvents)
        #expect(pairing.issues.isEmpty)
        #expect(pairing.spans.count == 12)
        let projectedModel = try ruleVisualModel(xml: source, tick: 0)
        let mappedWedges = score.wedgeEvents.map(MusicXMLCoreMapping.wedge)
        #expect(projectedModel.projection.wedgeEndpoints.map(\.source) == mappedWedges)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: projectedModel.projection, measureSpans: projectedModel.measureSpans
        ))
        #expect(prepared.wedges.count == 12)
        #expect(Set(prepared.wedges.compactMap(\.startID) + prepared.wedges.compactMap(\.endID))
            == Set(mappedWedges.compactMap(\.endpointID)))
        for span in pairing.spans {
            let start = mappedWedges[span.startIndex]
            let stop = mappedWedges[span.stopIndex]
            let geometry = try #require(prepared.wedges.first { $0.startID == start.endpointID })
            #expect(geometry.endID == stop.endpointID)
            #expect(geometry.startTick == start.writtenTick && geometry.endTick == stop.writtenTick)
            #expect(geometry.start.x < geometry.end.x)
            #expect((geometry.start.spread < geometry.end.spread) == (start.kind == .crescendoStart))
        }
        for index in stride(from: 0, to: score.wedgeEvents.count, by: 2) {
            let start = score.wedgeEvents[index]
            let stop = score.wedgeEvents[index + 1]
            try #require(start.kind != .stop && stop.kind == .stop && start.tick < stop.tick)
            let tick = start.tick + (stop.tick - start.tick) / 2
            let model = try ruleVisualModel(xml: source, tick: tick)
            let comparison = try ruleVisualModel(xml: control, tick: tick)
            let actual = try visualSnapshot(model: model, scrollTick: Double(tick), fullCanvas: true)
            let withoutWedges = try visualSnapshot(model: comparison, scrollTick: Double(tick), fullCanvas: true)
            print("NOTATION_SATIE_WEDGE_RED|\(digest)|pair=\(index / 2)|start=\(start.tick)|stop=\(stop.tick)|source=\(actual.hash)|control=\(withoutWedges.hash)")
            #expect(actual.sampledInkPixelCount > 100 && withoutWedges.sampledInkPixelCount > 100)
            #expect(actual.hash != withoutWedges.hash, "Missing visible wedge at span \(index / 2), \(digest)")
        }
    }
}

@MainActor
@Test
func notationArpeggiateGroupsUseWrittenEndpointsAndColors() throws {
    func redBounds(_ snapshot: VisualSnapshot) throws -> CGRect {
        let data = try #require(snapshot.pixels)
        return data.withUnsafeBytes { raw in
            let pixels = raw.bindMemory(to: UInt8.self)
            var bounds = CGRect.null
            for index in stride(from: 0, to: pixels.count, by: 4) {
                if Int(pixels[index]) - max(Int(pixels[index + 1]), Int(pixels[index + 2])) > 8 {
                    bounds = bounds.union(CGRect(x: index / 4 % snapshot.width, y: index / 4 / snapshot.width,
                        width: 1, height: 1))
                }
            }
            return bounds
        }
    }
    for crossStaff in [false, true] {
        for shared in [false, true] {
            let lowerStaff = crossStaff ? 2 : 1
            let lowerOctave = crossStaff ? 3 : 4
            let lowerNumber = shared ? 1 : 2
            let controls: [(String, String, String, String, String, Bool, Bool)] = [
                ("opaque", "#FF0000", "", "", "up", false, false),
                ("half", "#80FF0000", "", "", "up", false, false),
                ("transparent", "#00FF0000", "", "", "up", false, false),
                ("shifted", "#FF0000", #" relative-x="-10" relative-y="10""#, #" relative-x="-10" relative-y="10""#, "up", false, false),
                ("endpoints", "#FF0000", #" relative-y="15""#, #" relative-y="-5""#, "up", false, false),
                ("down", "#FF0000", "", "", "down", false, false),
                ("unbroken", "#FF0000", #" unbroken="yes""#, #" unbroken="yes""#, "up", false, false),
                ("hidden", "#FF0000", "", "", "up", true, false),
                ("absent", "#FF0000", "", "", "up", false, true)
            ]
            let models = try controls.map { name, color, topStyle, bottomStyle, direction, hidden, absent in
                func notation(number: Int, style: String, arrow: String = "") -> String {
                    if absent { return "" }
                    let wrapper = hidden ? #" print-object="no""# : ""
                    return "<notations\(wrapper)><arpeggiate number=\"\(number)\" color=\"\(color)\"\(style)\(arrow)/></notations>"
                }
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>\(notation(number: 1, style: bottomStyle))</note>
                <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>\(notation(number: 1, style: topStyle))</note>
                <backup><duration>1</duration></backup>
                <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff>\(notation(number: lowerNumber, style: bottomStyle))</note>
                <note><chord/><pitch><step>G</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff>\(notation(number: lowerNumber, style: topStyle, arrow: " direction=\"\(direction)\""))</note>
                </measure></part></score-partwise>
                """
                return (name, try ruleVisualModel(xml: xml, tick: 0), hidden || absent)
            }
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let viewport = CGSize(width: width, height: 320)
                    var hashes: [String: String] = [:]
                    var colors: [String: Int] = [:]
                    var geometries: [String: [GrandStaffArpeggioInk.Geometry]] = [:]
                    for (name, model, suppressed) in models {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                            lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                            measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                        let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                        hashes[name] = snapshot.hash
                        colors[name] = snapshot.chromaticInk?.red ?? 0
                        let marks = presentation.notationLayout.marks.filter { if case .arpeggio = $0.kind { true } else { false } }
                        #expect(marks.count == (suppressed ? 0 : shared ? 1 : 2))
                        let box = try redBounds(snapshot)
                        if suppressed || name == "transparent" {
                            #expect(box.isNull)
                            continue
                        }
                        let layout = presentation.viewportLayout
                        let distance = Double((layout.bassBottomLineY - layout.trebleBottomLineY) / layout.lineSpacing)
                        let translation = try #require(snapshot.contentTranslation)
                        // 测量后的 1/4 谱首已计入正文坐标。
                        let headerMeter = try #require(layout.headerMeterInk[1])
                        #expect(layout.context?.meters[1]?.displayText == "1/4")
                        #expect(!headerMeter.path.isEmpty)
                        let headerRight = layout.contextMinX
                            + (layout.header.meterOrigin + headerMeter.bounds.maxX) * layout.lineSpacing
                        #expect(layout.contentMinX > headerRight && layout.contentMinX < layout.contentMaxX)
                        #expect(layout.xPosition(0, clamped: false) == layout.contentMinX)
                        let bottom = layout.trebleBottomLineY + translation.y
                        var expected = CGRect.null
                        var resolved: [GrandStaffArpeggioInk.Geometry] = []
                        for mark in marks {
                            let ink = try #require(mark.arpeggioInk)
                            let geometry = ink.geometry(staffBottomDistance: distance)
                            resolved.append(geometry)
                            let b = geometry.bounds
                            let x = layout.xPosition(mark.xPosition, clamped: false) + translation.x
                            expected = expected.union(CGRect(x: x + b.minX * layout.lineSpacing,
                                y: bottom + b.minY * layout.lineSpacing,
                                width: b.width * layout.lineSpacing, height: b.height * layout.lineSpacing))
                        }
                        geometries[name] = resolved
                        #expect(!box.isNull, "\(name) cross=\(crossStaff) shared=\(shared) \(width) \(theme)")
                        #expect(abs(box.minX - expected.minX) <= 3)
                        #expect(abs(box.maxX - expected.maxX) <= 3)
                        #expect(abs(box.minY - expected.minY) <= 3)
                        #expect(abs(box.maxY - expected.maxY) <= 3)
                    }
                    #expect(hashes["opaque"] == hashes["unbroken"])
                    #expect(hashes["hidden"] == hashes["absent"])
                    #expect(hashes["opaque"] != hashes["down"])
                    #expect(hashes["opaque"] != hashes["shifted"])
                    #expect(hashes["opaque"] != hashes["endpoints"])
                    let opaque = try #require(colors["opaque"])
                    let half = try #require(colors["half"])
                    #expect(opaque > 0)
                    #expect(abs(Double(half) / Double(opaque) - 0.5) < 0.04)
                    for (a, b) in zip(geometries["opaque"] ?? [], geometries["shifted"] ?? []) {
                        #expect(abs(b.bounds.minY - a.bounds.minY + 1) < 0.000001)
                        #expect(abs(b.bounds.height - a.bounds.height) < 0.000001)
                    }
                    for (a, b) in zip(geometries["opaque"] ?? [], geometries["endpoints"] ?? []) {
                        #expect(b.bounds.height > a.bounds.height)
                    }
                    print("NOTATION_ARPEGGIATE|cross=\(crossStaff)|shared=\(shared)|width=\(width)|theme=\(theme)|opaque=\(opaque)|half=\(half)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationNonArpeggiateStylesUseMeasuredBracketInk() throws {
    func redBounds(_ snapshot: VisualSnapshot) throws -> CGRect {
        let data = try #require(snapshot.pixels)
        return data.withUnsafeBytes { raw in
            let pixels = raw.bindMemory(to: UInt8.self)
            var bounds = CGRect.null
            for index in stride(from: 0, to: pixels.count, by: 4) {
                if Int(pixels[index]) - max(Int(pixels[index + 1]), Int(pixels[index + 2])) > 8 {
                    bounds = bounds.union(CGRect(x: index / 4 % snapshot.width, y: index / 4 / snapshot.width,
                        width: 1, height: 1))
                }
            }
            return bounds
        }
    }
    let controls: [(String, String, String, Bool, Bool)] = [
        ("plain", "", "", false, false),
        ("opaque", ##" color="#FF0000""##, "", false, false),
        ("lower-color", "", ##" color="#FF0000""##, false, false),
        ("half", ##" color="#80FF0000""##, "", false, false),
        ("transparent", ##" color="#00FF0000""##, "", false, false),
        ("conflict", ##" color="#FF0000""##, ##" color="#0000FF""##, false, false),
        ("relative", ##" color="#FF0000" relative-x="-15" relative-y="10""##, #" relative-y="-10""#, false, false),
        ("absolute", ##" color="#FF0000" default-x="-35" default-y="30""##, #" default-y="-20""#, false, false),
        ("equivalent", ##" color="#FF0000" default-x="-30" relative-x="-5" default-y="20" relative-y="10""##, #" default-y="-10" relative-y="-10""#, false, false),
        ("bottom-x", ##" color="#FF0000""##, #" default-x="-35""#, false, false),
        ("split-x", ##" color="#FF0000" default-x="-20""##, #" default-x="-40""#, false, false),
        ("source-id", ##" color="#FF0000" id="bracket-top""##, #" id="bracket-bottom""#, false, false),
        ("invalid", ##" color="#invalid" relative-x="nan" default-y="inf""##, "", false, false),
        ("top-hidden", ##" color="#FF0000""##, "", true, false),
        ("bottom-hidden", ##" color="#FF0000""##, "", false, true),
        ("both-hidden", ##" color="#FF0000""##, "", true, true)
    ]
    for cross in [false, true] {
        let lowerStaff = cross ? 2 : 1
        let lowerOctave = cross ? 3 : 4
        let models = try controls.map { name, top, bottom, topHidden, bottomHidden in
            let a = topHidden ? #" print-object="no""# : ""
            let b = bottomHidden ? #" print-object="no""# : ""
            let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations\(a)><non-arpeggiate type="top" number="1"\(top)/></notations></note>
            <backup><duration>1</duration></backup>
            <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff><notations\(b)><non-arpeggiate type="bottom" number="1"\(bottom)/></notations></note>
            </measure></part></score-partwise>
            """
            return (name, try ruleVisualModel(xml: xml, tick: 0), topHidden || bottomHidden)
        }
        for width in [480, 800, 1600] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: width, height: 320)
                var hashes: [String: String] = [:]
                var colors: [String: Int] = [:]
                var geometries: [String: GrandStaffNonArpeggiateInk.Geometry] = [:]
                for (name, model, hidden) in models {
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                        measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                    hashes[name] = snapshot.hash
                    colors[name] = snapshot.chromaticInk?.red ?? 0
                    let marks = presentation.notationLayout.marks.filter { $0.kind == .nonArpeggiate }
                    #expect(marks.count == (hidden ? 0 : 1))
                    let box = try redBounds(snapshot)
                    if hidden || ["plain", "transparent", "invalid"].contains(name) {
                        #expect(box.isNull)
                        continue
                    }
                    let mark = try #require(marks.first)
                    let ink = try #require(mark.nonArpeggiateInk)
                    let layout = presentation.viewportLayout
                    let distance = Double((layout.bassBottomLineY - layout.trebleBottomLineY) / layout.lineSpacing)
                    let geometry = ink.geometry(staffBottomDistance: distance, collisionLevel: mark.collisionLevel)
                    geometries[name] = geometry
                    let translation = try #require(snapshot.contentTranslation)
                    let baseline = layout.trebleBottomLineY + translation.y
                    let origin = layout.xPosition(mark.xPosition, clamped: false) + translation.x
                    let bounds = geometry.bounds
                    let expected = CGRect(x: origin + bounds.minX * layout.lineSpacing,
                        y: baseline + bounds.minY * layout.lineSpacing, width: bounds.width * layout.lineSpacing,
                        height: bounds.height * layout.lineSpacing)
                    #expect(!box.isNull, "\(name) cross=\(cross) \(width) \(theme)")
                    #expect(abs(box.minX - expected.minX) <= 2)
                    #expect(abs(box.maxX - expected.maxX) <= 2)
                    #expect(abs(box.minY - expected.minY) <= 2)
                    #expect(abs(box.maxY - expected.maxY) <= 2)
                    #expect(snapshot.chromaticInk?.blue == 0)
                }
                #expect(hashes["opaque"] == hashes["lower-color"])
                #expect(hashes["opaque"] == hashes["conflict"])
                #expect(hashes["opaque"] == hashes["source-id"])
                #expect(hashes["absolute"] == hashes["equivalent"])
                let slanted = try #require(geometries["split-x"])
                #expect(abs(slanted.upperX - slanted.lowerX) > 1)
                #expect(slanted.bounds.width > 2)
                let bottomPositioned = try #require(geometries["bottom-x"])
                #expect(bottomPositioned.upperX == bottomPositioned.lowerX)
                #expect(hashes["invalid"] == hashes["plain"])
                #expect(hashes["top-hidden"] == hashes["bottom-hidden"])
                #expect(hashes["top-hidden"] == hashes["both-hidden"])
                let opaque = try #require(colors["opaque"])
                let half = try #require(colors["half"])
                #expect(opaque > 0)
                #expect(abs(Double(half) / Double(opaque) - 0.5) < 0.05)
                let before = try #require(geometries["opaque"])
                let after = try #require(geometries["relative"])
                #expect(abs(after.bounds.minX - before.bounds.minX + 1.5) < 0.000001)
                #expect(abs(after.bounds.minY - before.bounds.minY + 1) < 0.000001)
                #expect(abs(after.bounds.maxY - before.bounds.maxY - 1) < 0.000001)
                print("NOTATION_NONARPEGGIATE_STYLE|cross=\(cross)|width=\(width)|theme=\(theme)|opaque=\(opaque)|half=\(half)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationTieAndSlurUseWrittenCurveInk() throws {
    let controls: [(String, String, String, Bool, Bool)] = [
        ("plain", "", "", false, false),
        ("solid", #" line-type="solid""#, "", false, false),
        ("opaque", ##" color="#FF0000""##, "", false, false),
        ("stop-color", "", ##" color="#FF0000""##, false, false),
        ("half", ##" color="#80FF0000""##, "", false, false),
        ("transparent", ##" color="#00FF0000""##, "", false, false),
        ("conflict", ##" color="#FF0000""##, ##" color="#0000FF""##, false, false),
        ("dashed", ##" color="#FF0000" line-type="dashed""##, "", false, false),
        ("custom-dash", ##" color="#FF0000" line-type="dashed" dash-length="10" space-length="8""##, "", false, false),
        ("dotted", ##" color="#FF0000" line-type="dotted""##, "", false, false),
        ("wavy", ##" color="#FF0000" line-type="wavy""##, "", false, false),
        ("under", ##" color="#FF0000" orientation="under""##, "", false, false),
        ("below", ##" color="#FF0000" placement="below""##, "", false, false),
        ("absolute", ##" color="#FF0000" default-y="30""##, #" default-y="30""#, false, false),
        ("equivalent", ##" color="#FF0000" default-y="20" relative-y="10""##, #" default-y="20" relative-y="10""#, false, false),
        ("controls", ##" color="#FF0000" bezier-x="10" bezier-y="20""##, #" bezier-x="-10" bezier-y="20""#, false, false),
        ("relative", ##" color="#FF0000" relative-x="2" relative-y="10""##, #" relative-x="2" relative-y="10""#, false, false),
        ("invalid", ##" color="#invalid" relative-x="nan" bezier-y="inf""##, "", false, false),
        ("hidden-start", ##" color="#FF0000""##, "", true, false),
        ("hidden-stop", ##" color="#FF0000""##, "", false, true),
        ("hidden-both", ##" color="#FF0000""##, "", true, true)
    ]
    for staff in [1, 2] {
        for kind in ["tied", "slur"] {
            let octave = staff == 1 ? 5 : 3
            let models = try controls.map { name, a, b, hideA, hideB in
                func note(type: String, attributes: String, hidden: Bool) -> String {
                    let step = kind == "tied" || type == "start" ? "C" : "E"
                    let sound = kind == "tied" ? "<tie type=\"\(type)\"/>" : ""
                    let printout = hidden ? #" print-object="no""# : ""
                    return "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>1</duration>\(sound)<voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations\(printout)><\(kind) type=\"\(type)\"\(attributes)/></notations></note>"
                }
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                \(note(type: "start", attributes: a, hidden: hideA))
                \(note(type: "stop", attributes: b, hidden: hideB))
                </measure></part></score-partwise>
                """
                return (name, try ruleVisualModel(xml: xml, tick: 0), hideA || hideB)
            }
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let viewport = CGSize(width: width, height: 320)
                    var hashes: [String: String] = [:]
                    var red: [String: Int] = [:]
                    for (name, model, hidden) in models {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                            lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                            measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                        let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                        hashes[name] = snapshot.hash
                        red[name] = snapshot.chromaticInk?.red ?? 0
                        let count = kind == "tied" ? presentation.notationLayout.ties.count : presentation.notationLayout.slurs.count
                        #expect(count == (hidden ? 0 : 1))
                        if hidden || ["plain", "solid", "transparent", "invalid"].contains(name) {
                            #expect(red[name] == 0)
                        } else {
                            #expect((red[name] ?? 0) > 0, "\(name) staff=\(staff) \(kind) \(width) \(theme)")
                            #expect(snapshot.chromaticInk?.blue == 0)
                        }
                    }
                    #expect(hashes["plain"] == hashes["solid"] && hashes["plain"] == hashes["invalid"])
                    #expect(hashes["opaque"] == hashes["stop-color"] && hashes["opaque"] == hashes["conflict"])
                    #expect(hashes["under"] == hashes["below"])
                    #expect(hashes["absolute"] == hashes["equivalent"])
                    #expect(hashes["hidden-start"] == hashes["hidden-stop"] && hashes["hidden-start"] == hashes["hidden-both"])
                    #expect(hashes["transparent"] == hashes["hidden-both"])
                    let variants = ["opaque", "dashed", "custom-dash", "dotted", "wavy", "under", "absolute", "controls", "relative"]
                    #expect(Set(variants.compactMap { hashes[$0] }).count == variants.count)
                    let opaque = try #require(red["opaque"])
                    let half = try #require(red["half"])
                    #expect(opaque > 0 && abs(Double(half) / Double(opaque) - 0.5) < 0.06)
                    #expect((red["custom-dash"] ?? 0) < opaque && (red["dotted"] ?? 0) < opaque)
                    print("NOTATION_CURVE_STYLE|staff=\(staff)|kind=\(kind)|width=\(width)|theme=\(theme)|opaque=\(opaque)|half=\(half)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationCurvePairingPreservesContinuedAndLocalInk() throws {
    let red = ##" color="#FF0000""##
    for staff in [1, 2] {
        let octave = staff == 1 ? 5 : 3
        func model(_ declarations: [String]) throws -> VisualNotationModel {
            let notes = declarations.enumerated().map { _, declaration in
                "<note><pitch><step>C</step><octave>\(octave)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff>\(declaration)</note>"
            }.joined()
            return try ruleVisualModel(xml: """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                \(notes)
                </measure></part></score-partwise>
                """, tick: 0)
        }
        func notation(_ contents: String, hidden: Bool = false) -> String {
            "<notations" + (hidden ? #" print-object="no""# : "") + ">\(contents)</notations>"
        }
        var controls: [(String, VisualNotationModel, Int, Bool)] = [
            ("blank", try model(["", "", ""]), 0, false),
            ("let-ring", try model([notation("<tied type=\"let-ring\"\(red)/>"), "", ""]), 1, true),
            ("single", try model([notation("<tied type=\"start\"\(red)/><tied type=\"stop\"/>"), "", ""]), 1, true),
            ("local-hidden", try model([notation("<tied type=\"let-ring\"\(red)/>", hidden: true), "", ""]), 0, false)
        ]
        for kind in ["tied", "slur"] {
            let start = "<\(kind) type=\"start\" number=\"1\"\(red)/>"
            let incoming = "<\(kind) type=\"continue\" number=\"01\" bezier-x=\"-15\" bezier-y=\"12\""
            let stop = "<\(kind) type=\"stop\" number=\"1\"/>"
            controls += [
                ("\(kind)-continued", try model([notation(start), notation(incoming + "/>"), notation(stop)]), 2, true),
                ("\(kind)-hidden", try model([notation(start), notation(incoming + "/>", hidden: true), notation(stop)]), 0, false),
                ("\(kind)-unpaired", try model([notation(start), notation(incoming + "/>"), notation("<\(kind) type=\"stop\" number=\"2\"/>")]), 0, false)
            ]
            if kind == "slur" {
                let outgoing = #" bezier-x2="20" bezier-y2="-20""#
                controls.append(("slur-outgoing", try model([notation(start),
                    notation(incoming + outgoing + "/>"), notation(stop)]), 2, true))
            }
        }
        for width in [480, 800, 1600] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: width, height: 320)
                var hashes: [String: String] = [:]
                for (name, model, count, hasInk) in controls {
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                        measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    hashes[name] = snapshot.hash
                    #expect(presentation.notationLayout.ties.count + presentation.notationLayout.slurs.count == count)
                    #expect(((snapshot.chromaticInk?.red ?? 0) > 0) == hasInk, "\(name) staff=\(staff) \(width) \(theme)")
                    #expect(snapshot.chromaticInk?.blue == 0)
                }
                #expect(hashes["let-ring"] == hashes["single"])
                for name in ["local-hidden", "tied-hidden", "slur-hidden", "tied-unpaired", "slur-unpaired"] {
                    #expect(hashes[name] == hashes["blank"])
                }
                #expect(hashes["let-ring"] != hashes["blank"])
                #expect(hashes["tied-continued"] != hashes["slur-continued"])
                #expect(hashes["slur-continued"] != hashes["slur-outgoing"])
                print("NOTATION_CURVE_PAIRING|staff=\(staff)|width=\(width)|theme=\(theme)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
            }
        }
    }
}

@MainActor
private func ruleVisualModel(xml: String, tick: Int) throws -> VisualNotationModel {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let timeline = MusicXMLCoreMapping.attributeTimeline(score)
    return VisualNotationModel(
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
            plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score),
        overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
    )
}

// Research-only repeated layout timing. Candidate overlaps are deliberately
// scoped to different onsets on the same staff; chord seconds may overlap by
// design. This is a geometry lower bound, not a claim about all ink collisions.
@MainActor
private func referenceScrollSweep(
    digest: String,
    model: VisualNotationModel,
    timeline: ScoreAttributeTimeline,
    prepared: GrandStaffNotationLayoutService.Prepared,
    viewModel: GrandStaffNotationPresentationViewModel
) {
    let ticks = Array(Set(model.measureSpans.map(\.startTick))).sorted()
    for width in [CGFloat(480), 800, 1200] {
        var timings: [Double] = []
        var headPairs = 0
        var overlappingWindows = 0
        for repetition in 0..<3 {
            for tick in ticks {
                let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
                let start = DispatchTime.now().uptimeNanoseconds
                let presentation = viewModel.makePresentation(
                    size: CGSize(width: width, height: 320), lineSpacing: 14,
                    prepared: prepared, overlay: .empty, context: context,
                    focusedHand: nil, scrollTick: Double(tick)
                )
                timings.append(elapsedMilliseconds(since: start))
                if repetition == 0 {
                    let count = overlappingHeadPairs(presentation)
                    headPairs += count
                    overlappingWindows += count == 0 ? 0 : 1
                }
            }
        }
        let sorted = timings.sorted()
        guard let maximum = sorted.last else { continue }
        print("NOTATION_REFERENCE_SWEEP|\(digest)|width=\(Int(width))|anchors=\(ticks.count)|samples=\(sorted.count)|median_ms=\(sorted[sorted.count / 2])|p95_ms=\(sorted[Int(Double(sorted.count - 1) * 0.95)])|max_ms=\(maximum)|candidate_head_pairs=\(headPairs)|candidate_windows=\(overlappingWindows)")
    }
}

private func overlappingHeadPairs(_ presentation: GrandStaffNotationPresentation) -> Int {
    let viewport = presentation.viewportLayout
    let metrics = GrandStaffEngravingMetrics()
    let boxes = presentation.notationLayout.items.compactMap { item -> (tick: Int, staff: Int, rect: CGRect)? in
        guard let glyph = item.noteheadGlyphToken, let bounds = metrics.bounds(for: glyph) else { return nil }
        let scale = metrics.glyphScale(size: item.noteSize)
        let x = viewport.xPosition(item.xPosition) + item.noteheadXOffset * viewport.noteheadColumnWidth * scale
        guard x >= viewport.contentMinX, x <= viewport.contentMaxX else { return nil }
        let y = viewport.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber)
        let unit = viewport.lineSpacing * scale
        return (item.tick, item.staffNumber, CGRect(
            x: x + bounds.minX * unit, y: y - bounds.maxY * unit,
            width: bounds.width * unit, height: bounds.height * unit
        ))
    }.sorted { $0.rect.minX < $1.rect.minX }
    var count = 0
    for (index, box) in boxes.enumerated() {
        for other in boxes.dropFirst(index + 1) {
            if other.rect.minX >= box.rect.maxX { break }
            if box.staff == other.staff, box.tick != other.tick, box.rect.intersects(other.rect) {
                count += 1
            }
        }
    }
    return count
}

@MainActor
@Test
func notationDalSegnoKeepsOrphanEndpointsWithoutInventingInkOrVelocity() async throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1">
        <measure number="1">
          <attributes><divisions>2</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
          <direction placement="below"><direction-type><dynamics><p/></dynamics></direction-type><staff>1</staff></direction>
          <direction placement="above"><direction-type><wedge type="crescendo" number="1"/></direction-type><staff>1</staff></direction>
          <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type><staff>1</staff></note>
        </measure>
        <measure number="2">
          <direction><direction-type><segno/></direction-type><sound segno="S1"/></direction>
          <direction placement="above"><direction-type><wedge type="stop" number="1"/></direction-type><staff>1</staff></direction>
          <direction placement="below"><direction-type><dynamics><f/></dynamics></direction-type><staff>1</staff></direction>
          <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type><staff>1</staff></note>
        </measure>
        <measure number="3">
          <direction placement="below"><direction-type><dynamics><ff/></dynamics></direction-type><staff>1</staff></direction>
          <direction placement="above"><direction-type><wedge type="diminuendo" number="1"/></direction-type><staff>1</staff></direction>
          <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>eighth</type><staff>1</staff></note>
          <note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>eighth</type><staff>1</staff></note>
          <direction><direction-type><words>D.S.</words></direction-type><sound dalsegno="S1"/></direction>
        </measure>
        <measure number="4">
          <direction placement="above"><direction-type><wedge type="stop" number="1"/></direction-type><staff>1</staff></direction>
          <direction placement="below"><direction-type><dynamics><p/></dynamics></direction-type><staff>1</staff></direction>
          <note><pitch><step>G</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type><staff>1</staff></note>
        </measure>
      </part>
    </score-partwise>
    """
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "dal-segno.musicxml")
    try Data(xml.utf8).write(to: url)
    let prepared = try await prepareTestScorePerformance(
        songID: UUID(), from: url, options: .referencePlayback
    )
    let score = prepared.scoreContext.preparedScore
    let projection = prepared.notationProjection
    let events = prepared.performancePlan.noteEvents
    #expect(events.map(\.midiNote) == [60, 62, 64, 65, 62, 64, 65, 67])
    #expect(projection.wedgeEndpoints.map(\.source) == score.wedgeEvents.map(MusicXMLCoreMapping.wedge))
    #expect(score.wedgeEvents.count == 6)
    let association = MusicXMLWedgePairing(events: score.wedgeEvents)
    #expect(association.spans.count == 2)
    #expect(association.issues.count == 2)
    let q = ScoreTimebase.ticksPerQuarter
    let abandoned = try #require(events.first { $0.writtenOnTick == 2 * q + q / 2 })
    let completed = try #require(events.first { $0.writtenOnTick == 4 * q + q / 2 })
    #expect(abandoned.velocityResolution.curveVelocity == nil)
    #expect(Int(abandoned.velocity) == abandoned.velocityResolution.baseVelocity)
    #expect(try #require(completed.velocityResolution.curveVelocity) < Double(completed.velocityResolution.baseVelocity))

    let layout = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: projection, measureSpans: prepared.measureSpans
    ))
    #expect(layout.wedges.map(\.startTick) == [0, 4 * q])
    #expect(layout.wedges.map(\.endTick) == [q, 5 * q])
    let drawnIDs = Set(layout.wedges.flatMap { [$0.startID, $0.endID] })
    let pairedEndpoints = projection.wedgeEndpoints.filter { endpoint in
        endpoint.source.endpointID.map { drawnIDs.contains($0) } ?? false
    }
    #expect(pairedEndpoints.count == 4)
    let context = GrandStaffNotationContext(
        attributeTimeline: try #require(prepared.attributeTimeline), atTick: 3 * q
    )
    func model(endpoints: [ScoreNotationProjection.WedgeEndpoint]) -> VisualNotationModel {
        let sourceEndpoints = endpoints.map(\.source)
        let sourceWedges = score.wedgeEvents.filter {
            sourceEndpoints.contains(MusicXMLCoreMapping.wedge($0))
        }
        #expect(sourceWedges.map(MusicXMLCoreMapping.wedge) == sourceEndpoints)
        return VisualNotationModel(
            measureSpans: prepared.measureSpans,
            projection: ScoreNotationProjection(
                sourceNotes: projection.sourceNotes, performedOccurrences: projection.performedOccurrences,
                marks: projection.marks, wedgeEndpoints: endpoints,
                wedgePairing: MusicXMLCoreMapping.wedgePairing(MusicXMLWedgePairing(events: sourceWedges)),
                attributeChanges: projection.attributeChanges, fallbacks: projection.fallbacks
            ),
            overlay: .init(activeEventIDs: [], activeTickRange: nil), context: context
        )
    }
    for width in [480.0, 800.0, 1200.0] {
        for tick in [q / 2, 4 * q + q / 2] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: model(endpoints: projection.wedgeEndpoints),
                                            scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let completeOnly = try visualSnapshot(model: model(endpoints: pairedEndpoints),
                                                  scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let noWedges = try visualSnapshot(model: model(endpoints: []),
                                              scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.hash == completeOnly.hash)
            #expect(actual.hash != noWedges.hash)
        }
    }
}

@MainActor
@Test
func notationMalformedWedgeAppearanceKeepsSourceFactsButUsesSafeNativeGeometry() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let huge = String(repeating: "9", count: 310)
    func scoreXML(malformed: Bool) -> String {
        let placement = malformed ? "sideways" : "below"
        let style = malformed
            ? "niente=\"maybe\" line-type=\"broken\" color=\"#GGGGGG\" dash-length=\"-2\" space-length=\"0x1p2\" default-x=\"\(huge)\" default-y=\"\(huge)\" relative-x=\"1e308\" relative-y=\"NaN\""
            : ""
        let stopStyle = malformed ? "spread=\"-1\" relative-y=\"\(huge)\"" : ""
        return """
        <score-partwise version="4.0">
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <direction><direction-type><dynamics><p/></dynamics></direction-type><staff>1</staff></direction>
        <direction placement="\(placement)"><direction-type><wedge type="crescendo" number="1" \(style)/></direction-type><staff>1</staff></direction>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        <direction><direction-type><wedge type="stop" number="1" \(stopStyle)/></direction-type><staff>1</staff></direction>
        <direction><direction-type><dynamics><f/></dynamics></direction-type><staff>1</staff></direction>
        <note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        <barline location="right"><repeat direction="backward"/></barline>
        </measure></part></score-partwise>
        """
    }
    let service = ScorePreparationService()
    let sourceID = UUID()
    let bad = directory.appending(path: "malformed.musicxml")
    let good = directory.appending(path: "control.musicxml")
    try Data(scoreXML(malformed: true).utf8).write(to: bad)
    try Data(scoreXML(malformed: false).utf8).write(to: good)
    func prepare(_ url: URL, options: ScorePreparationOptions) async throws -> PreparedScorePerformance {
        try await prepareTestScorePerformance(songID: sourceID, from: url,
            options: options, preparation: service)
    }
    let q = ScoreTimebase.ticksPerQuarter
    for options in [ScorePreparationOptions.written, .referencePlayback] {
        let malformed = try await prepare(bad, options: options)
        let control = try await prepare(good, options: options)
        let projected = malformed.notationProjection.wedgeEndpoints.map(\.source)
        let sourceWedges = malformed.scoreContext.preparedScore.wedgeEvents
        #expect(projected == sourceWedges.map(MusicXMLCoreMapping.wedge))
        #expect(sourceWedges.first?.appearance.line.style.sourceAttributes.sourceValue(for: "default-y") == huge)
        #expect(sourceWedges.first?.appearance.line.style.sourceAttributes.sourceValue(for: "line-type") == "broken")
        #expect(sourceWedges.first?.appearance.line.style.sourceAttributes.sourceValue(for: "color") == "#GGGGGG")
        #expect(sourceWedges.last?.appearance.line.style.sourceAttributes.sourceValue(for: "spread") == "-1")
        #expect(malformed.performancePlan.noteEvents.map(\.velocityResolution) == control.performancePlan.noteEvents.map(\.velocityResolution))
        #expect(malformed.performancePlan.noteEvents.map(\.performedOnTick) == control.performancePlan.noteEvents.map(\.performedOnTick))
        #expect(malformed.performancePlan.noteEvents.map(\.performedOffTick) == control.performancePlan.noteEvents.map(\.performedOffTick))
        let layout = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: malformed.notationProjection, measureSpans: malformed.measureSpans
        ))
        #expect(layout.wedges.count == (options.scoreOrder == .written ? 1 : 2))
        for width in [480.0, 800.0, 1200.0] {
            for tick in options.scoreOrder == .written ? [q] : [q, 5 * q] {
                func model(_ prepared: PreparedScorePerformance) throws -> VisualNotationModel {
                    VisualNotationModel(measureSpans: prepared.measureSpans, projection: prepared.notationProjection,
                        overlay: .empty, context: GrandStaffNotationContext(
                            attributeTimeline: try #require(prepared.attributeTimeline), atTick: tick))
                }
                let viewport = CGSize(width: width, height: 320)
                let rawPixels = try visualSnapshot(model: model(malformed), scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
                let cleanPixels = try visualSnapshot(model: model(control), scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
                #expect(rawPixels.height == cleanPixels.height)
                #expect(rawPixels.height < 1000)
                #expect(rawPixels.hash == cleanPixels.hash)
            }
        }
    }
}

@MainActor
@Test
func notationEveryFermataShapeAndOrientationUsesDistinctInkAndStablePlayback() throws {
    // Independent source tokens and SMuFL reference values: do not derive expected
    // glyphs from the production shape resolver.
    let shapes: [(String, UInt32, UInt32)] = [
        ("normal", 0xE4C0, 0xE4C1), ("angled", 0xE4C4, 0xE4C5),
        ("square", 0xE4C6, 0xE4C7), ("double-angled", 0xE4C2, 0xE4C3),
        ("double-square", 0xE4C8, 0xE4C9), ("double-dot", 0xE4CA, 0xE4CB),
        ("half-curve", 0xE4CC, 0xE4CD), ("curlew", 0xE4D6, 0xE4D6),
    ]
    func xml(fermata: String, restFermata: String = "", hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff>
          <notations\(hidden ? " print-object=\"no\"" : "")>\(fermata)</notations></note>
        <note><rest/><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff>\(restFermata)</note>
        <note><pitch><step>G</step><octave>3</octave></pitch><duration>2</duration><voice>2</voice><type>half</type><staff>2</staff></note>
        <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
        """
    }
    let q = ScoreTimebase.ticksPerQuarter
    let controlXML = xml(fermata: "<fermata/>")
    let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let controlPlan = makeTestScorePerformancePlan(from: controlScore)
    var hashes: [Int: Set<String>] = [:]
    for (shape, aboveCode, belowCode) in shapes {
        for (type, code) in [("upright", aboveCode), ("inverted", belowCode)] {
            let sourceXML = xml(fermata: "<fermata type=\"\(type)\">\(shape)</fermata>")
            let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let plan = makeTestScorePerformancePlan(from: score)
            #expect(plan.noteEvents == controlPlan.noteEvents)
            #expect(plan.controllerEvents == controlPlan.controllerEvents)
            #expect(plan.tempoEvents == controlPlan.tempoEvents)
            let model = try ruleVisualModel(xml: sourceXML, tick: 0)
            let source = try #require(model.projection.marks.first { $0.kind == .fermata })
            #expect(score.fermataEvents.first?.appearance?.shapeToken == shape)
            #expect(source.fermataAppearance?.shape?.rawValue == shape)
            #expect(score.fermataEvents.first?.appearance?.style.sourceAttributes.sourceValue(for: "type") == type)
            #expect(source.fermataAppearance?.orientation?.rawValue == type)
            #expect(source.attachedNoteID?.sourceID == score.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
            let layout = GrandStaffNotationLayoutService().makeLayout(
                projection: model.projection, measureSpans: model.measureSpans,
                context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0
            )
            let mark = try #require(layout.marks.first { $0.kind == .fermata })
            #expect(mark.id == source.id)
            #expect(mark.glyphToken?.smuflCodePoint == code)
            #expect(mark.placement == (type == "upright" ? .above : .below))
            #expect(mark.staffNumber == 2)
            let attached = try #require(layout.items.first { $0.occurrenceID == source.attachedNoteID?.description })
            #expect(mark.minimumStaffStep == attached.staffStep)
            #expect(mark.maximumStaffStep == attached.staffStep)
            for width in [480, 800, 1600] {
                let snapshot = try visualSnapshot(
                    model: model, scrollTick: 0,
                    viewport: CGSize(width: CGFloat(width), height: 320), fullCanvas: true
                )
                #expect(snapshot.sampledInkPixelCount > 100)
                let inserted = hashes[width, default: []].insert(snapshot.hash).inserted
                #expect(inserted,
                        Comment(rawValue: "Duplicate ink: \(shape), \(type), \(width)"))
                print("NOTATION_FERMATA_PROBE|\(shape)|\(type)|\(width)|\(snapshot.description)")
            }
        }
    }
    #expect(hashes.values.allSatisfy { $0.count == 16 })

    let multiple = xml(fermata: "<fermata type=\"upright\">angled</fermata><fermata type=\"inverted\">square</fermata>",
                       restFermata: "<notations><fermata>double-dot</fermata></notations>")
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(multiple.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: makeTestScorePerformancePlan(from: expanded), sourceScore: written, performedScore: expanded)
    let signs = projection.marks.filter { $0.kind == .fermata }
    #expect(signs.count == 6)
    #expect(Set(signs.map(\.id)).count == 6)
    #expect(signs.map(\.tick) == [0, 0, q, 4*q, 4*q, 5*q])
    let repeatedLayout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: Double(3*q)
    )
    let restMark = try #require(repeatedLayout.marks.first { $0.kind == .fermata && $0.tick == q })
    let rest = try #require(repeatedLayout.rests.first { $0.tick == q })
    #expect(restMark.staffNumber == rest.staffNumber && restMark.minimumStaffStep == rest.staffStep)
    #expect(restMark.maximumStaffStep == rest.staffStep)

    let hiddenXML = xml(fermata: "<fermata>square</fermata>", hidden: true)
    let hiddenScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
    let hiddenModel = try ruleVisualModel(xml: hiddenXML, tick: 0)
    #expect(hiddenScore.fermataEvents.first?.appearance?.isPrintObjectVisible == false)
    #expect(hiddenModel.projection.marks.first { $0.kind == .fermata }?.fermataAppearance?.isPrintObjectVisible == false)
    #expect(makeTestScorePerformancePlan(from: hiddenScore).noteEvents == controlPlan.noteEvents)
    let absent = try ruleVisualModel(xml: xml(fermata: ""), tick: 0)
    for width in [480, 800, 1600] {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        #expect(try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true).hash
            == visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true).hash)
    }
    let invalidXML = xml(fermata: "<fermata type=\"inverted\">future</fermata>")
    let invalidSource = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(invalidXML.utf8))
    let invalid = try ruleVisualModel(xml: invalidXML, tick: 0)
    #expect(invalidSource.fermataEvents.first?.appearance?.shapeToken == "future")
    #expect(invalid.projection.marks.first { $0.kind == .fermata }?.fermataAppearance?.shape == nil)
    #expect(invalid.projection.fallbacks.contains { $0.kind == .mark && $0.sourceKindToken == "fermata" })
    #expect(try visualSnapshot(model: invalid, scrollTick: 0).hash == visualSnapshot(model: absent, scrollTick: 0).hash)
}

@MainActor
@Test
func notationCommonOrnamentsRetainWrittenIdentityAndVisibleInkWithoutChangingPlayback() throws {
    try compareNotationSourceRulePixels(trillVisualRuleProbe)
    let signs: [(String, UInt32)] = [
        ("trill-mark", 0xE566), ("mordent", 0xE56D), ("inverted-mordent", 0xE56C),
        ("turn", 0xE567), ("inverted-turn", 0xE568), ("turn slash=\"yes\"", 0xE569),
        ("vertical-turn", 0xE56A), ("inverted-vertical-turn", 0xE56B)
    ]
    func xml(sign: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(sign)</ornaments></notations></note>
        <note><pitch><step>G</step><octave>3</octave></pitch><duration>3</duration><voice>2</voice><type>half</type><dot/><staff>2</staff></note>
        <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
        """
    }
    let absent = try ruleVisualModel(xml: xml(sign: ""), tick: 0)
    var hashes: [Int: Set<String>] = [:]
    for (element, expectedCode) in signs {
        for placement in ["above", "below"] {
            let sign = "<\(element) placement=\"\(placement)\"/>"
            let sourceXML = xml(sign: sign)
            let hiddenXML = xml(sign: sign, hidden: true)
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
            let plan = makeTestScorePerformancePlan(from: source)
            let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
            #expect(plan.noteEvents == hiddenPlan.noteEvents)
            #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
            #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
            let model = try ruleVisualModel(xml: sourceXML, tick: 0)
            let hiddenModel = try ruleVisualModel(xml: hiddenXML, tick: 0)
            let notation = try #require(model.projection.sourceNotes[0].performanceNotations.first)
            #expect(notation.sourceID?.sourceNoteID == source.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
            #expect(notation.style.placement == (placement == "above" ? .above : .below))
            #expect(model.projection.fallbacks.allSatisfy { $0.sourceNotationID != notation.sourceID })
            let layout = GrandStaffNotationLayoutService().makeLayout(projection: model.projection,
                measureSpans: model.measureSpans, context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
            let mark = try #require(layout.marks.first { mark in if case .ornament = mark.kind { true } else { false } })
            #expect(mark.glyphToken?.smuflCodePoint == expectedCode)
            #expect(mark.placement == (placement == "above" ? .above : .below))
            #expect(mark.staffNumber == 2 && mark.voice == 2)
            let item = try #require(layout.items.first { $0.tick == 0 })
            #expect(mark.minimumStaffStep == item.staffStep && mark.maximumStaffStep == item.staffStep)
            #expect(mark.id.hasPrefix(item.occurrenceID + ":ornament:"))
            for width in [480, 800, 1600] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                let visible = try visualSnapshot(model: model, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let control = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(visible.hash != control.hash)
                #expect(invisible.hash == control.hash)
                let inserted = hashes[width, default: []].insert(visible.hash).inserted
                #expect(inserted, Comment(rawValue: "\(element), \(placement), \(width)"))
                print("NOTATION_ORNAMENT_PROBE|\(element)|\(placement)|\(width)|source=\(visible.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
    }
    #expect(hashes.values.allSatisfy { $0.count == 16 })
    let written = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml(sign: "<trill-mark/><mordent/>").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let projection = try ScoreNotationProjection(sourceScore: written).associatingPerformance(
        plan: makeTestScorePerformancePlan(from: expanded), sourceScore: written, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: 0)
    let marks = layout.marks.filter { mark in if case .ornament = mark.kind { true } else { false } }
    #expect(marks.count == 4 && Set(marks.map(\.id)).count == 4)
    #expect(marks.map(\.tick) == [0, 0, ScoreTimebase.ticksPerQuarter * 4, ScoreTimebase.ticksPerQuarter * 4])
    let unsupported = try ruleVisualModel(xml: xml(sign: "<other-ornament smufl=\"ornamentUnknown\"/><other-ornament smufl=\"ornamentUnknownTwo\"/>"), tick: 0)
    #expect(unsupported.projection.fallbacks.filter { $0.reason == .unsupportedPerformanceNotation }.count == 2)
    #expect(try visualSnapshot(model: unsupported, scrollTick: 0).hash == visualSnapshot(model: absent, scrollTick: 0).hash)
}

@MainActor
@Test
func notationArticulationsAndPausesKeepTheirWrittenShapesAndVisibleInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationArticulations")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_ARTICULATION_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let signs: [(String, String, String, UInt32, UInt32)] = [
        ("accent", "", "", 0xE4A0, 0xE4A1),
        ("strong-accent", " type=\"up\"", "", 0xE4AC, 0xE4AC),
        ("strong-accent", " type=\"down\"", "", 0xE4AD, 0xE4AD),
        ("staccato", "", "", 0xE4A2, 0xE4A3),
        ("tenuto", "", "", 0xE4A4, 0xE4A5),
        ("detached-legato", "", "", 0xE4B2, 0xE4B3),
        ("staccatissimo", "", "", 0xE4A6, 0xE4A7),
        ("spiccato", "", "", 0xE4AA, 0xE4AB),
        ("stress", "", "", 0xE4B6, 0xE4B7),
        ("unstress", "", "", 0xE4B8, 0xE4B9),
        ("soft-accent", "", "", 0xED40, 0xED41),
        ("breath-mark", "", "", 0xE4CE, 0xE4CE),
        ("breath-mark", "", "comma", 0xE4CE, 0xE4CE),
        ("breath-mark", "", "tick", 0xE4CF, 0xE4CF),
        ("breath-mark", "", "upbow", 0xE4D0, 0xE4D0),
        ("breath-mark", "", "salzedo", 0xE4D5, 0xE4D5),
        ("caesura", "", "", 0xE4D1, 0xE4D1),
        ("caesura", "", "normal", 0xE4D1, 0xE4D1),
        ("caesura", "", "thick", 0xE4D2, 0xE4D2),
        ("caesura", "", "short", 0xE4D3, 0xE4D3),
        ("caesura", "", "curved", 0xE4D4, 0xE4D4),
        ("caesura", "", "single", 0xF42C, 0xF42C)
    ]
    func xml(sign: String, hidden: Bool = false, rest: Bool = false, stem: String = "up") -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>4</octave></pitch>")<duration>1</duration><voice>1</voice><type>quarter</type>\(rest ? "" : "<stem>\(stem)</stem>")<staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><articulations>\(sign)</articulations></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }
    let service = GrandStaffNotationLayoutService()
    for (rest, stem) in [(false, "up"), (false, "down"), (true, "none")] {
        let absent = try ruleVisualModel(xml: xml(sign: "", rest: rest, stem: stem), tick: 0)
        var hashes: [Int: [String: String]] = [:]
        for (index, sign) in signs.enumerated() where !rest || index >= 11 {
            let (name, attributes, value, aboveCode, belowCode) = sign
            for placement in ["above", "below"] {
                let element = "<\(name)\(attributes) placement=\"\(placement)\">\(value)</\(name)>"
                let written = try ruleVisualModel(xml: xml(sign: element, rest: rest, stem: stem), tick: 0)
                let hidden = try ruleVisualModel(xml: xml(sign: element, hidden: true, rest: rest, stem: stem), tick: 0)
                let layout = service.makeLayout(projection: written.projection, measureSpans: written.measureSpans,
                    context: written.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
                let mark = try #require(layout.marks.first { $0.articulationAppearance != nil })
                let expectedCode = placement == "above" ? aboveCode : belowCode
                #expect(mark.glyphToken?.smuflCodePoint == expectedCode)
                #expect(mark.placement == (placement == "above" ? .above : .below))
                #expect(mark.articulationAppearance?.sourceID?.sourceNoteID == written.projection.sourceNotes[0].id)
                #expect((mark.attachedRestID != nil) == rest)
                #expect((mark.rightOffsetStaffSpaces != nil) == (index >= 11))
                #expect(written.projection.fallbacks.isEmpty)
                if !rest, index == 10 {
                    let item = try #require(layout.items.first { $0.tick == 0 })
                    let chord = try #require(layout.chords.first { $0.id == item.chordID })
                    let metrics = GrandStaffEngravingMetrics()
                    let sameSide = (stem == "up" && placement == "above") || (stem == "down" && placement == "below")
                    let anchor = try #require(placement == "above" ? mark.maximumStaffStep : mark.minimumStaffStep)
                    if sameSide {
                        let distance = Double(abs(anchor - item.staffStep)) / 2 + metrics.markNoteGap
                        #expect(distance >= chord.tremoloStemLength(beamed: false, metrics: metrics)
                            + metrics.stemThickness / 2 + metrics.articulationStemClearance)
                    } else { #expect(anchor == item.staffStep) }
                }
                let key = "\(expectedCode)-\(placement)"
                for width in [480, 800, 1600] {
                    let viewport = CGSize(width: CGFloat(width), height: 320)
                    let prefix = "\(rest ? "rest" : "note")-\(stem)-\(index)-\(placement)"
                    let actual = try visualSnapshot(model: written, scrollTick: 0,
                        imageURL: width == 800 ? output?.appending(path: "\(prefix).png") : nil,
                        viewport: viewport, fullCanvas: true)
                    let control = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    let invisible = try visualSnapshot(model: hidden, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    #expect(actual.sampledInkPixelCount > 100 && actual.hash != control.hash)
                    #expect(invisible.hash == control.hash)
                    if let prior = hashes[width]?[key] { #expect(prior == actual.hash) }
                    else {
                        #expect(hashes[width]?.values.contains(actual.hash) != true)
                        hashes[width, default: [:]][key] = actual.hash
                    }
                    print("NOTATION_ARTICULATION_PROBE|rest=\(rest)|stem=\(stem)|index=\(index)|placement=\(placement)|width=\(width)|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
                }
            }
        }
    }
}

@MainActor
@Test
func notationRestDisplayPositionChangesVisibleInkWithoutSoundingPitch() throws {
    try compareNotationSourceRulePixels(restPositionVisualRuleProbe)
    let sourceXML = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
    <clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>half</type></note>
    <note><rest><display-step>A</display-step><display-octave>5</display-octave></rest><duration>2</duration><type>half</type><notations><fermata/></notations></note>
    </measure></part></score-partwise>
    """
    let controlXML = sourceXML.replacingOccurrences(of: "<rest><display-step>A</display-step><display-octave>5</display-octave></rest>", with: "<rest/>")
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let sourcePlan = makeTestScorePerformancePlan(from: source)
    let controlPlan = makeTestScorePerformancePlan(from: control)
    #expect(sourcePlan.noteEvents == controlPlan.noteEvents)
    #expect(sourcePlan.tempoEvents == controlPlan.tempoEvents)
    #expect(sourcePlan.controllerEvents == controlPlan.controllerEvents)
    let tick = 2 * ScoreTimebase.ticksPerQuarter
    let sourceModel = try ruleVisualModel(xml: sourceXML, tick: tick)
    let controlModel = try ruleVisualModel(xml: controlXML, tick: tick)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: sourceModel.projection,
        measureSpans: sourceModel.measureSpans, context: sourceModel.context, viewportWidthStaffSpaces: 240,
        scrollTick: Double(tick))
    let rest = try #require(layout.rests.first)
    let fermata = try #require(layout.marks.first { $0.kind == .fermata })
    #expect(rest.staffStep == 10 && rest.glyphToken == .restHalfLegerLine)
    #expect(fermata.attachedRestID == rest.id && fermata.xPosition == rest.xPosition)
    #expect(fermata.maximumStaffStep == 10)
    for width in [480, 800, 1600] {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
        let expected = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
        #expect(actual.sampledInkPixelCount > 100 && expected.sampledInkPixelCount > 100)
        #expect(actual.hash != expected.hash)
        print("NOTATION_REST_POSITION_PROBE|\(width)|source=\(actual.hash)|control=\(expected.hash)")
    }
}

@MainActor
@Test
func notationGraceSlashUsesActualStemDirectionWithoutInventingDuration() throws {
    try compareNotationSourceRulePixels(graceSlashVisualRuleProbe)
    let sourceXML = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/grace-notation.musicxml"), encoding: .utf8)
    let controlXML = sourceXML.replacingOccurrences(of: "slash=\"yes\"", with: "slash=\"no\"")
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let sourcePlan = makeTestScorePerformancePlan(from: source)
    let controlPlan = makeTestScorePerformancePlan(from: control)
    #expect(sourcePlan.noteEvents.map(\.id) == controlPlan.noteEvents.map(\.id))
    #expect(sourcePlan.noteEvents.map(\.midiNote) == controlPlan.noteEvents.map(\.midiNote))
    #expect(sourcePlan.noteEvents.map(\.performedOnTick) == controlPlan.noteEvents.map(\.performedOnTick))
    #expect(sourcePlan.noteEvents.map(\.performedOffTick) == controlPlan.noteEvents.map(\.performedOffTick))
    #expect(sourcePlan.noteEvents.map(\.velocityResolution) == controlPlan.noteEvents.map(\.velocityResolution))
    let q = ScoreTimebase.ticksPerQuarter
    for (tick, code, beamed) in [(0, UInt32(0xE564), false), (q, 0xE565, false), (4*q, 0xE564, true), (6*q, 0xE565, true)] {
        let sourceModel = try ruleVisualModel(xml: sourceXML, tick: tick)
        let controlModel = try ruleVisualModel(xml: controlXML, tick: tick)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: sourceModel.projection,
            measureSpans: sourceModel.measureSpans, context: sourceModel.context, viewportWidthStaffSpaces: 240, scrollTick: Double(tick))
        let chord = try #require(layout.chords.first { $0.tick == tick && $0.graceSlashGlyphToken != nil })
        #expect(chord.graceSlashGlyphToken?.smuflCodePoint == code)
        #expect(layout.beams.contains { $0.chordIDs.contains(chord.id) } == beamed)
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let expected = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && expected.sampledInkPixelCount > 100)
            #expect(actual.hash != expected.hash)
            print("NOTATION_GRACE_SLASH_PROBE|\(tick)|\(code)|\(beamed)|\(width)|source=\(actual.hash)|control=\(expected.hash)")
        }
    }
}

private func verifyMeasuredMarkClearance(_ mark: GrandStaffNotationMark, in layout: GrandStaffNotationLayout) throws {
    let metrics = GrandStaffEngravingMetrics()
    let ink = try #require(mark.measuredInkBounds)
    let baseline = try #require(mark.measuredInkBaselineFromStaffBottom(metrics: metrics))
    let above = mark.placement == .above
    let nearEdge = baseline - (above ? ink.minY : ink.maxY)
    if let restID = mark.attachedRestID {
        let rest = try #require(layout.rests.first { $0.id == restID })
        let token = try #require(rest.glyphToken)
        let bounds = try #require(metrics.bounds(for: token))
        let edge = -Double(rest.staffStep) / 2 - (above ? bounds.maxY : bounds.minY) * metrics.glyphScale(size: rest.noteSize)
        #expect(above ? nearEdge <= edge - 0.24 : nearEdge >= edge + 0.24)
    }
    if let itemID = mark.attachedItemID,
       let item = layout.items.first(where: { $0.id == itemID }),
       let chord = layout.chords.first(where: { $0.id == item.chordID }),
       chord.stem.isVisible, chord.noteType.grandStaffHasStem,
       above == (chord.stem.direction == .up),
       let end = layout.items.first(where: { $0.id == chord.stem.endItemID }),
       end.staffNumber == item.staffNumber {
        let scale = metrics.glyphScale(size: chord.noteSize)
        let x = chord.stem.xOffset * metrics.noteheadColumnWidth * scale
        let halfStroke = metrics.stemThickness / 2
        if ink.minX <= x + halfStroke && ink.maxX >= x - halfStroke {
            let stemTip = -Double(end.staffStep) / 2 + (above ? -1 : 1) *
                chord.tremoloStemLength(beamed: false, metrics: metrics) * scale
            let gap = halfStroke + metrics.articulationStemClearance
            #expect(above ? nearEdge <= stemTip - gap + 1e-9 : nearEdge >= stemTip + gap - 1e-9)
        }
    }
}

@MainActor
@Test
func notationWrittenAccidentalMarksUseOwnedGlyphInkAndVisibility() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationAccidentalMarks")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_ACCIDENTAL_MARK_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func xml(notations: String, rest: Bool = false, pitch: String = "G", octave: Int = 4) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note>\(rest ? "<rest/>" : "<pitch><step>\(pitch)</step><octave>\(octave)</octave></pitch>")<duration>1</duration><voice>1</voice><type>quarter</type>\(rest ? "" : "<stem>down</stem>")<staff>1</staff>\(notations)</note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }

    let service = GrandStaffNotationLayoutService()
    let metrics = GrandStaffEngravingMetrics()
    let kinds = ScoreAccidentalKind.allCases.filter { $0 != .unsupported }
    for attached in [false, true] {
        let empty = try ruleVisualModel(xml: xml(notations: ""), tick: 0)
        let base = try ruleVisualModel(xml: xml(notations: attached ? "<notations><ornaments><turn/></ornaments></notations>" : ""), tick: 0)
        for placement in ["above", "below"] {
            var hashes: [Int: Set<String>] = [:]
            for kind in kinds {
                let element = "<accidental-mark placement=\"\(placement)\">\(kind.rawValue)</accidental-mark>"
                let body = attached ? "<ornaments><turn/>\(element)</ornaments>" : element
                let source = try ruleVisualModel(xml: xml(notations: "<notations>\(body)</notations>"), tick: 0)
                let hidden = try ruleVisualModel(xml: xml(notations: "<notations print-object=\"no\">\(body)</notations>"), tick: 0)
                let layout = service.makeLayout(projection: source.projection, measureSpans: source.measureSpans,
                    context: source.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
                let mark = try #require(layout.marks.first { $0.measuredInkBounds != nil })
                try verifyMeasuredMarkClearance(mark, in: layout)
                let ink: GrandStaffAccidentalMarkInk
                if attached {
                    let group = try #require(mark.ornamentInk)
                    #expect(group.accidentals.count == 1)
                    ink = try #require(group.accidentals.first?.ink)
                    #expect(ink.appearance.attachment != .note)
                } else {
                    guard case let .accidentalMark(standalone) = mark.kind else {
                        Issue.record("Standalone accidental was not rendered independently")
                        continue
                    }
                    ink = standalone
                    #expect(ink.appearance.attachment == .note)
                }
                #expect(ink.glyphInk.glyphName == kind.glyphToken?.rawValue)
                #expect(ink.placement == (placement == "above" ? .above : .below))
                #expect(ink.appearance.sourceID?.sourceNoteID == source.projection.sourceNotes[0].id)
                #expect(source.projection.fallbacks.isEmpty)
                for width in [480, 800, 1600] {
                    let viewport = CGSize(width: CGFloat(width), height: 320)
                    let prefix = "\(attached ? "ornament" : "standalone")-\(kind.rawValue)-\(placement)"
                    let actual = try visualSnapshot(model: source, scrollTick: 0,
                        imageURL: width == 800 ? output?.appending(path: "\(prefix).png") : nil,
                        viewport: viewport, fullCanvas: true)
                    let control = try visualSnapshot(model: base, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    let invisible = try visualSnapshot(model: hidden, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    let absent = try visualSnapshot(model: empty, scrollTick: 0, viewport: viewport, fullCanvas: true)
                    #expect(actual.sampledInkPixelCount > 100 && actual.hash != control.hash)
                    #expect(invisible.hash == absent.hash)
                    #expect(hashes[width, default: []].insert(actual.hash).inserted,
                        Comment(rawValue: "Duplicate ink: \(prefix) / \(width)"))
                    print("NOTATION_ACCIDENTAL_MARK_PROBE|\(prefix)|width=\(width)|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)|absent=\(absent.hash)")
                }
            }
        }
    }

    // Enclosure and explicit size are independent from the pitch and owner.
    for rest in [false, true] {
        for attached in [false, true] {
            let empty = try ruleVisualModel(xml: xml(notations: "", rest: rest, octave: 6), tick: 0)
            let base = try ruleVisualModel(xml: xml(notations: attached ? "<notations><ornaments><turn placement=\"above\"/></ornaments></notations>" : "",
                rest: rest, octave: 6), tick: 0)
            var hashes: Set<String> = []
            for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
                for (parens, brackets) in [(false, false), (true, false), (false, true), (true, true)] {
                    let element = "<accidental-mark placement=\"above\" size=\"\(size.rawValue)\" parentheses=\"\(parens ? "yes" : "no")\" bracket=\"\(brackets ? "yes" : "no")\">sharp</accidental-mark>"
                    let body = attached ? "<ornaments><turn placement=\"above\"/>\(element)</ornaments>" : element
                    let source = try ruleVisualModel(xml: xml(notations: "<notations>\(body)</notations>", rest: rest, octave: 6), tick: 0)
                    let hidden = try ruleVisualModel(xml: xml(notations: "<notations print-object=\"no\">\(body)</notations>", rest: rest, octave: 6), tick: 0)
                    let layout = service.makeLayout(projection: source.projection, measureSpans: source.measureSpans,
                        context: source.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
                    let mark = try #require(layout.marks.first { $0.measuredInkBounds != nil })
                    #expect((mark.attachedRestID != nil) == rest)
                    try verifyMeasuredMarkClearance(mark, in: layout)
                    let ink: GrandStaffAccidentalMarkInk
                    if attached { ink = try #require(mark.ornamentInk?.accidentals.first?.ink) }
                    else if case let .accidentalMark(standalone) = mark.kind { ink = standalone }
                    else { Issue.record("Missing standalone glyph"); continue }
                    #expect(ink.scale == metrics.glyphScale(size: size))
                    #expect(ink.glyphInk.enclosures.count == (parens ? 1 : 0) + (brackets ? 1 : 0))
                    let prefix = "style-\(rest)-\(attached)-\(size.rawValue)-\(parens)-\(brackets)"
                    let actual = try visualSnapshot(model: source, scrollTick: 0,
                        imageURL: output?.appending(path: "\(prefix).png"), fullCanvas: true)
                    let control = try visualSnapshot(model: base, scrollTick: 0, fullCanvas: true)
                    let invisible = try visualSnapshot(model: hidden, scrollTick: 0, fullCanvas: true)
                    let absent = try visualSnapshot(model: empty, scrollTick: 0, fullCanvas: true)
                    #expect(actual.hash != control.hash && invisible.hash == absent.hash)
                    #expect(hashes.insert(actual.hash).inserted)
                    print("NOTATION_ACCIDENTAL_MARK_PROBE|\(prefix)|width=800|source=\(actual.hash)|control=\(control.hash)|hidden=\(invisible.hash)|absent=\(absent.hash)")
                }
            }
        }
    }

    let fixture = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/ornament-accidental-notation.musicxml"), encoding: .utf8)
    let fixtureModel = try ruleVisualModel(xml: fixture, tick: 0)
    let fixtureLayout = service.makeLayout(projection: fixtureModel.projection, measureSpans: fixtureModel.measureSpans,
        context: fixtureModel.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
    for mark in fixtureLayout.marks where mark.measuredInkBounds != nil {
        try verifyMeasuredMarkClearance(mark, in: fixtureLayout)
    }
    let below = fixtureLayout.marks.filter { $0.tick == 0 && $0.placement == .below && $0.measuredInkBounds != nil }
        .sorted { $0.collisionLevel < $1.collisionLevel }
    #expect(below.count == 2)
    if below.count == 2 {
        let a = below[0], b = below[1]
        let outer = try #require(a.measuredInkBaselineFromStaffBottom(metrics: metrics)) - (try #require(a.measuredInkBounds)).minY
        let inner = try #require(b.measuredInkBaselineFromStaffBottom(metrics: metrics)) - (try #require(b.measuredInkBounds)).maxY
        #expect(inner >= outer + 0.24)
    }
    for width in [480, 800, 1600] {
        let snapshot = try visualSnapshot(model: fixtureModel, scrollTick: 0,
            imageURL: output?.appending(path: "multiple-\(width).png"),
            viewport: CGSize(width: CGFloat(width), height: 320), fullCanvas: true)
        #expect(snapshot.sampledInkPixelCount > 100)
        print("NOTATION_ACCIDENTAL_MARK_FIXTURE|width=\(width)|\(snapshot.description)")
    }
}

@MainActor
@Test
func notationExtendedPointOrnamentsUseExactMeasuredGlyphsAndVisibility() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationExtendedPointOrnaments")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_EXTENDED_ORNAMENT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let signs: [(String, UInt32)] = [
        ("mordent long=\"yes\"", 0xE5BD),
        ("inverted-mordent long=\"yes\"", 0xE56E),
        ("shake", 0xE56E),
        ("haydn", 0xE56F),
        ("schleifer", 0xE587),
        ("other-ornament smufl=\"ornamentTrill\"", 0xE566),
        ("other-ornament smufl=\"ornamentTurn\"", 0xE567),
        ("other-ornament smufl=\"ornamentTurnInverted\"", 0xE568),
        ("other-ornament smufl=\"ornamentTurnSlash\"", 0xE569),
        ("other-ornament smufl=\"ornamentTurnUp\"", 0xE56A),
        ("other-ornament smufl=\"ornamentTurnUpS\"", 0xE56B),
        ("other-ornament smufl=\"ornamentShortTrill\"", 0xE56C),
        ("other-ornament smufl=\"ornamentMordent\"", 0xE56D),
        ("other-ornament smufl=\"ornamentTremblement\"", 0xE56E),
        ("other-ornament smufl=\"ornamentHaydn\"", 0xE56F),
        ("other-ornament smufl=\"ornamentShake3\"", 0xE582),
        ("other-ornament smufl=\"ornamentShakeMuffat1\"", 0xE584),
        ("other-ornament smufl=\"ornamentSchleifer\"", 0xE587),
        ("other-ornament smufl=\"ornamentPinceCouperin\"", 0xE588),
        ("other-ornament smufl=\"ornamentTremblementCouperin\"", 0xE589),
        ("other-ornament smufl=\"ornamentPrecompSlide\"", 0xE5B0),
        ("other-ornament smufl=\"ornamentPrecompDescendingSlide\"", 0xE5B1),
        ("other-ornament smufl=\"ornamentPrecompAppoggTrill\"", 0xE5B2),
        ("other-ornament smufl=\"ornamentPrecompAppoggTrillSuffix\"", 0xE5B3),
        ("other-ornament smufl=\"ornamentPrecompTurnTrillDAnglebert\"", 0xE5B4),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillDAnglebert\"", 0xE5B5),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillMarpurg\"", 0xE5B6),
        ("other-ornament smufl=\"ornamentPrecompTurnTrillBach\"", 0xE5B7),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillBach\"", 0xE5B8),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillMuffat\"", 0xE5B9),
        ("other-ornament smufl=\"ornamentPrecompSlideTrillSuffixMuffat\"", 0xE5BA),
        ("other-ornament smufl=\"ornamentPrecompTrillSuffixDandrieu\"", 0xE5BB),
        ("other-ornament smufl=\"ornamentPrecompPortDeVoixMordent\"", 0xE5BC),
        ("other-ornament smufl=\"ornamentPrecompTrillWithMordent\"", 0xE5BD),
        ("other-ornament smufl=\"ornamentPrecompCadence\"", 0xE5BE),
        ("other-ornament smufl=\"ornamentPrecompCadenceWithTurn\"", 0xE5BF),
        ("other-ornament smufl=\"ornamentPrecompDoubleCadenceLowerPrefix\"", 0xE5C0),
        ("other-ornament smufl=\"ornamentPrecompCadenceUpperPrefix\"", 0xE5C1),
        ("other-ornament smufl=\"ornamentPrecompCadenceUpperPrefixTurn\"", 0xE5C2),
        ("other-ornament smufl=\"ornamentPrecompDoubleCadenceUpperPrefix\"", 0xE5C3),
        ("other-ornament smufl=\"ornamentPrecompDoubleCadenceUpperPrefixTurn\"", 0xE5C4),
        ("other-ornament smufl=\"ornamentPrecompMordentRelease\"", 0xE5C5),
        ("other-ornament smufl=\"ornamentPrecompMordentUpperPrefix\"", 0xE5C6),
        ("other-ornament smufl=\"ornamentPrecompInvertedMordentUpperPrefix\"", 0xE5C7),
        ("other-ornament smufl=\"ornamentPrecompTrillLowerSuffix\"", 0xE5C8),
    ]
    func xml(sign: String, side: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(side == "above" ? "up" : "down")</stem><staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(sign)</ornaments></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }

    let service = GrandStaffNotationLayoutService()
    for placement in ["above", "below"] {
        let absent = try ruleVisualModel(xml: xml(sign: "", side: placement), tick: 0)
        var hashes: [Int: [UInt32: String]] = [:]
        for (index, sign) in signs.enumerated() {
            let (element, expectedCode) = sign
            let body = "<\(element) placement=\"\(placement)\"/>"
            let sourceXML = xml(sign: body, side: placement)
            let hiddenXML = xml(sign: body, side: placement, hidden: true)
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
            let plan = makeTestScorePerformancePlan(from: source)
            let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
            #expect(plan.noteEvents == hiddenPlan.noteEvents)
            #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
            #expect(plan.controllerEvents == hiddenPlan.controllerEvents)

            let model = try ruleVisualModel(xml: sourceXML, tick: 0)
            let hiddenModel = try ruleVisualModel(xml: hiddenXML, tick: 0)
            let notation = try #require(model.projection.sourceNotes[0].performanceNotations.first)
            #expect(notation.sourceID?.sourceNoteID == source.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
            #expect(notation.style.placement == (placement == "above" ? .above : .below))
            #expect(model.projection.fallbacks.allSatisfy { $0.sourceNotationID != notation.sourceID })
            let layout = service.makeLayout(projection: model.projection, measureSpans: model.measureSpans,
                context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
            let mark = try #require(layout.marks.first { if case .ornament = $0.kind { true } else { false } })
            #expect(mark.glyphToken?.smuflCodePoint == expectedCode)
            #expect(mark.placement == (placement == "above" ? .above : .below))
            #expect(mark.measuredInkBounds != nil)
            try verifyMeasuredMarkClearance(mark, in: layout)
            for width in [480, 800, 1600] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                let name = String(format: "%02d-%04X-%@", index, expectedCode, placement)
                let visible = try visualSnapshot(model: model, scrollTick: 0,
                    imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                    viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let control = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(visible.sampledInkPixelCount > 100 && visible.hash != control.hash)
                #expect(invisible.hash == control.hash)
                // Different XML declarations for the exact same named glyph keep identical ink.
                if let prior = hashes[width]?[expectedCode] {
                    #expect(prior == visible.hash)
                } else {
                    hashes[width, default: [:]][expectedCode] = visible.hash
                }
                print("NOTATION_EXTENDED_ORNAMENT_PROBE|\(name)|width=\(width)|source=\(visible.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 40 })
        #expect(hashes.values.allSatisfy { Set($0.values).count == 40 })
    }
}

@MainActor
@Test
func notationCompoundOrnamentsPreserveEveryModifierAndDelayedPositionInActualInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationCompoundOrnaments")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_COMPOUND_ORNAMENT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    var signs: [(element: String, delayed: Bool)] = []
    for token in ["mordent", "inverted-mordent"] {
        for long in ["no", "yes"] {
            for approach in [nil, "above", "below"] as [String?] {
                for departure in [nil, "above", "below"] as [String?] {
                    let prefix = approach.map { " approach=\"\($0)\"" } ?? ""
                    let suffix = departure.map { " departure=\"\($0)\"" } ?? ""
                    signs.append(("\(token) long=\"\(long)\"\(prefix)\(suffix)", false))
                }
            }
        }
    }
    for token in ["turn", "inverted-turn", "delayed-turn", "delayed-inverted-turn"] {
        for slash in ["no", "yes"] {
            signs.append(("\(token) slash=\"\(slash)\"", token.hasPrefix("delayed-")))
        }
    }
    #expect(signs.count == 44)
    func xml(sign: String, side: String, hidden: Bool = false) -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(side == "above" ? "up" : "down")</stem><staff>1</staff>
        <notations\(hidden ? " print-object=\"no\"" : "")><ornaments>\(sign)</ornaments></notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>3</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>
        </measure></part></score-partwise>
        """
    }
    let service = GrandStaffNotationLayoutService()
    for placement in ["above", "below"] {
        let absent = try ruleVisualModel(xml: xml(sign: "", side: placement), tick: 0)
        var hashes: [Int: Set<String>] = [:]
        for (index, sign) in signs.enumerated() {
            let body = "<\(sign.element) placement=\"\(placement)\"/>"
            let sourceXML = xml(sign: body, side: placement)
            let hiddenXML = xml(sign: body, side: placement, hidden: true)
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
            let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
            let plan = makeTestScorePerformancePlan(from: source)
            let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
            #expect(plan.noteEvents == hiddenPlan.noteEvents)
            #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
            #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
            let model = try ruleVisualModel(xml: sourceXML, tick: 0)
            let hiddenModel = try ruleVisualModel(xml: hiddenXML, tick: 0)
            #expect(model.projection.fallbacks.allSatisfy { $0.reason != .unsupportedPerformanceNotation })
            let layout = service.makeLayout(projection: model.projection, measureSpans: model.measureSpans,
                context: model.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
            let mark = try #require(layout.marks.first { $0.ornamentInk != nil })
            let ink = try #require(mark.ornamentInk)
            let owner = try #require(layout.items.first { $0.id == mark.attachedItemID })
            let following = try #require(layout.items.first { $0.tick > owner.tick })
            #expect(ink.timing == (sign.delayed ? .delayed : .noteOnset))
            #expect(mark.tick == owner.tick + (sign.delayed ? owner.durationTicks / 2 : 0))
            if sign.delayed { #expect(mark.xPosition > owner.xPosition && mark.xPosition < following.xPosition) }
            else { #expect(mark.xPosition == owner.xPosition) }
            #expect(mark.placement == (placement == "above" ? .above : .below))
            try verifyMeasuredMarkClearance(mark, in: layout)
            for width in [480, 800, 1600] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                let name = String(format: "%02d-%@", index, placement)
                let visible = try visualSnapshot(model: model, scrollTick: 0,
                    imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                    viewport: viewport, fullCanvas: true)
                let invisible = try visualSnapshot(model: hiddenModel, scrollTick: 0, viewport: viewport, fullCanvas: true)
                let control = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
                #expect(visible.sampledInkPixelCount > 100 && visible.hash != control.hash)
                #expect(invisible.hash == control.hash)
                #expect(hashes[width, default: []].insert(visible.hash).inserted)
                print("NOTATION_COMPOUND_ORNAMENT_PROBE|\(name)|width=\(width)|source=\(visible.hash)|control=\(control.hash)|hidden=\(invisible.hash)")
            }
        }
        #expect(hashes.values.allSatisfy { $0.count == 44 })
    }
}

@MainActor
@Test
func notationNoteLinesRenderExactWrittenStylesAndWiggleGlyphs() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationNoteLines")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NOTE_LINE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let service = GrandStaffNotationLayoutService()
    let metrics = GrandStaffEngravingMetrics()
    let q = ScoreTimebase.ticksPerQuarter

    func xml(start: String, stop: String, pitch: String = "G", octave: Int = 4,
             staff: Int = 1, hidden: Bool = false) -> String {
        let visibility = hidden ? " print-object=\"no\"" : ""
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff>
        <notations\(visibility)>\(start)</notations></note>
        <note><pitch><step>\(pitch)</step><octave>\(octave)</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>\(staff)</staff>
        <notations\(visibility)>\(stop)</notations></note>
        </measure></part></score-partwise>
        """
    }

    func checkInk(name: String, sourceXML: String, hiddenXML: String, absentXML: String,
                  verify: (GrandStaffNoteLineSegment) throws -> Void) throws -> [Int: String] {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
        let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
        let sourcePlan = makeTestScorePerformancePlan(from: source)
        let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
        #expect(sourcePlan.noteEvents == hiddenPlan.noteEvents)
        #expect(sourcePlan.tempoEvents == hiddenPlan.tempoEvents)
        #expect(sourcePlan.controllerEvents == hiddenPlan.controllerEvents)
        let model = try ruleVisualModel(xml: sourceXML, tick: q)
        let hiddenModel = try ruleVisualModel(xml: hiddenXML, tick: q)
        let controlModel = try ruleVisualModel(xml: absentXML, tick: q)
        let prepared = service.prepare(input: .init(projection: model.projection, measureSpans: model.measureSpans))
        #expect(model.projection.fallbacks.isEmpty)
        try #require(prepared.noteLines.count == 1)
        let line = try #require(prepared.noteLines.first)
        #expect(line.startTick == 0 && line.endTick == 2*q)
        guard case .note(let startID, _) = line.startIdentity,
              case .note(let endID, _) = line.endIdentity else {
            Issue.record("Expected note-owned line endpoints")
            return [:]
        }
        #expect(startID.sourceNoteID == source.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
        #expect(endID.sourceNoteID == source.notes[1].sourceID.map(MusicXMLCoreMapping.noteID))
        #expect(line.start.x < line.end.x && line.start.y.isFinite && line.end.y.isFinite)
        try verify(line)
        #expect(service.prepare(input: .init(projection: hiddenModel.projection,
            measureSpans: hiddenModel.measureSpans)).noteLines.isEmpty)
        var hashes: [Int: String] = [:]
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(q),
                imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                viewport: viewport, fullCanvas: true)
            let invisible = try visualSnapshot(model: hiddenModel, scrollTick: Double(q),
                viewport: viewport, fullCanvas: true)
            let absent = try visualSnapshot(model: controlModel, scrollTick: Double(q),
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && actual.hash != absent.hash,
                Comment(rawValue: "Missing line ink: \(name)/\(width)"))
            #expect(invisible.hash == absent.hash,
                Comment(rawValue: "Hidden line changed ink: \(name)/\(width)"))
            hashes[width] = actual.hash
            print("NOTATION_NOTE_LINE_PROBE|\(name)|width=\(width)|source=\(actual.hash)|hidden=\(invisible.hash)|absent=\(absent.hash)")
        }
        return hashes
    }

    let destinations: [(String, Int, Int, String)] = [
        ("G", 4, 1, "ascending"), ("F", 3, 1, "descending"), ("C", 4, 1, "unison"),
        ("G", 3, 2, "cross-staff")
    ]
    for kind in [ScoreNoteLinePairing.Kind.glissando, .slide] {
        for (pitch, octave, staff, direction) in destinations {
            var hashes: [Int: [ScoreWrittenLineType: String]] = [:]
            for style in [nil] + ScoreWrittenLineType.allCases.map(Optional.some) {
                let lineType = style ?? (kind == .slide ? .solid : .wavy)
                let attribute = style.map { " line-type=\"\($0.rawValue)\"" } ?? ""
                let dash = lineType == .dashed ? " dash-length=\"8\" space-length=\"4\"" : ""
                let opening = "<\(kind.rawValue) type=\"start\" number=\"16\"\(attribute)\(dash)>\(kind == .slide ? "slide" : "gliss.")</\(kind.rawValue)>"
                let closing = "<\(kind.rawValue) type=\"stop\" number=\"16\"/>"
                let name = "\(kind.rawValue)-\(style?.rawValue ?? "default")-\(direction)"
                let actual = try checkInk(name: name,
                    sourceXML: xml(start: opening, stop: closing, pitch: pitch, octave: octave, staff: staff),
                    hiddenXML: xml(start: opening, stop: closing, pitch: pitch, octave: octave, staff: staff, hidden: true),
                    absentXML: xml(start: "", stop: "", pitch: pitch, octave: octave, staff: staff)
                ) { line in
                    #expect(line.kind == kind && line.appearance.lineType == lineType)
                    #expect(line.start.staffBlend == 0 && line.end.staffBlend == (staff == 2 ? 1 : 0))
                    #expect(line.label?.text == (kind == .slide ? "slide" : "gliss."))
                    #expect(line.wave?.tile == (lineType == .wavy ? .wiggleGlissando : nil))
                    if lineType == .dashed {
                        #expect(line.appearance.dashLength == 0.8 && line.appearance.spaceLength == 0.4)
                    }
                }
                for (width, hash) in actual {
                    if let prior = hashes[width]?[lineType] { #expect(prior == hash) }
                    else { hashes[width, default: [:]][lineType] = hash }
                }
            }
            #expect(hashes.values.allSatisfy { $0.count == 4 && Set($0.values).count == 4 })
        }
    }

    for side in ["above", "below"] {
        for glyph in ScoreNoteLineGlyph.allCases {
            let token = try #require(GrandStaffGlyphToken(rawValue: glyph.rawValue))
            let opening = "<ornaments><wavy-line type=\"start\" number=\"1\" placement=\"\(side)\" smufl=\"\(glyph.rawValue)\"/></ornaments>"
            let closing = "<ornaments><wavy-line type=\"stop\" number=\"1\" placement=\"\(side)\"/></ornaments>"
            _ = try checkInk(name: "\(glyph.rawValue)-\(side)",
                sourceXML: xml(start: opening, stop: closing),
                hiddenXML: xml(start: opening, stop: closing, hidden: true),
                absentXML: xml(start: "", stop: "")
            ) { line in
                let wave = try #require(line.wave)
                #expect(line.kind == .wavyLine && line.appearance.lineType == .wavy)
                if glyph.isCap { #expect(wave.leading == token) }
                else { #expect(wave.tile == token && wave.leading == nil) }
                let halfHeight = wave.halfHeight(metrics: metrics)
                #expect(halfHeight > 0)
                #expect(line.start.y == line.end.y)
                let head = try #require(metrics.bounds(for: .noteheadHalf))
                // C4 is one ledger line below the treble staff; G4 lies inside it.
                // Clearance is from actual ink, not from the line's center.
                let clearance = metrics.accidentalNoteheadGap
                if side == "above" {
                    #expect(line.start.y + halfHeight <= -clearance + 1e-9)
                } else {
                    #expect(line.start.y - halfHeight >= 5 - head.minY + clearance - 1e-9)
                }
            }
        }
    }

    // Explicit positioning and the finite terminal glyph remain source-addressed.
    let opening = "<ornaments><wavy-line type=\"start\" placement=\"above\" smufl=\"wiggleCircularStart\" default-y=\"25\" relative-y=\"5\" color=\"#A04020\"/></ornaments>"
    let closing = "<ornaments><wavy-line type=\"stop\" placement=\"above\" smufl=\"wiggleCircularEnd\" default-y=\"25\" relative-y=\"5\"/></ornaments>"
    _ = try checkInk(name: "circular-caps-explicit",
        sourceXML: xml(start: opening, stop: closing), hiddenXML: xml(start: opening, stop: closing, hidden: true),
        absentXML: xml(start: "", stop: "")) { line in
        #expect(line.start.y == -3 && line.end.y == -3)
        #expect(line.appearance.argb == 0xFFA04020)
        #expect(line.wave?.leading == .wiggleCircularStart && line.wave?.trailing == .wiggleCircularEnd)
        #expect(line.wave?.tile == .wiggleCircular)
    }
}


@MainActor
@Test
func notationExtendedHeadsAndCanonicalNamesRenderActualInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationExtendedHeads")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_EXTENDED_HEAD_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func xml(type: String, duration: Int, declaration: String, stem: String = "") -> String {
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>\(duration)</duration><type>\(type)</type>\(stem)\(declaration)</note>
        </measure></part></score-partwise>
        """
    }

    func check(name: String, type: ScoreNoteType, duration: Int, declaration: String,
               glyph: GrandStaffGlyphToken, stem: String = "") throws {
        let sourceXML = xml(type: type.rawValue, duration: duration, declaration: declaration, stem: stem)
        let namedXML = xml(type: type.rawValue, duration: duration,
            declaration: "<notehead smufl=\"\(glyph.rawValue)\">other</notehead>", stem: stem)
        let absentXML = xml(type: type.rawValue, duration: duration, declaration: "<notehead>none</notehead>", stem: stem)
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
        let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(absentXML.utf8))
        let plan = makeTestScorePerformancePlan(from: source)
        let controlPlan = makeTestScorePerformancePlan(from: control)
        #expect(plan.noteEvents == controlPlan.noteEvents && plan.controllerEvents == controlPlan.controllerEvents && plan.tempoEvents == controlPlan.tempoEvents)
        let model = try ruleVisualModel(xml: sourceXML, tick: 0)
        let named = try ruleVisualModel(xml: namedXML, tick: 0)
        let absent = try ruleVisualModel(xml: absentXML, tick: 0)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: model.projection,
            measureSpans: model.measureSpans, context: model.context, viewportWidthStaffSpaces: 240)
        #expect(model.projection.fallbacks.isEmpty)
        #expect(layout.items.first?.noteheadGlyphToken == glyph)
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: 0,
                imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                viewport: viewport, fullCanvas: true)
            let canonical = try visualSnapshot(model: named, scrollTick: 0, viewport: viewport, fullCanvas: true)
            let invisible = try visualSnapshot(model: absent, scrollTick: 0, viewport: viewport, fullCanvas: true)
            #expect(actual.hash == canonical.hash, Comment(rawValue: "\(name)/\(width): source and exact named glyph differ"))
            #expect(actual.sampledInkPixelCount > 100)
            #expect((actual.hash == invisible.hash) == (glyph == .noteheadNull), Comment(rawValue: "\(name)/\(width): missing or unexpected ink"))
            print("NOTATION_EXTENDED_HEAD_PROBE|\(name)|width=\(width)|source=\(actual.hash)|named=\(canonical.hash)|absent=\(invisible.hash)")
        }
    }

    let shapes = ["slash", "circle dot", "do", "re", "mi", "fa", "fa up", "so", "la", "ti"]
    let types: [(ScoreNoteType, Int)] = [(.quarter, 1), (.half, 2), (.whole, 4), (.breve, 8)]
    for shape in shapes {
        for (type, duration) in types {
            for filled: Bool? in [nil, true, false] {
                let sourceShape = try #require(MusicXMLNoteheadShape(rawValue: shape))
                let glyph = try #require(type.noteheadInk(written: .shape(MusicXMLCoreMapping.noteheadShape(sourceShape)), filled: filled)?.glyphToken)
                let fillToken = filled.map { $0 ? "yes" : "no" }
                let attribute = fillToken.map { " filled=\"\($0)\"" } ?? ""
                try check(name: "\(shape.replacingOccurrences(of: " ", with: "-"))-\(type.rawValue)-\(fillToken ?? "default")",
                    type: type, duration: duration, declaration: "<notehead\(attribute)>\(shape)</notehead>", glyph: glyph)
            }
        }
    }
    // Isolate actual named glyph ink from the separate stem-anchor/beam task.
    for name in ScoreNamedNoteheadGlyph.allCases {
        let glyph = try #require(GrandStaffGlyphToken(rawValue: name.rawValue))
        try check(name: name.rawValue, type: .quarter, duration: 1,
            declaration: "<notehead smufl=\"\(name.rawValue)\">other</notehead>", glyph: glyph, stem: "<stem>none</stem>")
    }
}

@MainActor
@Test
func notationExplicitHeadAndAccidentalColorsPreserveInkAndPlaybackHighlight() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationWrittenColors")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_WRITTEN_COLOR_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(head: String?, accidental: String?, staff: Int = 1, highlighted: Bool = false) throws -> VisualNotationModel {
        let headColor = head.map { " color=\"\($0)\"" } ?? ""
        let accidentalColor = accidental.map { " color=\"\($0)\"" } ?? ""
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves>
          <clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>1</duration><type>quarter</type>
          <accidental\(accidentalColor) parentheses="yes">sharp</accidental>
          <stem>none</stem><notehead\(headColor) parentheses="yes">diamond</notehead><staff>\(staff)</staff></note>
        </measure></part></score-partwise>
        """
        let value = try ruleVisualModel(xml: xml, tick: 0)
        guard highlighted else { return value }
        return VisualNotationModel(measureSpans: value.measureSpans, projection: value.projection,
            overlay: .init(activeEventIDs: Set(value.projection.performedOccurrences.flatMap(\.performanceEventIDs)),
                activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            func snapshot(_ model: VisualNotationModel, name: String? = nil) throws -> VisualSnapshot {
                let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\($0).png") } : nil
                return try visualSnapshot(model: model, scrollTick: 0, imageURL: imageURL, viewport: viewport, fullCanvas: true,
                    inspectColors: true, colorScheme: theme)
            }
            let control = try snapshot(model(head: nil, accidental: nil), name: "control")
            let opaque = try snapshot(model(head: "#FF0000", accidental: "#0000FF"), name: "opaque")
            let explicitAlpha = try snapshot(model(head: "#FFFF0000", accidental: "#FF0000FF"))
            let partial = try snapshot(model(head: "#40FF0000", accidental: "#800000FF"), name: "partial")
            let transparent = try snapshot(model(head: "#00FF0000", accidental: "#000000FF"), name: "transparent")
            let transparentOther = try snapshot(model(head: "#0000FF00", accidental: "#00FF0000"))
            let headOnly = try snapshot(model(head: "#FF0000", accidental: nil))
            let accidentalOnly = try snapshot(model(head: nil, accidental: "#0000FF"))
            let invalid = try snapshot(model(head: "#abcdef", accidental: "#12345"))
            let ink = try #require(opaque.chromaticInk)
            let partialInk = try #require(partial.chromaticInk)
            #expect(opaque.hash != control.hash)
            #expect(explicitAlpha.hash == opaque.hash)
            #expect(ink.red > 0 && ink.blue > 0)
            #expect(headOnly.chromaticInk?.red == ink.red && headOnly.chromaticInk?.blue == 0)
            #expect(accidentalOnly.chromaticInk?.blue == ink.blue && accidentalOnly.chromaticInk?.red == 0)
            #expect(partialInk.red > 0 && partialInk.red < ink.red)
            #expect(partialInk.blue > 0 && partialInk.blue < ink.blue)
            #expect(transparent.chromaticInk?.red == 0 && transparent.chromaticInk?.blue == 0)
            #expect(transparent.hash == transparentOther.hash && transparent.hash != control.hash)
            #expect(invalid.hash == control.hash)

            // The playback overlay replaces RGB, not the source transparency.
            for staff in [1, 2] {
                let active = try snapshot(model(head: "#FF0000", accidental: "#0000FF", staff: staff, highlighted: true))
                let activeControl = try snapshot(model(head: nil, accidental: nil, staff: staff, highlighted: true))
                let activeTransparent = try snapshot(model(head: "#00FF0000", accidental: "#000000FF", staff: staff, highlighted: true))
                let activeInk = try #require(active.chromaticInk)
                #expect(active.hash == activeControl.hash)
                #expect(activeTransparent.hash != active.hash)
                #expect(staff == 1 ? activeInk.yellow > 0 : activeInk.cyan > 0)
                #expect(activeTransparent.chromaticInk?.yellow == 0 && activeTransparent.chromaticInk?.cyan == 0)
            }
            print("NOTATION_WRITTEN_COLOR_PROBE|width=\(width)|theme=\(theme)|opaque=\(opaque.hash)|transparent=\(transparent.hash)|red=\(ink.red)|blue=\(ink.blue)|partialRed=\(partialInk.red)|partialBlue=\(partialInk.blue)")
        }
    }
}

@MainActor
@Test
func notationNoteheadTextRendersNativeLetterAndAccidentalInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationTextHeads")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_HEAD_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(_ label: String, type: String, color: String = "#FF0000", active: Bool = false) throws -> VisualNotationModel {
        let value = try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>\(type == "half" ? 2 : 1)</duration>
            <type>\(type)</type><stem>none</stem><notehead color="\(color)">normal</notehead>\(label)</note></measure></part></score-partwise>
            """, tick: 0)
        #expect(value.projection.fallbacks.isEmpty)
        guard active else { return value }
        let events = try #require(value.projection.performedOccurrences.first).performanceEventIDs
        return VisualNotationModel(measureSpans: value.measureSpans, projection: value.projection,
            overlay: .init(activeEventIDs: Set(events), activeTickRange: nil), context: value.context)
    }

    let label = """
    <notehead-text><display-text font-weight="bold">C</display-text><accidental-text>sharp</accidental-text><display-text>4</display-text></notehead-text>
    """
    let colored = label.replacingOccurrences(of: "<accidental-text>", with: "<accidental-text color=\"#0000FF\">")
    let alternative = label.replacingOccurrences(of: ">C<", with: ">G<")
    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            for type in ["quarter", "half"] {
                func snapshot(_ text: String, color: String = "#FF0000", active: Bool = false, name: String? = nil) throws -> VisualSnapshot {
                    let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\(type)-\($0).png") } : nil
                    return try visualSnapshot(model: model(text, type: type, color: color, active: active),
                        scrollTick: 0, imageURL: imageURL, viewport: CGSize(width: CGFloat(width), height: 320),
                        fullCanvas: true, inspectColors: true, colorScheme: theme)
                }
                let plain = try snapshot("", name: "plain")
                let text = try snapshot(label, name: "text")
                let changed = try snapshot(alternative)
                let blue = try snapshot(colored, name: "colored")
                let half = try snapshot(label, color: "#80FF0000")
                let clear = try snapshot(label, color: "#00FF0000")
                let highlighted = try snapshot(label, active: true, name: "highlighted")
                let red = try #require(text.chromaticInk?.red)
                let halfRed = try #require(half.chromaticInk?.red)
                #expect(text.hash != plain.hash && text.hash != changed.hash && red > 0)
                #expect(blue.hash != text.hash && (blue.chromaticInk?.blue ?? 0) > 0)
                #expect(Double(halfRed) > Double(red) * 0.4 && Double(halfRed) < Double(red) * 0.6)
                #expect(clear.chromaticInk?.red == 0)
                #expect(highlighted.hash != text.hash && (highlighted.chromaticInk?.yellow ?? 0) > 0)
                print("NOTATION_TEXT_HEAD|\(type)|\(theme)|\(width)|\(plain.hash)|\(text.hash)|\(blue.hash)|\(highlighted.hash)")
            }
        }
    }
}

@MainActor
@Test
func notationNamedAccidentalTextUsesEveryCanonicalGlyph() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationNamedAccidentalText")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NAMED_ACCIDENTAL_TEXT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    try PianoNotationFont.register()
    let samples: Set<String> = ["accidentalSharp", "accidentalSharpOneArrowUp", "accSagittal5CommaUp",
        "medRenFlatHardB", "medRenNatural", "medRenSharpCroix", "kievanAccidentalFlat"]
    func model(_ run: String) throws -> VisualNotationModel {
        try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
            <stem>none</stem><notehead color="#FF0000">normal</notehead><notehead-text><display-text>C</display-text>\(run)</notehead-text></note></measure></part></score-partwise>
            """, tick: 0)
    }
    func snapshot(_ model: VisualNotationModel, width: Int, theme: ColorScheme, imageURL: URL? = nil) throws -> VisualSnapshot {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
            projection: model.projection, overlay: model.overlay, measureSpans: model.measureSpans,
            context: model.context, focusedHand: nil, scrollTick: 0)
        return try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation, imageURL: imageURL,
            viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
    }
    let names = ScoreNamedAccidentalGlyph.allCases
    #expect(names.count == 491)
    for glyph in names {
        let scalar = try #require(UnicodeScalar(glyph.codePoint))
        let named = try model("<accidental-text color=\"#0000FF\" smufl=\"\(glyph.name)\">other</accidental-text>")
        let direct = try model("<display-text color=\"#0000FF\" font-family=\"Bravura\">\(String(scalar))</display-text>")
        #expect(named.projection.fallbacks.isEmpty, "\(glyph.name)")
        #expect(named.projection.sourceNotes.first?.appearance.noteheadTextRuns.last?.writtenAccidental == .named(glyph))
        let configurations: [(Int, ColorScheme)] = samples.contains(glyph.name)
            ? [480, 800, 1600].flatMap { width in [ColorScheme.light, .dark].map { (width, $0) } }
            : [(800, .light)]
        for (width, theme) in configurations {
            let imageURL = samples.contains(glyph.name) && width == 800 ? output?.appending(path: "\(glyph.name)-\(theme).png") : nil
            let actual = try snapshot(named, width: width, theme: theme, imageURL: imageURL)
            let expected = try snapshot(direct, width: width, theme: theme)
            #expect(actual.hash == expected.hash, "\(glyph.name) / \(width) / \(theme)")
            let blueSignal = actual.chromaticInk?.blueOverGreen ?? 0
            #expect(blueSignal > 0, "\(glyph.name) / \(width) / \(theme)")
            if (actual.chromaticInk?.blue ?? 0) == 0 {
                // Preserve geometry and change only alpha to distinguish subpixel ink from omitted ink.
                let transparent = try model("<accidental-text color=\"#000000FF\" smufl=\"\(glyph.name)\">other</accidental-text>")
                let stem = "subpixel-\(glyph.name)-\(theme)-\(width)"
                let control = try snapshot(transparent, width: width, theme: theme,
                                           imageURL: output?.appending(path: "\(stem)-transparent.png"))
                #expect(control.chromaticInk?.blueOverGreen == 0, "\(stem)")
                #expect(actual.hash != control.hash, "\(stem): visible ink must differ from transparent control")
                if let output {
                    _ = try snapshot(named, width: width, theme: theme, imageURL: output.appending(path: "\(stem)-blue.png"))
                }
                print("NOTATION_NAMED_ACCIDENTAL_SUBPIXEL|\(stem)|\(blueSignal)|\(actual.hash)|\(control.hash)")
            }
            print("NOTATION_NAMED_ACCIDENTAL_TEXT|\(glyph.name)|\(glyph.codePoint)|\(theme)|\(width)|\(actual.hash)")
        }
    }
    let plain = try model("")
    for name in ["accSagittalUnused1", "accSagittalUnused2", "accSagittalUnused3", "accSagittalUnused4", "accidentalNotARealGlyph", "noteheadBlack"] {
        let unsupported = try model("<accidental-text smufl=\"\(name)\">sharp</accidental-text>")
        #expect(unsupported.projection.fallbacks.count == 1)
        #expect(unsupported.projection.fallbacks.first?.sourceKindToken == name)
        for width in [480, 800, 1600] {
            let actual = try snapshot(unsupported, width: width, theme: .light)
            let expected = try snapshot(plain, width: width, theme: .light)
            #expect(actual.hash == expected.hash, "\(name)")
        }
    }
}

@MainActor
@Test
func notationNamedAccidentalsUseSharedInkOutsideTheHead() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationNamedOutsideAccidentals")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NAMED_OUTSIDE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    try PianoNotationFont.register()
    let samples: Set<String> = ["accidentalSharp", "accidentalSharpOneArrowUp", "accSagittal5CommaUp",
        "medRenFlatHardB", "medRenNatural", "medRenSharpCroix", "kievanAccidentalFlat"]
    func model(name: String, value: String, ordinary: Bool = true, attached: Bool = true,
               standalone: Bool = true, enclosed: Bool = false, color: String = "#0000FF") throws -> VisualNotationModel {
        let attrs = "smufl=\"\(name)\""
        let accidental = ordinary ? "<accidental \(attrs) color=\"\(color)\" parentheses=\"\(enclosed ? "yes" : "no")\">\(value)</accidental>" : ""
        let upper = attached ? "<accidental-mark \(attrs) placement=\"above\" bracket=\"\(enclosed ? "yes" : "no")\">\(value)</accidental-mark>" : ""
        let lower = standalone ? "<accidental-mark \(attrs) placement=\"below\" size=\"cue\">\(value)</accidental-mark>" : ""
        return try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><key><fifths>1</fifths></key><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>F</step><alter>1</alter><octave>5</octave></pitch><duration>1</duration><type>quarter</type><stem>none</stem>
            \(accidental)<notations><ornaments><turn placement="above"/>\(upper)</ornaments>\(lower)</notations></note>
            </measure></part></score-partwise>
            """, tick: 0)
    }
    func snapshot(_ model: VisualNotationModel, width: Int, theme: ColorScheme, imageURL: URL? = nil) throws -> VisualSnapshot {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
            projection: model.projection, overlay: model.overlay, measureSpans: model.measureSpans,
            context: model.context, focusedHand: nil, scrollTick: 0)
        return try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation, imageURL: imageURL,
            viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
    }
    let service = GrandStaffNotationLayoutService()
    for glyph in ScoreNamedAccidentalGlyph.allCases {
        let name = glyph.name
        let source = try model(name: name, value: "other")
        let override = try model(name: name, value: "sharp")
        #expect(source.projection.fallbacks.isEmpty && override.projection.fallbacks.isEmpty, "\(name)")
        let layout = service.makeLayout(projection: source.projection, measureSpans: source.measureSpans,
            context: source.context, viewportWidthStaffSpaces: 240, scrollTick: 0)
        let ordinary = try #require(layout.items.first?.displayedAccidental?.ink)
        let ornament = try #require(layout.marks.compactMap(\.ornamentInk).first?.accidentals.first?.ink)
        let independent = try #require(layout.marks.compactMap { mark -> GrandStaffAccidentalMarkInk? in
            if case let .accidentalMark(ink) = mark.kind { return ink }; return nil
        }.first)
        let code = String(try #require(UnicodeScalar(glyph.codePoint)))
        #expect(ordinary.glyph == code && ornament.glyphInk.glyph == code && independent.glyphInk.glyph == code, "\(name)")
        #expect(ordinary.glyphName == name && ornament.glyphInk.glyphName == name && independent.glyphInk.glyphName == name)
        #expect(ordinary.bounds == ornament.glyphInk.bounds && ordinary.bounds == independent.glyphInk.bounds)
        let actual = try snapshot(source, width: 800, theme: .light)
        let equivalent = try snapshot(override, width: 800, theme: .light)
        #expect(actual.hash == equivalent.hash && (actual.chromaticInk?.blueOverGreen ?? 0) > 0, "\(name)")
        print("NOTATION_NAMED_OUTSIDE|\(name)|\(actual.hash)|\(equivalent.hash)")
        if samples.contains(name) {
            let enclosed = try model(name: name, value: "other", enclosed: true)
            let transparent = try model(name: name, value: "other", enclosed: true, color: "#000000FF")
            let noAttached = try model(name: name, value: "other", attached: false, enclosed: true)
            let noStandalone = try model(name: name, value: "other", standalone: false, enclosed: true)
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let visible = try snapshot(enclosed, width: width, theme: theme,
                        imageURL: width == 800 ? output?.appending(path: "\(name)-\(theme).png") : nil)
                    let zero = try snapshot(transparent, width: width, theme: theme)
                    let upper = try snapshot(noAttached, width: width, theme: theme)
                    let lower = try snapshot(noStandalone, width: width, theme: theme)
                    #expect(visible.hash != zero.hash && zero.chromaticInk?.blueOverGreen == 0, "\(name)")
                    #expect(visible.hash != upper.hash && visible.hash != lower.hash, "\(name)")
                    print("NOTATION_NAMED_OUTSIDE_CONTROL|\(name)|\(width)|\(theme)|\(visible.hash)|\(zero.hash)|\(upper.hash)|\(lower.hash)")
                }
            }
        }
    }
    let absent = try model(name: "", value: "other", ordinary: false, attached: false, standalone: false)
    for name in ["accSagittalUnused1", "accSagittalUnused2", "accSagittalUnused3", "accSagittalUnused4", "accidentalNotARealGlyph", "noteheadBlack"] {
        let invalid = try model(name: name, value: "sharp")
        #expect(invalid.projection.fallbacks.count == 3 && invalid.projection.fallbacks.allSatisfy { $0.sourceKindToken == name })
        for width in [480, 800, 1600] {
            let actual = try snapshot(invalid, width: width, theme: .light)
            let control = try snapshot(absent, width: width, theme: .light)
            #expect(actual.hash == control.hash, "\(name)")
        }
    }
}

@MainActor
@Test
func notationTextPositionsUseGlobalTenthsAndWrittenAnchors() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationTextPosition")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_POSITION_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let cases: [(String, String)] = [
        ("automatic", ""), ("relative", "relative-x=\"12.5\" relative-y=\"-7.5\""),
        ("absolute", "default-x=\"7.5\" relative-x=\"2.5\" default-y=\"-17.5\" relative-y=\"-2.5\" halign=\"right\" valign=\"top\""),
        ("absolute-sum", "default-x=\"10\" default-y=\"-20\" halign=\"right\" valign=\"top\""),
        ("left", "default-x=\"10\" default-y=\"-20\" halign=\"left\" valign=\"top\""),
        ("center", "default-x=\"10\" default-y=\"-20\" halign=\"center\" valign=\"top\""),
        ("justify-right", "default-x=\"10\" default-y=\"-20\" justify=\"right\" valign=\"top\""),
        ("bottom", "default-x=\"10\" default-y=\"-20\" halign=\"right\" valign=\"bottom\""),
        ("baseline", "default-x=\"10\" default-y=\"-20\" halign=\"right\" valign=\"baseline\""),
        ("above", "default-x=\"10\" default-y=\"40\" halign=\"right\" valign=\"top\"")
    ]
    let metrics = GrandStaffEngravingMetrics()
    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
        let models = try cases.map { name, attributes in
            (name, try ruleVisualModel(xml: """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type size="\(size.rawValue)">quarter</type><stem>none</stem>
                <notehead color="#FF0000">normal</notehead><notehead-text><display-text color="#0000FF" \(attributes)>C4</display-text></notehead-text></note>
                </measure></part></score-partwise>
                """, tick: 0))
        }
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for theme: ColorScheme in [.light, .dark] {
                var hashes: [String: String] = [:]
                for (name, model) in models {
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
                        projection: model.projection, overlay: model.overlay, measureSpans: model.measureSpans,
                        context: model.context, focusedHand: nil, scrollTick: 0)
                    let item = try #require(presentation.notationLayout.items.first)
                    guard case let .text(ink) = item.noteheadInk else { Issue.record("Missing positioned text"); continue }
                    let layout = presentation.viewportLayout
                    let scale = metrics.glyphScale(size: item.noteSize)
                    let unit = layout.lineSpacing * scale
                    let x = layout.xPosition(item.xPosition) + item.noteheadXOffset * layout.noteheadColumnWidth * scale
                    let y = layout.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber) + layout.canvasYOffset
                    let box = ink.runs[0].path.cgPath.boundingBoxOfPath
                    let bounds = CGRect(x: x + box.minX * unit, y: y - box.maxY * unit, width: box.width * unit, height: box.height * unit)
                    #expect(bounds.minY >= 0 && bounds.maxY <= layout.requiredHeight)
                    let imageURL = width == 800 && size == .full ? output?.appending(path: "\(name)-\(theme).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.blueOverGreen ?? 0) > 0, "\(name) / \(size.rawValue) / \(width)")
                    hashes[name] = snapshot.hash
                    print("NOTATION_TEXT_POSITION|\(name)|\(size.rawValue)|\(width)|\(theme)|\(bounds.minX)|\(bounds.minY)|\(bounds.maxX)|\(bounds.maxY)|\(snapshot.hash)")
                }
                #expect(hashes["absolute"] == hashes["absolute-sum"] && hashes["absolute"] == hashes["justify-right"])
                #expect(Set(["automatic", "relative", "absolute", "left", "center", "bottom", "baseline", "above"].compactMap { hashes[$0] }).count == 8)
            }
        }
    }
}

@MainActor
@Test
func notationTextHeadTypographyUsesWrittenLinesAndEnclosures() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationTextTypography")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_TYPOGRAPHY_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    let shapes = ["none", "rectangle", "square", "oval", "circle", "bracket", "inverted-bracket", "triangle",
        "diamond", "pentagon", "hexagon", "heptagon", "octagon", "nonagon", "decagon"]
    let groups: [[(String, String)]] = [
        shapes.map { ($0, "<display-text enclosure=\"\($0)\">C4</display-text>") },
        [("single", "<display-text>WW I</display-text>")] + ["left", "center", "right"].map {
            ("justify-\($0)", "<display-text justify=\"\($0)\">WW\nI</display-text>")
        },
        ["80", "180"].map { ("leading-\($0)", "<display-text line-height=\"\($0)\">WW\nI</display-text>") },
        ["left", "center", "right"].map {
            ("rotate-\($0)", "<display-text>F</display-text><display-text rotation=\"90\" halign=\"\($0)\" valign=\"baseline\">C4</display-text>")
        }
    ]
    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for group in groups {
                var hashes = Set<String>()
                for (name, runs) in group {
                    let model = try ruleVisualModel(xml: """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
                        <stem>none</stem><notehead color="#FF0000">normal</notehead><notehead-text>\(runs)</notehead-text></note></measure></part></score-partwise>
                        """, tick: 0)
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
                        projection: model.projection, overlay: model.overlay, measureSpans: model.measureSpans,
                        context: model.context, focusedHand: nil, scrollTick: 0)
                    let imageURL = width == 800 && theme == .light ? output?.appending(path: "\(name).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(name)")
                    #expect(hashes.insert(snapshot.hash).inserted, "\(name) / \(theme) / \(width)")
                    print("NOTATION_TEXT_TYPOGRAPHY|\(name)|\(theme)|\(width)|\(snapshot.hash)")
                }
            }
        }
    }
}

@MainActor
@Test
func notationNamedClustersRenderCanonicalInkAndCoherentAssemblies() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationNamedClusters")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NAMED_CLUSTER_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(_ notes: [(String, String?)], color: String = "#FF0000", active: Int? = nil) throws -> VisualNotationModel {
        let elements = notes.enumerated().map { index, note in
            let head = note.1.map { "<notehead color=\"\(color)\" smufl=\"\($0)\">other</notehead>" } ?? "<notehead>none</notehead>"
            return """
            <note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(note.0)</step><octave>4</octave></pitch>
            <duration>2</duration><type>half</type><stem>none</stem>\(head)</note>
            """
        }.joined()
        let value = try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            \(elements)</measure></part></score-partwise>
            """, tick: 0)
        #expect(value.projection.fallbacks.isEmpty)
        guard let active else { return value }
        let occurrence = value.projection.performedOccurrences[active]
        return VisualNotationModel(measureSpans: value.measureSpans, projection: value.projection,
            overlay: .init(activeEventIDs: Set(occurrence.performanceEventIDs), activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        let viewport = CGSize(width: CGFloat(width), height: 320)
        for theme: ColorScheme in [.light, .dark] {
            func snapshot(_ value: VisualNotationModel, name: String? = nil) throws -> VisualSnapshot {
                let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\($0).png") } : nil
                return try visualSnapshot(model: value, scrollTick: 0, imageURL: imageURL, viewport: viewport,
                    fullCanvas: true, inspectColors: true, colorScheme: theme)
            }
            let absent = try snapshot(model([("G", nil)]))
            if theme == .light {
                for name in ScoreNamedClusterGlyph.allCases {
                    let actual = try snapshot(model([("G", name.rawValue)]), name: name.rawValue)
                    #expect(actual.hash != absent.hash && (actual.chromaticInk?.red ?? 0) > 0, Comment(rawValue: name.rawValue))
                    print("NOTATION_NAMED_CLUSTER_GLYPH|\(name.rawValue)|\(width)|\(actual.hash)")
                }
            }
            for bottom in ScoreNamedClusterGlyph.allCases where bottom.rawValue.hasSuffix("Bottom") {
                let family = String(bottom.rawValue.dropLast("Bottom".count))
                let notes: [(String, String?)] = [("E", bottom.rawValue), ("G", family + "Middle"), ("B", family + "Top")]
                let full = try snapshot(model(notes), name: family)
                let endpoints = try snapshot(model([notes[0], notes[2]]))
                let half = try snapshot(model(notes, color: "#80FF0000"), name: family + "-alpha")
                let transparent = try snapshot(model(notes, color: "#00FF0000"))
                let owner = try snapshot(model(notes, active: 0))
                let member = try snapshot(model(notes, active: 2), name: family + "-highlighted")
                let red = try #require(full.chromaticInk?.red)
                let halfRed = try #require(half.chromaticInk?.red)
                #expect(red > 0)
                #expect(full.hash == endpoints.hash, Comment(rawValue: family + ": explicit middle vs assembled span"))
                #expect(Double(halfRed) > Double(red) * 0.42 && Double(halfRed) < Double(red) * 0.58)
                #expect(transparent.chromaticInk?.red == 0)
                #expect(owner.hash == member.hash && owner.hash != full.hash)
                #expect((member.chromaticInk?.yellow ?? 0) > 0)
                print("NOTATION_NAMED_CLUSTER_ASSEMBLY|\(family)|\(width)|\(theme)|\(full.hash)|\(endpoints.hash)|red=\(red)|halfRed=\(halfRed)")
            }
            for name in ["noteheadClusterSquareWhite", "noteheadClusterSquareBlack", "noteheadClusterRoundWhite", "noteheadClusterRoundBlack"] {
                let short = try snapshot(model([("G", name)]))
                let long = try snapshot(model([("E", name), ("G", name), ("B", name)]), name: name + "-span")
                #expect((long.chromaticInk?.red ?? 0) > (short.chromaticInk?.red ?? 0))
                print("NOTATION_NAMED_CLUSTER_PRIMITIVE|\(name)|\(width)|\(theme)|\(short.hash)|\(long.hash)")
            }
        }
    }
}

@MainActor
@Test
func notationPrimitiveHeadsUseMeasuredNativeInkAndSharedClusterHighlight() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationPrimitiveHeads")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_PRIMITIVE_HEAD_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(shape: String, pitches: [String], filled: Bool?, parentheses: Bool = false,
               type: String = "quarter", color: String = "#FF0000", active: Int? = nil) throws -> VisualNotationModel {
        let duration = type == "half" ? 2 : 1
        let fill = filled.map { " filled=\"\($0 ? "yes" : "no")\"" } ?? ""
        let parens = parentheses ? " parentheses=\"yes\"" : ""
        let notes = pitches.enumerated().map { index, step in
            """
            <note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(step)</step><octave>4</octave></pitch>
            <duration>\(duration)</duration><type>\(type)</type><stem>none</stem>
            <notehead color="\(color)"\(fill)\(parens)>\(shape)</notehead></note>
            """
        }.joined()
        let value = try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions>
            <clef><sign>G</sign><line>2</line></clef></attributes>\(notes)</measure></part></score-partwise>
            """, tick: 0)
        #expect(value.projection.fallbacks.isEmpty)
        #expect(value.projection.sourceNotes.count == pitches.count)
        guard let active else { return value }
        let occurrence = value.projection.performedOccurrences[active]
        return VisualNotationModel(measureSpans: value.measureSpans, projection: value.projection,
            overlay: .init(activeEventIDs: Set(occurrence.performanceEventIDs), activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            func snapshot(_ value: VisualNotationModel, name: String? = nil) throws -> VisualSnapshot {
                let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\($0).png") } : nil
                return try visualSnapshot(model: value, scrollTick: 0, imageURL: imageURL, viewport: viewport,
                    fullCanvas: true, inspectColors: true, colorScheme: theme)
            }
            for shape in ["rectangle", "cluster"] {
                let pitches = shape == "rectangle" ? ["G"] : ["E", "G", "B"]
                let filled = try snapshot(model(shape: shape, pitches: pitches, filled: true), name: "\(shape)-filled")
                let defaultFill = try snapshot(model(shape: shape, pitches: pitches, filled: nil))
                let hollow = try snapshot(model(shape: shape, pitches: pitches, filled: false), name: "\(shape)-hollow")
                let hollowHalf = try snapshot(model(shape: shape, pitches: pitches, filled: nil, type: "half"))
                let explicitHalf = try snapshot(model(shape: shape, pitches: pitches, filled: false, type: "half"))
                let parenthesized = try snapshot(model(shape: shape, pitches: pitches, filled: true, parentheses: true), name: "\(shape)-parenthesized")
                let absent = try snapshot(model(shape: "none", pitches: pitches, filled: nil))
                let transparent = try snapshot(model(shape: shape, pitches: pitches, filled: true, color: "#00FF0000"))
                let red = try #require(filled.chromaticInk?.red)
                let hollowRed = try #require(hollow.chromaticInk?.red)
                #expect(red > hollowRed && hollowRed > 0)
                #expect(filled.hash == defaultFill.hash)
                #expect(hollowHalf.hash == explicitHalf.hash)
                #expect(filled.hash != absent.hash && hollow.hash != absent.hash)
                #expect(parenthesized.chromaticInk?.red ?? 0 > red)
                #expect(transparent.chromaticInk?.red == 0)
                if shape == "cluster" {
                    let singleton = try snapshot(model(shape: shape, pitches: ["G"], filled: true))
                    #expect(red > (singleton.chromaticInk?.red ?? 0) * 2)
                    let owner = try snapshot(model(shape: shape, pitches: pitches, filled: true, active: 0))
                    let member = try snapshot(model(shape: shape, pitches: pitches, filled: true, active: 2), name: "cluster-highlighted")
                    #expect(owner.hash == member.hash && owner.hash != filled.hash)
                    #expect(member.chromaticInk?.yellow ?? 0 > 0)
                }
                print("NOTATION_PRIMITIVE_HEAD_PROBE|\(shape)|width=\(width)|theme=\(theme)|filled=\(filled.hash)|hollow=\(hollow.hash)|red=\(red)|hollowRed=\(hollowRed)")
            }
        }
    }
}

@MainActor
@Test
func notationClusterTextKeepsOneBodyAndAllWrittenLabels() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationClusterText")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_CLUSTER_TEXT_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }

    func model(family: String, labels: Int, color: String = "#FF0000", active: Int? = nil) throws -> VisualNotationModel {
        let names: [String?]
        switch family {
        case "square": names = Array(repeating: "noteheadClusterSquareWhite", count: 3)
        case "round": names = Array(repeating: "noteheadClusterRoundBlack", count: 3)
        case "fixed": names = Array(repeating: "noteheadClusterHalf2nd", count: 2)
        case "component": names = ["noteheadClusterHalfBottom", "noteheadClusterHalfMiddle", "noteheadClusterHalfTop"]
        default: names = Array(repeating: nil, count: 3)
        }
        let pitches = names.count == 2 ? ["C", "D"] : ["C", "D", "G"]
        let notes = names.indices.map { index -> String in
            let head = names[index].map { "<notehead color=\"\(color)\" smufl=\"\($0)\">other</notehead>" }
                ?? "<notehead color=\"\(color)\" filled=\"yes\">cluster</notehead>"
            let text = labels == 2 || (labels == 1 && index == 1)
                ? "<notehead-text><display-text color=\"#0000FF\">\(index == 1 ? "EXTENDED" : "C\(index)")</display-text><accidental-text color=\"#00FF00\">sharp</accidental-text></notehead-text>" : ""
            return "<note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(pitches[index])</step><octave>4</octave></pitch><duration>2</duration><type>half</type><stem>none</stem>\(head)\(text)</note>"
        }.joined()
        let value = try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            \(notes)</measure></part></score-partwise>
            """, tick: 0)
        #expect(value.projection.fallbacks.isEmpty)
        guard let active else { return value }
        return VisualNotationModel(measureSpans: value.measureSpans, projection: value.projection,
            overlay: .init(activeEventIDs: Set(value.projection.performedOccurrences[active].performanceEventIDs), activeTickRange: nil), context: value.context)
    }

    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for family in ["primitive", "square", "round", "fixed", "component"] {
                func snapshot(labels: Int, color: String = "#FF0000", active: Int? = nil, name: String? = nil) throws -> VisualSnapshot {
                    let imageURL = width == 800 ? name.flatMap { output?.appending(path: "\(theme)-\(family)-\($0).png") } : nil
                    return try visualSnapshot(model: model(family: family, labels: labels, color: color, active: active),
                        scrollTick: 0, imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                }
                let plain = try snapshot(labels: 0)
                let memberOnly = try snapshot(labels: 1, name: "member")
                let all = try snapshot(labels: 2, name: "all")
                let half = try snapshot(labels: 2, color: "#80FF0000", name: "half")
                let transparent = try snapshot(labels: 2, color: "#00FF0000")
                let owner = try snapshot(labels: 2, active: 0)
                let activeMember = try snapshot(labels: 2, active: 1, name: "active")
                let red = try #require(all.chromaticInk?.red)
                let blue = try #require(all.chromaticInk?.blueOverGreen)
                let halfRed = try #require(half.chromaticInk?.red)
                #expect(plain.hash != memberOnly.hash && memberOnly.hash != all.hash)
                #expect(red > 0 && blue > (memberOnly.chromaticInk?.blueOverGreen ?? 0))
                #expect((all.chromaticInk?.green ?? 0) > 0)
                #expect(Double(halfRed) > Double(red) * 0.42 && Double(halfRed) < Double(red) * 0.58)
                #expect(transparent.chromaticInk?.red == 0 && transparent.chromaticInk?.blueOverGreen == 0)
                #expect(owner.hash == activeMember.hash && owner.hash != all.hash)
                #expect((activeMember.chromaticInk?.yellow ?? 0) > 0)
                print("NOTATION_CLUSTER_TEXT|\(family)|\(width)|\(theme)|\(plain.hash)|\(memberOnly.hash)|\(all.hash)|\(owner.hash)|\(activeMember.hash)|red=\(red)|halfRed=\(halfRed)|blue=\(blue)")
            }
        }
    }
}


@MainActor
@Test
func notationTextFontSizesSurviveNativeHeadFitting() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationTextSize")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_TEXT_SIZE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let cases: [(String, String, Double)] = [("automatic", "", 1), ("half", "font-size=\"4.5\"", 0.5),
        ("normal", "font-size=\"9\"", 1), ("double", "font-size=\"18\"", 2),
        ("xx-small", "font-size=\"xx-small\"", 0.6), ("x-small", "font-size=\"x-small\"", 0.75),
        ("small", "font-size=\"small\"", 0.85), ("medium", "font-size=\"medium\"", 1),
        ("large", "font-size=\"large\"", 1.2), ("x-large", "font-size=\"x-large\"", 1.44),
        ("xx-large", "font-size=\"xx-large\"", 1.73)]
    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
        let models = try cases.map { name, attributes, ratio in
            (name, ratio, try ruleVisualModel(xml: """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
                <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type size="\(size.rawValue)">quarter</type><stem>none</stem>
                <notehead color="#FF0000">normal</notehead><notehead-text><accidental-text color="#0000FF" \(attributes)>sharp</accidental-text></notehead-text></note>
                </measure></part></score-partwise>
                """, tick: 0))
        }
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for theme: ColorScheme in [.light, .dark] {
                var baseline: CGRect?
                var hashes: [String: String] = [:]
                for (name, ratio, model) in models {
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport, lineSpacing: 22,
                        projection: model.projection, overlay: model.overlay, measureSpans: model.measureSpans,
                        context: model.context, focusedHand: nil, scrollTick: 0)
                    let item = try #require(presentation.notationLayout.items.first)
                    guard case let .text(ink) = item.noteheadInk else { Issue.record("Missing font-size ink"); continue }
                    let box = ink.runs[0].path.cgPath.boundingBoxOfPath
                    if baseline == nil { baseline = box }
                    let reference = try #require(baseline)
                    #expect(abs(box.height / reference.height - ratio) < 0.005)
                    #expect(abs(box.width / reference.width - ratio) < 0.005)
                    let imageURL = width == 800 && size == .full ? output?.appending(path: "\(name)-\(theme).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.blueOverGreen ?? 0) > 0, "\(name) / \(size.rawValue) / \(width) / \(theme)")
                    hashes[name] = snapshot.hash
                    print("NOTATION_TEXT_SIZE|\(name)|\(size.rawValue)|\(width)|\(theme)|\(ratio)|\(box.width)|\(box.height)|\(snapshot.hash)")
                }
                #expect(hashes["automatic"] == hashes["normal"] && hashes["normal"] == hashes["medium"])
                #expect(Set(["automatic", "half", "double", "xx-small", "x-small", "small", "large", "x-large", "xx-large"].compactMap { hashes[$0] }).count == 9)
            }
        }
    }
}

@MainActor
@Test
func notationPointMarksUseIndependentWrittenColorsAndAlpha() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationPointColors")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_POINT_COLORS_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let families = ["fermata", "accent", "breath", "caesura", "turn", "compound", "standalone", "attached"]
    func source(family: String, color: String?, below: Bool, rest: Bool, ornamentColor: String? = nil) throws -> VisualNotationModel {
        let attrs = color.map { " color=\"\($0)\"" } ?? ""
        let side = below ? "below" : "above"
        let placement = " placement=\"\(side)\""
        let body: String
        switch family {
        case "fermata": body = "<fermata type=\"\(below ? "inverted" : "upright")\"\(attrs)>double-angled</fermata>"
        case "accent": body = "<articulations><accent\(placement)\(attrs)/></articulations>"
        case "breath": body = "<articulations><breath-mark\(placement)\(attrs)>comma</breath-mark></articulations>"
        case "caesura": body = "<articulations><caesura\(placement)\(attrs)>curved</caesura></articulations>"
        case "turn": body = "<ornaments><turn\(placement)\(attrs)/></ornaments>"
        case "compound": body = "<ornaments><mordent\(placement)\(attrs) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>"
        case "standalone": body = "<accidental-mark\(placement)\(attrs) parentheses=\"yes\" bracket=\"yes\">sharp</accidental-mark>"
        default:
            let ownerColor = ornamentColor.map { " color=\"\($0)\"" } ?? ""
            body = "<ornaments><turn\(placement)\(ownerColor)/><accidental-mark\(placement)\(attrs) parentheses=\"yes\">sharp</accidental-mark></ornaments>"
        }
        return try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>4</octave></pitch>")<duration>1</duration><type>quarter</type>\(rest ? "" : "<stem>none</stem>")<notations>\(body)</notations></note>
            <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
            </measure></part></score-partwise>
            """, tick: 0)
    }
    for family in families {
        for below in [false, true] {
            for rest in [false, true] {
                let models = try [("default", nil), ("red", "#FF0000"), ("blue", "#0000FF"), ("half", "#80FF0000"), ("clear", "#00FF0000")].map { name, color in
                    (name, try source(family: family, color: color, below: below, rest: rest))
                }
                for width in [480, 800, 1600] {
                    // Full matrix of attachment and orientation; additional widths exercise note/rest placement.
                    for theme: ColorScheme in [.light, .dark] {
                        var results: [String: VisualSnapshot] = [:]
                        for (name, model) in models {
                            #expect(model.projection.fallbacks.isEmpty, "\(family)")
                            let imageURL = width == 800 && !rest && !below ? output?.appending(path: "\(family)-\(theme)-\(name).png") : nil
                            results[name] = try visualSnapshot(model: model, scrollTick: 0, imageURL: imageURL,
                                viewport: .init(width: CGFloat(width), height: 320), fullCanvas: true, inspectColors: true, colorScheme: theme)
                        }
                        let normal = try #require(results["default"]), red = try #require(results["red"]), blue = try #require(results["blue"])
                        let half = try #require(results["half"]), clear = try #require(results["clear"])
                        let a = try #require(red.chromaticInk?.red), b = try #require(half.chromaticInk?.red)
                        #expect(a > 0 && (blue.chromaticInk?.blueOverGreen ?? 0) > 0, "\(family) / \(below) / \(rest) / \(width) / \(theme)")
                        #expect(normal.chromaticInk?.red == 0 && normal.chromaticInk?.blueOverGreen == 0)
                        #expect(clear.chromaticInk?.red == 0 && clear.chromaticInk?.blueOverGreen == 0)
                        #expect(Double(b) > Double(a) * 0.38 && Double(b) < Double(a) * 0.64)
                        #expect(Set([normal.hash, red.hash, blue.hash, half.hash, clear.hash]).count == 5)
                        print("NOTATION_POINT_COLOR|\(family)|\(below)|\(rest)|\(width)|\(theme)|\(a)|\(b)|\(blue.chromaticInk?.blueOverGreen ?? 0)|\(normal.hash)|\(red.hash)|\(blue.hash)|\(half.hash)|\(clear.hash)")
                    }
                }
            }
        }
    }
    // An ornament and its auxiliary accidental retain independent colors.
    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            func snapshot(owner: String, auxiliary: String, name: String) throws -> VisualSnapshot {
                try visualSnapshot(model: source(family: "attached", color: auxiliary, below: false, rest: false, ornamentColor: owner),
                    scrollTick: 0, imageURL: width == 800 ? output?.appending(path: "ownership-\(theme)-\(name).png") : nil,
                    viewport: .init(width: CGFloat(width), height: 320), fullCanvas: true, inspectColors: true, colorScheme: theme)
            }
            let both = try snapshot(owner: "#FF0000", auxiliary: "#0000FF", name: "both")
            let ownerOnly = try snapshot(owner: "#FF0000", auxiliary: "#000000FF", name: "owner")
            let auxiliaryOnly = try snapshot(owner: "#00FF0000", auxiliary: "#0000FF", name: "auxiliary")
            #expect((both.chromaticInk?.red ?? 0) > 0 && (both.chromaticInk?.blueOverGreen ?? 0) > 0)
            #expect(ownerOnly.chromaticInk?.red == both.chromaticInk?.red && ownerOnly.chromaticInk?.blueOverGreen == 0)
            #expect(auxiliaryOnly.chromaticInk?.red == 0 && auxiliaryOnly.chromaticInk?.blueOverGreen == both.chromaticInk?.blueOverGreen)
        }
    }
}

@MainActor
@Test
func notationPointPositionsUseWrittenOriginsAndActualInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationPointPosition")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_POINT_POSITION_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let families = ["fermata", "accent", "breath", "caesura", "turn", "compound", "standalone", "attached", "delayed"]
    for family in families {
        for staff in [1, 2] {
            for below in [false, true] {
                for rest in [false, true] {
                    let direction = below ? -1 : 1
                    let side = below ? "below" : "above"
                    let defaultY = direction * (family == "attached" ? 30 : 80)
                    let relativeY = direction * 15
                    let controls = [("automatic", ""), ("relative", "relative-x=\"20\" relative-y=\"\(relativeY)\""),
                        ("combined", "default-x=\"30\" default-y=\"\(defaultY)\" relative-x=\"-10\" relative-y=\"\(-relativeY)\""),
                        ("absolute", "default-x=\"20\" default-y=\"\(defaultY - relativeY)\"")]
                    let models = try controls.map { name, position in
                        (name, try pointMarkVisualModel(family: family, staff: staff, below: below,
                            rest: rest, attributes: position))
                    }
                    for width in [480, 800, 1600] {
                        let viewport = CGSize(width: CGFloat(width), height: 320)
                        for theme: ColorScheme in [.light, .dark] {
                            var snapshots: [String: VisualSnapshot] = [:]
                            for (name, model) in models {
                                #expect(model.projection.fallbacks.isEmpty)
                                let imageURL = width == 800 && staff == 1 && !rest ? output?.appending(path: "\(family)-\(side)-\(theme)-\(name).png") : nil
                                snapshots[name] = try visualSnapshot(model: model, scrollTick: 0,
                                    imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                            }
                            let a = try #require(snapshots["automatic"]), b = try #require(snapshots["relative"])
                            let c = try #require(snapshots["combined"]), d = try #require(snapshots["absolute"])
                            #expect(a.hash != b.hash && a.hash != c.hash && b.hash != c.hash, "\(family) / \(staff) / \(side) / \(rest) / \(width) / \(theme)")
                            #expect(c.hash == d.hash)
                            #expect([a, b, c, d].allSatisfy { ($0.chromaticInk?.red ?? 0) > 0 })
                            print("NOTATION_POINT_POSITION|\(family)|\(staff)|\(side)|\(rest)|\(width)|\(theme)|\(a.hash)|\(b.hash)|\(c.hash)|\(d.hash)|\(a.chromaticInk?.red ?? 0)|\(b.chromaticInk?.red ?? 0)|\(c.chromaticInk?.red ?? 0)")
                        }
                    }
                }
            }
        }
    }
}

@MainActor
private func pointMarkVisualModel(family: String, staff: Int, below: Bool, rest: Bool, attributes: String) throws -> VisualNotationModel {
    let side = below ? "below" : "above"
    let a = "color=\"#FF0000\" \(attributes)"
    let p = "placement=\"\(side)\""
    let body: String
    switch family {
    case "fermata": body = "<fermata type=\"\(below ? "inverted" : "upright")\" \(a)>double-angled</fermata>"
    case "accent": body = "<articulations><accent \(p) \(a)/></articulations>"
    case "breath": body = "<articulations><breath-mark \(p) \(a)>comma</breath-mark></articulations>"
    case "caesura": body = "<articulations><caesura \(p) \(a)>curved</caesura></articulations>"
    case "turn": body = "<ornaments><turn \(p) \(a)/></ornaments>"
    case "compound": body = "<ornaments><mordent \(p) \(a) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>"
    case "standalone": body = "<accidental-mark \(p) \(a) parentheses=\"yes\">sharp</accidental-mark>"
    case "delayed": body = "<ornaments><delayed-turn \(p) \(a)/></ornaments>"
    default: body = "<ornaments><turn \(p) color=\"#0000FF\"/><accidental-mark \(p) \(a)>flat</accidental-mark></ornaments>"
    }
    return try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch>")<duration>1</duration><type>quarter</type>\(rest ? "" : "<stem>none</stem>")<staff>\(staff)</staff><notations>\(body)</notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """, tick: 0)
}

@MainActor
@Test
func notationPointFontSizesUseMeasuredInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PianoNotationPointSize")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_POINT_SIZE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let cases: [(String, String, Double)] = [("automatic", "", 1), ("half", "font-size=\"4.5\"", 0.5),
        ("normal", "font-size=\"9\"", 1), ("double", "font-size=\"18\"", 2),
        ("xx-small", "font-size=\"xx-small\"", 0.6), ("x-small", "font-size=\"x-small\"", 0.75),
        ("small", "font-size=\"small\"", 0.85), ("medium", "font-size=\"medium\"", 1),
        ("large", "font-size=\"large\"", 1.2), ("x-large", "font-size=\"x-large\"", 1.44),
        ("xx-large", "font-size=\"xx-large\"", 1.73)]
    let metrics = GrandStaffEngravingMetrics()
    for family in ["fermata", "accent", "breath", "caesura", "turn", "compound", "standalone", "attached", "delayed"] {
        // Geometry integration separately exhausts all staff/rest/side combinations.
        // Rotate those conditions across widths and themes here to limit raster cost.
        for (width, staff, rest, below, theme) in [(480, 1, true, true, ColorScheme.light),
            (480, 2, false, false, .dark), (800, 1, false, false, .light),
            (800, 1, false, false, .dark), (1600, 2, true, false, .light), (1600, 2, false, true, .dark)] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for fixed in [false, true] {
                var baseline: GrandStaffGlyphBounds?
                var snapshots: [String: VisualSnapshot] = [:]
                for (name, size, ratio) in cases {
                    let y = (below ? -1 : 1) * (family == "attached" ? 30 : 65)
                    let position = fixed ? "default-x=\"20\" default-y=\"\(y)\"" : ""
                    let model = try pointMarkVisualModel(family: family, staff: staff, below: below,
                        rest: rest, attributes: "\(position) \(size)")
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, projection: model.projection, overlay: model.overlay,
                        measureSpans: model.measureSpans, context: model.context, focusedHand: nil, scrollTick: 0)
                    let mark = try #require(presentation.notationLayout.marks.first { mark in
                        switch mark.kind {
                        case .fermata, .articulation, .ornament, .accidentalMark: true
                        default: false
                        }
                    })
                    let bounds: GrandStaffGlyphBounds
                    if let auxiliary = mark.ornamentInk?.accidentals.first {
                        bounds = auxiliary.ink.bounds
                    } else if let ink = mark.pointInkBounds(metrics: metrics) {
                        bounds = ink
                    } else {
                        let token = try #require(mark.glyphToken)
                        let ink = try #require(metrics.bounds(for: token))
                        let scale = metrics.ordinaryMarkScale
                        bounds = .init(minX: ink.minX * scale, minY: ink.minY * scale,
                            maxX: ink.maxX * scale, maxY: ink.maxY * scale)
                    }
                    if baseline == nil { baseline = bounds }
                    let reference = try #require(baseline)
                    #expect(abs(bounds.width - reference.width * ratio) < 1e-8)
                    #expect(abs(bounds.height - reference.height * ratio) < 1e-8)
                    let imageURL = width == 800 && ["half", "automatic", "double"].contains(name)
                        ? output?.appending(path: "\(family)-\(fixed ? "fixed" : "auto")-\(theme)-\(name).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(family) / \(fixed) / \(width) / \(theme) / \(name)")
                    snapshots[name] = snapshot
                    print("NOTATION_POINT_SIZE|\(family)|\(fixed)|\(width)|\(staff)|\(rest)|\(below)|\(theme)|\(name)|\(ratio)|\(bounds.width)|\(bounds.height)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
                }
                #expect(snapshots["automatic"]?.hash == snapshots["normal"]?.hash && snapshots["normal"]?.hash == snapshots["medium"]?.hash)
                #expect(Set(["automatic", "half", "double", "xx-small", "x-small", "small", "large", "x-large", "xx-large"].compactMap { snapshots[$0]?.hash }).count == 9)
                let half = try #require(snapshots["half"]?.chromaticInk?.red)
                let normal = try #require(snapshots["automatic"]?.chromaticInk?.red)
                let double = try #require(snapshots["double"]?.chromaticInk?.red)
                #expect(half < normal && normal < double)
            }
        }
    }
}

@MainActor
@Test
func notationWrittenDirectionsRenderMeasuredSourceInkNotPlaybackEvents() throws {
    func model(_ body: String, staff: Int) throws -> VisualNotationModel {
        try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <direction placement="\(staff == 1 ? "above" : "below")">\(body)<staff>\(staff)</staff><sound tempo="90" dynamics="60" damper-pedal="yes"/></direction>
        <note><pitch><step>C</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """, tick: 0)
    }
    let tokens = "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init)
    var dynamicHashes = Set<String>()
    for token in tokens {
        let value = try model("<direction-type><dynamics color=\"#FF0000\"><\(token)/></dynamics></direction-type>", staff: 1)
        let snapshot = try visualSnapshot(model: value, scrollTick: 0, fullCanvas: true, inspectColors: true)
        #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(token)")
        dynamicHashes.insert(snapshot.hash)
        print("NOTATION_DIRECTION_DYNAMIC|\(token)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
    }
    #expect(dynamicHashes.count == tokens.count)
    var beatHashes = Set<String>()
    for beat in ["maxima", "long", "breve", "whole", "half", "quarter", "eighth", "16th", "32nd", "64th", "128th", "256th", "512th", "1024th"] {
        let value = try model("<direction-type><metronome color=\"#FF0000\"><beat-unit>\(beat)</beat-unit><beat-unit-dot/><per-minute>60-72</per-minute></metronome></direction-type>", staff: 1)
        let snapshot = try visualSnapshot(model: value, scrollTick: 0, fullCanvas: true, inspectColors: true)
        #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(beat)")
        beatHashes.insert(snapshot.hash)
        print("NOTATION_DIRECTION_BEAT|\(beat)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
    }
    #expect(beatHashes.count == 14)
    let controls: [(String, String)] = [
        ("blank", "<direction-type><words/></direction-type>"),
        ("hidden", "<direction-type><metronome print-object=\"no\"><beat-unit>quarter</beat-unit><per-minute>90</per-minute></metronome></direction-type>"),
        ("dynamic", "<direction-type><dynamics color=\"#FF0000\"><sfz/><p/></dynamics></direction-type>"),
        ("text", "<direction-type><words color=\"#FF0000\">dolce</words></direction-type>"),
        ("text-large", "<direction-type><words color=\"#FF0000\" font-size=\"18\">dolce</words></direction-type>"),
        ("text-fixed", "<direction-type><words color=\"#FF0000\" default-x=\"24\" default-y=\"55\">dolce</words></direction-type>"),
        ("rehearsal", "<direction-type><rehearsal color=\"#FF0000\">A</rehearsal></direction-type>"),
        ("segno", "<direction-type><segno color=\"#FF0000\"/></direction-type>"),
        ("coda", "<direction-type><coda color=\"#FF0000\"/></direction-type>"),
        ("tempo", "<direction-type><metronome color=\"#FF0000\" parentheses=\"yes\"><beat-unit>eighth</beat-unit><beat-unit-dot/><per-minute>60-72</per-minute></metronome></direction-type>"),
        ("modulation", "<direction-type><metronome color=\"#FF0000\"><beat-unit>quarter</beat-unit><beat-unit>eighth</beat-unit><beat-unit-dot/></metronome></direction-type>"),
        ("pedal", "<direction-type><pedal type=\"start\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/></direction-type>"),
        ("sostenuto", "<direction-type><pedal type=\"sostenuto\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/></direction-type>")
    ]
    for width in [480, 800, 1600] {
        for staff in [1, 2] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                var results: [String: VisualSnapshot] = [:]
                for (name, body) in controls {
                    let value = try model(body, staff: staff)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, projection: value.projection, overlay: value.overlay,
                        measureSpans: value.measureSpans, context: value.context, focusedHand: nil, scrollTick: 0)
                    let snapshot = try visualSnapshot(model: value, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    if name == "blank" || name == "hidden" {
                        #expect(presentation.notationLayout.marks.isEmpty)
                        #expect(snapshot.chromaticInk?.red == 0)
                    } else {
                        let mark = try #require(presentation.notationLayout.marks.first)
                        let ink = try #require(mark.pointInk)
                        #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
                        #expect(mark.staffNumber == staff)
                        #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(name) / \(staff) / \(width) / \(theme)")
                    }
                    results[name] = snapshot
                    print("NOTATION_DIRECTION_POINT|\(name)|\(width)|\(staff)|\(theme)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
                }
                #expect(results["hidden"]?.hash == results["blank"]?.hash)
                #expect(results["text-fixed"]?.hash != results["text"]?.hash)
                #expect((results["text-large"]?.chromaticInk?.red ?? 0) > (results["text"]?.chromaticInk?.red ?? 0))
                #expect(results["segno"]?.hash != results["coda"]?.hash)
                #expect(results["pedal"]?.hash != results["sostenuto"]?.hash)
            }
        }
    }
}

@MainActor
@Test
func notationWrittenDirectionSpansDrawActualLineInkAcrossViewports() throws {
    let q = ScoreTimebase.ticksPerQuarter
    struct Control {
        let name: String
        let first: String
        let middle: String
        let last: String
        let line: Bool
        let ink: Bool

        init(_ name: String, _ first: String, _ middle: String, _ last: String,
             line: Bool = true, ink: Bool = true) {
            self.name = name
            self.first = first
            self.middle = middle
            self.last = last
            self.line = line
            self.ink = ink
        }
    }
    let controls: [Control] = [
        .init("blank", "", "", "", line: false, ink: false),
        .init("pedal-none", "<pedal type=\"start\" line=\"no\" sign=\"no\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"no\" sign=\"no\"/>", line: false, ink: false),
        .init("pedal-sign", "<pedal type=\"start\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"no\" sign=\"yes\" color=\"#FF0000\"/>", line: false),
        .init("pedal-line", "<pedal type=\"start\" line=\"yes\" sign=\"no\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"yes\" sign=\"no\"/>"),
        .init("pedal-notch", "<pedal type=\"sostenuto\" number=\"2\" line=\"yes\" sign=\"no\" color=\"#FF0000\"/>",
            "<pedal type=\"change\" number=\"02\" line=\"yes\" sign=\"no\"/>",
            "<pedal type=\"stop\" number=\"2\" line=\"yes\" sign=\"no\"/>"),
        .init("pedal-both", "<pedal type=\"sostenuto\" line=\"yes\" sign=\"yes\" color=\"#FF0000\"/>", "",
            "<pedal type=\"stop\" line=\"yes\" sign=\"yes\" color=\"#FF0000\"/>"),
        .init("octave", "<octave-shift type=\"down\" size=\"8\" color=\"#FF0000\"/>",
            "<octave-shift type=\"continue\" size=\"8\"/>", "<octave-shift type=\"stop\" size=\"8\"/>"),
        .init("dashes", "<dashes type=\"start\" color=\"#FF0000\" dash-length=\"6\" space-length=\"3\"/>",
            "<dashes type=\"continue\"/>", "<dashes type=\"stop\"/>"),
        .init("bracket", "<bracket type=\"start\" line-end=\"both\" end-length=\"8\" line-type=\"solid\" color=\"#FF0000\"/>",
            "<bracket type=\"continue\" line-end=\"none\"/>", "<bracket type=\"stop\" line-end=\"arrow\" end-length=\"8\"/>")
    ]
    func model(_ control: Control, staff: Int) throws -> VisualNotationModel {
        let placement = control.name.hasPrefix("pedal") || control.name.hasPrefix("octave-up") ? "below" : "above"
        func direction(_ body: String) -> String {
            body.isEmpty ? "" : "<direction placement=\"\(placement)\"><direction-type>\(body)</direction-type><staff>\(staff)</staff></direction>"
        }
        return try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        \(direction(control.first))
        <note><pitch><step>C</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        \(direction(control.middle))
        <note><pitch><step>E</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        <note><pitch><step>G</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        \(direction(control.last))
        <note><pitch><step>C</step><octave>\(staff == 1 ? 5 : 4)</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
        </measure></part></score-partwise>
        """, tick: q)
    }

    for width in [480, 800, 1600] {
        for staff in [1, 2] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: CGFloat(width), height: 320)
                var results: [String: VisualSnapshot] = [:]
                for control in controls {
                    let value = try model(control, staff: staff)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: viewport, lineSpacing: 14, projection: value.projection,
                        overlay: value.overlay, measureSpans: value.measureSpans, context: value.context,
                        focusedHand: nil, scrollTick: Double(q))
                    let snapshot = try visualSnapshot(model: value, scrollTick: Double(q),
                        preparedPresentation: presentation, viewport: viewport,
                        fullCanvas: true, inspectColors: true, colorScheme: theme)
                    let lines = presentation.notationLayout.directionLines
                    #expect(lines.isEmpty == !control.line, "\(control.name) / \(staff) / \(width)")
                    #expect(((snapshot.chromaticInk?.red ?? 0) > 0) == control.ink,
                        "\(control.name) / \(staff) / \(width) / \(theme)")
                    if control.line {
                        #expect(lines.allSatisfy { $0.startEndpoint.displayStaff == staff })
                        #expect(lines.contains { $0.body != nil })
                    }
                    results[control.name] = snapshot
                    print("NOTATION_DIRECTION_LINE|\(control.name)|\(width)|\(staff)|\(theme)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
                }
                #expect(results["pedal-none"]?.hash == results["blank"]?.hash)
                #expect(results["pedal-line"]?.hash != results["pedal-sign"]?.hash)
                #expect(results["pedal-line"]?.hash != results["pedal-notch"]?.hash)
                #expect(results["pedal-both"]?.hash != results["pedal-sign"]?.hash)
                #expect(results["dashes"]?.hash != results["bracket"]?.hash)
            }
        }
    }

    var octaveHashes = Set<String>()
    for size in [8, 15, 22] {
        for type in ["up", "down"] {
            let control = Control("octave-\(type)-\(size)",
                "<octave-shift type=\"\(type)\" size=\"\(size)\" color=\"#FF0000\"/>", "",
                "<octave-shift type=\"stop\" size=\"\(size)\"/>")
            let value = try model(control, staff: 1)
            let viewport = CGSize(width: 1600, height: 320)
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: viewport, lineSpacing: 14, projection: value.projection, overlay: value.overlay,
                measureSpans: value.measureSpans, context: value.context, focusedHand: nil, scrollTick: Double(q))
            let image = try visualSnapshot(model: value, scrollTick: Double(q), preparedPresentation: presentation,
                viewport: viewport, fullCanvas: true, inspectColors: true)
            #expect((image.chromaticInk?.red ?? 0) > 0)
            #expect(presentation.notationLayout.directionLines.count == 1)
            #expect(presentation.notationLayout.marks.filter { $0.pointInk != nil }.count == 1)
            octaveHashes.insert(image.hash)
            print("NOTATION_DIRECTION_OCTAVE|\(control.name)|\(image.chromaticInk?.red ?? 0)|\(image.hash)")
        }
    }
    #expect(octaveHashes.count == 6)

    // All four written line styles and all five bracket endings must reach
    // Canvas, rather than differing only in projection or layout metadata.
    var bracketHashes = Set<String>()
    for style in ["solid", "dashed", "dotted", "wavy"] {
        for cap in ["up", "down", "both", "arrow", "none"] {
            let control = Control("bracket-\(style)-\(cap)",
                "<bracket type=\"start\" line-end=\"\(cap)\" line-type=\"\(style)\" color=\"#FF0000\" dash-length=\"6\" space-length=\"3\" end-length=\"10\"/>",
                "<bracket type=\"continue\" line-end=\"none\" color=\"#0000FF\"/>",
                "<bracket type=\"stop\" line-end=\"\(cap)\" end-length=\"10\"/>")
            let value = try model(control, staff: 1)
            let viewport = CGSize(width: 1600, height: 320)
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: viewport, lineSpacing: 14, projection: value.projection, overlay: value.overlay,
                measureSpans: value.measureSpans, context: value.context, focusedHand: nil, scrollTick: Double(q))
            let image = try visualSnapshot(model: value, scrollTick: Double(q), preparedPresentation: presentation,
                viewport: viewport, fullCanvas: true, inspectColors: true)
            #expect((image.chromaticInk?.red ?? 0) > 0)
            #expect((image.chromaticInk?.blue ?? 0) > 0)
            #expect(presentation.notationLayout.directionLines.count == 2)
            bracketHashes.insert(image.hash)
            print("NOTATION_DIRECTION_BRACKET|\(control.name)|\(image.chromaticInk?.red ?? 0)|\(image.chromaticInk?.blue ?? 0)|\(image.hash)")
        }
    }
    #expect(bracketHashes.count == 20)
}

@MainActor
@Test
func notationWrittenBarlineStylesDrawActualInkAcrossViewports() throws {
    let q = ScoreTimebase.ticksPerQuarter
    let styles = ["regular", "dotted", "dashed", "heavy", "light-light", "light-heavy",
                  "heavy-light", "heavy-heavy", "tick", "short", "none"]

    func model(style: String, location: String, color: String) throws -> (VisualNotationModel, Int) {
        let barline = "<barline location=\"\(location)\"><bar-style color=\"\(color)\">\(style)</bar-style></barline>"
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>"
        let tick = location == "left" ? 4 * q : location == "middle" ? 6 * q : 8 * q
        let value = try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(note)\(note)</measure>
        <measure number="2">\(location == "left" ? barline : "")\(note)\(location == "middle" ? barline : "")\(note)\(location == "right" ? barline : "")</measure>
        <measure number="3">\(note)\(note)</measure>
        </part></score-partwise>
        """, tick: tick)
        return (value, tick)
    }

    for location in ["left", "middle", "right"] {
        for width in [480, 800, 1600] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for theme in [ColorScheme.light, .dark] {
                var hashes = Set<String>()
                for style in styles {
                    let (value, tick) = try model(style: style, location: location, color: "#FF0000")
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: viewport, lineSpacing: 14, projection: value.projection,
                        overlay: value.overlay, measureSpans: value.measureSpans, context: value.context,
                        focusedHand: nil, scrollTick: Double(tick))
                    let image = try visualSnapshot(model: value, scrollTick: Double(tick),
                        preparedPresentation: presentation, viewport: viewport,
                        fullCanvas: true, inspectColors: true, colorScheme: theme)
                    let red = image.chromaticInk?.red ?? 0
                    #expect((red > 0) == (style != "none"), "\(style)/\(location)/\(width)/\(theme)")
                    hashes.insert(image.hash)
                    print("NOTATION_BARLINE_STYLE|\(style)|\(location)|\(width)|\(theme)|\(red)|\(image.hash)")
                }
                #expect(hashes.count == styles.count, "\(location)/\(width)/\(theme)")
            }
        }
    }
}
