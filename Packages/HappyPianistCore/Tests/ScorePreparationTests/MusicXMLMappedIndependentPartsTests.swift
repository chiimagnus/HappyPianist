import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing

@Test(arguments: [false, true])
func mappedPianoPitchesRetainIndependentInstrumentParts(timewise: Bool) throws {
    let flute = """
    <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>G</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><voice>1</voice><staff>1</staff></note>
    """
    let cello = """
    <attributes><divisions>1</divisions><clef><sign>F</sign><line>4</line></clef></attributes>
    <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><voice>2</voice><staff>1</staff></note>
    """
    let header = """
    <part-list>
      <score-part id="FL"><part-name>Flute</part-name></score-part>
      <score-part id="VC"><part-name>Cello</part-name></score-part>
    </part-list>
    """
    let document = timewise
        ? "<score-timewise version=\"4.0\">\(header)<measure number=\"1\"><part id=\"FL\">\(flute)</part><part id=\"VC\">\(cello)</part></measure></score-timewise>"
        : "<score-partwise version=\"4.0\">\(header)<part id=\"FL\"><measure number=\"1\">\(flute)</measure></part><part id=\"VC\"><measure number=\"1\">\(cello)</measure></part></score-partwise>"
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(document.utf8))

    #expect(score.partMetadata.map(\.partID) == ["FL", "VC"])
    #expect(score.partMetadata.compactMap(\.name) == ["Flute", "Cello"])
    #expect(score.notes.map(\.partID) == ["FL", "VC"])
    #expect(score.notes.compactMap(\.pianoMIDINote) == [79, 48])
    #expect(score.notes.compactMap(\.voice) == [1, 2])
    #expect(score.notes.compactMap(\.staff) == [1, 1])
    #expect(Set(score.notes.compactMap(\.sourceID)).count == 2)
    #expect(score.notes.allSatisfy { $0.durationTicks == ScoreTimebase.ticksPerQuarter })
    let filtered = score.filtering(toPartIDs: ["VC"])
    #expect(filtered.notes == Array(score.notes.suffix(1)))
    #expect(filtered.partMetadata.map(\.partID) == ["VC"])
    #expect(score.notes.count == 2)
}
