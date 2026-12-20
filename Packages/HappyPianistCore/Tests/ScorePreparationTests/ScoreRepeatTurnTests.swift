import Foundation
import MusicCore
import MusicXML
import ScorePerformance
import ScorePreparation
import Testing

struct ScoreRepeatTurnTests {
    @Test func onlyTheSelectedBackwardRepeatYieldsAReleaseWithOptionalSustain() async throws {
        let input = try await prepare()
        let choices: [ScoreSourceNoteID: ScoreHandAssignment] = [:]
        let original = try input.preparePerformance(handAssignments: choices).performancePlan
        let visits = original.noteEvents.filter { $0.midiNote == 67 }
        let leaving = try #require(visits.first)
        let ordinary = try #require(visits.last)
        #expect(leaving.id != ordinary.id)
        let dry = try input.preparePerformance(handAssignments: choices, repeatTurn:
            .init(releasingOccurrenceID: leaving.id.description, usesSustain: false)).performancePlan
        let wet = try input.preparePerformance(handAssignments: choices, repeatTurn:
            .init(releasingOccurrenceID: leaving.id.description, usesSustain: true)).performancePlan
        let before = try #require(original.physicalKeyPlan?.strokes)
        let pressed = try #require(dry.physicalKeyPlan?.strokes)
        let changes = zip(before, pressed).filter { $0 != $1 }
        #expect(changes.map { $0.0.id } == [leaving.id])
        let changed = try #require(changes.first?.1)
        #expect(changed.physicalReleaseTick == leaving.performedOffTick - 960)
        #expect(changed.onTick == leaving.performedOnTick)
        #expect(changed.owners.map(\.endTick) == [changed.physicalReleaseTick])
        let untouched = original.noteEvents.filter { $0.id != leaving.id }
        #expect(untouched == dry.noteEvents.filter { $0.id != leaving.id })
        let releaseNote = try #require(dry.noteEvents.first { $0.id == leaving.id })
        #expect(releaseNote.writtenOffTick == leaving.writtenOffTick)
        #expect(releaseNote.performedOnTick == leaving.performedOnTick)
        #expect(releaseNote.fingerings == leaving.fingerings)
        #expect(wet.physicalKeyPlan == dry.physicalKeyPlan)
        #expect(wet.noteEvents == dry.noteEvents)
        #expect(dry.controllerEvents == original.controllerEvents)
        #expect(wet.controllerEvents.map(\.tick) == [changed.physicalReleaseTick - 480, leaving.performedOffTick - 120])
        #expect(wet.controllerEvents.map(\.value) == [127, 0])
        #expect(try input.preparePerformance(handAssignments: choices).performancePlan == original)
        #expect(throws: ScorePreparationError.self) {
            try input.preparePerformance(handAssignments: choices, repeatTurn:
                .init(releasingOccurrenceID: ordinary.id.description, usesSustain: true))
        }

        let incoming = try #require(original.noteEvents.first {
            $0.midiNote == 77 && $0.performedOnTick == leaving.performedOffTick
        })
        let otherHand = ScoreHandAssignment(hand: .left, provenance: .score)
        #expect(throws: ScorePreparationError.self) {
            try input.preparePerformance(handAssignments: [incoming.sourceNoteID: otherHand], repeatTurn:
                .init(releasingOccurrenceID: leaving.id.description, usesSustain: false))
        }

        let timelineTempo = ScoreTempoMap(performanceEvents: wet.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: wet, tempoMap: timelineTempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: timelineTempo.timeSeconds(atTick:), startTick: 0)
        let events = schedule.channelEvents(tickToSeconds: timelineTempo.timeSeconds(atTick:))
        let off = try #require(events.first {
            $0.timeSeconds == timelineTempo.timeSeconds(atTick: changed.physicalReleaseTick) && $0.kind == .noteOff(midi: 67)
        })
        #expect(events.contains { $0.kind == .controlChange(controller: 64, value: 127) && $0.timeSeconds < off.timeSeconds })
        #expect(events.contains { $0.kind == .controlChange(controller: 64, value: 0) && $0.timeSeconds > off.timeSeconds })
    }

    @Test func noSpaceAndUnintendedBassCatchAreRejected() async throws {
        let fast = try await prepare(tempo: 240)
        let bass = try await prepare(shortBass: true)
        for input in [fast, bass] {
            let facts = try input.preparePerformance(handAssignments: [:])
            let note = try #require(facts.performancePlan.noteEvents.first { $0.midiNote == 67 })
            #expect(throws: ScorePreparationError.self) {
                try input.preparePerformance(handAssignments: [:], repeatTurn:
                    .init(releasingOccurrenceID: note.id.description, usesSustain: true))
            }
        }
        let bassFacts = try bass.preparePerformance(handAssignments: [:])
        let bassNote = try #require(bassFacts.performancePlan.noteEvents.first { $0.midiNote == 67 })
        _ = try bass.preparePerformance(handAssignments: [:], repeatTurn:
            .init(releasingOccurrenceID: bassNote.id.description, usesSustain: false))
    }

    @Test func aReturnInstructionIsNotABackwardRepeatAndSubthresholdPedalIsRestored() async throws {
        let returnOnly = try await prepare(returnOnly: true)
        let facts = try returnOnly.preparePerformance(handAssignments: [:])
        let visits = facts.performancePlan.noteEvents.filter { $0.midiNote == 67 }
        #expect(visits.count >= 2)
        let first = try #require(visits.first)
        #expect(throws: ScorePreparationError.self) {
            try returnOnly.preparePerformance(handAssignments: [:], repeatTurn:
                .init(releasingOccurrenceID: first.id.description, usesSustain: false))
        }

        let partial = try await prepare(partialDamper: true)
        let base = try partial.preparePerformance(handAssignments: [:]).performancePlan
        let release = try #require(base.noteEvents.first { $0.midiNote == 67 })
        let edited = try partial.preparePerformance(handAssignments: [:], repeatTurn:
            .init(releasingOccurrenceID: release.id.description, usesSustain: true)).performancePlan
        let writtenState = try #require(base.controllerEvents.first { $0.controllerNumber == 64 })
        #expect(writtenState.value != 0)
        #expect(!PianoPedalSwitch.isDown(writtenState.value))
        let inserted = edited.controllerEvents.filter { !base.controllerEvents.contains($0) }
        #expect(inserted.map(\.value) == [127, writtenState.value])
    }

    private func prepare(tempo: Int = 112, shortBass: Bool = false, returnOnly: Bool = false,
                         partialDamper: Bool = false) async throws -> ScorePreparationInput {
        let bassDuration = shortBass ? 3 : 4
        let bassType = shortBass ? "<type>eighth</type><dot/>" : "<type>quarter</type>"
        let rest = shortBass ? "<note><rest/><duration>1</duration><voice>2</voice><type>16th</type><staff>2</staff></note>" : ""
        let boundary = returnOnly ? #"<direction><sound dacapo="yes"/></direction>"# :
            #"<barline location="right"><repeat direction="backward"/></barline>"#
        let openingRepeat = returnOnly ? "" : #"<barline location="left"><repeat direction="forward"/></barline>"#
        let damper = partialDamper ? #" damper-pedal="25""# : ""
        let xml = """
        <?xml version="1.0"?>
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">
          <measure number="1">
            <attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
              <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            \(openingRepeat)
            <direction><sound tempo="\(tempo)"\(damper)/></direction>
            <note><pitch><step>F</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff>
              <notations><technical><fingering>3</fingering></technical></notations></note>
            <backup><duration>4</duration></backup>
            <note><pitch><step>F</step><octave>3</octave></pitch><duration>4</duration><voice>2</voice><staff>2</staff></note>
          </measure>
          <measure number="2">
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
            <backup><duration>4</duration></backup>
            <note><pitch><step>C</step><octave>3</octave></pitch><duration>\(bassDuration)</duration><voice>2</voice>\(bassType)<staff>2</staff></note>
            \(rest)
            \(boundary)
          </measure>
          <measure number="3">
            <note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
          </measure>
        </part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        return try await ScorePreparationService().preparePerformanceSource(songID: UUID(), parsedScore: score,
            options: .r1ReferencePlayback)
    }
}
