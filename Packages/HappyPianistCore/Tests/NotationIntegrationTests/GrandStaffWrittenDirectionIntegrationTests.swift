import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenPointDirectionsPreserveIndependentOrderOffsetAndVisibility() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <direction placement="below" id="combined">
      <direction-type><dynamics placement="above"><sfz/><p/></dynamics><dynamics><ff/></dynamics></direction-type>
      <direction-type><words>dolce</words><words default-x="5">espressivo</words></direction-type>
      <offset sound="no">2</offset><voice>2</voice><staff>2</staff>
    </direction>
    <direction placement="above"><direction-type><metronome parentheses="yes"><beat-unit>eighth</beat-unit><beat-unit-dot/><per-minute>60-72</per-minute></metronome></direction-type><voice>1</voice><staff>1</staff><sound tempo="90"/></direction>
    <direction placement="above"><direction-type><metronome print-object="no"><beat-unit>quarter</beat-unit><per-minute>120</per-minute></metronome></direction-type><staff>1</staff></direction>
    <direction placement="above"><direction-type><rehearsal>A</rehearsal></direction-type><staff>1</staff></direction>
    <direction placement="below"><direction-type><pedal type="start" line="no" sign="yes"/></direction-type><staff>2</staff></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <direction><direction-type><words/></direction-type><sound tempo="100" dynamics="70" damper-pedal="yes"/></direction>
    <direction placement="below"><direction-type><pedal type="stop" line="no" sign="yes"/></direction-type><staff>2</staff></direction>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let q = ScoreTimebase.ticksPerQuarter
    let marks = projection.marks.filter { $0.kind != .repeatForward && $0.kind != .repeatBackward }
    #expect(Set(marks.map(\.id)).count == marks.count)
    for offset in [0, 4*q] {
        let local = marks.filter { $0.tick >= offset && $0.tick < offset + 4*q }
        let dynamics = local.filter { $0.kind == .dynamic }
        #expect(dynamics.map(\.text) == ["sfzp", "ff"])
        #expect(dynamics.allSatisfy { $0.tick == offset + q + q/2 && $0.staff == 2 && $0.voice == 2 })
        #expect(dynamics.allSatisfy { $0.placement == .below })
        let words = local.filter { $0.text == "dolce" || $0.text == "espressivo" }
        #expect(words.first { $0.text == "dolce" }?.tick == offset + q + q/2)
        #expect(words.first { $0.text == "espressivo" }?.tick == offset + q)
        #expect(words.allSatisfy { $0.staff == 2 && $0.voice == 2 })
        #expect(local.filter { $0.kind == .tempo }.map(\.text) == ["(♪. = 60-72)"])
        #expect(local.contains { $0.text == "A" })
        #expect(local.filter { $0.kind == .pedalStart }.map(\.tick) == [offset + q])
        #expect(local.filter { $0.kind == .pedalStop }.map(\.tick) == [offset + 2*q])
    }
    // Keep the existing playback timeline distinct from the written direction.
    #expect(expanded.pedalEvents.contains { $0.tick == 2*q && $0.value == .on })
    #expect(expanded.dynamicEvents.contains { $0.tick == q && $0.markToken == "p" })
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(layout.marks.contains { $0.text == "(♪. = 60-72)" })
    #expect(layout.marks.contains { $0.text == "sfzp" })
    // Measured same-direction ink must be ordered in a single visual lane,
    // with actual bounds and clearance rather than estimated text width.
    for offset in [0, 4*q] {
        let local = layout.marks.filter { $0.tick == offset + q + q/2 && $0.kind == .dynamic }
            .sorted { ($0.pointInk?.source.sourceElementOrdinal ?? 0) < ($1.pointInk?.source.sourceElementOrdinal ?? 0) }
        try #require(local.count == 2)
        let first = try #require(local[0].pointInk)
        let second = try #require(local[1].pointInk)
        let firstRight = (local[0].writtenXOffset ?? local[0].rightOffsetStaffSpaces ?? 0) + first.bounds.maxX
        let secondLeft = (local[1].writtenXOffset ?? local[1].rightOffsetStaffSpaces ?? 0) + second.bounds.minX
        #expect(local[0].placement == .below && local[1].placement == .below)
        #expect(local[0].collisionLevel == local[1].collisionLevel)
        #expect(secondLeft - firstRight >= 0.199)
    }
}
