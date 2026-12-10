import MusicCore
import Testing

private func beamSourceID(measure: Int, ordinal: Int, staff: Int = 1) -> ScoreSourceNoteID {
    .init(partID: "P1", sourceMeasureIndex: measure, sourceMeasureNumberToken: String(measure + 1),
        staff: staff, voice: 1, sourceOrdinal: ordinal)
}

@Test
func beamOccurrenceAssociationsFollowActualSourceRuns() throws {
    let ids = [beamSourceID(measure: 0, ordinal: 0), beamSourceID(measure: 0, ordinal: 1),
        beamSourceID(measure: 1, ordinal: 0), beamSourceID(measure: 1, ordinal: 1)]
    let group = ScoreNotationProjection.BeamGroupID(partID: "P1", voice: 1,
        numberToken: "1", startSourceNoteID: ids[0])
    let notes = ids.enumerated().map { index, id in
        ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: index * 960,
            writtenDurationTicks: 960, writtenPitch: .init(step: "C", octave: 4),
            writtenRhythm: .init(noteType: .sixteenth), beams: [
                .init(groupID: group, sourceOrdinal: 0, numberToken: "1",
                    value: index == 0 ? .begin : index == 3 ? .end : .continue,
                    repeaterToken: nil, fanToken: nil)
            ])
    }
    let cases: [(sources: [Int], visits: [Int], ticks: [Int], runs: [Int])] = [
        ([0, 1, 2, 3], [0, 0, 1, 1], [0, 960, 1920, 2880], [0, 0, 0, 0]),
        ([0, 1, 2, 3, 0, 1, 2, 3], [0, 0, 1, 1, 2, 2, 3, 3],
            [0, 960, 1920, 2880, 3840, 4800, 5760, 6720], [0, 0, 0, 0, 1, 1, 1, 1]),
        ([0, 1, 0, 1, 2, 3], [0, 0, 1, 1, 2, 2],
            [0, 960, 1920, 2880, 3840, 4800], [0, 0, 1, 1, 1, 1]),
        ([0, 1, 3], [0, 0, 1], [0, 960, 1920], [0, 0, 1]),
        ([0, 1, 2, 3], [0, 0, 3, 3], [0, 960, 7680, 8640], [0, 0, 1, 1]),
        ([2, 3, 0, 1], [0, 0, 1, 1], [0, 960, 1920, 2880], [0, 0, 1, 1])
    ]
    for scenario in cases {
        let occurrences = scenario.sources.enumerated().map { index, source in
            ScoreNotationProjection.PerformedOccurrence(
                id: .init(sourceID: ids[source], occurrenceIndex: scenario.visits[index]),
                sourceNoteID: ids[source], performanceEventIDs: [],
                writtenOnTick: scenario.ticks[index], handAssignment: .unknown)
        }
        let projection = ScoreNotationProjection(sourceNotes: Array(notes.reversed()),
            performedOccurrences: Array(occurrences.reversed()))
        let associations = try occurrences.map { try #require(projection.beamOccurrences[$0.id, group]) }
        for (i, lhs) in associations.enumerated() {
            for (j, rhs) in associations.enumerated() {
                #expect((lhs == rhs) == (scenario.runs[i] == scenario.runs[j]))
                #expect((lhs.description == rhs.description) == (scenario.runs[i] == scenario.runs[j]))
            }
        }
    }
    let staticScore = ScoreNotationProjection(sourceNotes: notes)
    let staticAssociations = try staticScore.performedOccurrences.map {
        try #require(staticScore.beamOccurrences[$0.id, group])
    }
    #expect(Set(staticAssociations).count == 1)
}

@Test
func simultaneousChordMembersShareOneBeamOccurrence() throws {
    let root = beamSourceID(measure: 0, ordinal: 0)
    let member = beamSourceID(measure: 0, ordinal: 1, staff: 2)
    let next = beamSourceID(measure: 0, ordinal: 2)
    let group = ScoreNotationProjection.BeamGroupID(partID: "P1", voice: 1,
        numberToken: "1", startSourceNoteID: root)
    let notes = [(root, root, 0, ScoreBeamValue.begin), (member, root, 0, .begin), (next, next, 960, .end)].map { entry in
        ScoreNotationProjection.SourceNote(id: entry.0, chordID: entry.1, writtenOnTick: entry.2,
            writtenDurationTicks: 960, writtenPitch: .init(step: "C", octave: 4),
            writtenRhythm: .init(noteType: .sixteenth), beams: [
                .init(groupID: group, sourceOrdinal: 0, numberToken: "1",
                    value: entry.3, repeaterToken: nil, fanToken: nil)
            ])
    }
    let projection = ScoreNotationProjection(sourceNotes: notes)
    let first = try #require(projection.beamOccurrences[.init(sourceID: root, occurrenceIndex: 0), group])
    let last = try #require(projection.beamOccurrences[.init(sourceID: next, occurrenceIndex: 0), group])
    #expect(first == last)
}
