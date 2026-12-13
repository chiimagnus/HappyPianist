import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
@testable import MusicXML
@testable import ScorePreparation
@testable import HappyPianistAVP
import Testing

@Test
func heuristicRoutingAssignsClearSingleStaffRegistersWithoutChangingScore() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("SingleStaffHandRoutingClear.musicxml"))
    let originalStaffAndVoice = score.notes.map { ($0.staff, $0.voice) }

    let result = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score))
    let assignmentsByPitch = assignmentsByMIDINote(score: score, result: result)

    #expect(assignmentsByPitch[48]?.hand == .left)
    #expect(assignmentsByPitch[72]?.hand == .right)
    #expect(assignmentsByPitch[48]?.provenance == .heuristic)
    #expect(assignmentsByPitch[72]?.confidence != nil)
    #expect(score.notes.map { ($0.staff, $0.voice) }.elementsEqual(originalStaffAndVoice, by: ==))
}

@Test
func heuristicRoutingIsDeterministicForInterleavingFixture() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("SingleStaffHandRoutingInterleaving.musicxml"))

    let first = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score))
    let second = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score))
    let assignments = assignmentsByMIDINote(score: score, result: first)

    #expect(first == second)
    #expect(assignments[55]?.hand == .left)
    #expect(assignments[57]?.hand == .left)
    #expect(assignments[65]?.hand == .right)
    #expect(assignments[67]?.hand == .right)
}

@Test
func ambiguousSingleStaffMaterialRemainsUnknown() {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        note(sourceOrdinal: 0, pitch: .init(step: "B", octave: 3, alter: 0)),
        note(sourceOrdinal: 1, pitch: .init(step: "C", octave: 4, alter: 0)),
        note(sourceOrdinal: 2, pitch: .init(step: "C", octave: 4, alter: 1)),
        note(sourceOrdinal: 3, pitch: .init(step: "C", octave: 5, alter: 0)),
    ])

    let result = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score))
    let assignments = assignmentsByMIDINote(score: score, result: result)

    #expect(assignments[59]?.hand == .left)
    #expect(assignments[60]?.hand == .unknown)
    #expect(assignments[61]?.hand == .unknown)
    #expect(assignments[72]?.hand == .right)
}

@Test
func existingMultipleStavesAreNeverReinterpretedAsHands() {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
        note(sourceOrdinal: 0, pitch: .init(step: "C", octave: 3, alter: 0), staff: 2),
        note(sourceOrdinal: 1, pitch: .init(step: "C", octave: 5, alter: 0), staff: 1),
    ])

    let result = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score))

    #expect(result.isEmpty)
    #expect(score.notes.map(\.staff) == [2, 1])
}

private func assignmentsByMIDINote(
    score: MusicXMLScore,
    result: [ScoreSourceNoteID: ScoreHandAssignment]
) -> [Int: ScoreHandAssignment] {
    Dictionary(uniqueKeysWithValues: score.notes.compactMap { note in
        guard let midiNote = note.pianoMIDINote else { return nil }
        let assignment = note.sourceID.map(MusicXMLCoreMapping.noteID).flatMap { result[$0] } ?? .unknown
        return (midiNote, assignment)
    })
}

private func note(sourceOrdinal: Int, pitch: MusicXMLPitch, staff: Int = 1) -> MusicXMLNoteEvent {
    MusicXMLNoteEvent(
        sourceID: MusicXMLNoteID(
            partID: "P1",
            sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1",
            staff: staff,
            voice: 1,
            sourceOrdinal: sourceOrdinal
        ),
        partID: "P1",
        measureNumber: 1,
        tick: sourceOrdinal * 120,
        durationTicks: 120,
        writtenPitch: pitch,
        performance: .init(
            attack: .init(quantity: .init(units: 0, divisions: .init(unitsPerQuarter: ScoreTimebase.ticksPerQuarter)), ticks: 0),
            release: .init(quantity: .init(units: 0, divisions: .init(unitsPerQuarter: ScoreTimebase.ticksPerQuarter)), ticks: 0)
        ),
        isRest: false,
        isChord: false,
        isGrace: false,
        staff: staff,
        voice: 1,
        articulations: [],
        arpeggiates: [],
        fingerings: []
    )
}

@Test
func crossStaffGoldenFixtureKeepsStaffAndVoiceFactsWithoutInventingHands() throws {
    let fixture = try PianoPerformanceFixtureLoader().fixture(id: "cross-staff-hand-assignment")
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: fixture.url)
    let before = score.notes.map { ($0.sourceID, $0.staff, $0.voice, $0.pianoMIDINote) }

    let result = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score))

    #expect(result.isEmpty)
    #expect(score.notes.map { ($0.sourceID, $0.staff, $0.voice, $0.pianoMIDINote) }.elementsEqual(before, by: ==))
    #expect(score.notes.map(\.staff) == [1, 2, 1, 2])
    #expect(score.notes.map(\.voice) == [1, 2, 3, 4])
    #expect(score.notes.compactMap(\.sourceID).count == 4)
    #expect(Set(score.notes.compactMap(\.sourceID)).count == 4)
}
