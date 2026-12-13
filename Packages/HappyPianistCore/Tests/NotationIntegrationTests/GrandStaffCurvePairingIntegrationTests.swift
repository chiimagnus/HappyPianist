import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenCurveContinuationNumberAndEnharmonicIdentitySurviveRepeats() throws {
    for kind in ["tied", "slur"] {
        for staff in [1, 2] {
            let octave = staff == 1 ? 5 : 3
            let notes = [
                "<note><pitch><step>C</step><alter>1</alter><octave>\(octave)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations><\(kind) type=\"start\" number=\"1\" color=\"#FF0000\"/></notations></note>",
                "<note><pitch><step>C</step><alter>1</alter><octave>\(octave)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations><\(kind) type=\"continue\" number=\"01\" bezier-x=\"-15\" bezier-y=\"12\"/></notations></note>",
                "<note><pitch><step>D</step><alter>-1</alter><octave>\(octave)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations><\(kind) type=\"stop\" number=\"1\"/></notations></note>"
            ]
            let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <barline location="left"><repeat direction="forward"/></barline>
            \(notes.joined())
            <barline location="right"><repeat direction="backward"/></barline>
            </measure></part></score-partwise>
            """
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
            let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
            let plan = makeTestScorePerformancePlan(from: expanded)
            let projection = try ScoreNotationProjection(sourceScore: source)
                .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
            let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
                measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
            let endpoints = kind == "tied"
                ? layout.ties.map { ($0.startOccurrenceID, $0.endOccurrenceID, $0.appearance) }
                : layout.slurs.map { ($0.startOccurrenceID, $0.endOccurrenceID, $0.appearance) }
            #expect(endpoints.count == 4)
            #expect(endpoints.allSatisfy { $0.0 != nil && $0.1 != nil })
            #expect(endpoints.filter { $0.2.end.controlX == -1.5 && $0.2.end.controlY == 1.2 }.count == 2)
            #expect(endpoints.allSatisfy { $0.2.line.argb == 0xFFFF0000 })
        }
    }
}

@Test
func writtenCurvePairingHonorsIndependentContinuationControlsAndHiddenEndpoints() throws {
    for kind in ["tied", "slur"] {
        for hidden in [false, true] {
            let extra = kind == "slur" ? #" bezier-x2="20" bezier-y2="-8""# : ""
            let printout = hidden ? #" print-object="no""# : ""
            let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <forward><duration>2</duration></forward>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><\(kind) type="stop" number="2"/></notations></note>
            <backup><duration>3</duration></backup>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations><\(kind) type="start" number="02" color="#FF0000"/></notations></note>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations\(printout)><\(kind) type="continue" number="2" bezier-x="-15" bezier-y="12"\(extra)/></notations></note>
            </measure></part></score-partwise>
            """
            let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
            let projection = try ScoreNotationProjection(sourceScore: score)
                .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
            let span = try #require(projection.curvePairing.spans.first)
            #expect(span.endpoints.map(\.role) == [.start, .continuation, .stop])
            #expect(span.endpoints.map(\.isVisible) == [true, !hidden, true])
            #expect(projection.curvePairing.invalidEndpoints.isEmpty)
            let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
                viewportWidthStaffSpaces: 2_000, scrollTick: 0)
            let appearances = kind == "tied" ? layout.ties.map(\.appearance) : layout.slurs.map(\.appearance)
            #expect(appearances.count == (hidden ? 0 : 2))
            if !hidden {
                #expect(appearances[0].end.controlX == -1.5 && appearances[0].end.controlY == 1.2)
                #expect(appearances[1].start.controlX == (kind == "slur" ? 2 : nil))
                #expect(appearances[1].start.controlY == (kind == "slur" ? -0.8 : nil))
                #expect(appearances.allSatisfy { $0.line.argb == 0xFFFF0000 })
            }
        }
    }
}

@Test
func writtenLocalTiesNeverAttachToAnotherOccurrence() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1">
    <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><notations><tied type="let-ring" color="#FF0000"/></notations></note>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><notations><tied type="start" color="#FF0000"/><tied type="stop"/></notations></note>
    <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: expanded), sourceScore: score, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(projection.curvePairing.spans.count == 2)
    #expect(projection.curvePairing.occurrences.count == 4)
    #expect(projection.curvePairing.invalidEndpoints.isEmpty)
    #expect(layout.ties.count == 4)
    #expect(layout.ties.allSatisfy { $0.startOccurrenceID != nil && $0.startOccurrenceID == $0.endOccurrenceID })
    #expect(Set(layout.ties.map(\.id)).count == 4)
}
