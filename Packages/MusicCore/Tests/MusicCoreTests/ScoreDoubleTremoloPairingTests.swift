import MusicCore
import Testing

private func doubleNote(_ ordinal: Int, tick: Int, staff: Int = 1, measure: Int = 0,
                        count: Int = 2, visible: Bool = true, chord: ScoreSourceNoteID? = nil) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: measure, sourceMeasureNumberToken: String(measure + 1),
        staff: staff, voice: 1, sourceOrdinal: ordinal)
    let notation = ScorePerformanceNotation(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0),
        kind: .tremolo, isPrintObjectVisible: visible, isDoubleTremoloEndpoint: true, writtenTremoloStrokeCount: count)
    return .init(id: id, chordID: chord ?? id, writtenOnTick: tick, writtenDurationTicks: 960,
        writtenPitch: .init(step: "C", octave: 4), writtenRhythm: .init(noteType: .half),
        staff: staff, voice: 1, performanceNotations: [notation])
}

@Test func doubleTremoloOccurrencePairingRejectsTruncationAndAmbiguousVisits() throws {
    let start = doubleNote(0, tick: 0, staff: 2)
    let stop = doubleNote(0, tick: 960, measure: 1)
    let span = ScoreDoubleTremoloPairing.Span(startChordID: start.id, stopChordID: stop.id,
        startTick: 0, stopTick: 960, strokes: 2,
        startEndpoints: [.init(sourceNoteID: start.id, notation: start.performanceNotations[0])],
        stopEndpoints: [.init(sourceNoteID: stop.id, notation: stop.performanceNotations[0])])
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
    let pairing = ScoreNotationProjection(sourceNotes: [stop, start], performedOccurrences: [late, fourth, orphan, second, first, third], doubleTremoloSpans: [span]).doubleTremoloPairing
    #expect(pairing.spans.count == 1 && pairing.occurrences.count == 2)
    #expect(pairing.occurrences.map(\.startChordID) == [first.id, third.id])
    #expect(pairing.occurrences.map(\.stopChordID) == [second.id, fourth.id])
    #expect(Set(pairing.unpairedChordOccurrences) == [orphan.id, late.id])
    let duplicate = visit(stop, index: 6, tick: 960)
    let ambiguous = ScoreNotationProjection(sourceNotes: [start, stop], performedOccurrences: [first, second, duplicate], doubleTremoloSpans: [span]).doubleTremoloPairing
    #expect(ambiguous.occurrences.isEmpty)
    #expect(Set(ambiguous.unpairedChordOccurrences) == [first.id, second.id, duplicate.id])
}

private func boundDoubleSpan(_ start: ScoreNotationProjection.SourceNote,
                             _ stop: ScoreNotationProjection.SourceNote, count: Int = 2,
                             startMembers: [ScoreNotationProjection.SourceNote] = []) -> ScoreDoubleTremoloPairing.Span {
    func endpoint(_ note: ScoreNotationProjection.SourceNote) -> ScoreDoubleTremoloPairing.Endpoint {
        .init(sourceNoteID: note.id, notation: note.performanceNotations[0],
            isVisible: note.performanceNotations[0].isPrintObjectVisible)
    }
    return .init(startChordID: start.chordID, stopChordID: stop.chordID,
        startTick: start.writtenOnTick, stopTick: stop.writtenOnTick, strokes: count,
        startEndpoints: ([start] + startMembers).map(endpoint), stopEndpoints: [endpoint(stop)])
}

@Test func associatedDoubleTremoloSpansKeepAllCountsVisibilityAndStaticOccurrences() throws {
    for count in 0...8 {
        for startVisible in [true, false] {
            for stopVisible in [true, false] {
                let start = doubleNote(0, tick: 0, staff: 2, count: count, visible: startVisible)
                let stop = doubleNote(0, tick: 960, measure: 1, count: count, visible: stopVisible)
                let projection = ScoreNotationProjection(sourceNotes: [stop, start],
                    doubleTremoloSpans: [boundDoubleSpan(start, stop, count: count)])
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

@Test func alreadyBoundChordMembersKeepOneDoubleTremoloOccurrenceInOriginalInputOrder() {
    let start = doubleNote(0, tick: 0)
    let stop = doubleNote(1, tick: 960)
    let member = doubleNote(2, tick: 0, staff: 2, chord: start.id)
    let projection = ScoreNotationProjection(sourceNotes: [start, stop, member],
        doubleTremoloSpans: [boundDoubleSpan(start, stop, startMembers: [member])])
    #expect(projection.doubleTremoloPairing.spans.count == 1)
    #expect(projection.doubleTremoloPairing.spans.first?.startEndpoints.count == 2)
    #expect(projection.doubleTremoloPairing.occurrences.count == 1)
    #expect(projection.doubleTremoloPairing.occurrences.first?.startChordID
        == .init(sourceID: start.id, occurrenceIndex: 0))
}

@Test func rejectedDoubleTremoloFactsPreserveFallbackIDsBesideValidAssociatedNeighbors() {
    for invalidCount in 1...3 {
        let invalid = (0..<invalidCount).map { doubleNote($0, tick: $0 * 960) }
        let validStart = doubleNote(10, tick: 3840)
        let validStop = doubleNote(11, tick: 4800)
        let rejected = invalid.map {
            ScoreDoubleTremoloPairing.Endpoint(sourceNoteID: $0.id, notation: $0.performanceNotations[0])
        }
        let projection = ScoreNotationProjection(sourceNotes: invalid + [validStart, validStop],
            doubleTremoloSpans: [boundDoubleSpan(validStart, validStop)], invalidDoubleTremoloEndpoints: rejected)
        let pairing = projection.doubleTremoloPairing
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.startChordID == validStart.id)
        let invalidIDs = Set(invalid.flatMap(\.performanceNotations).compactMap(\.sourceID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
        #expect(Set(projection.fallbacks.filter { $0.reason == .invalidDoubleTremoloEndpoint }
            .compactMap(\.sourceNotationID)) == invalidIDs)

        let noSpans = ScoreNotationProjection(sourceNotes: invalid,
            invalidDoubleTremoloEndpoints: rejected)
        #expect(noSpans.doubleTremoloPairing.spans.isEmpty)
        #expect(noSpans.doubleTremoloPairing.occurrences.isEmpty)
        #expect(noSpans.doubleTremoloPairing.unpairedChordOccurrences.isEmpty)
        #expect(noSpans.doubleTremoloPairing.invalidEndpoints == rejected)
        #expect(noSpans.fallbacks.map(\.sourceNotationID) == rejected.map { $0.notation.sourceID })
    }
}

@Test func performedChordVisitTickBoundariesMatchExactlyAndRejectOverflow() {
    let start = doubleNote(0, tick: 0)
    let stop = doubleNote(1, tick: 1)
    let span = boundDoubleSpan(start, stop)
    let overflowing = ScoreDoubleTremoloPairing(sourceSpans: [span], performedChordVisits: [
        (chordID: .init(sourceID: start.chordID, occurrenceIndex: 0), writtenOnTick: Int.max)
    ])
    #expect(overflowing.occurrences.isEmpty)
    #expect(overflowing.unpairedChordOccurrences == [.init(sourceID: start.chordID, occurrenceIndex: 0)])

    let exact = ScoreDoubleTremoloPairing(sourceSpans: [span], performedChordVisits: [
        (chordID: .init(sourceID: start.chordID, occurrenceIndex: 0), writtenOnTick: Int.max - 1),
        (chordID: .init(sourceID: stop.chordID, occurrenceIndex: 0), writtenOnTick: Int.max)
    ])
    #expect(exact.occurrences.map(\.startTick) == [Int.max - 1])
    #expect(exact.occurrences.map(\.stopTick) == [Int.max])
    #expect(exact.unpairedChordOccurrences.isEmpty)
}
