import Foundation
import MusicCore
@testable import ScorePreparation
@testable import MusicXML
@testable import HappyPianistAVP
import Testing

struct MusicXMLParserDynamicsTests {
    @Test
    func parserParsesDirectionTypeDynamicsMarkIntoDynamicEvents() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list>
            <score-part id="P1"><part-name>Piano</part-name></score-part>
          </part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions></attributes>
              <direction>
                <direction-type>
                  <dynamics><mf/></dynamics>
                </direction-type>
              </direction>
              <note>
                <pitch><step>C</step><octave>4</octave></pitch>
                <duration>1</duration>
                <type>quarter</type>
              </note>
            </measure>
          </part>
        </score-partwise>
        """

        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.dynamicEvents.count == 1)
        let event = try #require(score.dynamicEvents.first)
        #expect(event.tick == 0)
        #expect(event.pianoVelocity == 75)
        #expect(event.scope.partID == "P1")
        #expect(event.scope.staff == nil)
        #expect(event.source == .directionDynamics)
    }

    @Test
    func parserParsesSoundDynamicsAttributeIntoDynamicEventsWithDirectionStaff() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list>
            <score-part id="P1"><part-name>Piano</part-name></score-part>
          </part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions></attributes>
              <direction>
                <sound dynamics="64"/>
                <staff>2</staff>
              </direction>
            </measure>
          </part>
        </score-partwise>
        """

        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.dynamicEvents.count == 1)
        let event = try #require(score.dynamicEvents.first)
        #expect(event.tick == 0)
        #expect(event.pianoVelocity == 58)
        #expect(event.scope.partID == "P1")
        #expect(event.scope.staff == 2)
        #expect(event.source == .soundDynamicsAttribute)
    }

    @Test
    func parserParsesNoteDynamicsOverrideIntoNoteEvent() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list>
            <score-part id="P1"><part-name>Piano</part-name></score-part>
          </part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions></attributes>
              <note dynamics="100">
                <pitch><step>C</step><octave>4</octave></pitch>
                <duration>1</duration>
                <type>quarter</type>
              </note>
            </measure>
          </part>
        </score-partwise>
        """

        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.notes.count == 1)
        #expect(score.notes.first?.pianoDynamicsVelocity == 90)
    }
}

@Test
func parserUsesMusicXMLDynamicsPercentageForDecimalAndBoundaryValues() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <direction><sound dynamics="72.5"/></direction>
        <note dynamics="200"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <note dynamics="-10"><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <note dynamics="invalid"><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
      </measure></part>
    </score-partwise>
    """

    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))

    #expect(score.dynamicEvents.first?.pianoVelocity == 65)
    #expect(score.notes.map(\.pianoDynamicsVelocity) == [127, 0, nil])
}

@Test
func directionOffsetMovesDynamicsAndSoundDynamicsExactlyOnce() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>2</divisions></attributes>
      <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type></note>
      <direction><direction-type><dynamics><mf/></dynamics></direction-type><sound dynamics="100"/><offset sound="yes">-1</offset></direction>
    </measure></part></score-partwise>
    """
    let events = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8)).dynamicEvents
    #expect(events.map(\.tick) == [ScoreTimebase.ticksPerQuarter / 2, ScoreTimebase.ticksPerQuarter / 2])
}
