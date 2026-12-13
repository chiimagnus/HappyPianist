import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
import Testing

@Test
func phraseAnnotationsKeepFirstEventAndExactDeclarationOrder() {
    for fixture in phraseFixtures() {
        let plan = phrasePlan(fixture)
        #expect(plan.annotations.filter { $0.kind == .phrase } == fixture.expected, "\(fixture.name)")
        #expect(plan.noteEvents.map(\.contributingPerformedNoteIDs)
            == fixture.eventContributions.map { $0.map(MusicXMLCoreMapping.noteOccurrence) },
            "\(fixture.name)")
    }
}

private struct PhraseFixture {
    let name: String
    let notes: [MusicXMLNoteEvent]
    let timing: ScoreTimingSchedule
    let eventContributions: [[MusicXMLNoteOccurrenceID]]
    let expected: [ScorePerformanceAnnotation]
}

private func phraseFixtures() -> [PhraseFixture] {
    let a = phraseSourceID(0)
    let d = phraseSourceID(3)
    let aVisit = MusicXMLNoteOccurrenceID(sourceID: a, occurrenceIndex: 2)
    let dVisit = MusicXMLNoteOccurrenceID(sourceID: d, occurrenceIndex: 3)
    let a0 = MusicXMLNotationID(sourceNoteID: a, sourceOrdinal: 0)
    let a1 = MusicXMLNotationID(sourceNoteID: a, sourceOrdinal: 1)
    let a2 = MusicXMLNotationID(sourceNoteID: a, sourceOrdinal: 2)
    let d0 = MusicXMLNotationID(sourceNoteID: d, sourceOrdinal: 0)
    let reference = MusicXMLEditorial(level: .init(text: "reference", reference: true))
    let declarations: [MusicXMLPerformanceNotation] = [
        .init(sourceID: a0, kind: .breathMark, text: "first"),
        .init(kind: .trillMark, text: "not a phrase"),
        .init(sourceID: a1, kind: .breathMark, text: nil, isPrintObjectVisible: false),
        .init(sourceID: a2, kind: .breathMark, text: "reference", editorial: reference),
        .init(sourceID: a0, kind: .breathMark, text: "first"),
    ]
    let hidden = phraseNote(a, occurrence: 2, declarations: declarations,
        appearance: .init(notationEditorial: [2: reference]), visible: false)
    let contribution = phraseNote(d, occurrence: 3,
        declarations: [.init(sourceID: d0, kind: .breathMark, text: "contribution")])
    let aExpected = [
        phraseAnnotation(a0, occurrence: 2, text: "first", tick: 70),
        phraseAnnotation(a0, occurrence: 2, text: "first", tick: 70),
        phraseAnnotation(a1, occurrence: 2, text: nil, tick: 70),
    ]
    let dExpected = phraseAnnotation(d0, occurrence: 3, text: "contribution", tick: 41)
    return [
        .init(name: "no-breath", notes: [
            phraseNote(a, occurrence: 2, declarations: [.init(kind: .trillMark)]),
            phraseNote(d, occurrence: 3, declarations: []),
        ], timing: .init(entries: [
            phraseTiming(0, writtenOn: 0, writtenOff: 20, on: 0, off: 70),
            phraseTiming(1, writtenOn: 20, writtenOff: 40, on: 1, off: 99),
        ]), eventContributions: [[aVisit], [dVisit]], expected: []),
        .init(name: "hidden-declarations-reference-and-first-match", notes: [hidden],
            timing: .init(entries: [], generatedNotes: [
                phraseGenerated([0, 0], on: 0, off: 70),
                phraseGenerated([0], on: 1, off: 3),
            ]), eventContributions: [[aVisit, aVisit], [aVisit]], expected: aExpected),
        .init(name: "nil-source-and-missing-occurrence", notes: [
            phraseNote(nil, occurrence: 2, declarations: [.init(kind: .breathMark, text: "nil identity")]),
            phraseNote(a, occurrence: 9, declarations: declarations),
            phraseNote(a, occurrence: 2, declarations: []),
        ], timing: .init(entries: [phraseTiming(2, writtenOn: 0, writtenOff: 20, on: 0, off: 70)]),
            eventContributions: [[aVisit]], expected: []),
        .init(name: "tie-contribution", notes: [
            phraseNote(a, occurrence: 2, declarations: [], duration: 20,
                ties: [.init(sourceElement: .sound, role: .start)]),
            phraseNote(d, occurrence: 3,
                declarations: [.init(sourceID: d0, kind: .breathMark, text: "contribution")],
                tick: 20, duration: 20, ties: [.init(sourceElement: .sound, role: .stop)]),
        ], timing: .init(entries: [
            phraseTiming(0, writtenOn: 0, writtenOff: 20, on: 0, off: 20),
            phraseTiming(1, writtenOn: 20, writtenOff: 40, on: 20, off: 41),
        ], generatedNotes: [phraseGenerated([1], on: 50, off: 99)]),
            eventContributions: [[aVisit, dVisit], [dVisit]], expected: [dExpected]),
        .init(name: "duplicate-contribution-first-match", notes: [contribution],
            timing: .init(entries: [], generatedNotes: [
                phraseGenerated([0, 0], on: 0, off: 41),
                phraseGenerated([0], on: 1, off: 99),
            ]), eventContributions: [[dVisit, dVisit], [dVisit]], expected: [dExpected]),
        .init(name: "repeated-notes-and-declaration-order", notes: [contribution, hidden, contribution],
            timing: .init(entries: [], generatedNotes: [
                phraseGenerated([1, 1], on: 0, off: 70),
                phraseGenerated([1, 0, 0], on: 1, off: 41),
                phraseGenerated([0, 2], on: 2, off: 99),
            ]), eventContributions: [[aVisit, aVisit], [aVisit, dVisit, dVisit], [dVisit, dVisit]],
            expected: [dExpected, dExpected] + aExpected),
        .init(name: "whole-note-reference", notes: [
            phraseNote(a, occurrence: 2, declarations: declarations, appearance: .init(editorial: reference)),
        ], timing: .init(entries: [], generatedNotes: [phraseGenerated([0], on: 0, off: 70)]),
            eventContributions: [[aVisit]], expected: []),
        .init(name: "no-events", notes: [hidden, contribution], timing: .init(entries: []),
            eventContributions: [], expected: []),
    ]
}

private func phrasePlan(_ fixture: PhraseFixture) -> ScorePerformancePlan {
    let instrument = MusicXMLLogicalInstrument(id: "phrase-piano", memberPartIDs: ["P1"],
        classification: .piano, evidence: [])
    return ScorePerformancePlanBuilder().build(
        sourceIdentity: .init(songID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            scoreRevision: "phrase-matrix", logicalInstrumentID: instrument.id),
        order: .init(requested: .written, applied: .written), logicalInstrument: instrument,
        notes: fixture.notes, timingSchedule: fixture.timing,
        velocityResolver: .init(dynamicEvents: []), expressivity: .init(), handAssignments: [:])
}

private func phraseSourceID(_ ordinal: Int) -> MusicXMLNoteID {
    .init(partID: "P1", sourceMeasureIndex: 1, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: ordinal)
}

private func phraseNote(_ id: MusicXMLNoteID?, occurrence: Int,
                        declarations: [MusicXMLPerformanceNotation],
                        appearance: MusicXMLNoteAppearance = .init(), visible: Bool = true,
                        tick: Int = 0, duration: Int = 3840, ties: [MusicXMLTie] = []) -> MusicXMLNoteEvent {
    .init(sourceID: id, performedOccurrenceIndex: occurrence, partID: "P1", measureNumber: 1,
        tick: tick, durationTicks: duration, writtenPitch: .init(step: "C", octave: 4, alter: 0),
        appearance: appearance, isRest: false, isPrintObjectVisible: visible, isChord: false,
        ties: ties, staff: 1, voice: 1, performanceNotations: declarations)
}

private func phraseTiming(_ noteIndex: Int, writtenOn: Int, writtenOff: Int,
                          on: Int, off: Int) -> ScoreTimingEntry {
    .init(noteIndex: noteIndex, sourceNoteID: nil, performedNoteID: nil,
        writtenOnTick: writtenOn, writtenOffTick: writtenOff,
        performedOnTick: on, performedOffTick: off,
        onsetOffsetTicks: on - writtenOn, releaseOffsetTicks: off - writtenOff,
        releasePolicy: .writtenDuration, provenance: [.score])
}

private func phraseGenerated(_ indices: [Int], on: Int, off: Int) -> ScoreGeneratedNoteEvent {
    .init(sourceNoteIndices: indices, sourceNotationID: nil, notationKind: .trillMark,
        purpose: .ornament, ordinal: 0, midiNote: 60, onTick: on, offTick: off,
        interpretationProfileID: "phrase-matrix")
}

private func phraseAnnotation(_ id: MusicXMLNotationID, occurrence: Int,
                              text: String?, tick: Int) -> ScorePerformanceAnnotation {
    .init(sourceDirectionID: nil, performedOccurrenceIndex: occurrence, tick: tick,
        durationTicks: nil, kind: .phrase, text: text,
        provenance: [.init(kind: .performanceNotation, sourceIdentity: id.description, detail: "breath-mark")])
}
