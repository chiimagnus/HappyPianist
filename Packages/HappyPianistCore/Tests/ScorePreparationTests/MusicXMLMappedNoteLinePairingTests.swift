import MusicCore
@testable import MusicXML
@testable import ScorePreparation
import Testing

private func mappedLineNote(
    _ ordinal: Int, tick: Int, type: String?, kind: MusicXMLNoteLinePairing.Kind = .glissando,
    number: String? = "1", staff: Int = 1, voice: Int = 1, part: String = "P1",
    measure: Int = 0, visible: Bool = true, rest: Bool = false, attributes: [String: String] = [:],
    editorial: MusicXMLEditorial? = nil
) -> MusicXMLNoteEvent {
    let id = MusicXMLNoteID(partID: part, sourceMeasureIndex: measure,
        sourceMeasureNumberToken: String(measure + 1), staff: staff, voice: voice, sourceOrdinal: ordinal)
    let marks: [MusicXMLPerformanceNotation] = type.map { type in
        [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0),
            kind: kind == .glissando ? .glissando : .other, rawElementToken: kind.rawValue,
            typeToken: type, numberToken: number, placementToken: attributes["placement"],
            textToken: nil, attributes: attributes, isPrintObjectVisible: visible)]
    } ?? []
    return .init(sourceID: id, partID: part, measureNumber: measure + 1, tick: tick, durationTicks: 960,
        writtenPitch: rest ? nil : .init(step: "C", octave: 4, alter: 0),
        writtenRhythm: .init(noteType: .quarter, dotCount: 0,
            duration: .init(units: nil, divisions: .init(unitsPerQuarter: 3840))),
        appearance: .init(editorial: editorial), isRest: rest, isChord: false,
        staff: staff, voice: voice, performanceNotations: marks)
}

@Test func mappedNoteLineSourcePairingPreservesNumberDocumentOrderAndVisibility() throws {
    for kind in [MusicXMLNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
        for number in 1...16 {
            for crossStaff in [false, true] {
                for reversedDocumentOrder in [false, true] {
                    for (startVisible, stopVisible) in [(true, true), (false, true), (true, false), (false, false)] {
                        let start = mappedLineNote(reversedDocumentOrder ? 2 : 0, tick: 0, type: "start",
                            kind: kind, number: String(number), staff: 1, visible: startVisible)
                        let stop = mappedLineNote(reversedDocumentOrder ? 0 : 2, tick: 1920, type: "stop",
                            kind: kind, number: String(number), staff: crossStaff ? 2 : 1,
                            voice: crossStaff ? 2 : 1, visible: stopVisible)
                        let continuation = mappedLineNote(1, tick: 960, type: "continue", kind: kind,
                            number: String(number), staff: 1, visible: false)
                        let notes = kind == .wavyLine ? [stop, continuation, start] : [stop, start]
                        let projection = try mappedAssociationProjection(notes: notes)
                        let pairing = projection.noteLinePairing
                        let span = try #require(pairing.spans.first)
                        #expect(pairing.spans.count == 1 && pairing.occurrences.count == 1)
                        #expect(span.kind == MusicXMLCoreMapping.noteLineKind(kind))
                        #expect(span.endpoints.map(\.sourceNoteID) == (kind == .wavyLine ? [mappedAssociationNoteID(start), mappedAssociationNoteID(continuation), mappedAssociationNoteID(stop)] : [mappedAssociationNoteID(start), mappedAssociationNoteID(stop)]))
                        #expect(span.isVisible == (startVisible || stopVisible))
                        #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
                    }
                }
            }
        }
    }
    let implicitStart = mappedLineNote(0, tick: 0, type: "start", number: nil)
    let explicitStop = mappedLineNote(1, tick: 960, type: "stop", number: "01")
    #expect(try mappedAssociationProjection(notes: [implicitStart, explicitStop]).noteLinePairing.spans.count == 1)
}

@Test func mappedNoteLineNumberReuseAndMalformedSpansKeepOnlyUnambiguousAssociations() throws {
    let a = mappedLineNote(0, tick: 0, type: "start")
    let b = mappedLineNote(1, tick: 960, type: "stop")
    let c = mappedLineNote(2, tick: 0, type: "start", staff: 2)
    let d = mappedLineNote(3, tick: 960, type: "stop", staff: 2)
    let valid = try mappedAssociationProjection(notes: [d, b, c, a]).noteLinePairing
    #expect(Set(valid.spans.map { $0.endpoints[0].sourceNoteID }) == [mappedAssociationNoteID(a), mappedAssociationNoteID(c)])
    #expect(valid.spans.allSatisfy { $0.endpoints[0].sourceNoteID.staff == $0.endpoints[1].sourceNoteID.staff })

    let laterStart = mappedLineNote(20, tick: 3840, type: "start", number: "16")
    let laterStop = mappedLineNote(21, tick: 4800, type: "stop", number: "16")
    let ambiguousStart = mappedLineNote(1, tick: 480, type: "start")
    let laterAmbiguousStop = mappedLineNote(2, tick: 960, type: "stop")
    let invalidGroups = [
        [a], [b],
        [a, mappedLineNote(1, tick: 960, type: "stop", number: "2")],
        [a, mappedLineNote(1, tick: 960, type: "stop", part: "P2")],
        [a, mappedLineNote(1, tick: 960, type: "stop", kind: .slide)],
        [mappedLineNote(0, tick: 0, type: "start", number: "0"), b],
        [mappedLineNote(0, tick: 0, type: "start", number: "17"), b],
        [mappedLineNote(0, tick: 0, type: "start", number: "x"), b],
        [mappedLineNote(0, tick: 0, type: "start", rest: true), b],
        [a, mappedLineNote(1, tick: 0, type: "stop")],
        [a, mappedLineNote(1, tick: 960, type: "continue")],
        [mappedLineNote(0, tick: 0, type: "unknown"), b],
        [mappedLineNote(0, tick: 0, type: "continue", kind: .wavyLine)],
    ]
    for notes in invalidGroups {
        let projection = try mappedAssociationProjection(notes: notes + [laterStart, laterStop])
        let pairing = projection.noteLinePairing
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.endpoints.first?.sourceNoteID == mappedAssociationNoteID(laterStart))
        let invalidIDs = Set(notes.flatMap(\.performanceNotations).compactMap(\.sourceID).map(MusicXMLCoreMapping.notationID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
        #expect(Set(projection.fallbacks.filter { $0.reason == .invalidNoteLineEndpoint }.compactMap(\.sourceNotationID)) == invalidIDs)
    }
    // A second start before a stop does not consume the first orphan.
    let recovered = try mappedAssociationProjection(notes: [a, ambiguousStart, laterAmbiguousStop, laterStart, laterStop])
    #expect(recovered.noteLinePairing.spans.count == 2)
    #expect(recovered.noteLinePairing.invalidEndpoints.map(\.sourceNoteID) == [mappedAssociationNoteID(a)])

    // A valid adjacent document association wins even if times overlap.
    let reversed = mappedLineNote(0, tick: 960, type: "stop", kind: .slide)
    let beginning = mappedLineNote(1, tick: 0, type: "start", kind: .slide)
    #expect(try mappedAssociationProjection(notes: [reversed, beginning]).noteLinePairing.spans.count == 1)
}

@Test func mappedBarlineContinuationsBelongToUniqueOriginalSourceSpans() throws {
    let start = mappedLineNote(0, tick: 0, type: "start", kind: .wavyLine, number: "02")
    let stop = mappedLineNote(1, tick: 1920, type: "stop", kind: .wavyLine, number: "2")
    let measure = MusicXMLMeasureID(partID: "P1", sourceMeasureIndex: 0, sourceNumberToken: "1")
    func boundary(tick: Int, visit: Int = 0, ordinal: Int = 1, part: String = "P1",
                  type: String = "continue", number: String = "2", glyph: String = "wiggleTrillFast") -> MusicXMLBarlineLineContinuation {
        .init(measureOccurrenceID: .init(sourceMeasureID: .init(partID: part,
            sourceMeasureIndex: measure.sourceMeasureIndex, sourceNumberToken: measure.sourceNumberToken),
            occurrenceIndex: visit), barlineOrdinal: ordinal, elementOrdinal: 0,
            tick: tick, content: .init(element: .init(name: "wavy-line",
                attributes: ["type": type, "number": number, "smufl": glyph])))
    }
    let original = boundary(tick: 960)
    let notes = [start, stop]

    let invalid = [boundary(tick: 960, ordinal: 2, part: "P2"),
        boundary(tick: 960, ordinal: 3, type: "start"), boundary(tick: 960, ordinal: 4, number: "1"),
        boundary(tick: 960, ordinal: 5, glyph: "unknown"), boundary(tick: 0, ordinal: 6),
        boundary(tick: 2400, ordinal: 7)]
    let rejected = try mappedAssociationProjection(notes: notes, sourceBarlineContinuations: invalid).noteLinePairing
    let expectedInvalid = invalid.map { boundary in
        MusicXMLCoreMapping.barlineContinuation(boundary,
            displayStaff: boundary.measureOccurrenceID.sourceMeasureID.partID == "P1" ? 1 : nil)
    }
    #expect(expectedInvalid.map(\.displayStaff) == [nil, 1, 1, 1, 1, 1])
    #expect(rejected.unresolvedBarlineContinuations == expectedInvalid)
    #expect(rejected.unpairedBarlineVisits == expectedInvalid)
    #expect(rejected.spans.first?.barlineContinuations.isEmpty == true)
    let collision = try mappedAssociationProjection(notes: notes,
        sourceBarlineContinuations: [original, boundary(tick: 960, ordinal: 8)]).noteLinePairing
    #expect(collision.unresolvedBarlineContinuations.count == 2)
    #expect(collision.spans.first?.barlineContinuations.isEmpty == true)

    let otherStart = mappedLineNote(2, tick: 480, type: "start", kind: .wavyLine, number: "2", staff: 2)
    let otherStop = mappedLineNote(3, tick: 2400, type: "stop", kind: .wavyLine, number: "2", staff: 2)
    let overlapping = try mappedAssociationProjection(notes: notes + [otherStart, otherStop],
        sourceBarlineContinuations: [original]).noteLinePairing
    #expect(overlapping.spans.count == 2)
    #expect(overlapping.unresolvedBarlineContinuations == [mappedAssociationBoundary(original)])
}

@Test func mappedNoteLineGlyphNamesAndInvalidAppearanceRetainSourceDiagnostics() throws {
    #expect(ScoreNoteLineGlyph.allCases.count == 84)
    for glyph in ScoreNoteLineGlyph.allCases {
        let start = mappedLineNote(0, tick: 0, type: "start", kind: .wavyLine, attributes: ["smufl": glyph.rawValue])
        let stop = mappedLineNote(1, tick: 960, type: "stop", kind: .wavyLine)
        #expect(try mappedAssociationProjection(notes: [start, stop]).fallbacks.isEmpty)
    }
    for attributes in [["smufl": "wiggleUnrecognized"], ["line-type": "invalid"]] {
        let start = mappedLineNote(0, tick: 0, type: "start", kind: .wavyLine, attributes: attributes)
        let stop = mappedLineNote(1, tick: 960, type: "stop", kind: .wavyLine)
        let projection = try mappedAssociationProjection(notes: [start, stop])
        #expect(projection.noteLinePairing.spans.count == 1)
        #expect(projection.fallbacks.map(\.reason) == [.unsupportedNoteLineAppearance])
        #expect(projection.fallbacks.first?.sourceNotationID == start.performanceNotations.first?.sourceID.map(MusicXMLCoreMapping.notationID))
    }
}

@Test func mappedEditorialNoteLinesPairOnlyWithTheirOwnReferenceState() throws {
    let reference = MusicXMLEditorial(level: .init(text: "Original", attributes: ["reference": "yes"]))
    for kind in [MusicXMLNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
        let a = mappedLineNote(0, tick: 0, type: "start", kind: kind)
        let b = mappedLineNote(1, tick: 480, type: "start", kind: kind, editorial: reference)
        let c = mappedLineNote(2, tick: 960, type: "stop", kind: kind)
        let d = mappedLineNote(3, tick: 1440, type: "stop", kind: kind, editorial: reference)
        let pairing = try mappedAssociationProjection(notes: [a, b, c, d]).noteLinePairing
        #expect(pairing.spans.count == 2)
        #expect(pairing.spans.allSatisfy { Set($0.endpoints.map(\.isEditorialReference)).count == 1 })
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([mappedAssociationNoteID(a), mappedAssociationNoteID(c)]))
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([mappedAssociationNoteID(b), mappedAssociationNoteID(d)]))
        #expect(try mappedAssociationProjection(notes: [a, d]).noteLinePairing.spans.isEmpty)
    }
}
