@testable import MusicXML
import Testing

private func doubleNote(_ ordinal: Int, tick: Int, role: String? = nil, count: String = "2",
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

@Test func doubleTremoloSourcePairingKeepsAllCountsAndVisibility() throws {
    for count in 0...8 {
        for startVisible in [true, false] {
            for stopVisible in [true, false] {
                let start = doubleNote(0, tick: 0, role: "start", count: String(count), staff: 2, visible: startVisible)
                let stop = doubleNote(0, tick: 960, role: "stop", count: String(count), measure: 1, visible: stopVisible)
                let projection = MusicXMLDoubleTremoloPairing(notes: [stop, start])
                let pairing = projection
                let span = try #require(pairing.spans.first)
                #expect(pairing.spans.count == 1)
                #expect(span.startChordID == start.sourceID! && span.stopChordID == stop.sourceID!)
                #expect(span.strokes == count)
                #expect(span.isVisible == (startVisible || stopVisible))
                #expect(pairing.invalidEndpoints.isEmpty)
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
        [start, doubleNote(2, tick: 0, role: "start", count: "3", chord: start.sourceID!), stop],
        [start, doubleNote(2, tick: 0, role: "stop", chord: start.sourceID!), stop]
    ]
    for invalid in cases {
        let validStart = doubleNote(10, tick: 3840, role: "start")
        let validStop = doubleNote(11, tick: 4800, role: "stop")
        let projection = MusicXMLDoubleTremoloPairing(notes: invalid + [validStart, validStop])
        let pairing = projection
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.startChordID == validStart.sourceID!)
        let invalidIDs = Set(invalid.flatMap(\.performanceNotations).compactMap(\.sourceID))
        #expect(Set(pairing.invalidEndpoints.compactMap { $0.notation.sourceID }) == invalidIDs)
    }
}
