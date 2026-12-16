@testable import ScorePreparation
import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import HappyPianistAVP
import Testing

struct MusicXMLParserFermataArpeggiateTests {
    @Test
    func parserParsesNoteFermataAndArpeggiate() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list>
            <score-part id="P1"><part-name>Piano</part-name></score-part>
          </part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions></attributes>
              <note>
                <pitch><step>C</step><octave>4</octave></pitch>
                <duration>1</duration><type>quarter</type>
                <staff>1</staff>
                <voice>1</voice>
                <notations>
                  <fermata/>
                  <arpeggiate number="1" direction="up"/>
                </notations>
              </note>
            </measure>
          </part>
        </score-partwise>
        """

        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.notes.count == 1)
        let note = try #require(score.notes.first)
        #expect(note.arpeggiates.count == 1)
        #expect(note.arpeggiates.first?.attributes == ["number": "1", "direction": "up"])
        #expect(note.arpeggiates.first?.sourceID?.sourceNoteID == note.sourceID)
        #expect(note.arpeggiates.first?.normalizedNumberToken == "1")
        #expect(note.arpeggiates.first?.direction == .up)

        #expect(score.fermataEvents.count == 1)
        let fermata = try #require(score.fermataEvents.first)
        #expect(fermata.tick == 0)
        #expect(fermata.source == .noteNotations)
        #expect(fermata.scope.partID == "P1")
        #expect(fermata.scope.staff == 1)
        #expect(fermata.scope.voice == 1)
    }

    @Test
    func parserParsesDirectionFermataWithStaffBackfill() throws {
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
                <direction-type><fermata/></direction-type>
                <staff>2</staff>
              </direction>
            </measure>
          </part>
        </score-partwise>
        """

        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.fermataEvents.count == 1)
        let fermata = try #require(score.fermataEvents.first)
        #expect(fermata.source == .directionType)
        #expect(fermata.scope.staff == 2)
    }

    @Test
    func timingScheduleMergesSameNumberAcrossLogicalPianoStaves() throws {
        let notes = [
            makeArpeggioNote(partID: "RH", staff: 1, pitch: .init(step: "C", octave: 4, alter: 0), number: "7", direction: "down"),
            makeArpeggioNote(partID: "LH", staff: 2, pitch: .init(step: "C", octave: 5, alter: 0), number: "7", direction: "down"),
        ]
        let instrument = MusicXMLLogicalInstrument(
            id: "piano:LH+RH",
            memberPartIDs: ["LH", "RH"],
            classification: .piano,
            evidence: []
        )

        let schedule = try ScoreTimingScheduleBuilder().build(
            notes: notes,
            logicalInstruments: [instrument],
            arpeggiateEnabled: true
        )

        #expect(schedule[1].performedOnTick == 0)
        #expect(schedule[0].performedOnTick == ScoreTimebase.ticksPerQuarter / 16)
        #expect(schedule[0].provenance.contains(.arpeggio(numberToken: "7", direction: .down)))
    }

    @Test
    func timingScheduleKeepsDifferentNumbersAndUnmarkedNeighborsSeparate() throws {
        let notes = [
            makeArpeggioNote(partID: "P1", staff: 1, pitch: .init(step: "C", octave: 4, alter: 0), number: "1", direction: "up"),
            makeArpeggioNote(partID: "P1", staff: 1, pitch: .init(step: "G", octave: 4, alter: 0), number: "1", direction: "up"),
            makeArpeggioNote(partID: "P1", staff: 1, pitch: .init(step: "C", octave: 5, alter: 0), number: "2", direction: "up"),
            MusicXMLNoteEvent(
                partID: "P1",
                measureNumber: 1,
                tick: 0,
                durationTicks: ScoreTimebase.ticksPerQuarter,
                writtenPitch: .init(step: "E", octave: 4, alter: 0),
                isRest: false,
                isChord: true,
                staff: 1,
                voice: 1
            ),
        ]

        let schedule = try ScoreTimingScheduleBuilder().build(notes: notes, arpeggiateEnabled: true)

        #expect(schedule[0].performedOnTick == 0)
        #expect(schedule[1].performedOnTick == ScoreTimebase.ticksPerQuarter / 16)
        #expect(schedule[2].performedOnTick == 0)
        #expect(schedule[3].performedOnTick == 0)
    }

    private func makeArpeggioNote(
        partID: String,
        staff: Int,
        pitch: MusicXMLPitch,
        number: String,
        direction: String
    ) -> MusicXMLNoteEvent {
        MusicXMLNoteEvent(
            partID: partID,
            measureNumber: 1,
            tick: 0,
            durationTicks: ScoreTimebase.ticksPerQuarter,
            writtenPitch: pitch,
            isRest: false,
            isChord: MusicXMLPianoValues.midiNote(pitch) != 60,
            staff: staff,
            voice: 1,
            arpeggiates: [MusicXMLArpeggiate(attributes: ["number": number, "direction": direction])]
        )
    }
}

@Test
func directionOffsetMovesDirectionFermata() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>2</divisions></attributes>
      <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type></note>
      <direction><direction-type><fermata/></direction-type><offset sound="yes">-1</offset></direction>
    </measure></part></score-partwise>
    """
    #expect(try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8)).fermataEvents.first?.tick == ScoreTimebase.ticksPerQuarter / 2)
}
