@testable import ScorePreparation
import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import HappyPianistAVP
import Testing

struct MusicXMLParserGraceDetailsTests {
    @Test
    func parserParsesGraceSlashAndStealTimeAttributes() throws {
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
                <grace slash="yes" steal-time-following="25"/>
                <pitch><step>C</step><octave>4</octave></pitch>
                <type>eighth</type>
              </note>
            </measure>
          </part>
        </score-partwise>
        """

        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        #expect(score.notes.count == 1)
        let note = try #require(score.notes.first)
        #expect(note.isGrace == true)
        #expect(note.graceSlash == true)
        #expect(note.pianoGraceStealPrevious == nil)
        #expect(note.pianoGraceStealFollowing == 0.25)
    }

    @Test
    func parserConvertsGraceMakeTimeFromDivisionsToTicks() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list>
            <score-part id="P1"><part-name>Piano</part-name></score-part>
          </part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>4</divisions></attributes>
              <note>
                <grace make-time="1.5"/>
                <pitch><step>D</step><octave>4</octave></pitch>
                <type>16th</type>
              </note>
            </measure>
          </part>
        </score-partwise>
        """

        let note = try #require(MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8)).notes.first)
        #expect(note.pianoGraceMakeTimeTicks == ScoreTimebase.ticksPerQuarter * 3 / 8)
    }

    @Test
    func scheduleStealsPreviousAndFollowingFromTheirOwnAnchors() throws {
        let notes = [
            makeNote(tick: 0, duration: 480, pitch: .init(step: "C", octave: 4, alter: 0)),
            makeNote(
                tick: 480,
                duration: 0,
                pitch: .init(step: "D", octave: 4, alter: 0),
                isGrace: true,
                stealPrevious: 0.25,
                stealFollowing: 0.125
            ),
            makeNote(tick: 480, duration: 480, pitch: .init(step: "E", octave: 4, alter: 0)),
        ]

        let schedule = try ScoreTimingScheduleBuilder().build(notes: notes)

        #expect(schedule[0].performedOffTick == 360)
        #expect(schedule[1].performedOnTick == 360)
        #expect(schedule[1].performedOffTick == 540)
        #expect(schedule[2].performedOnTick == 540)
        #expect(schedule[2].performedOffTick == 960)
        #expect(schedule[1].releasePolicy == .graceStealPreviousAndFollowing)
    }

    @Test
    func scheduleMakeTimeShiftsFollowingMeasuresWithoutStealing() throws {
        let notes = [
            makeNote(tick: 0, duration: 480, pitch: .init(step: "C", octave: 4, alter: 0), measure: 1),
            makeNote(tick: 480, duration: 0, pitch: .init(step: "D", octave: 4, alter: 0), measure: 2, isGrace: true, makeTime: 120),
            makeNote(tick: 480, duration: 480, pitch: .init(step: "E", octave: 4, alter: 0), measure: 2),
            makeNote(tick: 960, duration: 480, pitch: .init(step: "F", octave: 4, alter: 0), measure: 3),
        ]

        let schedule = try ScoreTimingScheduleBuilder().build(notes: notes)

        #expect(schedule[0].performedOnTick == 0)
        #expect(schedule[0].performedOffTick == 480)
        #expect(schedule[1].performedOnTick == 480)
        #expect(schedule[1].performedOffTick == 600)
        #expect(schedule[2].performedOnTick == 600)
        #expect(schedule[2].performedOffTick == 1080)
        #expect(schedule[3].performedOnTick == 1080)
        #expect(schedule[3].performedOffTick == 1560)
    }

    @Test
    func scheduleKeepsInvalidPreviousStealAsUnresolvedEvidence() throws {
        let notes = [
            makeNote(tick: 0, duration: 0, pitch: .init(step: "D", octave: 4, alter: 0), isGrace: true, stealPrevious: 0.25),
            makeNote(tick: 0, duration: 480, pitch: .init(step: "E", octave: 4, alter: 0)),
        ]

        let schedule = try ScoreTimingScheduleBuilder().build(notes: notes)

        #expect(schedule[0].performedOnTick == 0)
        #expect(schedule[0].performedOffTick == 0)
        #expect(schedule[0].provenance.contains(.approximation(reason: "grace-steal-previous-missing-anchor")))
        #expect(schedule[1].performedOnTick == 0)
    }

    @Test
    func schedulePartitionsConsecutiveGraceNotesAndRecordsSlashProvenance() throws {
        let notes = [
            makeNote(
                tick: 480,
                duration: 0,
                pitch: .init(step: "C", octave: 4, alter: 0),
                isGrace: true,
                graceSlash: true,
                stealFollowing: 0.25
            ),
            makeNote(tick: 480, duration: 0, pitch: .init(step: "D", octave: 4, alter: 0), isGrace: true),
            makeNote(tick: 480, duration: 480, pitch: .init(step: "E", octave: 4, alter: 0)),
        ]

        let schedule = try ScoreTimingScheduleBuilder().build(notes: notes)

        #expect(schedule[0].performedOnTick == 480)
        #expect(schedule[0].performedOffTick == 540)
        #expect(schedule[1].performedOnTick == 540)
        #expect(schedule[1].performedOffTick == 600)
        #expect(schedule[2].performedOnTick == 600)
        #expect(schedule[2].performedOffTick == 960)
        #expect(schedule[0].provenance.contains(.approximation(reason: "grace-slash-does-not-define-duration")))
    }

    @Test
    func scheduleRecordsDefaultGraceRuleWhenFollowingAnchorIsMissing() throws {
        let notes = [
            makeNote(tick: 480, duration: 0, pitch: .init(step: "C", octave: 4, alter: 0), isGrace: true, graceSlash: true),
        ]

        let entry = try ScoreTimingScheduleBuilder().build(notes: notes)[0]

        #expect(entry.performedOnTick == 480)
        #expect(entry.performedOffTick == 480)
        #expect(entry.provenance.contains(.approximation(reason: "grace-steal-following-missing-anchor")))
        #expect(entry.provenance.contains(.approximation(reason: "grace-default-steal-following-25-percent")))
        #expect(entry.provenance.contains(.approximation(reason: "grace-slash-does-not-define-duration")))
    }

    private func makeNote(
        tick: Int,
        duration: Int,
        pitch: MusicXMLPitch,
        measure: Int = 1,
        isGrace: Bool = false,
        graceSlash: Bool = false,
        stealPrevious: Double? = nil,
        stealFollowing: Double? = nil,
        makeTime: Int? = nil
    ) -> MusicXMLNoteEvent {
        MusicXMLNoteEvent(
            partID: "P1",
            measureNumber: measure,
            tick: tick,
            durationTicks: duration,
            writtenPitch: pitch,
            performance: .init(grace: isGrace ? .init(
                slash: graceSlash,
                stealTimePrevious: stealPrevious.map { .init(value: $0) },
                stealTimeFollowing: stealFollowing.map { .init(value: $0) },
                makeTime: makeTime.map { .init(quantity: .init(units: Double($0), divisions: .init(unitsPerQuarter: ScoreTimebase.ticksPerQuarter)), ticks: $0) }
            ) : nil),
            isRest: false,
            isChord: false,
            isGrace: isGrace,
            staff: 1,
            voice: 1
        )
    }
}
