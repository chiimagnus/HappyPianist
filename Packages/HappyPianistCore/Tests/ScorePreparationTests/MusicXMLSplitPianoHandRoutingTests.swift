@testable import ScorePreparation
import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
import Testing
@testable import MusicXML

@Suite struct MusicXMLSplitPianoHandRoutingTests {
    @Test(arguments: [true, false])
    func splitPianoUsesItsExistingPartRolesAcrossOverlappingRegisters(namedHands: Bool) throws {
        let raw = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: scoreData(namedHands: namedHands))
        let score = raw
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
        let instrument = try #require(instruments.first)
        #expect(instrument.memberPartIDs.count == 2)
        #expect(instrument.grandStaffPartAssignments.count == 2)
        let routing = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments))
        for note in score.notes where !note.isRest {
            let assignment = assignment(of: note, in: routing)
            #expect(assignment.hand == (note.partID == "upper" ? .right : .left))
            #expect(assignment.provenance == .heuristic)
        }
        #expect(score.notes.map(\.sourceID) == raw.notes.map(\.sourceID))
        #expect(score.notes.map(\.staff) == raw.notes.map(\.staff))
        #expect(score.notes.map(\.voice) == raw.notes.map(\.voice))
        #expect(score.notes.map(\.pianoMIDINote) == raw.notes.map(\.pianoMIDINote))
    }

    @Test func splitPianoHandRoutingDoesNotChangeWithLaterChromaticMaterial() throws {
        let full = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: scoreData())
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: full)
        var prefix = full
        prefix.notes = Array(full.notes.filter { $0.measureNumber == 1 })
        let early = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: prefix, instruments: instruments))
        let complete = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: full, instruments: instruments))
        for note in prefix.notes {
            #expect(assignment(of: note, in: early) == assignment(of: note, in: complete))
        }
    }

    @Test func restingUpperPartKeepsItsLogicalRoleBeforeTheFirstPitchedEntry() throws {
        let raw = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: scoreData(namedHands: false, upperRests: true))
        let score = raw
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
        let piano = try #require(instruments.first)
        #expect(piano.memberPartIDs.count == 2)
        #expect(piano.grandStaffPartAssignments.count == 2)
        let routing = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments))
        for note in score.notes where !note.isRest {
            #expect(note.partID == "lower")
            #expect(assignment(of: note, in: routing).hand == .left)
        }
        #expect(score.notes == raw.notes)
    }

    @Test func explicitFingeringHandIsNotOverruledByPartRole() throws {
        let raw = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: scoreData(manualHand: true))
        let score = raw
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
        let note = try #require(score.notes.first { !$0.fingerings.isEmpty })
        #expect(note.partID == "upper")
        #expect(note.fingerings.first?.hand == .left)
        let assignment = assignment(of: note, in: PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments)))
        #expect(assignment == ScoreHandAssignment(hand: .left, provenance: .score))
        #expect(note.fingerings == raw.notes.first { !$0.fingerings.isEmpty }?.fingerings)
    }

    @Test(arguments: [1, 2])
    func explicitHandIsPreservedOnEitherWrittenStaff(staff: Int) throws {
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(
            data: scoreData(manualHand: true, staff: staff)
        )
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
        let note = try #require(score.notes.first { !$0.fingerings.isEmpty })
        #expect(assignment(of: note, in: PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments)))
            == ScoreHandAssignment(hand: .left, provenance: .score))
        #expect(note.staff == staff)
    }

    @Test func conflictingExplicitHandsRemainUnresolved() throws {
        let xml = String(decoding: scoreData(manualHand: true), as: UTF8.self)
            .replacingOccurrences(of: "<fingering hand=\"left\">1</fingering>",
                                  with: "<fingering hand=\"left\">1</fingering><fingering hand=\"right\">2</fingering>")
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
        let note = try #require(score.notes.first { !$0.fingerings.isEmpty })
        #expect(note.fingerings.count == 2)
        #expect(assignment(of: note, in: PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments))) == .unknown)
    }

    @Test func existingMultiStaffSourceStillKeepsItsWrittenStaffFacts() throws {
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: scoreData(staff: 2))
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
        let ids = score.notes.map(\.sourceID)
        #expect(PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments)).isEmpty)
        #expect(score.notes[0].staff == 2)
        #expect(score.notes.map(\.sourceID) == ids)
    }

    private func assignment(of note: MusicXMLNoteEvent, in routing: [ScoreSourceNoteID: ScoreHandAssignment]) -> ScoreHandAssignment {
        guard let sourceID = note.sourceID.map(MusicXMLCoreMapping.noteID) else { return .unknown }
        return routing[sourceID] ?? .unknown
    }

    private func scoreData(namedHands: Bool = true, manualHand: Bool = false, staff: Int? = nil, upperRests: Bool = false) -> Data {
        func note(_ step: String, _ octave: Int, manual: Bool = false) -> String {
            let fingering = manual ? "<notations><technical><fingering hand=\"left\">1</fingering></technical></notations>" : ""
            let writtenStaff = staff.map { "<staff>\($0)</staff>" } ?? ""
            return "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>1</duration><type>quarter</type>\(writtenStaff)\(fingering)</note>"
        }
        let upperName = namedHands ? "Piano RH" : "Piano"
        let lowerName = namedHands ? "Piano LH" : "Piano"
        let rests = String(repeating: "<note><rest/><duration>1</duration><type>quarter</type></note>", count: 3)
        let upperFirst = upperRests ? rests : note("C", 4, manual: manualHand) + note("C", 5) + note("C", 3)
        let upperSecond = upperRests ? rests : note("D", 4) + note("E", 4) + note("F", 4)
        return Data("""
        <score-partwise version="4.0">
          <part-list>
            <score-part id="upper"><part-name>\(upperName)</part-name></score-part>
            <score-part id="lower"><part-name>\(lowerName)</part-name></score-part>
          </part-list>
          <part id="upper">
            <measure number="1"><attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
              \(upperFirst)
            </measure>
            <measure number="2">\(upperSecond)</measure>
          </part>
          <part id="lower">
            <measure number="1"><attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
              \(note("C", 3))\(note("C", 2))\(note("C", 6))
            </measure>
            <measure number="2">\(note("G", 4))\(note("A", 4))\(note("B", 4))</measure>
          </part>
        </score-partwise>
        """.utf8)
    }
}
