import MusicCore
@testable import MusicXML
@testable import ScorePreparation
import Testing

private func mappedDoubleNote(_ ordinal: Int, tick: Int, role: String? = nil, count: String = "2",
                        staff: Int = 1, voice: Int = 1, part: String = "P1", measure: Int = 0,
                        visible: Bool = true, rest: Bool = false, chord: MusicXMLNoteID? = nil,
                        grace: Bool = false, cue: Bool = false) -> MusicXMLNoteEvent {
    let id = MusicXMLNoteID(partID: part, sourceMeasureIndex: measure, sourceMeasureNumberToken: String(measure + 1),
        staff: staff, voice: voice, sourceOrdinal: ordinal)
    let marks: [MusicXMLPerformanceNotation] = role.map { role in
        [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0), kind: .tremolo,
            rawElementToken: "tremolo", typeToken: role, numberToken: nil, placementToken: nil,
            textToken: count, attributes: [:], isPrintObjectVisible: visible)]
    } ?? []
    return .init(sourceID: id, partID: part, measureNumber: measure + 1, tick: tick, durationTicks: 960,
        writtenPitch: rest ? nil : .init(step: "C", octave: 4, alter: 0),
        writtenRhythm: .init(noteType: .half, dotCount: 0,
            duration: .init(units: nil, divisions: .init(unitsPerQuarter: 3840))),
        isRest: rest, isChord: chord != nil && chord != id, isGrace: grace, isCue: cue,
        staff: staff, voice: voice, performanceNotations: marks)
}

@Test func mappedDoubleTremoloSourcePairingKeepsAllCountsAndVisibility() throws {
    for count in 0...8 {
        for startVisible in [true, false] {
            for stopVisible in [true, false] {
                let start = mappedDoubleNote(0, tick: 0, role: "start", count: String(count), staff: 2, visible: startVisible)
                let stop = mappedDoubleNote(0, tick: 960, role: "stop", count: String(count), measure: 1, visible: stopVisible)
                let projection = try mappedAssociationProjection(notes: [stop, start])
                let pairing = projection.doubleTremoloPairing
                let span = try #require(pairing.spans.first)
                #expect(pairing.spans.count == 1 && pairing.occurrences.count == 1)
                #expect(span.startChordID == mappedAssociationNoteID(start) && span.stopChordID == mappedAssociationNoteID(stop))
                #expect(span.strokes == count)
                #expect(span.isVisible == (startVisible || stopVisible))
                #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
            }
        }
    }
}

@Test func mappedDoubleTremoloRejectsInvalidAndConflictingEndpointsWithoutConsumingValidNeighbors() throws {
    let start = mappedDoubleNote(0, tick: 0, role: "start")
    let stop = mappedDoubleNote(1, tick: 960, role: "stop")
    let ordinary = mappedDoubleNote(1, tick: 960)
    let cases = [
        [start], [stop],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", count: "3")],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", count: "-1")],
        [mappedDoubleNote(0, tick: 0, role: "start", count: "9"), stop],
        [mappedDoubleNote(0, tick: 0, role: "start", count: "x"), stop],
        [start, mappedDoubleNote(2, tick: 1920, role: "stop")],
        [start, ordinary, mappedDoubleNote(2, tick: 1920, role: "stop")],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", rest: true)],
        [mappedDoubleNote(0, tick: 0, role: "start", rest: true), stop],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", voice: 2)],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", part: "P2")],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", grace: true)],
        [start, mappedDoubleNote(1, tick: 960, role: "stop", cue: true)],
        [start, mappedDoubleNote(2, tick: 0, role: "start", count: "3", chord: start.sourceID!), stop],
        [start, mappedDoubleNote(2, tick: 0, role: "stop", chord: start.sourceID!), stop]
    ]
    for invalid in cases {
        let validStart = mappedDoubleNote(10, tick: 3840, role: "start")
        let validStop = mappedDoubleNote(11, tick: 4800, role: "stop")
        let projection = try mappedAssociationProjection(notes: invalid + [validStart, validStop])
        let pairing = projection.doubleTremoloPairing
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.startChordID == mappedAssociationNoteID(validStart))
        let invalidIDs = Set(invalid.flatMap(\.performanceNotations).compactMap(\.sourceID).map(MusicXMLCoreMapping.notationID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
        #expect(Set(projection.fallbacks.filter { $0.reason == .invalidDoubleTremoloEndpoint }.compactMap(\.sourceNotationID)) == invalidIDs)
    }
    // Explicit already-bound chord membership in [start, stop, member] remains
    // covered by Core's original-order binding test; MusicXML uses predecessor membership.
}
