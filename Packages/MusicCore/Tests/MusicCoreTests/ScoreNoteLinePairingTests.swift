import MusicCore
import Testing

private func lineNote(_ ordinal: Int, tick: Int, staff: Int = 1, voice: Int = 1,
                      kind: ScoreNoteLinePairing.Kind = .wavyLine, visible: Bool = true,
                      appearance: ScoreLineAppearance = .init(), supported: Bool = true) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: staff, voice: voice, sourceOrdinal: ordinal)
    let notation = ScorePerformanceNotation(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0),
        kind: kind == .glissando ? .glissando : .other, diagnosticKindToken: kind.rawValue,
        lineAppearance: appearance, isPrintObjectVisible: visible,
        noteLineKind: kind, hasSupportedNoteLineAppearance: supported)
    return .init(id: id, chordID: id, writtenOnTick: tick, writtenDurationTicks: 960,
        writtenPitch: .init(step: "C", octave: 4), writtenRhythm: .init(noteType: .quarter),
        staff: staff, voice: voice, performanceNotations: [notation])
}

private func span(_ notes: [ScoreNotationProjection.SourceNote], kind: ScoreNoteLinePairing.Kind = .wavyLine,
                  boundaries: [ScoreBarlineLineContinuation] = []) -> ScoreNoteLinePairing.Span {
    .init(kind: kind, endpoints: notes.map {
        .init(sourceNoteID: $0.id, notation: $0.performanceNotations[0], tick: $0.writtenOnTick,
            isVisible: $0.performanceNotations[0].isPrintObjectVisible)
    }, barlineContinuations: boundaries)
}

@Test func noteLineOccurrenceMatchingDoesNotBridgeTruncatedOrAmbiguousVisits() throws {
    let start = lineNote(0, tick: 0)
    let middle = lineNote(1, tick: 960)
    let stop = lineNote(2, tick: 1920, staff: 2)
    func visit(_ note: ScoreNotationProjection.SourceNote, index: Int, tick: Int) -> ScoreNotationProjection.PerformedOccurrence {
        .init(id: .init(sourceID: note.id, occurrenceIndex: index), sourceNoteID: note.id,
            performanceEventIDs: [], writtenOnTick: tick, handAssignment: .unknown)
    }
    let first = [visit(start, index: 0, tick: 0), visit(middle, index: 0, tick: 960),
        visit(stop, index: 0, tick: 1920)]
    let abandoned = [visit(start, index: 1, tick: 2880), visit(stop, index: 1, tick: 4800)]
    let second = [visit(start, index: 2, tick: 5760), visit(middle, index: 2, tick: 6720),
        visit(stop, index: 2, tick: 7680)]
    let pairing = ScoreNotationProjection(sourceNotes: [stop, start, middle],
        performedOccurrences: Array((first + abandoned + second).reversed()), noteLineSpans: [span([start, middle, stop])]).noteLinePairing
    #expect(pairing.spans.count == 1)
    #expect(pairing.occurrences.map { $0.visits.map(\.noteID) } == [first.map(\.id), second.map(\.id)])
    #expect(Set(pairing.unpairedVisits.map(\.noteID)) == Set(abandoned.map(\.id)))
    let duplicate = visit(middle, index: 3, tick: 960)
    let ambiguous = ScoreNotationProjection(sourceNotes: [start, middle, stop],
        performedOccurrences: first + [duplicate], noteLineSpans: [span([start, middle, stop])]).noteLinePairing
    #expect(ambiguous.occurrences.isEmpty)
    #expect(Set(ambiguous.unpairedVisits.map(\.noteID)) == Set((first + [duplicate]).map(\.id)))
}

@Test func barlineContinuationsBelongToUniqueOriginalSpansAndActualVisits() {
    let start = lineNote(0, tick: 0)
    let stop = lineNote(1, tick: 1920)
    let measure = ScoreSourceMeasureID(partID: "P1", sourceMeasureIndex: 0, sourceNumberToken: "1")
    func boundary(tick: Int, visit: Int = 0) -> ScoreBarlineLineContinuation {
        .init(measureOccurrenceID: .init(sourceMeasureID: measure, occurrenceIndex: visit),
            barlineOrdinal: 1, elementOrdinal: 0, tick: tick, displayStaff: nil,
            appearance: .init(style: .init(smuflName: "wiggleTrillFast")))
    }
    let original = boundary(tick: 960)
    let repeated = boundary(tick: 3840, visit: 1)
    func visit(_ note: ScoreNotationProjection.SourceNote, index: Int, tick: Int) -> ScoreNotationProjection.PerformedOccurrence {
        .init(id: .init(sourceID: note.id, occurrenceIndex: index), sourceNoteID: note.id,
            performanceEventIDs: [], writtenOnTick: tick, handAssignment: .unknown)
    }
    let notes = [start, stop]
    let visits = [visit(start, index: 0, tick: 0), visit(stop, index: 0, tick: 1920),
        visit(start, index: 1, tick: 2880), visit(stop, index: 1, tick: 4800)]
    let pairing = ScoreNotationProjection(sourceNotes: notes, performedOccurrences: visits,
        noteLineSpans: [span(notes, boundaries: [original])], performedBarlineContinuations: [repeated, original]).noteLinePairing
    #expect(pairing.spans.first?.barlineContinuations == [original])
    #expect(pairing.occurrences.map(\.barlineVisits) == [[original], [repeated]])
    #expect(pairing.unresolvedBarlineContinuations.isEmpty && pairing.unpairedBarlineVisits.isEmpty)
    let incomplete = ScoreNotationProjection(sourceNotes: notes, performedOccurrences: visits,
        noteLineSpans: [span(notes, boundaries: [original])], performedBarlineContinuations: [repeated]).noteLinePairing
    #expect(incomplete.occurrences.map(\.barlineVisits) == [[repeated]])
    #expect(incomplete.unpairedVisits.count == 2)
    let duplicate = ScoreNotationProjection(sourceNotes: notes, performedOccurrences: visits,
        noteLineSpans: [span(notes, boundaries: [original])], performedBarlineContinuations: [original, original, repeated]).noteLinePairing
    #expect(duplicate.occurrences.map(\.barlineVisits) == [[repeated]])
    #expect(duplicate.unpairedBarlineVisits == [original, original])
}

@Test func associatedNoteLinesKeepStaticVisitsVisibilityAndCrossStaffIdentity() throws {
    for kind in [ScoreNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
        for crossStaff in [false, true] {
            for reversedDocumentOrder in [false, true] {
                for (startVisible, stopVisible) in [(true, true), (false, true), (true, false), (false, false)] {
                    let start = lineNote(reversedDocumentOrder ? 2 : 0, tick: 0, kind: kind, visible: startVisible)
                    let stop = lineNote(reversedDocumentOrder ? 0 : 2, tick: 1920, staff: crossStaff ? 2 : 1,
                        voice: crossStaff ? 2 : 1, kind: kind, visible: stopVisible)
                    let middle = lineNote(1, tick: 960, kind: kind, visible: false)
                    let ordered = kind == .wavyLine ? [start, middle, stop] : [start, stop]
                    let source = kind == .wavyLine ? [stop, middle, start] : [stop, start]
                    let projection = ScoreNotationProjection(sourceNotes: source, noteLineSpans: [span(ordered, kind: kind)])
                    let pairing = projection.noteLinePairing
                    let writtenSpan = try #require(pairing.spans.first)
                    #expect(pairing.spans.count == 1 && pairing.occurrences.count == 1)
                    #expect(writtenSpan.kind == kind)
                    #expect(writtenSpan.endpoints.map(\.sourceNoteID) == ordered.map(\.id))
                    #expect(writtenSpan.isVisible == (startVisible || stopVisible))
                    #expect(pairing.occurrences.first?.visits.map(\.noteID)
                        == ordered.map { .init(sourceID: $0.id, occurrenceIndex: 0) })
                    #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
                }
            }
        }
    }
}

@Test func rejectedNoteLineFactsKeepFallbackIDsWithoutConsumingAssociatedNeighbors() {
    let invalid = [lineNote(0, tick: 0), lineNote(1, tick: 960)]
    let laterStart = lineNote(20, tick: 3840)
    let laterStop = lineNote(21, tick: 4800)
    let rejected = invalid.map {
        ScoreNoteLinePairing.Endpoint(sourceNoteID: $0.id, notation: $0.performanceNotations[0], tick: $0.writtenOnTick)
    }
    let projection = ScoreNotationProjection(sourceNotes: invalid + [laterStart, laterStop],
        noteLineSpans: [span([laterStart, laterStop])], invalidNoteLineEndpoints: rejected)
    let pairing = projection.noteLinePairing
    #expect(pairing.spans.count == 1)
    #expect(pairing.spans.first?.endpoints.first?.sourceNoteID == laterStart.id)
    let invalidIDs = Set(invalid.flatMap(\.performanceNotations).compactMap(\.sourceID))
    #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
    #expect(Set(projection.fallbacks.filter { $0.reason == .invalidNoteLineEndpoint }.compactMap(\.sourceNotationID)) == invalidIDs)
}

@Test func unresolvedWrittenBarlineFactsRemainUnpairedInAStaticProjection() {
    let start = lineNote(0, tick: 0)
    let stop = lineNote(1, tick: 1920)
    let invalid = (2...7).map { ordinal in
        ScoreBarlineLineContinuation(measureOccurrenceID: .init(sourceMeasureID: .init(
            partID: ordinal == 2 ? "P2" : "P1", sourceMeasureIndex: 0, sourceNumberToken: "1"), occurrenceIndex: 0),
            barlineOrdinal: ordinal, elementOrdinal: 0,
            tick: ordinal == 6 ? 0 : ordinal == 7 ? 2400 : 960, displayStaff: nil,
            appearance: .init(style: .init(smuflName: ordinal == 5 ? "unknown" : "wiggleTrillFast")))
    }
    let rejected = ScoreNotationProjection(sourceNotes: [start, stop],
        noteLineSpans: [span([start, stop])], unresolvedBarlineContinuations: invalid).noteLinePairing
    #expect(rejected.unresolvedBarlineContinuations == invalid)
    #expect(rejected.unpairedBarlineVisits == invalid)
    #expect(rejected.spans.first?.barlineContinuations.isEmpty == true)
    let explicitlyNoVisits = ScoreNotationProjection(sourceNotes: [start, stop],
        noteLineSpans: [span([start, stop])], unresolvedBarlineContinuations: invalid,
        performedBarlineContinuations: []).noteLinePairing
    #expect(explicitlyNoVisits.unresolvedBarlineContinuations == invalid)
    #expect(explicitlyNoVisits.unpairedBarlineVisits.isEmpty)
    let valid = ScoreBarlineLineContinuation(measureOccurrenceID: .init(sourceMeasureID: .init(
        partID: "P1", sourceMeasureIndex: 0, sourceNumberToken: "1"), occurrenceIndex: 0),
        barlineOrdinal: 1, elementOrdinal: 0, tick: 960, displayStaff: nil,
        appearance: .init(style: .init(smuflName: "wiggleTrillFast")))
    let orderedDuplicates = [invalid[4], invalid[1], invalid[4]]
    let mixed = ScoreNotationProjection(sourceNotes: [start, stop],
        noteLineSpans: [span([start, stop], boundaries: [valid])],
        unresolvedBarlineContinuations: orderedDuplicates).noteLinePairing
    #expect(mixed.occurrences.map(\.barlineVisits) == [[valid]])
    #expect(mixed.unpairedBarlineVisits == orderedDuplicates)
    let explicitOrder = [invalid[3], invalid[3], invalid[0]]
    let explicit = ScoreNotationProjection(sourceNotes: [start, stop],
        noteLineSpans: [span([start, stop])], unresolvedBarlineContinuations: invalid,
        performedBarlineContinuations: explicitOrder).noteLinePairing
    #expect(explicit.unpairedBarlineVisits == explicitOrder)

    let rejectedEndpoints = span([stop, start, stop]).endpoints
    let visitVariants: [[ScoreBarlineLineContinuation]?] = [nil, [], explicitOrder]
    for visits in visitVariants {
        let noSpans = ScoreNotationProjection(sourceNotes: [start, stop],
            invalidNoteLineEndpoints: rejectedEndpoints,
            unresolvedBarlineContinuations: orderedDuplicates,
            performedBarlineContinuations: visits)
        let pairing = noSpans.noteLinePairing
        #expect(pairing.spans.isEmpty && pairing.occurrences.isEmpty && pairing.unpairedVisits.isEmpty)
        #expect(pairing.invalidEndpoints == rejectedEndpoints)
        #expect(pairing.unresolvedBarlineContinuations == orderedDuplicates)
        #expect(pairing.unpairedBarlineVisits == (visits ?? orderedDuplicates))
        #expect(noSpans.fallbacks.map(\.sourceNotationID) == rejectedEndpoints.map { $0.notation.sourceID })
    }
}

@Test func canonicalNoteLineGlyphsAndUnsupportedTypedAppearanceRetainDiagnosticIDs() {
    #expect(ScoreNoteLineGlyph.allCases.count == 84)
    for glyph in ScoreNoteLineGlyph.allCases {
        #expect(ScoreNoteLineGlyph(rawValue: glyph.rawValue) == glyph)
        let start = lineNote(0, tick: 0, appearance: .init(style: .init(smuflName: glyph.rawValue)))
        let stop = lineNote(1, tick: 960)
        #expect(ScoreNotationProjection(sourceNotes: [start, stop], noteLineSpans: [span([start, stop])]).fallbacks.isEmpty)
    }
    for appearance in [ScoreLineAppearance(style: .init(smuflName: "wiggleUnrecognized")),
                       ScoreLineAppearance(declaredFields: [.lineType])] {
        let start = lineNote(0, tick: 0, appearance: appearance, supported: false)
        let stop = lineNote(1, tick: 960)
        let projection = ScoreNotationProjection(sourceNotes: [start, stop], noteLineSpans: [span([start, stop])])
        #expect(projection.noteLinePairing.spans.count == 1)
        #expect(projection.fallbacks.map(\.reason) == [.unsupportedNoteLineAppearance])
        #expect(projection.fallbacks.first?.sourceNotationID == start.performanceNotations.first?.sourceID)
    }
}
