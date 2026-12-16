import CoreGraphics
import Foundation
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
import SwiftUI
import Testing
import ZIPFoundation
@testable import PianoNotation
@testable import ScorePreparation

@MainActor
@Test(arguments: ["partwise-xml", "timewise-xml", "partwise-mxl", "timewise-mxl"],
                 [ScorePreparationOptions.written, .referencePlayback, .r1ReferencePlayback])
private func transposePreservesPreparedNotationWithoutRewritingWrittenPitch(format: String, options: ScorePreparationOptions) async throws {
    try PianoNotationFont.register()
    let folder = notationTestTemporaryDirectory.appendingPathComponent("transpose-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let timewise = format.hasPrefix("timewise")
    let root = timewise ? "score-timewise" : "score-partwise"
    let transposition = """
    <transpose number="1"><diatonic>1</diatonic><chromatic>2.0</chromatic><octave-change>1</octave-change><double above="yes"/></transpose>
    <transpose number="2"><chromatic>-.5</chromatic><double/></transpose>
    """
    let notes = """
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    <backup><duration>1</duration></backup>
    <note><pitch><step>E</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>2</staff></note>
    """
    let songID = UUID()
    func prepare(including declaration: String?, name: String) async throws -> PreparedScorePerformance {
        let contents = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
        \(declaration ?? "")</attributes><barline location="left"><repeat direction="forward"/></barline>
        \(notes)<barline location="right"><repeat direction="backward"/></barline>
        """
        let score = """
        <\(root) version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        \(timewise ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>")
        </\(root)>
        """
        let scoreData = Data(score.utf8)
        let url = folder.appendingPathComponent(name + (format.hasSuffix("mxl") ? ".mxl" : ".musicxml"))
        if format.hasSuffix("mxl") {
            let containerData = Data("""
            <container><rootfiles><rootfile full-path="score.musicxml"
            media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>
            """.utf8)
            let archive = try Archive(url: url, accessMode: .create)
            for (path, data) in [("META-INF/container.xml", containerData), ("score.musicxml", scoreData)] {
                try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                    compressionMethod: .deflate) { position, count in
                    let offset = Int(position)
                    return data.subdata(in: offset..<(offset + count))
                }
            }
        } else {
            try scoreData.write(to: url)
        }
        let service = ScorePreparationService()
        let input = try await service.preparePerformanceSource(songID: songID, from: url, options: options)
        let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        let prepared = try facts.project(performancePlan: facts.performancePlan)
        #expect(prepared.scoreContext.sourceScore.source?.originalData == (try Data(contentsOf: url)))
        #expect(prepared.scoreContext.sourceScore.source?.scoreXMLData == scoreData)
        return prepared
    }
    let actual = try await prepare(including: transposition, name: "declared")
    let control = try await prepare(including: nil, name: "absent")
    let projection = actual.notationProjection
    let expected: [ScoreNotationProjection.TransposeFact?] = [
        .init(diatonic: 1, chromatic: 2, octaveChange: 1, doubling: .up),
        .init(diatonic: nil, chromatic: -0.5, octaveChange: 0, doubling: .down),
    ]
    #expect(projection.sourceNotes.map(\.transpose) == expected)
    #expect(actual.writtenNotationProjection.sourceNotes.map(\.transpose) == expected)
    #expect(projection.sourceNotes.map(\.writtenPitch) == control.notationProjection.sourceNotes.map(\.writtenPitch))
    let count = options.scoreOrder == .written ? 2 : 4
    #expect(projection.performedOccurrences.count == count)
    #expect(actual.performancePlan.noteEvents.count == count)
    #expect(Set(actual.performancePlan.noteEvents.map(\.midiNote)) == [52, 72])
    #expect(actual.performancePlan.noteEvents == control.performancePlan.noteEvents)
    #expect(actual.performancePlan.tempoEvents == control.performancePlan.tempoEvents)
    #expect(actual.performancePlan.controllerEvents == control.performancePlan.controllerEvents)
    #expect(actual.performancePlan.physicalKeyPlan == control.performancePlan.physicalKeyPlan)
    if options == .r1ReferencePlayback {
        try #require(actual.performancePlan.physicalKeyPlan?.strokes.count == count)
    }

    func raster(_ prepared: PreparedScorePerformance, width: CGFloat, theme: ColorScheme, tick: Int) throws -> NotationRasterInk {
        let timeline = try #require(prepared.attributeTimeline)
        let input = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: prepared.notationProjection, measureSpans: prepared.measureSpans))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: width, height: 320), lineSpacing: 14, prepared: input, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: tick), focusedHand: nil, scrollTick: Double(tick))
        return try notationRasterInk(presentation, colorScheme: theme)
    }
    for span in actual.measureSpans {
        for width: CGFloat in [480, 800, 1600] {
            for theme in [ColorScheme.light, .dark] {
                let actualRaster = try raster(actual, width: width, theme: theme, tick: span.startTick)
                let controlRaster = try raster(control, width: width, theme: theme, tick: span.startTick)
                #expect(actualRaster.hash == controlRaster.hash)
            }
        }
    }
    func paper(_ prepared: PreparedScorePerformance) async throws -> [Data] {
        let timeline = try #require(prepared.attributeTimeline)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: prepared.writtenNotationProjection, measureSpans: prepared.writtenMeasureSpans,
            attributeTimeline: timeline, title: "", composer: "", size: .init(width: 800, height: 1100), maximumPages: 1)
        try #require(!pages.isEmpty)
        return try pages.map { try #require($0.dataProvider?.data) as Data }
    }
    let printed = try await paper(actual)
    let controlPrinted = try await paper(control)
    #expect(printed == controlPrinted)
}
