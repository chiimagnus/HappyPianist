import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
@testable import PianoNotation
import Testing

@Test
func writtenDirectionSpansUseRawSourceAndActualMeasureVisits() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">
    <measure number="a"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <direction placement="above"><direction-type><octave-shift type="down" size="8" number="2"/></direction-type><staff>1</staff></direction>
    <direction placement="below"><direction-type><pedal type="sostenuto" line="yes" sign="yes" number="1"/></direction-type><staff>2</staff></direction>
    <direction><direction-type><words/></direction-type><sound damper-pedal="yes"/></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
    </measure>
    <measure number="b">
    <direction placement="above"><direction-type><octave-shift type="continue" number="02"/></direction-type><staff>1</staff></direction>
    <direction placement="above"><direction-type><dashes type="start" number="2" dash-length="10" space-length="4"/></direction-type><staff>1</staff></direction>
    <direction placement="below"><direction-type><pedal type="change" line="yes" number="1"/></direction-type><staff>2</staff></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
    </measure>
    <measure number="c">
    <direction placement="above"><direction-type><octave-shift type="stop" number="2"/></direction-type><staff>1</staff></direction>
    <direction placement="above"><direction-type><dashes type="stop" number="2"/></direction-type><staff>1</staff></direction>
    <direction placement="below"><direction-type><pedal type="stop" line="yes" number="1"/></direction-type><staff>2</staff></direction>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
    <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let q = ScoreTimebase.ticksPerQuarter
    for (score, count) in [(source, 1), (expanded, 2)] {
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: source, performedScore: score)
        let pairing = projection.directionLinePairing
        #expect(pairing.sourceSpans.count == 3)
        #expect(pairing.performedSpans.count == 3 * count)
        #expect(pairing.unresolvedSourceEndpoints.isEmpty)
        for occurrence in 0..<count {
            let local = pairing.performedSpans.filter {
                guard let first = $0.endpoints.first else { return false }
                return first.tick >= occurrence * 3*q && first.tick < (occurrence+1)*3*q
            }
            let octave = try #require(local.first { $0.endpoints.first?.family == .octaveShift })
            #expect(octave.endpoints.map(\.tick) == [0, q, 2*q].map { $0 + occurrence*3*q })
            let pedal = try #require(local.first { $0.endpoints.first?.family == .pedal })
            #expect(pedal.endpoints.map(\.displayStaff) == [2, 2, 2])
            let nativePedal = score.writtenDirections.filter {
                $0.content.line?.family == .pedal && $0.tick >= occurrence * 3*q && $0.tick < (occurrence+1)*3*q
            }
            #expect(nativePedal.map { $0.content.line?.style.style.sourceAttributes.sourceValue(for: "type") } == ["sostenuto", "change", "stop"])
            #expect(pedal.endpoints.map(\.pedalAction) == [.sostenuto, .change, .stop])
            #expect(pedal.endpoints.map(\.tick) == [0, q, 2*q].map { $0 + occurrence*3*q })
        }
    }
}

@Test
func writtenDirectionLinesAffectNativeLayoutIndependentlyOfPlayback() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <direction placement="above"><direction-type><dashes type="start" number="2" color="#FF0000"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>
    <direction placement="above"><direction-type><dashes type="stop" number="02"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>
    </measure></part></score-partwise>
    """
    let control = xml.replacingOccurrences(of: "<direction placement=\"above\"><direction-type><dashes type=\"start\" number=\"2\" color=\"#FF0000\"/></direction-type><staff>1</staff></direction>", with: "")
        .replacingOccurrences(of: "<direction placement=\"above\"><direction-type><dashes type=\"stop\" number=\"02\"/></direction-type><staff>1</staff></direction>", with: "")
    func layout(_ input: String) throws -> GrandStaffNotationLayout {
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(input.utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
        return GrandStaffNotationLayoutService().makeLayout(projection: projection,
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 200, scrollTick: 0)
    }
    let marked = try layout(xml)
    let plain = try layout(control)
    #expect(marked != plain)
    let plainPaths = [[1, 0, 1], [1, 0, 2]]
    let markedPaths = [[1, 0, 2], [1, 0, 4]]
    #expect(plain.items.compactMap { $0.sourceLocation?.elementPath } == plainPaths)
    #expect(marked.items.compactMap { $0.sourceLocation?.elementPath } == markedPaths)
    let expectedItems = try zip(plain.items, markedPaths).map { item, path in
        var expected = item
        expected.sourceLocation = .init(measure: try #require(item.sourceLocation).measure, elementPath: path)
        return expected
    }
    #expect(marked.items == expectedItems)
    #expect(marked.marks == plain.marks)
}
