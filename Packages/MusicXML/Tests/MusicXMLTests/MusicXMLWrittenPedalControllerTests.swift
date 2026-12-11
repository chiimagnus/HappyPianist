import Foundation
import MusicCore
import MusicXML
import Testing

@Test
func writtenPedalControllerIdentityIsIndependentOfLineStyle() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>4</divisions><time><beats>5</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <direction placement="below"><direction-type><pedal type="start" number="1" line="yes" sign="no"/></direction-type><staff>2</staff></direction>
        <direction placement="below"><direction-type><pedal type="sostenuto" number="02" line="yes" sign="yes"/></direction-type><staff>2</staff></direction>
        <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>2</staff></note>
        <direction placement="below"><direction-type><pedal type="change" number="2" line="yes"/></direction-type><staff>2</staff></direction>
        <direction placement="below"><direction-type><pedal type="continue" number="1" line="yes"/></direction-type><staff>2</staff></direction>
        <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>2</staff></note>
        <direction placement="below"><direction-type><pedal type="discontinue" number="2" line="yes"/></direction-type><staff>2</staff></direction>
        <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>2</staff></note>
        <direction placement="below"><direction-type><pedal type="resume" number="2" line="yes"/></direction-type><staff>2</staff></direction>
        <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>2</staff></note>
        <direction placement="below"><direction-type><pedal type="stop" number="2" line="yes"/></direction-type><staff>2</staff></direction>
        <direction placement="below"><direction-type><pedal type="stop" number="1" line="yes"/></direction-type><staff>2</staff></direction>
        <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>2</staff></note>
        <barline location="right"><repeat direction="backward"/></barline>
      </measure></part>
    </score-partwise>
    """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let q = ScoreTimebase.ticksPerQuarter
    let values = source.pedalEvents.filter { $0.value != nil }
    #expect(values.map(\.controller) == [.damper, .sostenuto, .sostenuto, .sostenuto, .sostenuto, .damper])
    #expect(values.map(\.tick) == [0, 0, q, q, 4*q, 4*q])
    #expect(values.compactMap(\.value?.midiValue) == [127, 127, 0, 127, 0, 0])
    #expect(source.pedalEvents.filter { $0.kind == .continue }.count == 1)
    #expect(source.writtenDirections.filter { $0.element.name == "pedal" }.count == 8)
    let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let expanded = performed.pedalEvents.filter { $0.value != nil }
    #expect(expanded.count == 2 * values.count)
    // Different controllers at one tick may be sorted by controller; the
    // ordered events and source identities of each controller must survive.
    for controller in [MusicXMLPedalController.damper, .sostenuto] {
        let expected = values.filter { $0.controller == controller }
        let actual = expanded.filter { $0.controller == controller }
        #expect(actual.map(\.tick) == expected.map(\.tick) + expected.map { $0.tick + 5*q })
        #expect(actual.map(\.kind) == expected.map(\.kind) + expected.map(\.kind))
        #expect(actual.compactMap(\.value?.midiValue) == expected.compactMap(\.value?.midiValue) + expected.compactMap(\.value?.midiValue))
        #expect(actual.map(\.sourceID) == expected.map(\.sourceID) + expected.map(\.sourceID))
        #expect(Set(actual.map(\.performedOccurrenceIndex)).count == 2)
    }
}
