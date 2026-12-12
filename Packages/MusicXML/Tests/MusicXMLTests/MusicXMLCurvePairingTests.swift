@testable import MusicXML
import Testing

private func curveNote(
    _ ordinal: Int, tick: Int, kind: MusicXMLCurvePairing.Kind, roles: [String],
    number: String? = "1", staff: Int = 1, voice: Int = 1, part: String = "P1",
    pitch: MusicXMLPitch? = .init(step: "C", octave: 4, alter: 0), visible: Bool = true,
    sourceElement: MusicXMLTieSourceElement = .notation, editorial: MusicXMLEditorial? = nil
) -> MusicXMLNoteEvent {
    let id = MusicXMLNoteID(partID: part, sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: staff, voice: voice, sourceOrdinal: ordinal)
    let attrs = roles.map { role -> [String: String] in
        var result = ["type": role]
        result["number"] = number
        return result
    }
    let ties = kind == .tie ? attrs.enumerated().map {
        MusicXMLTie(sourceID: .init(sourceNoteID: id, sourceOrdinal: $0.offset),
            sourceElement: sourceElement, attributes: $0.element, isPrintObjectVisible: visible)
    } : []
    let slurs = kind == .slur ? attrs.enumerated().map {
        MusicXMLSlur(sourceID: .init(sourceNoteID: id, sourceOrdinal: $0.offset),
            attributes: $0.element, isPrintObjectVisible: visible)
    } : []
    return .init(sourceID: id, partID: part, measureNumber: 1, tick: tick, durationTicks: 960,
        writtenPitch: pitch,
        writtenRhythm: .init(noteType: .quarter, dotCount: 0,
            duration: .init(units: nil, divisions: .init(unitsPerQuarter: 3840))),
        appearance: .init(editorial: editorial), isRest: pitch == nil, isChord: false,
        ties: ties, slurs: slurs, staff: staff, voice: voice)
}

@Test func sourceCurvesUseNumberAndMusicalOrderAcrossStaffAndDocumentOrder() throws {
    for kind in [MusicXMLCurvePairing.Kind.tie, .slur] {
        for number in 1...16 {
            for crossStaff in [false, true] {
                for reversed in [false, true] {
                    let start = curveNote(reversed ? 2 : 0, tick: 0, kind: kind, roles: ["start"],
                        number: String(number))
                    let continuation = curveNote(1, tick: 960, kind: kind, roles: ["continue"],
                        number: "0" + String(number), staff: crossStaff ? 2 : 1,
                        voice: crossStaff ? 2 : 1, visible: false)
                    let stop = curveNote(reversed ? 0 : 2, tick: 1920, kind: kind, roles: ["stop"],
                        number: String(number), staff: crossStaff ? 2 : 1, voice: crossStaff ? 2 : 1,
                        pitch: .init(step: "B", octave: 3, alter: 1))
                    let projection = MusicXMLCurvePairing(notes: [stop, start, continuation])
                    let span = try #require(projection.spans.first)
                    #expect(projection.spans.count == 1)
                    #expect(span.endpoints.map(\.sourceNoteID) == [start.sourceID!, continuation.sourceID!, stop.sourceID!])
                    #expect(span.endpoints.map(\.isVisible) == [true, false, true])
                    #expect(span.endpoints.map { $0.numberToken } == [String(number), "0" + String(number), String(number)])
                    #expect(projection.invalidEndpoints.isEmpty)
                }
            }
        }
    }
    let implicit = curveNote(0, tick: 0, kind: .slur, roles: ["start"], number: nil)
    let explicit = curveNote(1, tick: 960, kind: .slur, roles: ["stop"], number: "01")
    #expect(MusicXMLCurvePairing(notes: [implicit, explicit]).spans.count == 1)
}

@Test func curveSourceInvalidEndpointsNeverCreateUnboundedSpans() {
    for kind in [MusicXMLCurvePairing.Kind.tie, .slur] {
        let a = curveNote(0, tick: 0, kind: kind, roles: ["start"])
        let b = curveNote(1, tick: 960, kind: kind, roles: ["stop"])
        let invalid: [[MusicXMLNoteEvent]] = [
            [a], [b],
            [a, curveNote(1, tick: 960, kind: kind, roles: ["stop"], number: "2")],
            [a, curveNote(1, tick: 960, kind: kind, roles: ["stop"], part: "P2")],
            [a, curveNote(1, tick: 960, kind: kind, roles: ["continue"])],
            [a, curveNote(1, tick: 0, kind: kind, roles: ["stop"])],
            [curveNote(0, tick: 0, kind: kind, roles: ["start"], number: "0"), b],
            [curveNote(0, tick: 0, kind: kind, roles: ["start"], number: "17"), b],
            [curveNote(0, tick: 0, kind: kind, roles: ["start"], number: "bad"), b],
            [curveNote(0, tick: 0, kind: kind, roles: ["unknown"]), b]
        ]
        for notes in invalid {
            let projection = MusicXMLCurvePairing(notes: notes)
            #expect(projection.spans.isEmpty)
            #expect(projection.invalidEndpoints.count == notes.count)
        }
    }
    let start = curveNote(0, tick: 0, kind: .tie, roles: ["start"])
    let wrongPitch = curveNote(1, tick: 960, kind: .tie, roles: ["stop"], pitch: .init(step: "D", octave: 4, alter: 0))
    let rest = curveNote(1, tick: 960, kind: .tie, roles: ["stop"], pitch: nil)
    for stop in [wrongPitch, rest] {
        #expect(MusicXMLCurvePairing(notes: [start, stop]).invalidEndpoints.count == 2)
    }
}

@Test func localTiesAndSoundOnlyDeclarationsRemainDistinct() throws {
    let ring = curveNote(0, tick: 0, kind: .tie, roles: ["let-ring"], number: nil)
    let local = curveNote(1, tick: 960, kind: .tie, roles: ["start", "stop"], number: nil)
    let sound = curveNote(2, tick: 1920, kind: .tie, roles: ["start", "stop"],
        number: nil, sourceElement: .sound)
    let projection = MusicXMLCurvePairing(notes: [local, sound, ring])
    let pairing = projection
    #expect(pairing.spans.count == 2)
    #expect(pairing.spans.map { $0.endpoints.map(\.role) } == [[.letRing], [.start, .stop]])
    #expect(pairing.invalidEndpoints.isEmpty)
}

@Test func impliedTieNumberUsesVoiceAndUniquePitchWithoutGuessing() throws {
    let start = curveNote(0, tick: 0, kind: .tie, roles: ["start"], number: nil)
    let crossVoice = curveNote(1, tick: 960, kind: .tie, roles: ["stop"], number: "16", staff: 2, voice: 2)
    let unique = MusicXMLCurvePairing(notes: [crossVoice, start])
    #expect(unique.spans.count == 1)
    #expect(unique.invalidEndpoints.isEmpty)

    let a = curveNote(0, tick: 0, kind: .tie, roles: ["start"], number: nil)
    let b = curveNote(1, tick: 0, kind: .tie, roles: ["start"], number: nil, staff: 2, voice: 2)
    let c = curveNote(2, tick: 960, kind: .tie, roles: ["stop"], number: nil)
    let d = curveNote(3, tick: 960, kind: .tie, roles: ["stop"], number: nil, staff: 2, voice: 2)
    let independent = MusicXMLCurvePairing(notes: [d, b, c, a])
    #expect(independent.spans.count == 2)
    #expect(independent.spans.allSatisfy { $0.endpoints[0].sourceNoteID.voice == $0.endpoints[1].sourceNoteID.voice })
    let uncertainStop = curveNote(4, tick: 960, kind: .tie, roles: ["stop"], number: nil, voice: 3)
    let uncertain = MusicXMLCurvePairing(notes: [a, b, uncertainStop])
    #expect(uncertain.spans.isEmpty)
    #expect(uncertain.invalidEndpoints.count == 3)
}

@Test func reusedSlurNumbersAndOutOfOrderContinuationUseWrittenIntervals() throws {
    let a = curveNote(0, tick: 0, kind: .slur, roles: ["start"])
    let b = curveNote(1, tick: 1920, kind: .slur, roles: ["stop"])
    let c = curveNote(2, tick: 0, kind: .slur, roles: ["start"], staff: 2, voice: 2)
    let d = curveNote(3, tick: 960, kind: .slur, roles: ["stop"], staff: 2, voice: 2)
    let e = curveNote(4, tick: 1440, kind: .slur, roles: ["continue"], staff: 2)
    let pairing = MusicXMLCurvePairing(notes: [e, d, c, b, a])
    #expect(pairing.spans.count == 2)
    #expect(pairing.invalidEndpoints.isEmpty)
    let first = try #require(pairing.spans.first { $0.endpoints.first?.sourceNoteID == a.sourceID! })
    #expect(first.endpoints.map(\.sourceNoteID) == [a.sourceID!, e.sourceID!, b.sourceID!])
}

@Test func editorialCurvesPairOnlyWithTheirOwnReferenceState() {
    let reference = MusicXMLEditorial(level: .init(text: "Original", attributes: ["reference": "yes"]))
    for kind in [MusicXMLCurvePairing.Kind.tie, .slur] {
        let a = curveNote(0, tick: 0, kind: kind, roles: ["start"])
        let b = curveNote(1, tick: 480, kind: kind, roles: ["start"], editorial: reference)
        let c = curveNote(2, tick: 960, kind: kind, roles: ["stop"])
        let d = curveNote(3, tick: 1440, kind: kind, roles: ["stop"], editorial: reference)
        let pairing = MusicXMLCurvePairing(notes: [a, b, c, d])
        #expect(pairing.spans.count == 2)
        #expect(pairing.spans.allSatisfy { Set($0.endpoints.map(\.isEditorialReference)).count == 1 })
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([a.sourceID!, c.sourceID!]))
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([b.sourceID!, d.sourceID!]))
        #expect(MusicXMLCurvePairing(notes: [a, d]).spans.isEmpty)
    }
}
