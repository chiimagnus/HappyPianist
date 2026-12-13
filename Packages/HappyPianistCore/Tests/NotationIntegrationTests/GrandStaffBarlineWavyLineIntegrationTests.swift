import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test
func writtenBarlineContinuesWavyLineWithItsOwnInkAcrossRepeatVisits() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    func score(_ continuation: Bool) throws -> MusicXMLScore {
        let wave = continuation ? """
            <wavy-line type="continue" number="1" color="#0000FF" smufl="wiggleTrillFast" default-y="35"/>
            """ : ""
        let xml = """
            <score-partwise version="4.0">
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1">
                <measure number="1">
                  <barline location="left"><repeat direction="forward"/></barline>
                  <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                  <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>half</type><staff>1</staff><notations><ornaments><wavy-line type="start" number="1" color="#FF0000" smufl="wiggleTrillSlow"/></ornaments></notations></note>
                  <barline location="middle"><bar-style>dotted</bar-style>\(wave)</barline>
                  <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><type>half</type><staff>1</staff></note>
                </measure>
                <measure number="2">
                  <note><pitch><step>E</step><octave>4</octave></pitch><duration>2</duration><type>half</type><staff>1</staff></note>
                  <note><pitch><step>F</step><octave>4</octave></pitch><duration>2</duration><type>half</type><staff>1</staff><notations><ornaments><wavy-line type="stop" number="1"/></ornaments></notations></note>
                  <barline location="right"><repeat direction="backward"/></barline>
                </measure>
              </part>
            </score-partwise>
            """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let written = try score(true)
    let plain = try score(false)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: written)
    let baseline = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: plain)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: baseline)
    #expect(expanded.notes == baseline.notes)
    #expect(expanded.measures == baseline.measures)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let service = GrandStaffNotationLayoutService()
    func prepared(_ source: MusicXMLScore, _ performed: MusicXMLScore,
                  _ plan: ScorePerformancePlan) throws -> GrandStaffNotationLayoutService.Prepared {
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
        return service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    }
    let actual = try prepared(written, expanded, plan)
    let omitted = try prepared(plain, baseline, controlPlan)
    #expect(actual.noteLines.map(\.startTick) == [0, 2*q, 8*q, 10*q])
    #expect(actual.noteLines.map(\.endTick) == [2*q, 6*q, 10*q, 14*q])
    #expect(actual.noteLines.map(\.appearance.argb) == [0xFFFF0000, 0xFF0000FF, 0xFFFF0000, 0xFF0000FF])
    #expect(actual.noteLines.map { $0.wave?.tile } == [.wiggleTrillSlow, .wiggleTrillFast, .wiggleTrillSlow, .wiggleTrillFast])
    #expect(omitted.noteLines.count == 2)
    let pairing = actual.input.projection.noteLinePairing
    #expect(pairing.spans.count == 1 && pairing.occurrences.count == 2)
    #expect(pairing.unresolvedBarlineContinuations.isEmpty && pairing.unpairedBarlineVisits.isEmpty)
    let sourceBoundary = try #require(pairing.spans.first?.barlineContinuations.first)
    #expect(sourceBoundary.tick == 2*q)
    for occurrence in pairing.occurrences {
        let boundary = try #require(occurrence.barlineVisits.first)
        #expect(boundary.sourceID == sourceBoundary.sourceID)
        let writtenBoundary = try #require(expanded.writtenBarlines.first {
            MusicXMLCoreMapping.measureOccurrence($0.measureOccurrenceID) == boundary.measureOccurrenceID
                && $0.sourceOrdinal == boundary.barlineOrdinal
        })
        #expect(writtenBoundary.tick == boundary.tick)
        let native = try #require(writtenBoundary.lineContinuations.first { $0.elementOrdinal == boundary.elementOrdinal })
        let raw = try #require(writtenBoundary.sourceElement)
        #expect(MusicXMLOpaqueAttributes(raw.children[boundary.elementOrdinal].attributes) == native.content.style.style.sourceAttributes)
        #expect(boundary == MusicXMLCoreMapping.barlineContinuation(native, displayStaff: boundary.displayStaff))
        let before = try #require(actual.noteLines.first { $0.endIdentity == .barline(boundary.occurrenceID) })
        let after = try #require(actual.noteLines.first { $0.startIdentity == .barline(boundary.occurrenceID) })
        #expect(before.end == after.start && after.start.y == -3.5)
        let layout = service.makeLayout(prepared: actual, viewportWidthStaffSpaces: 1000, scrollTick: Double(boundary.tick))
        let barline = try #require(layout.barlines.first { $0.tick == boundary.tick })
        let clipped = try #require(layout.noteLines.first { $0.startIdentity == .barline(boundary.occurrenceID) })
        #expect(abs(clipped.start.x - barline.xPosition * 1000) < 1e-8)
    }
    for width in [480, 800, 1600] {
        for tick in [4*q, 12*q] {
            for theme in [ColorScheme.light, .dark] {
                func render(_ layout: GrandStaffNotationLayoutService.Prepared) throws -> NotationRasterInk {
                    try notationRasterInk(GrandStaffNotationPresentationViewModel().makePresentation(
                        size: CGSize(width: width, height: 320), lineSpacing: 14, prepared: layout,
                        overlay: .empty, context: .init(keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)]),
                        focusedHand: nil, scrollTick: Double(tick)), colorScheme: theme)
                }
                let ink = try render(actual), reference = try render(omitted)
                #expect(ink.blue > 0)
                #expect(reference.blue == 0)
                #expect(ink.hash != reference.hash)
                print("NOTATION_BARLINE_WAVY_LINE|\(width)|\(tick)|\(theme)|\(ink.red)|\(ink.blue)|\(ink.hash)")
            }
        }
    }
}
