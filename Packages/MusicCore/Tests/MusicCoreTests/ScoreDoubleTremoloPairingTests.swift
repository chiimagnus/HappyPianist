import MusicCore
import Testing

private func doubleNote(_ ordinal: Int, tick: Int, role: String? = nil, count: String = "2",
                        staff: Int = 1, voice: Int = 1, part: String = "P1", measure: Int = 0,
                        visible: Bool = true, rest: Bool = false, chord: ScoreSourceNoteID? = nil,
                        grace: Bool = false, cue: Bool = false) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: part, sourceMeasureIndex: measure, sourceMeasureNumberToken: String(measure + 1),
        staff: staff, voice: voice, sourceOrdinal: ordinal)
    let marks: [ScorePerformanceNotation] = role.map { role in
        [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0), kind: .tremolo,
            rawElementToken: "tremolo", typeToken: role, numberToken: nil, placementToken: nil,
            textToken: count, attributes: [:], isPrintObjectVisible: visible)]
    } ?? []
    return .init(id: id, chordID: chord ?? id, writtenOnTick: tick, writtenDurationTicks: 960,
        writtenPitch: rest ? nil : .init(step: "C", octave: 4), writtenRhythm: .init(noteType: .half),
        isRest: rest, staff: staff, voice: voice, isGrace: grace, isCue: cue, performanceNotations: marks)
}

@Test func doubleTremoloSourcePairingKeepsAllCountsAndVisibility() throws {
    for count in 0...8 {
        for startVisible in [true, false] {
            for stopVisible in [true, false] {
                let start = doubleNote(0, tick: 0, role: "start", count: String(count), staff: 2, visible: startVisible)
                let stop = doubleNote(0, tick: 960, role: "stop", count: String(count), measure: 1, visible: stopVisible)
                let projection = ScoreNotationProjection(sourceNotes: [stop, start])
                let pairing = projection.doubleTremoloPairing
                let span = try #require(pairing.spans.first)
                #expect(pairing.spans.count == 1 && pairing.occurrences.count == 1)
                #expect(span.startChordID == start.id && span.stopChordID == stop.id)
                #expect(span.strokes == count)
                #expect(span.isVisible == (startVisible || stopVisible))
                #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
            }
        }
    }
}

@Test func doubleTremoloRejectsInvalidAndConflictingEndpointsWithoutConsumingValidNeighbors() throws {
    let start = doubleNote(0, tick: 0, role: "start")
    let stop = doubleNote(1, tick: 960, role: "stop")
    let ordinary = doubleNote(1, tick: 960)
    let cases = [
        [start], [stop],
        [start, doubleNote(1, tick: 960, role: "stop", count: "3")],
        [start, doubleNote(1, tick: 960, role: "stop", count: "-1")],
        [doubleNote(0, tick: 0, role: "start", count: "9"), stop],
        [doubleNote(0, tick: 0, role: "start", count: "x"), stop],
        [start, doubleNote(2, tick: 1920, role: "stop")],
        [start, ordinary, doubleNote(2, tick: 1920, role: "stop")],
        [start, doubleNote(1, tick: 960, role: "stop", rest: true)],
        [doubleNote(0, tick: 0, role: "start", rest: true), stop],
        [start, doubleNote(1, tick: 960, role: "stop", voice: 2)],
        [start, doubleNote(1, tick: 960, role: "stop", part: "P2")],
        [start, doubleNote(1, tick: 960, role: "stop", grace: true)],
        [start, doubleNote(1, tick: 960, role: "stop", cue: true)],
        [start, doubleNote(2, tick: 0, role: "start", count: "3", chord: start.id), stop],
        [start, doubleNote(2, tick: 0, role: "stop", chord: start.id), stop]
    ]
    for invalid in cases {
        let validStart = doubleNote(10, tick: 3840, role: "start")
        let validStop = doubleNote(11, tick: 4800, role: "stop")
        let projection = ScoreNotationProjection(sourceNotes: invalid + [validStart, validStop])
        let pairing = projection.doubleTremoloPairing
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.startChordID == validStart.id)
        let invalidIDs = Set(invalid.flatMap(\.performanceNotations).compactMap(\.sourceID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
        #expect(Set(projection.fallbacks.filter { $0.reason == .invalidDoubleTremoloEndpoint }.compactMap(\.sourceNotationID)) == invalidIDs)
    }
    let member = doubleNote(2, tick: 0, role: "start", staff: 2, chord: start.id)
    let projection = ScoreNotationProjection(sourceNotes: [start, stop, member])
    #expect(projection.doubleTremoloPairing.spans.count == 1)
    #expect(projection.doubleTremoloPairing.spans.first?.startEndpoints.count == 2)
    #expect(projection.doubleTremoloPairing.occurrences.count == 1)
}

@Test func doubleTremoloOccurrencePairingRejectsTruncationAndAmbiguousVisits() throws {
    let start = doubleNote(0, tick: 0, role: "start", staff: 2)
    let stop = doubleNote(0, tick: 960, role: "stop", measure: 1)
    func visit(_ note: ScoreNotationProjection.SourceNote, index: Int, tick: Int) -> ScoreNotationProjection.PerformedOccurrence {
        .init(id: .init(sourceID: note.id, occurrenceIndex: index), sourceNoteID: note.id,
            performanceEventIDs: [], writtenOnTick: tick, handAssignment: .unknown)
    }
    let first = visit(start, index: 0, tick: 0)
    let second = visit(stop, index: 1, tick: 960)
    let orphan = visit(start, index: 2, tick: 1920)
    let third = visit(start, index: 3, tick: 3840)
    let fourth = visit(stop, index: 4, tick: 4800)
    let late = visit(stop, index: 5, tick: 7680)
    let pairing = ScoreNotationProjection(sourceNotes: [stop, start], performedOccurrences: [late, fourth, orphan, second, first, third]).doubleTremoloPairing
    #expect(pairing.spans.count == 1 && pairing.occurrences.count == 2)
    #expect(pairing.occurrences.map(\.startChordID) == [first.id, third.id])
    #expect(pairing.occurrences.map(\.stopChordID) == [second.id, fourth.id])
    #expect(Set(pairing.unpairedChordOccurrences) == [orphan.id, late.id])
    let duplicate = visit(stop, index: 6, tick: 960)
    let ambiguous = ScoreNotationProjection(sourceNotes: [start, stop], performedOccurrences: [first, second, duplicate]).doubleTremoloPairing
    #expect(ambiguous.occurrences.isEmpty)
    #expect(Set(ambiguous.unpairedChordOccurrences) == [first.id, second.id, duplicate.id])
}
