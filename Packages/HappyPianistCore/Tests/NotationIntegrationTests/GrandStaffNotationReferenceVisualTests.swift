import CoreGraphics
import MusicCore
import ScorePerformance
import PianoPerformance
import CryptoKit
import Foundation
import ImageIO
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

// Public Satie is frozen below; private inputs remain outside the repository fixtures.
private let frozenScoreDigests = [
    "04f98b09eb01f58e6a1c11401404a2dba7c943c9b4a21121975a8eb3a6999716",
    "387a7a9f2b5d1b05bf42ba3720cdec33bae477e4d7edcdd526887029f969ddbe",
    "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085",
    "e610f8eab451d943d218ae890ad82724da786aa9090df143ed522f7b43998839",
    "eb40e0f61405bb86f3d0f316aad4a7bc833e857103374ffa952138d7396fbd32",
]

// The frozen private corpus is supplied as test data, without building or loading an App.
private func baselineScoreURLs(expected: Set<String>) throws -> [String: URL] {
    var roots = [testFixtureURL("NotationFidelity/ReferenceScores")]
    if let directory = ProcessInfo.processInfo.environment["NOTATION_FROZEN_SCORE_DIRECTORY"] {
        roots.append(URL(filePath: directory, directoryHint: .isDirectory))
    }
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

@concurrent
private func prepareTestScorePerformance(
    songID: UUID,
    from scoreURL: URL,
    options: ScorePreparationOptions = .written,
    preparation: any ScorePreparationServiceProtocol = ScorePreparationService()
) async throws -> PreparedScorePerformance {
    let input = try await preparation.preparePerformanceSource(songID: songID, from: scoreURL, options: options)
    let assignments = PianoHandRouter().assignments(for: input.handRoutingInput)
    let facts = try input.preparePerformance(handAssignments: assignments)
    return try facts.project(performancePlan: facts.performancePlan)
}

// Each score is a separate Swift Testing case. The private input discovery
// is immutable and shared; parsing, preparation, and scroll geometry are not.
private enum ReferenceScoreInput: Sendable, CustomStringConvertible {
    case frozen(String)
    case fixture(String)

    var description: String {
        switch self {
        case .frozen(let digest): digest
        case .fixture(let name): name
        }
    }

    static let all: [Self] = frozenScoreDigests.map(Self.frozen) + [
        "satie-gymnopedie-1.original.musicxml", "bach-invention-8.mxl",
        "chopin-nocturne-b49.mxl", "chopin-fantaisie-impromptu-op66.mxl", "debussy-arabesque-1.mxl",
        "extreme.musicxml", "note-semantics.musicxml", "direction-semantics.musicxml",
    ].map(Self.fixture)

    private static let frozenURLs = Result { try baselineScoreURLs(expected: Set(frozenScoreDigests)) }

    func url() throws -> URL {
        switch self {
        case .frozen(let digest):
            try #require(Self.frozenURLs.get()[digest], "Missing frozen reference input: \(digest)")
        case .fixture(let name):
            testFixtureURL("NotationFidelity/ReferenceScores/\(name)")
        }
    }
}

// Opt-in baseline: research scores are local LFS inputs; rendered images are not tracked.
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_REFERENCE_PROBE"] == "1"),
      arguments: ReferenceScoreInput.all)
@concurrent
private func notationProfessionalReferenceProbe(_ input: ReferenceScoreInput) async throws {
    let url = try input.url()
    let digest = baselineDigest(try Data(contentsOf: url))
    if case .frozen(let expected) = input {
        try #require(digest == expected)
    }
    if case .fixture("satie-gymnopedie-1.original.musicxml") = input {
        #expect(digest == "d589f95df335932a9e2db54d7ca9cd68110c60beaaa4a55aa23b0745bd6a6f60")
    }
    let output: URL
    if let directory = ProcessInfo.processInfo.environment["NOTATION_REFERENCE_OUTPUT_DIRECTORY"] {
        try #require(directory.hasPrefix("/"), "Reference output directory must be absolute")
        output = URL(fileURLWithPath: directory, isDirectory: true)
    } else {
        output = notationTestTemporaryDirectory.appending(path: "PianoNotationReference", directoryHint: .isDirectory)
    }
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    print("NOTATION_REFERENCE_OUTPUT|\(output.path)")
    let songID = try #require(UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211"))
    let viewModel = GrandStaffNotationPresentationViewModel()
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
        let projection: ScoreNotationProjection
        let measures: [ScoreMeasureSpan]
        let timeline: ScoreAttributeTimeline
        let preparationMode: String
        do {
            let prepared = try await prepareTestScorePerformance(songID: songID, from: url, options: .written)
            timeline = try #require(prepared.attributeTimeline)
            measures = prepared.measureSpans
            projection = prepared.notationProjection
            preparationMode = "product"
        } catch {
            // Keep the product failure independent of source-only rendering.
            print("NOTATION_REFERENCE_PREPARATION_FAILURE|\(digest)|\(error)")
            Issue.record("Reference product preparation failed: \(digest): \(error)")
            timeline = try MusicXMLCoreMapping.attributeTimeline(score)
            measures = score.measures.map(MusicXMLCoreMapping.measure)
            projection = try ScoreNotationProjection(sourceScore: score).associatingPerformance(
                plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
            preparationMode = "source-only"
        }
        let prepareMS = elapsedMilliseconds(since: prepareStart)
        let layoutStart = DispatchTime.now().uptimeNanoseconds
        let preparedLayout = try await viewModel.prepareOffMain(
            input: .init(projection: projection, measureSpans: measures)
        )
        let layoutMS = elapsedMilliseconds(since: layoutStart)
        let fallbackCounts = Dictionary(grouping: projection.fallbacks, by: { $0.reason.rawValue }).mapValues(\.count)
        let marks = Dictionary(grouping: projection.marks, by: { String(describing: $0.kind) }).mapValues(\.count)
        let end = try #require(measures.map(\.endTick).max())
        print("NOTATION_REFERENCE_PROJECTION|\(digest)|mode=\(preparationMode)|source_notes=\(projection.sourceNotes.count)|occurrences=\(projection.performedOccurrences.count)|marks=\(marks.sorted(by: { $0.key < $1.key }))|fallbacks=\(fallbackCounts.sorted(by: { $0.key < $1.key }))|prepare_ms=\(prepareMS)|layout_prepare_ms=\(layoutMS)")
        if ProcessInfo.processInfo.environment["NOTATION_REFERENCE_SWEEP"] == "1" {
            referenceScrollSweep(digest: digest, measures: measures, timeline: timeline,
                prepared: preparedLayout, viewModel: viewModel)
        }
        var anchors: Set<Int> = [0, end / 2, max(0, end - 1)]
        if let firstWedge = score.wedgeEvents.first { anchors.insert(firstWedge.tick) }
        try await renderReferenceAnchors(digest: digest, anchors: anchors.sorted(), output: output,
            measures: measures, timeline: timeline, prepared: preparedLayout)
    } catch {
        print("NOTATION_REFERENCE_FAILURE|\(digest)|\(error)")
        Issue.record("Reference source or rendering failed: \(digest): \(error)")
    }
}

@MainActor
private func renderReferenceAnchors(digest: String, anchors: [Int], output: URL,
                                    measures: [ScoreMeasureSpan], timeline: ScoreAttributeTimeline,
                                    prepared: GrandStaffNotationLayoutService.Prepared) throws {
    let viewModel = GrandStaffNotationPresentationViewModel()
    let model = VisualNotationModel(prepared: prepared,
        overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0))
    for tick in anchors {
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        let scrollStart = DispatchTime.now().uptimeNanoseconds
        let presentation = viewModel.makePresentation(
            size: CGSize(width: 800, height: 320), lineSpacing: 14,
            prepared: prepared, overlay: .empty, context: context, focusedHand: nil, scrollTick: Double(tick)
        )
        let scrollMS = elapsedMilliseconds(since: scrollStart)
        let layout = presentation.notationLayout
        let imageURL = output.appending(path: "\(digest)-\(tick).png")
        let renderStart = DispatchTime.now().uptimeNanoseconds
        let snapshot = try visualSnapshot(model: model, scrollTick: Double(tick),
            preparedPresentation: presentation, imageURL: imageURL)
        let renderMS = elapsedMilliseconds(since: renderStart)
        let activeMeasures = measures.filter { $0.startTick <= tick && tick < $0.endTick }
            .map(\.sourceMeasureNumberToken)
        print("NOTATION_REFERENCE_VISUAL|\(digest)|tick=\(tick)|measures=\(activeMeasures)|items=\(layout.items.count)|rests=\(layout.rests.count)|marks=\(layout.marks.count)|ties=\(layout.ties.count)|slurs=\(layout.slurs.count)|tuplets=\(layout.tuplets.count)|beams=\(layout.beams.count)|scroll_ms=\(scrollMS)|raster_and_write_ms=\(renderMS)|\(snapshot.description)")
        #expect(snapshot.sampledInkPixelCount > 100)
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
private let wedgeVisualRuleProbe = NotationVisualRuleProbe(rule: "T2 wedge span and clipping", file: "extreme", source: "<direction placement=\"above\"><direction-type><wedge type=\"crescendo\" number=\"1\" spread=\"0\" niente=\"yes\" line-type=\"solid\" default-y=\"18\"/></direction-type><voice>1</voice><staff>1</staff></direction>", control: "", additionalRemovals: ["<direction placement=\"above\"><direction-type><wedge type=\"continue\" number=\"1\" spread=\"12\"/></direction-type><voice>1</voice><staff>1</staff></direction>", "<direction placement=\"above\"><direction-type><wedge type=\"stop\" number=\"1\" spread=\"15\"/></direction-type><voice>1</voice><staff>1</staff></direction>"])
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
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1"))
func notationSatieWedgeSpansChangePixels() throws {
    let performedDigest = "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085"
    let frozen = try baselineScoreURLs(expected: [performedDigest])
    let performed = try #require(frozen[performedDigest])
    let original = testFixtureURL("NotationFidelity/ReferenceScores/satie-gymnopedie-1.original.musicxml")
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
        let prepared = projectedModel.prepared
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
// Research-only repeated layout timing. Candidate overlaps are deliberately
// scoped to different onsets on the same staff; chord seconds may overlap by
// design. This is a geometry lower bound, not a claim about all ink collisions.
private func referenceScrollSweep(
    digest: String,
    measures: [ScoreMeasureSpan],
    timeline: ScoreAttributeTimeline,
    prepared: GrandStaffNotationLayoutService.Prepared,
    viewModel: GrandStaffNotationPresentationViewModel
) {
    let ticks = Array(Set(measures.map(\.startTick))).sorted()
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
    let directory = notationTestTemporaryDirectory.appending(path: UUID().uuidString)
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
    let directory = notationTestTemporaryDirectory.appending(path: UUID().uuidString)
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
