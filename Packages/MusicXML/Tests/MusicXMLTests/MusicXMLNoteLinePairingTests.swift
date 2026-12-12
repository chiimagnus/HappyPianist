@testable import MusicXML
import Testing

private func lineNote(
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

@Test func noteLineSourcePairingPreservesNumberDocumentOrderAndVisibility() throws {
    for kind in [MusicXMLNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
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
                        let projection = MusicXMLNoteLinePairing(notes: notes)
                        let pairing = projection
                        let span = try #require(pairing.spans.first)
                        #expect(pairing.spans.count == 1)
                        #expect(span.kind == kind)
                        #expect(span.endpoints.map(\.sourceNoteID) == (kind == .wavyLine ? [start.sourceID!, continuation.sourceID!, stop.sourceID!] : [start.sourceID!, stop.sourceID!]))
                        #expect(span.isVisible == (startVisible || stopVisible))
                        #expect(pairing.invalidEndpoints.isEmpty)
                    }
                }
            }
        }
    }
    let implicitStart = lineNote(0, tick: 0, type: "start", number: nil)
    let explicitStop = lineNote(1, tick: 960, type: "stop", number: "01")
    #expect(MusicXMLNoteLinePairing(notes: [implicitStart, explicitStop]).spans.count == 1)
}

@Test func noteLineNumberReuseAndMalformedSpansKeepOnlyUnambiguousAssociations() throws {
    let a = lineNote(0, tick: 0, type: "start")
    let b = lineNote(1, tick: 960, type: "stop")
    let c = lineNote(2, tick: 0, type: "start", staff: 2)
    let d = lineNote(3, tick: 960, type: "stop", staff: 2)
    let valid = MusicXMLNoteLinePairing(notes: [d, b, c, a])
    #expect(Set(valid.spans.map { $0.endpoints[0].sourceNoteID }) == [a.sourceID!, c.sourceID!])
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
        let projection = MusicXMLNoteLinePairing(notes: notes + [laterStart, laterStop])
        let pairing = projection
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.endpoints.first?.sourceNoteID == laterStart.sourceID!)
        let invalidIDs = Set(notes.flatMap(\.performanceNotations).compactMap(\.sourceID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
    }
    // A second start before a stop does not consume the first orphan.
    let recovered = MusicXMLNoteLinePairing(notes: [a, ambiguousStart, laterAmbiguousStop, laterStart, laterStop])
    #expect(recovered.spans.count == 2)
    #expect(recovered.invalidEndpoints.map(\.sourceNoteID) == [a.sourceID!])

    // A valid adjacent document association wins even if times overlap.
    let reversed = lineNote(0, tick: 960, type: "stop", kind: .slide)
    let beginning = lineNote(1, tick: 0, type: "start", kind: .slide)
    #expect(MusicXMLNoteLinePairing(notes: [reversed, beginning]).spans.count == 1)
}

@Test func barlineContinuationsBelongToUniqueOriginalSourceSpans() {
    let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine, number: "02")
    let stop = lineNote(1, tick: 1920, type: "stop", kind: .wavyLine, number: "2")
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
    let rejected = MusicXMLNoteLinePairing(notes: notes, sourceBarlineContinuations: invalid)
    #expect(rejected.unresolvedBarlineContinuations == invalid)
    #expect(rejected.spans.first?.barlineContinuations.isEmpty == true)
    let collision = MusicXMLNoteLinePairing(notes: notes,
        sourceBarlineContinuations: [original, boundary(tick: 960, ordinal: 8)])
    #expect(collision.unresolvedBarlineContinuations.count == 2)
    #expect(collision.spans.first?.barlineContinuations.isEmpty == true)

    let otherStart = lineNote(2, tick: 480, type: "start", kind: .wavyLine, number: "2", staff: 2)
    let otherStop = lineNote(3, tick: 2400, type: "stop", kind: .wavyLine, number: "2", staff: 2)
    let overlapping = MusicXMLNoteLinePairing(notes: notes + [otherStart, otherStop],
        sourceBarlineContinuations: [original])
    #expect(overlapping.spans.count == 2)
    #expect(overlapping.unresolvedBarlineContinuations == [original])
}

@Test func noteLineGlyphNamesAndInvalidAppearanceRetainSourceDiagnostics() {
    #expect(MusicXMLNoteLineSymbol.allCases.count == 84)
    for glyph in MusicXMLNoteLineSymbol.allCases {
        let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine, attributes: ["smufl": glyph.rawValue])
        let stop = lineNote(1, tick: 960, type: "stop", kind: .wavyLine)
        let pairing = MusicXMLNoteLinePairing(notes: [start, stop])
        #expect(pairing.spans.first?.endpoints.first?.notation.noteLineSymbol == glyph)
        #expect(start.performanceNotations.allSatisfy { $0.hasSupportedNoteLineAppearance })
    }
    for attributes in [["smufl": "wiggleUnrecognized"], ["line-type": "invalid"]] {
        let start = lineNote(0, tick: 0, type: "start", kind: .wavyLine, attributes: attributes)
        let stop = lineNote(1, tick: 960, type: "stop", kind: .wavyLine)
        let projection = MusicXMLNoteLinePairing(notes: [start, stop])
        #expect(projection.spans.count == 1)
        #expect(start.performanceNotations.allSatisfy { !$0.hasSupportedNoteLineAppearance })
        #expect(projection.spans.first?.endpoints.first?.notation.sourceID == start.performanceNotations.first?.sourceID)
    }
}

@Test func editorialNoteLinesPairOnlyWithTheirOwnReferenceState() {
    let reference = MusicXMLEditorial(level: .init(text: "Original", attributes: ["reference": "yes"]))
    for kind in [MusicXMLNoteLinePairing.Kind.glissando, .slide, .wavyLine] {
        let a = lineNote(0, tick: 0, type: "start", kind: kind)
        let b = lineNote(1, tick: 480, type: "start", kind: kind, editorial: reference)
        let c = lineNote(2, tick: 960, type: "stop", kind: kind)
        let d = lineNote(3, tick: 1440, type: "stop", kind: kind, editorial: reference)
        let pairing = MusicXMLNoteLinePairing(notes: [a, b, c, d])
        #expect(pairing.spans.count == 2)
        #expect(pairing.spans.allSatisfy { Set($0.endpoints.map(\.isEditorialReference)).count == 1 })
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([a.sourceID!, c.sourceID!]))
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([b.sourceID!, d.sourceID!]))
        #expect(MusicXMLNoteLinePairing(notes: [a, d]).spans.isEmpty)
    }
}
