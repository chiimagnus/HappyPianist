import MusicCore
import Testing

private func curveNote(
    _ ordinal: Int, tick: Int, kind: ScoreCurvePairing.Kind, roles: [String],
    number: String? = "1", staff: Int = 1, voice: Int = 1, part: String = "P1",
    pitch: ScoreWrittenPitch? = .init(step: "C", octave: 4), visible: Bool = true,
    sourceElement: ScoreTieSourceElement = .notation, editorial: ScoreEditorial? = nil
) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: part, sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: staff, voice: voice, sourceOrdinal: ordinal)
    let attrs = roles.map { role -> [String: String] in
        var result = ["type": role]
        result["number"] = number
        return result
    }
    let ties = kind == .tie ? attrs.enumerated().map {
        ScoreTie(sourceID: .init(sourceNoteID: id, sourceOrdinal: $0.offset),
            sourceElement: sourceElement, attributes: $0.element, isPrintObjectVisible: visible)
    } : []
    let slurs = kind == .slur ? attrs.enumerated().map {
        ScoreSlur(sourceID: .init(sourceNoteID: id, sourceOrdinal: $0.offset),
            attributes: $0.element, isPrintObjectVisible: visible)
    } : []
    return .init(id: id, chordID: id, writtenOnTick: tick, writtenDurationTicks: 960,
        writtenPitch: pitch, writtenRhythm: .init(noteType: .quarter),
        appearance: .init(editorial: editorial), isRest: pitch == nil, staff: staff, voice: voice, ties: ties, slurs: slurs)
}

@Test func sourceCurvesUseNumberAndMusicalOrderAcrossStaffAndDocumentOrder() throws {
    for kind in [ScoreCurvePairing.Kind.tie, .slur] {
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
                    let projection = ScoreNotationProjection(sourceNotes: [stop, start, continuation])
                    let span = try #require(projection.curvePairing.spans.first)
                    #expect(projection.curvePairing.spans.count == 1)
                    #expect(span.endpoints.map(\.sourceNoteID) == [start.id, continuation.id, stop.id])
                    #expect(span.endpoints.map(\.isVisible) == [true, false, true])
                    #expect(span.endpoints.map { $0.attributes["number"] } == [String(number), "0" + String(number), String(number)])
                    #expect(projection.curvePairing.occurrences.count == 1)
                    #expect(projection.curvePairing.invalidEndpoints.isEmpty)
                    #expect(projection.fallbacks.isEmpty)
                }
            }
        }
    }
    let implicit = curveNote(0, tick: 0, kind: .slur, roles: ["start"], number: nil)
    let explicit = curveNote(1, tick: 960, kind: .slur, roles: ["stop"], number: "01")
    #expect(ScoreNotationProjection(sourceNotes: [implicit, explicit]).curvePairing.spans.count == 1)
}

@Test func curveSourceInvalidEndpointsNeverCreateUnboundedSpans() {
    for kind in [ScoreCurvePairing.Kind.tie, .slur] {
        let a = curveNote(0, tick: 0, kind: kind, roles: ["start"])
        let b = curveNote(1, tick: 960, kind: kind, roles: ["stop"])
        let invalid: [[ScoreNotationProjection.SourceNote]] = [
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
            let projection = ScoreNotationProjection(sourceNotes: notes)
            #expect(projection.curvePairing.spans.isEmpty)
            #expect(projection.curvePairing.occurrences.isEmpty)
            #expect(projection.curvePairing.invalidEndpoints.count == notes.count)
            #expect(projection.fallbacks.filter { $0.reason == .invalidCurveEndpoint }.count == notes.count)
        }
    }
    let start = curveNote(0, tick: 0, kind: .tie, roles: ["start"])
    let wrongPitch = curveNote(1, tick: 960, kind: .tie, roles: ["stop"], pitch: .init(step: "D", octave: 4))
    let rest = curveNote(1, tick: 960, kind: .tie, roles: ["stop"], pitch: nil)
    for stop in [wrongPitch, rest] {
        #expect(ScoreNotationProjection(sourceNotes: [start, stop]).curvePairing.invalidEndpoints.count == 2)
    }
}

@Test func localTiesAndSoundOnlyDeclarationsRemainDistinct() throws {
    let ring = curveNote(0, tick: 0, kind: .tie, roles: ["let-ring"], number: nil)
    let local = curveNote(1, tick: 960, kind: .tie, roles: ["start", "stop"], number: nil)
    let sound = curveNote(2, tick: 1920, kind: .tie, roles: ["start", "stop"],
        number: nil, sourceElement: .sound)
    let projection = ScoreNotationProjection(sourceNotes: [local, sound, ring])
    let pairing = projection.curvePairing
    #expect(pairing.spans.count == 2)
    #expect(pairing.spans.map { $0.endpoints.map(\.role) } == [[.letRing], [.start, .stop]])
    #expect(pairing.occurrences[0].visits.count == 1)
    #expect(pairing.occurrences[1].visits.map(\.noteID) == Array(repeating: .init(sourceID: local.id, occurrenceIndex: 0), count: 2))
    #expect(pairing.invalidEndpoints.isEmpty && projection.fallbacks.isEmpty)
}

@Test func curveVisitsDoNotBridgeAbandonedRepeatOrAmbiguousOccurrence() {
    let start = curveNote(0, tick: 0, kind: .tie, roles: ["start"])
    let middle = curveNote(1, tick: 960, kind: .tie, roles: ["continue"])
    let stop = curveNote(2, tick: 1920, kind: .tie, roles: ["stop"])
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
        performedOccurrences: Array((first + abandoned + second).reversed())).curvePairing
    #expect(pairing.occurrences.map { $0.visits.map(\.noteID) } == [first.map(\.id), second.map(\.id)])
    #expect(Set(pairing.unpairedVisits.map(\.noteID)) == Set(abandoned.map(\.id)))
    let duplicate = visit(middle, index: 3, tick: 960)
    let ambiguous = ScoreNotationProjection(sourceNotes: notes,
        performedOccurrences: first + [duplicate]).curvePairing
    #expect(ambiguous.occurrences.isEmpty)
    #expect(Set(ambiguous.unpairedVisits.map(\.noteID)) == Set((first + [duplicate]).map(\.id)))
}

@Test func impliedTieNumberUsesVoiceAndUniquePitchWithoutGuessing() throws {
    let start = curveNote(0, tick: 0, kind: .tie, roles: ["start"], number: nil)
    let crossVoice = curveNote(1, tick: 960, kind: .tie, roles: ["stop"], number: "16", staff: 2, voice: 2)
    let unique = ScoreNotationProjection(sourceNotes: [crossVoice, start]).curvePairing
    #expect(unique.spans.count == 1)
    #expect(unique.invalidEndpoints.isEmpty)

    let a = curveNote(0, tick: 0, kind: .tie, roles: ["start"], number: nil)
    let b = curveNote(1, tick: 0, kind: .tie, roles: ["start"], number: nil, staff: 2, voice: 2)
    let c = curveNote(2, tick: 960, kind: .tie, roles: ["stop"], number: nil)
    let d = curveNote(3, tick: 960, kind: .tie, roles: ["stop"], number: nil, staff: 2, voice: 2)
    let independent = ScoreNotationProjection(sourceNotes: [d, b, c, a]).curvePairing
    #expect(independent.spans.count == 2)
    #expect(independent.spans.allSatisfy { $0.endpoints[0].sourceNoteID.voice == $0.endpoints[1].sourceNoteID.voice })
    let uncertainStop = curveNote(4, tick: 960, kind: .tie, roles: ["stop"], number: nil, voice: 3)
    let uncertain = ScoreNotationProjection(sourceNotes: [a, b, uncertainStop]).curvePairing
    #expect(uncertain.spans.isEmpty)
    #expect(uncertain.invalidEndpoints.count == 3)
}

@Test func reusedSlurNumbersAndOutOfOrderContinuationUseWrittenIntervals() throws {
    let a = curveNote(0, tick: 0, kind: .slur, roles: ["start"])
    let b = curveNote(1, tick: 1920, kind: .slur, roles: ["stop"])
    let c = curveNote(2, tick: 0, kind: .slur, roles: ["start"], staff: 2, voice: 2)
    let d = curveNote(3, tick: 960, kind: .slur, roles: ["stop"], staff: 2, voice: 2)
    let e = curveNote(4, tick: 1440, kind: .slur, roles: ["continue"], staff: 2)
    let pairing = ScoreNotationProjection(sourceNotes: [e, d, c, b, a]).curvePairing
    #expect(pairing.spans.count == 2)
    #expect(pairing.invalidEndpoints.isEmpty)
    let first = try #require(pairing.spans.first { $0.endpoints.first?.sourceNoteID == a.id })
    #expect(first.endpoints.map(\.sourceNoteID) == [a.id, e.id, b.id])
}

@Test func editorialCurvesPairOnlyWithTheirOwnReferenceState() {
    let reference = ScoreEditorial(level: .init(text: "Original", attributes: ["reference": "yes"]))
    for kind in [ScoreCurvePairing.Kind.tie, .slur] {
        let a = curveNote(0, tick: 0, kind: kind, roles: ["start"])
        let b = curveNote(1, tick: 480, kind: kind, roles: ["start"], editorial: reference)
        let c = curveNote(2, tick: 960, kind: kind, roles: ["stop"])
        let d = curveNote(3, tick: 1440, kind: kind, roles: ["stop"], editorial: reference)
        let pairing = ScoreNotationProjection(sourceNotes: [a, b, c, d]).curvePairing
        #expect(pairing.spans.count == 2)
        #expect(pairing.spans.allSatisfy { Set($0.endpoints.map(\.isEditorialReference)).count == 1 })
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([a.id, c.id]))
        #expect(pairing.spans.map { $0.endpoints.map(\.sourceNoteID) }.contains([b.id, d.id]))
        #expect(ScoreNotationProjection(sourceNotes: [a, d]).curvePairing.spans.isEmpty)
    }
}
