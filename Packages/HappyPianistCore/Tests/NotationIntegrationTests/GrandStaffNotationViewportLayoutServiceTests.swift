import CoreGraphics
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func crossStaffChordAndBeamKeepSourceIdentityInsteadOfHandRouting() throws {
    let score = crossStaffNotationScore()
    let sourceIDs = try score.notes.map { MusicXMLCoreMapping.noteID(try #require($0.sourceID)) }
    let handAssignments = Dictionary(uniqueKeysWithValues: zip(sourceIDs, score.notes).map { sourceID, note in
        let hand: ScoreHand = note.staff == 1 ? .left : .right
        return (sourceID, ScoreHandAssignment(hand: hand, provenance: .teacher))
    })
    let base = makeTestScorePerformancePlan(from: score, handAssignments: handAssignments)
    let events = base.noteEvents.sorted { $0.sourceNoteID.sourceOrdinal < $1.sourceNoteID.sourceOrdinal }.map {
        notationTestEvent($0, midiNote: 60 + $0.sourceNoteID.sourceOrdinal)
    }
    let plan = notationTestPlan(base, events: events)
    #expect(score.notes.compactMap { $0.writtenPitch?.step } == ["G", "E", "F", "A"])
    #expect(plan.noteEvents.map(\.midiNote) == [60, 61, 62, 63])
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)

    #expect(projection.sourceNotes.map(\.staff) == [1, 2, 2, 1])
    #expect(projection.sourceNotes.map(\.voice) == [1, 1, 1, 1])
    #expect(projection.sourceNotes.map(\.chordID) == [sourceIDs[0], sourceIDs[0], sourceIDs[2], sourceIDs[2]])
    #expect(Set(projection.sourceNotes.flatMap(\.beams).map(\.groupID)).count == 1)

    let notation = GrandStaffNotationLayoutService().makeLayout(projection: projection)
    #expect(notation.chords.count == 2)
    #expect(notation.chords.allSatisfy { $0.itemIDs.count == 2 })
    #expect(notation.chords.allSatisfy { $0.stem.direction == .down })
    #expect(notation.beams.count == 1)
    #expect(notation.beams[0].chordIDs == notation.chords.map(\.id))
    #expect(Set(notation.items.map(\.staffNumber)) == [1, 2])
    #expect(Set(notation.items.map(\.hand)) == [.left, .right])

    let viewport = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: 800, height: 220),
        items: notation.items,
        chords: notation.chords,
        beams: notation.beams,
        context: nil
    )
    let upperStaffItem = try #require(notation.items.first { $0.staffNumber == 1 })
    let lowerStaffItem = try #require(notation.items.first { $0.staffNumber == 2 })
    #expect(viewport.yPosition(staffStep: upperStaffItem.staffStep, staffNumber: 1) !=
        viewport.yPosition(staffStep: upperStaffItem.staffStep, staffNumber: 2))
    #expect(viewport.yPosition(staffStep: lowerStaffItem.staffStep, staffNumber: 2) !=
        viewport.yPosition(staffStep: lowerStaffItem.staffStep, staffNumber: 1))
}

@Test
func repeatedPerformedOccurrencesMapToOneSourceAndClipByOccurrenceTick() throws {
    let score = repeatedNotationScore()
    let plan = makeTestScorePerformancePlan(from: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let repeatedEvent = try #require(plan.noteEvents.first { $0.performedNoteID.occurrenceIndex == 1 })

    #expect(projection.sourceNotes.count == 2)
    #expect(Set(projection.sourceNotes.map(\.id)) == Set(score.notes.compactMap(\.sourceID).map(MusicXMLCoreMapping.noteID)))
    #expect(projection.performedOccurrences.count == 4)
    #expect(Set(projection.performedOccurrences.map(\.id.occurrenceIndex)) == [0, 1])

    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        overlay: .init(
            activeEventIDs: [repeatedEvent.id],
            activeTickRange: 900 ..< 1440
        ),
        viewportWidthStaffSpaces: 12,
        scrollTick: 960
    )
    let note = try #require(layout.items.first)
    let rest = try #require(layout.rests.first)
    #expect(layout.items.count == 1)
    #expect(layout.rests.count == 1)
    #expect(note.occurrenceID.hasSuffix("@1"))
    #expect(rest.id.hasSuffix("@1"))
    #expect(note.isHighlighted)
    #expect(rest.isHighlighted == false)
}

@Test
func repeatedPerformedScoreKeepsEveryVisibleRestOccurrence() throws {
    let performedScore = repeatedNotationScore()
    let sourceScore = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: Array(performedScore.notes.prefix(2)))
    let projection = try ScoreNotationProjection(sourceScore: sourceScore)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: performedScore), sourceScore: sourceScore, performedScore: performedScore)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        viewportWidthStaffSpaces: 60,
        scrollTick: 480
    )

    #expect(projection.sourceNotes.count == 2)
    #expect(projection.performedOccurrences.filter { occurrence in
        projection.sourceNotes.first { $0.id == occurrence.sourceNoteID }?.isRest == true
    }.map(\.id.occurrenceIndex) == [0, 1])
    #expect(layout.rests.map(\.id).allSatisfy { $0.hasSuffix("@0") || $0.hasSuffix("@1") })
    #expect(layout.rests.count == 2)
}

private func crossStaffNotationScore() -> MusicXMLScore {
    let fixtures: [(tick: Int, staff: Int, isChord: Bool, beam: MusicXMLBeamValue, pitch: MusicXMLPitch)] = [
        (0, 1, false, .begin, .init(step: "G", octave: 4, alter: 0)),
        (0, 2, true, .begin, .init(step: "E", octave: 4, alter: 0)),
        (240, 2, false, .end, .init(step: "F", octave: 4, alter: 0)),
        (240, 1, true, .end, .init(step: "A", octave: 4, alter: 0)),
    ]
    return MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: fixtures.enumerated().map { ordinal, fixture in
        MusicXMLNoteEvent(
            sourceID: MusicXMLNoteID(
                partID: "P1",
                sourceMeasureIndex: 0,
                sourceMeasureNumberToken: "1",
                staff: fixture.staff,
                voice: 1,
                sourceOrdinal: ordinal
            ),
            partID: "P1",
            measureNumber: 1,
            tick: fixture.tick,
            durationTicks: 240,
            hasExplicitDuration: true,
            writtenPitch: fixture.pitch,
            writtenRhythm: .init(noteType: .eighth, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: false,
            isChord: fixture.isChord,
            stem: .down,
            beams: [.init(numberToken: "1", value: fixture.beam, repeaterToken: nil, fanToken: nil)],
            staff: fixture.staff,
            voice: 1
        )
    })
}

private func repeatedNotationScore() -> MusicXMLScore {
    let noteID = MusicXMLNoteID(
        partID: "P1",
        sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1",
        staff: 1,
        voice: 1,
        sourceOrdinal: 0
    )
    let restID = MusicXMLNoteID(
        partID: "P1",
        sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1",
        staff: 2,
        voice: 2,
        sourceOrdinal: 1
    )
    return MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: [0, 1].flatMap { occurrenceIndex in
        let tick = occurrenceIndex * 960
        return [
            MusicXMLNoteEvent(
                sourceID: noteID,
                performedOccurrenceIndex: occurrenceIndex,
                partID: "P1",
                measureNumber: 1,
                tick: tick,
                durationTicks: 480,
            hasExplicitDuration: true,
                writtenPitch: .init(step: "C", octave: 4, alter: 0),
                writtenRhythm: .init(noteType: .quarter, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
                isRest: false,
                isChord: false,
                staff: 1,
                voice: 1
            ),
            MusicXMLNoteEvent(
                sourceID: restID,
                performedOccurrenceIndex: occurrenceIndex,
                partID: "P1",
                measureNumber: 1,
                tick: tick,
                durationTicks: 480,
            hasExplicitDuration: true,
                writtenRhythm: .init(noteType: .quarter, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
                isRest: true,
                isChord: false,
                staff: 2,
                voice: 2
            ),
        ]
    })
}
