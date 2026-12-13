import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing

@Test
func mappedDalSegnoDoesNotPairAnAbandonedStartWithAnUnrelatedRevisitedStop() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">
    <measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <direction><direction-type><wedge type="crescendo" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
    <measure number="2"><direction><direction-type><segno/></direction-type><sound segno="S1"/></direction>
    <direction><direction-type><wedge type="stop" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
    <measure number="3"><direction><direction-type><wedge type="diminuendo" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <direction><direction-type><words>D.S.</words></direction-type><sound dalsegno="S1"/></direction></measure>
    <measure number="4"><direction><direction-type><wedge type="stop" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
    </part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(MusicXMLWedgePairing(events: source.wedgeEvents).spans.count == 2)
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.approximationReason == nil)
    let score = expansion.score
    #expect(score.notes.compactMap(\.pianoMIDINote) == [60, 62, 64, 62, 64, 65])
    try #require(score.wedgeEvents.count == 6)
    let pairing = MusicXMLWedgePairing(events: score.wedgeEvents)
    try #require(pairing.spans.count == 2)
    let q = ScoreTimebase.ticksPerQuarter
    #expect(pairing.spans.map { score.wedgeEvents[$0.startIndex].tick } == [0, 4*q])
    #expect(pairing.spans.map { score.wedgeEvents[$0.stopIndex].tick } == [q, 5*q])
    #expect(pairing.issues.map(\.reason.rawValue).sorted() == [
        "wedge-start-without-stop", "wedge-stop-without-start"
    ])
    #expect(pairing.issues.map { score.wedgeEvents[$0.index].performedOccurrenceIndex }.sorted() == [2, 3])
}
