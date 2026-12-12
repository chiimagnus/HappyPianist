import MusicCore
import Testing

private func lineNote(
    _ ordinal: Int, tick: Int, type: String?, kind: ScoreNoteLinePairing.Kind = .glissando,
    number: String? = "1", staff: Int = 1, voice: Int = 1, part: String = "P1",
    measure: Int = 0, visible: Bool = true, rest: Bool = false, attributes: [String: String] = [:],
    editorial: ScoreEditorial? = nil
) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: part, sourceMeasureIndex: measure,
        sourceMeasureNumberToken: String(measure + 1), staff: staff, voice: voice, sourceOrdinal: ordinal)
    let marks: [ScorePerformanceNotation] = type.map { type in
        [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0),
            kind: kind == .glissando ? .glissando : .other, rawElementToken: kind.rawValue,
            typeToken: type, numberToken: number, placementToken: attributes["placement"],
            textToken: nil, attributes: attributes, isPrintObjectVisible: visible)]
    } ?? []
    return .init(id: id, chordID: id, writtenOnTick: tick, writtenDurationTicks: 960,
        writtenPitch: rest ? nil : .init(step: "C", octave: 4), writtenRhythm: .init(noteType: .quarter),
        appearance: .init(editorial: editorial), isRest: rest, staff: staff, voice: voice, isGrace: false, isCue: false,
        performanceNotations: marks)
}

@Test func noteLineSourcePairingPreservesNumberDocumentOrderAndVisibility() throws {
    for kind in [ScoreNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
        for number in 1...16 {
            for crossStaff in [false, true] {
                for reversedDocumentOrder in [false, true] {
                    for (startVisible, stopVisible) in [(true, true), (false, true), (true, false), (false, false)] {
                        let start = lineNote(reversedDocumentOrder ? 2 : 0, tick: 0, type: "start",
                            kind: kind, number: String(number), staff: 1, visible: startVisible)
                        let stop = lineNote(reversedDocumentOrder ? 0 : 2, tick: 1920, type: "stop",
                            kind: kind, number: String(number), staff: crossStaff ? 2 : 1,
                            voice: crossStaff ? 2 : 1, visible: stopVisible)
                        let continuation = lineNote(1, tick: 960, type: "continue", kind: kind,
                            number: String(number), staff: 1, visible: false)
                        let notes = kind == .wavyLine ? [stop, continuation, start] : [stop, start]
                        let projection = ScoreNotationProjection(sourceNotes: notes)
                        let pairing = projection.noteLinePairing
                        let span = try #require(pairing.spans.first)
                        #expect(pairing.spans.count == 1 && pairing.occurrences.count == 1)
                        #expect(span.kind == kind)
                        #expect(span.endpoints.map(\.sourceNoteID) == (kind == .wavyLine ? [start.id, continuation.id, stop.id] : [start.id, stop.id]))
                        #expect(span.isVisible == (startVisible || stopVisible))
                        #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
                    }
                }
            }
        }
    }
    let implicitStart = lineNote(0, tick: 0, type: "start", number: nil)
    let explicitStop = lineNote(1, tick: 960, type: "stop", number: "01")
    #expect(ScoreNotationProjection(sourceNotes: [implicitStart, explicitStop]).noteLinePairing.spans.count == 1)
}

@Test func noteLineNumberReuseAndMalformedSpansKeepOnlyUnambiguousAssociations() throws {
    let a = lineNote(0, tick: 0, type: "start")
    let b = lineNote(1, tick: 960, type: "stop")
    let c = lineNote(2, tick: 0, type: "start", staff: 2)
    let d = lineNote(3, tick: 960, type: "stop", staff: 2)
    let valid = ScoreNotationProjection(sourceNotes: [d, b, c, a]).noteLinePairing
    #expect(Set(valid.spans.map { $0.endpoints[0].sourceNoteID }) == [a.id, c.id])
    #expect(valid.spans.allSatisfy { $0.endpoints[0].sourceNoteID.staff == $0.endpoints[1].sourceNoteID.staff })

    let laterStart = lineNote(20, tick: 3840, type: "start", number: "16")
    let laterStop = lineNote(21, tick: 4800, type: "stop", number: "16")
    let ambiguousStart = lineNote(1, tick: 480, type: "start")
    let laterAmbiguousStop = lineNote(2, tick: 960, type: "stop")
    let invalidGroups = [
        [a], [b],
        [a, lineNote(1, tick: 960, type: "stop", number: "2")],
        [a, lineNote(1, tick: 960, type: "stop", part: "P2")],
        [a, lineNote(1, tick: 960, type: "stop", kind: .slide)],
        [lineNote(0, tick: 0, type: "start", number: "0"), b],
        [lineNote(0, tick: 0, type: "start", number: "17"), b],
        [lineNote(0, tick: 0, type: "start", number: "x"), b],
        [lineNote(0, tick: 0, type: "start", rest: true), b],
        [a, lineNote(1, tick: 0, type: "stop")],
        [a, lineNote(1, tick: 960, type: "continue")],
        [lineNote(0, tick: 0, type: "unknown"), b],
        [lineNote(0, tick: 0, type: "continue", kind: .wavyLine)],
    ]
    for notes in invalidGroups {
        let projection = ScoreNotationProjection(sourceNotes: notes + [laterStart, laterStop])
        let pairing = projection.noteLinePairing
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.endpoints.first?.sourceNoteID == laterStart.id)
        let invalidIDs = Set(notes.flatMap(\.performanceNotations).compactMap(\.sourceID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
        #expect(Set(projection.fallbacks.filter { $0.reason == .invalidNoteLineEndpoint }.compactMap(\.sourceNotationID)) == invalidIDs)
    }
    // A second start before a stop does not consume the first orphan.
    let recovered = ScoreNotationProjection(sourceNotes: [a, ambiguousStart, laterAmbiguousStop, laterStart, laterStop])
    #expect(recovered.noteLinePairing.spans.count == 2)
    #expect(recovered.noteLinePairing.invalidEndpoints.map(\.sourceNoteID) == [a.id])

    // A valid adjacent document association wins even if times overlap.
    let reversed = lineNote(0, tick: 960, type: "stop", kind: .slide)
    let beginning = lineNote(1, tick: 0, type: "start", kind: .slide)
    #expect(ScoreNotationProjection(sourceNotes: [reversed, beginning]).noteLinePairing.spans.count == 1)
}

@Test func noteLineOccurrenceMatchingDoesNotBridgeTruncatedOrAmbiguousVisits() throws {
    let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine)
    let middle = lineNote(1, tick: 960, type: "continue", kind: .wavyLine)
    let stop = lineNote(2, tick: 1920, type: "stop", kind: .wavyLine, staff: 2)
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
        performedOccurrences: Array((first + abandoned + second).reversed())).noteLinePairing
    #expect(pairing.spans.count == 1)
    #expect(pairing.occurrences.map { $0.visits.map(\.noteID) } == [first.map(\.id), second.map(\.id)])
    #expect(Set(pairing.unpairedVisits.map(\.noteID)) == Set(abandoned.map(\.id)))
    let duplicate = visit(middle, index: 3, tick: 960)
    let ambiguous = ScoreNotationProjection(sourceNotes: [start, middle, stop],
        performedOccurrences: first + [duplicate]).noteLinePairing
    #expect(ambiguous.occurrences.isEmpty)
    #expect(Set(ambiguous.unpairedVisits.map(\.noteID)) == Set((first + [duplicate]).map(\.id)))
}

@Test func barlineContinuationsBelongToUniqueOriginalSpansAndActualVisits() {
    let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine, number: "02")
    let stop = lineNote(1, tick: 1920, type: "stop", kind: .wavyLine, number: "2")
    let measure = ScoreSourceMeasureID(partID: "P1", sourceMeasureIndex: 0, sourceNumberToken: "1")
    func boundary(tick: Int, visit: Int = 0, ordinal: Int = 1, part: String = "P1",
                  type: String = "continue", number: String = "2", glyph: String = "wiggleTrillFast") -> ScoreBarlineLineContinuation {
        .init(measureOccurrenceID: .init(sourceMeasureID: .init(partID: part,
            sourceMeasureIndex: measure.sourceMeasureIndex, sourceNumberToken: measure.sourceNumberToken),
            occurrenceIndex: visit), barlineOrdinal: ordinal, elementOrdinal: 0,
            tick: tick, displayStaff: nil, attributes: ["type": type, "number": number, "smufl": glyph])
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
        sourceBarlineContinuations: [original], performedBarlineContinuations: [repeated, original]).noteLinePairing
    #expect(pairing.spans.first?.barlineContinuations == [original])
    #expect(pairing.occurrences.map(\.barlineVisits) == [[original], [repeated]])
    #expect(pairing.unresolvedBarlineContinuations.isEmpty && pairing.unpairedBarlineVisits.isEmpty)
    let incomplete = ScoreNotationProjection(sourceNotes: notes, performedOccurrences: visits,
        sourceBarlineContinuations: [original], performedBarlineContinuations: [repeated]).noteLinePairing
    #expect(incomplete.occurrences.map(\.barlineVisits) == [[repeated]])
    #expect(incomplete.unpairedVisits.count == 2)
    let duplicate = ScoreNotationProjection(sourceNotes: notes, performedOccurrences: visits,
        sourceBarlineContinuations: [original], performedBarlineContinuations: [original, original, repeated]).noteLinePairing
    #expect(duplicate.occurrences.map(\.barlineVisits) == [[repeated]])
    #expect(duplicate.unpairedBarlineVisits == [original, original])

    let invalid = [boundary(tick: 960, ordinal: 2, part: "P2"),
        boundary(tick: 960, ordinal: 3, type: "start"), boundary(tick: 960, ordinal: 4, number: "1"),
        boundary(tick: 960, ordinal: 5, glyph: "unknown"), boundary(tick: 0, ordinal: 6),
        boundary(tick: 2400, ordinal: 7)]
    let rejected = ScoreNotationProjection(sourceNotes: notes, sourceBarlineContinuations: invalid).noteLinePairing
    #expect(rejected.unresolvedBarlineContinuations == invalid)
    #expect(rejected.unpairedBarlineVisits == invalid)
    #expect(rejected.spans.first?.barlineContinuations.isEmpty == true)
    let collision = ScoreNotationProjection(sourceNotes: notes,
        sourceBarlineContinuations: [original, boundary(tick: 960, ordinal: 8)]).noteLinePairing
    #expect(collision.unresolvedBarlineContinuations.count == 2)
    #expect(collision.spans.first?.barlineContinuations.isEmpty == true)

    let otherStart = lineNote(2, tick: 480, type: "start", kind: .wavyLine, number: "2", staff: 2)
    let otherStop = lineNote(3, tick: 2400, type: "stop", kind: .wavyLine, number: "2", staff: 2)
    let overlapping = ScoreNotationProjection(sourceNotes: notes + [otherStart, otherStop],
        sourceBarlineContinuations: [original]).noteLinePairing
    #expect(overlapping.spans.count == 2)
    #expect(overlapping.unresolvedBarlineContinuations == [original])
}

@Test func noteLineGlyphNamesAndInvalidAppearanceRetainSourceDiagnostics() {
    #expect(ScoreNoteLineGlyph.allCases.count == 84)
    for glyph in ScoreNoteLineGlyph.allCases {
        let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine, attributes: ["smufl": glyph.rawValue])
        let stop = lineNote(1, tick: 960, type: "stop", kind: .wavyLine)
        #expect(ScoreNotationProjection(sourceNotes: [start, stop]).fallbacks.isEmpty)
    }
    for attributes in [["smufl": "wiggleUnrecognized"], ["line-type": "invalid"]] {
        let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine, attributes: attributes)
        let stop = lineNote(1, tick: 960, type: "stop", kind: .wavyLine)
        let projection = ScoreNotationProjection(sourceNotes: [start, stop])
        #expect(projection.noteLinePairing.spans.count == 1)
        #expect(projection.fallbacks.map(\.reason) == [.unsupportedNoteLineAppearance])
        #expect(projection.fallbacks.first?.sourceNotationID == start.performanceNotations.first?.sourceID)
    }
}

@Test func editorialNoteLinesPairOnlyWithTheirOwnReferenceState() {
    let reference = ScoreEditorial(level: .init(text: "Original", attributes: ["reference": "yes"]))
    for kind in [ScoreNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
        let a = lineNote(0, tick: 0, type: "start", kind: kind)
        let b = lineNote(1, tick: 480, type: "start", kind: kind, editorial: reference)
        let c = lineNote(2, tick: 960, type: "stop", kind: kind)
        let d = lineNote(3, tick: 1440, type: "stop", kind: kind, editorial: reference)
        let pairing = ScoreNotationProjection(sourceNotes: [a, b, c, d]).noteLinePairing
        #expect(pairing.spans.count == 2)
        #expect(pairing.spans.allSatisfy { Set($0.endpoints.map(\.isEditorialReference)).count == 1 })
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([a.id, c.id]))
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([b.id, d.id]))
        #expect(ScoreNotationProjection(sourceNotes: [a, d]).noteLinePairing.spans.isEmpty)
    }
}
