import MusicCore
import Testing

private func curveNote(_ ordinal: Int, tick: Int, staff: Int = 1, voice: Int = 1,
                       pitch: ScoreWrittenPitch = .init(step: "C", octave: 4)) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: staff, voice: voice, sourceOrdinal: ordinal)
    return .init(id: id, chordID: id, writtenOnTick: tick, writtenDurationTicks: 960,
        writtenPitch: pitch, writtenRhythm: .init(noteType: .quarter), staff: staff, voice: voice)
}

@Test func curveVisitsDoNotBridgeAbandonedRepeatOrAmbiguousOccurrence() {
    let start = curveNote(0, tick: 0)
    let middle = curveNote(1, tick: 960)
    let stop = curveNote(2, tick: 1920)
    let span = ScoreCurvePairing.Span(kind: .tie, endpoints: zip([start, middle, stop],
        [ScoreCurvePairing.Role.start, .continuation, .stop]).map { note, role in
            .init(kind: .tie, sourceNoteID: note.id, sourceID: .init(sourceNoteID: note.id, sourceOrdinal: 0),
                ordinal: 0, tick: note.writtenOnTick, role: role)
        })
    func visit(_ note: ScoreNotationProjection.SourceNote, index: Int, tick: Int) -> ScoreNotationProjection.PerformedOccurrence {
        .init(id: .init(sourceID: note.id, occurrenceIndex: index), sourceNoteID: note.id,
            performanceEventIDs: [], writtenOnTick: tick, handAssignment: .unknown)
    }
    let first = [visit(start, index: 0, tick: 0), visit(middle, index: 0, tick: 960),
        visit(stop, index: 0, tick: 1920)]
    let abandoned = [visit(start, index: 1, tick: 2880), visit(stop, index: 1, tick: 4800)]
    let second = [visit(start, index: 2, tick: 5760), visit(middle, index: 2, tick: 6720),
        visit(stop, index: 2, tick: 7680)]
    let notes = [stop, start, middle]
    let pairing = ScoreNotationProjection(sourceNotes: notes,
        performedOccurrences: Array((first + abandoned + second).reversed()), curveSpans: [span]).curvePairing
    #expect(pairing.occurrences.map { $0.visits.map(\.noteID) } == [first.map(\.id), second.map(\.id)])
    #expect(Set(pairing.unpairedVisits.map(\.noteID)) == Set(abandoned.map(\.id)))
    let duplicate = visit(middle, index: 3, tick: 960)
    let ambiguous = ScoreNotationProjection(sourceNotes: notes,
        performedOccurrences: first + [duplicate], curveSpans: [span]).curvePairing
    #expect(ambiguous.occurrences.isEmpty)
    #expect(Set(ambiguous.unpairedVisits.map(\.noteID)) == Set((first + [duplicate]).map(\.id)))
}

@Test func associatedCurveSpansInstantiateStaticVisitsAcrossStaffAndDocumentOrder() throws {
    for kind in [ScoreCurvePairing.Kind.tie, .slur] {
        for number in 1...16 {
            for crossStaff in [false, true] {
                for reversed in [false, true] {
                    let start = curveNote(reversed ? 2 : 0, tick: 0)
                    let middle = curveNote(1, tick: 960, staff: crossStaff ? 2 : 1, voice: crossStaff ? 2 : 1)
                    let stop = curveNote(reversed ? 0 : 2, tick: 1920, staff: crossStaff ? 2 : 1,
                        voice: crossStaff ? 2 : 1, pitch: .init(step: "B", octave: 3, alter: 1))
                    let notes = [start, middle, stop]
                    let labels = [String(number), "0" + String(number), String(number)]
                    let roles: [ScoreCurvePairing.Role] = [.start, .continuation, .stop]
                    let endpoints = notes.enumerated().map { index, note in
                        ScoreCurvePairing.Endpoint(kind: kind, sourceNoteID: note.id,
                            sourceID: .init(sourceNoteID: note.id, sourceOrdinal: 0), ordinal: 0,
                            numberToken: labels[index], tick: note.writtenOnTick, role: roles[index],
                            isVisible: index != 1)
                    }
                    let projection = ScoreNotationProjection(sourceNotes: [stop, start, middle],
                        curveSpans: [.init(kind: kind, endpoints: endpoints)])
                    let span = try #require(projection.curvePairing.spans.first)
                    #expect(projection.curvePairing.spans.count == 1)
                    #expect(span.endpoints.map(\.sourceNoteID) == [start.id, middle.id, stop.id])
                    #expect(span.endpoints.map(\.isVisible) == [true, false, true])
                    #expect(span.endpoints.map(\.numberToken) == labels)
                    #expect(projection.curvePairing.occurrences.count == 1)
                    #expect(projection.curvePairing.occurrences.first?.visits.map(\.noteID)
                        == notes.map { .init(sourceID: $0.id, occurrenceIndex: 0) })
                    #expect(projection.curvePairing.invalidEndpoints.isEmpty)
                    #expect(projection.fallbacks.isEmpty)
                }
            }
        }
    }
}

@Test func localCurveSpansRetainSingleAndRepeatedSameNoteVisits() {
    let ring = curveNote(0, tick: 0)
    let local = curveNote(1, tick: 960)
    let soundOnly = curveNote(2, tick: 1920)
    func endpoint(_ note: ScoreNotationProjection.SourceNote, ordinal: Int, role: ScoreCurvePairing.Role) -> ScoreCurvePairing.Endpoint {
        .init(kind: .tie, sourceNoteID: note.id, sourceID: .init(sourceNoteID: note.id, sourceOrdinal: ordinal),
            ordinal: ordinal, tick: note.writtenOnTick, role: role)
    }
    let projection = ScoreNotationProjection(sourceNotes: [local, soundOnly, ring], curveSpans: [
        .init(kind: .tie, endpoints: [endpoint(ring, ordinal: 0, role: .letRing)]),
        .init(kind: .tie, endpoints: [endpoint(local, ordinal: 0, role: .start), endpoint(local, ordinal: 1, role: .stop)])
    ])
    let pairing = projection.curvePairing
    #expect(pairing.spans.count == 2)
    #expect(pairing.spans.map { $0.endpoints.map(\.role) } == [[.letRing], [.start, .stop]])
    #expect(pairing.occurrences[0].visits.count == 1)
    #expect(pairing.occurrences[1].visits.map(\.noteID)
        == Array(repeating: .init(sourceID: local.id, occurrenceIndex: 0), count: 2))
    #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
}

@Test func rejectedCurveFactsKeepTheirExactDiagnosticIdentityWithoutOccurrences() {
    for kind in [ScoreCurvePairing.Kind.tie, .slur] {
        let notes = [curveNote(0, tick: 0), curveNote(1, tick: 960)]
        let rejected = notes.map { note in
            ScoreCurvePairing.Endpoint(kind: kind, sourceNoteID: note.id,
                sourceID: .init(sourceNoteID: note.id, sourceOrdinal: 0),
                ordinal: 0, tick: note.writtenOnTick, role: nil)
        }
        let projection = ScoreNotationProjection(sourceNotes: notes, invalidCurveEndpoints: rejected)
        #expect(projection.curvePairing.spans.isEmpty)
        #expect(projection.curvePairing.occurrences.isEmpty)
        #expect(projection.curvePairing.invalidEndpoints == rejected)
        #expect(projection.fallbacks.filter { $0.reason == .invalidCurveEndpoint }.count == notes.count)
        #expect(projection.fallbacks.map(\.sourceNotationID) == rejected.map(\.sourceID))
    }
}
