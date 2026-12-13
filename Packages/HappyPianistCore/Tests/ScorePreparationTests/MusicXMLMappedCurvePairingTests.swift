import MusicCore
@testable import MusicXML
@testable import ScorePreparation
import Testing

private func mappedCurveNote(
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

@Test func mappedSourceCurvesUseNumberAndMusicalOrderAcrossStaffAndDocumentOrder() throws {
    for kind in [MusicXMLCurvePairing.Kind.tie, .slur] {
        for number in 1...16 {
            for crossStaff in [false, true] {
                for reversed in [false, true] {
                    let start = mappedCurveNote(reversed ? 2 : 0, tick: 0, kind: kind, roles: ["start"],
                        number: String(number))
                    let continuation = mappedCurveNote(1, tick: 960, kind: kind, roles: ["continue"],
                        number: "0" + String(number), staff: crossStaff ? 2 : 1,
                        voice: crossStaff ? 2 : 1, visible: false)
                    let stop = mappedCurveNote(reversed ? 0 : 2, tick: 1920, kind: kind, roles: ["stop"],
                        number: String(number), staff: crossStaff ? 2 : 1, voice: crossStaff ? 2 : 1,
                        pitch: .init(step: "B", octave: 3, alter: 1))
                    let projection = try mappedAssociationProjection(notes: [stop, start, continuation])
                    let span = try #require(projection.curvePairing.spans.first)
                    #expect(projection.curvePairing.spans.count == 1)
                    #expect(span.endpoints.map(\.sourceNoteID) == [mappedAssociationNoteID(start), mappedAssociationNoteID(continuation), mappedAssociationNoteID(stop)])
                    #expect(span.endpoints.map(\.isVisible) == [true, false, true])
                    #expect(span.endpoints.map { $0.numberToken } == [String(number), "0" + String(number), String(number)])
                    #expect(projection.curvePairing.occurrences.count == 1)
                    #expect(projection.curvePairing.invalidEndpoints.isEmpty)
                    #expect(projection.fallbacks.isEmpty)
                }
            }
        }
    }
    let implicit = mappedCurveNote(0, tick: 0, kind: .slur, roles: ["start"], number: nil)
    let explicit = mappedCurveNote(1, tick: 960, kind: .slur, roles: ["stop"], number: "01")
    #expect(try mappedAssociationProjection(notes: [implicit, explicit]).curvePairing.spans.count == 1)
}

@Test func mappedCurveSourceInvalidEndpointsNeverCreateUnboundedSpans() throws {
    for kind in [MusicXMLCurvePairing.Kind.tie, .slur] {
        let a = mappedCurveNote(0, tick: 0, kind: kind, roles: ["start"])
        let b = mappedCurveNote(1, tick: 960, kind: kind, roles: ["stop"])
        let invalid: [[MusicXMLNoteEvent]] = [
            [a], [b],
            [a, mappedCurveNote(1, tick: 960, kind: kind, roles: ["stop"], number: "2")],
            [a, mappedCurveNote(1, tick: 960, kind: kind, roles: ["stop"], part: "P2")],
            [a, mappedCurveNote(1, tick: 960, kind: kind, roles: ["continue"])],
            [a, mappedCurveNote(1, tick: 0, kind: kind, roles: ["stop"])],
            [mappedCurveNote(0, tick: 0, kind: kind, roles: ["start"], number: "0"), b],
            [mappedCurveNote(0, tick: 0, kind: kind, roles: ["start"], number: "17"), b],
            [mappedCurveNote(0, tick: 0, kind: kind, roles: ["start"], number: "bad"), b],
            [mappedCurveNote(0, tick: 0, kind: kind, roles: ["unknown"]), b]
        ]
        for notes in invalid {
            let projection = try mappedAssociationProjection(notes: notes)
            #expect(projection.curvePairing.spans.isEmpty)
            #expect(projection.curvePairing.occurrences.isEmpty)
            #expect(projection.curvePairing.invalidEndpoints.count == notes.count)
            #expect(projection.fallbacks.filter { $0.reason == .invalidCurveEndpoint }.count == notes.count)
        }
    }
    let start = mappedCurveNote(0, tick: 0, kind: .tie, roles: ["start"])
    let wrongPitch = mappedCurveNote(1, tick: 960, kind: .tie, roles: ["stop"], pitch: .init(step: "D", octave: 4, alter: 0))
    let rest = mappedCurveNote(1, tick: 960, kind: .tie, roles: ["stop"], pitch: nil)
    for stop in [wrongPitch, rest] {
        #expect(try mappedAssociationProjection(notes: [start, stop]).curvePairing.invalidEndpoints.count == 2)
    }
}

@Test func mappedLocalTiesAndSoundOnlyDeclarationsRemainDistinct() throws {
    let ring = mappedCurveNote(0, tick: 0, kind: .tie, roles: ["let-ring"], number: nil)
    let local = mappedCurveNote(1, tick: 960, kind: .tie, roles: ["start", "stop"], number: nil)
    let sound = mappedCurveNote(2, tick: 1920, kind: .tie, roles: ["start", "stop"],
        number: nil, sourceElement: .sound)
    let projection = try mappedAssociationProjection(notes: [local, sound, ring])
    let pairing = projection.curvePairing
    #expect(pairing.spans.count == 2)
    #expect(pairing.spans.map { $0.endpoints.map(\.role) } == [[.letRing], [.start, .stop]])
    #expect(pairing.occurrences[0].visits.count == 1)
    #expect(pairing.occurrences[1].visits.map(\.noteID) == Array(repeating: .init(sourceID: mappedAssociationNoteID(local), occurrenceIndex: 0), count: 2))
    #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
}

@Test func mappedImpliedTieNumberUsesVoiceAndUniquePitchWithoutGuessing() throws {
    let start = mappedCurveNote(0, tick: 0, kind: .tie, roles: ["start"], number: nil)
    let crossVoice = mappedCurveNote(1, tick: 960, kind: .tie, roles: ["stop"], number: "16", staff: 2, voice: 2)
    let unique = try mappedAssociationProjection(notes: [crossVoice, start]).curvePairing
    #expect(unique.spans.count == 1)
    #expect(unique.invalidEndpoints.isEmpty)

    let a = mappedCurveNote(0, tick: 0, kind: .tie, roles: ["start"], number: nil)
    let b = mappedCurveNote(1, tick: 0, kind: .tie, roles: ["start"], number: nil, staff: 2, voice: 2)
    let c = mappedCurveNote(2, tick: 960, kind: .tie, roles: ["stop"], number: nil)
    let d = mappedCurveNote(3, tick: 960, kind: .tie, roles: ["stop"], number: nil, staff: 2, voice: 2)
    let independent = try mappedAssociationProjection(notes: [d, b, c, a]).curvePairing
    #expect(independent.spans.count == 2)
    #expect(independent.spans.allSatisfy { $0.endpoints[0].sourceNoteID.voice == $0.endpoints[1].sourceNoteID.voice })
    let uncertainStop = mappedCurveNote(4, tick: 960, kind: .tie, roles: ["stop"], number: nil, voice: 3)
    let uncertain = try mappedAssociationProjection(notes: [a, b, uncertainStop]).curvePairing
    #expect(uncertain.spans.isEmpty)
    #expect(uncertain.invalidEndpoints.count == 3)
}

@Test func mappedReusedSlurNumbersAndOutOfOrderContinuationUseWrittenIntervals() throws {
    let a = mappedCurveNote(0, tick: 0, kind: .slur, roles: ["start"])
    let b = mappedCurveNote(1, tick: 1920, kind: .slur, roles: ["stop"])
    let c = mappedCurveNote(2, tick: 0, kind: .slur, roles: ["start"], staff: 2, voice: 2)
    let d = mappedCurveNote(3, tick: 960, kind: .slur, roles: ["stop"], staff: 2, voice: 2)
    let e = mappedCurveNote(4, tick: 1440, kind: .slur, roles: ["continue"], staff: 2)
    let pairing = try mappedAssociationProjection(notes: [e, d, c, b, a]).curvePairing
    #expect(pairing.spans.count == 2)
    #expect(pairing.invalidEndpoints.isEmpty)
    let first = try #require(pairing.spans.first { $0.endpoints.first?.sourceNoteID == mappedAssociationNoteID(a) })
    #expect(first.endpoints.map(\.sourceNoteID) == [mappedAssociationNoteID(a), mappedAssociationNoteID(e), mappedAssociationNoteID(b)])
}

@Test func mappedEditorialCurvesPairOnlyWithTheirOwnReferenceState() throws {
    let reference = MusicXMLEditorial(level: .init(text: "Original", attributes: ["reference": "yes"]))
    for kind in [MusicXMLCurvePairing.Kind.tie, .slur] {
        let a = mappedCurveNote(0, tick: 0, kind: kind, roles: ["start"])
        let b = mappedCurveNote(1, tick: 480, kind: kind, roles: ["start"], editorial: reference)
        let c = mappedCurveNote(2, tick: 960, kind: kind, roles: ["stop"])
        let d = mappedCurveNote(3, tick: 1440, kind: kind, roles: ["stop"], editorial: reference)
        let pairing = try mappedAssociationProjection(notes: [a, b, c, d]).curvePairing
        #expect(pairing.spans.count == 2)
        #expect(pairing.spans.allSatisfy { Set($0.endpoints.map(\.isEditorialReference)).count == 1 })
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([mappedAssociationNoteID(a), mappedAssociationNoteID(c)]))
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([mappedAssociationNoteID(b), mappedAssociationNoteID(d)]))
        #expect(try mappedAssociationProjection(notes: [a, d]).curvePairing.spans.isEmpty)
    }
}
