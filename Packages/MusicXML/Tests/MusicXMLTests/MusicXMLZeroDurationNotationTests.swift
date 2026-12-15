import Foundation
import MusicXML
import Testing

struct MusicXMLZeroDurationNotationTests {
    @Test(arguments: [false, true], [1, 2])
    func zeroLengthMeasuresKeepTheirOwnStaffStateAndBarlineOrder(timewise: Bool, count: Int) throws {
        var bodies: [String] = []
        for index in 0..<count {
            bodies.append("""
            <attributes>\(index == 0 ? "<divisions>1</divisions><staves>4</staves>" : "")
            <staff-details number="3"><staff-lines>\(9 - 2 * index)</staff-lines><staff-size>\(125 - 25 * index)</staff-size></staff-details></attributes>
            <note><grace/><pitch><step>G</step><octave>4</octave></pitch><voice>3</voice><type>eighth</type><staff>3</staff>
            \(index == 0 ? "<notations><ornaments><wavy-line type=\"start\" number=\"1\"/></ornaments></notations>" : "")</note>
            <barline location="right"><wavy-line type="continue" number="1"/></barline>
            """)
        }
        bodies.append("""
        <attributes><staff-details number="3"><staff-lines>5</staff-lines><staff-size>75</staff-size></staff-details></attributes>
        <note><rest/><duration>1</duration><voice>3</voice><type>quarter</type><staff>3</staff></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>3</voice><type>quarter</type><staff>3</staff>
        <notations><ornaments><wavy-line type="stop" number="1"/></ornaments></notations></note>
        """)
        let score = try zeroNotationScore(bodies, timewise: timewise, fixture: "staff-\(count)")
        #expect(score.measures.map(\.startTick) == Array(repeating: 0, count: count + 1))
        #expect(score.measures.map(\.endTick) == Array(repeating: 0, count: count) + [7680])
        let timeline = try MusicXMLStaffLayoutTimeline(measures: score.measures,
            attributes: score.writtenAttributes, notes: score.notes)
        for index in 0..<count {
            let state = timeline.definition(measure: score.measures[index].sourceMeasureID, offset: 0, staff: 3)
            #expect(state.isPresent && state.lineCount == 9 - 2 * index)
            #expect(state.staffSizePercent == Double(125 - 25 * index))
        }
        let restored = timeline.definition(measure: score.measures[count].sourceMeasureID, offset: 0, staff: 3)
        #expect(restored.isPresent && restored.lineCount == 5 && restored.staffSizePercent == 75)
        let visits = try timeline.performedSpans(measures: score.measures)
        #expect(Set(visits.map { $0.source.measure }) == Set(score.measures.map(\.sourceMeasureID)))
        let pairing = MusicXMLNoteLinePairing(notes: score.notes,
            sourceBarlineContinuations: score.writtenBarlines.flatMap(\.lineContinuations))
        #expect(pairing.invalidEndpoints.isEmpty && pairing.unresolvedBarlineContinuations.isEmpty)
        let span = try #require(pairing.spans.first)
        #expect(span.barlineContinuations.map { $0.sourceID.measure.sourceMeasureIndex } == score.measures.prefix(count).map(\.sourceMeasureIndex))
        #expect(Set(span.barlineContinuations.map(\.sourceID)).count == count)
        print("ZERO_SOURCE_ORDER|timewise=\(timewise)|count=\(count)|notes=\(score.notes.map { $0.sourceReference?.partwiseElementPath ?? [] })|attributes=\(score.writtenAttributes.map { $0.sourceReference?.partwiseElementPath ?? [] })|barlines=\(score.writtenBarlines.map { $0.sourceReference?.partwiseElementPath ?? [] })")
    }

    @Test(arguments: [false, true])
    func graceEndpointsAtOneTickUseDistinctWrittenSourceOrder(timewise: Bool) throws {
        let notes = ["start", "continue", "stop"].map { role in
            "<note><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type>"
                + "<notations><ornaments><wavy-line type=\"\(role)\" number=\"1\"/></ornaments></notations></note>"
        }.joined()
        let score = try zeroNotationScore(["<attributes><divisions>1</divisions></attributes>" + notes], timewise: timewise, fixture: "endpoints")
        #expect(score.notes.count == 3 && score.notes.allSatisfy { $0.tick == 0 && $0.durationTicks == 0 })
        let pairing = MusicXMLNoteLinePairing(notes: score.notes)
        #expect(pairing.invalidEndpoints.isEmpty)
        #expect(pairing.spans.count == 1)
        #expect(pairing.spans.first?.endpoints.map { $0.sourceNoteID.sourceOrdinal } == [0, 1, 2])
        #expect(score.notes.allSatisfy { $0.sourceID != nil && $0.performedID != nil && $0.sourceReference != nil })
    }
    @Test(arguments: [false, true])
    func graceStaffChangesAtOneTickKeepEachSourceState(timewise: Bool) throws {
        let body = ["regular", "alternate", "regular"].map { kind in
            "<attributes><staff-details><staff-type>\(kind)</staff-type></staff-details></attributes>"
                + "<note><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type></note>"
        }.joined()
        let score = try zeroNotationScore([body], timewise: timewise, fixture: "classification")
        #expect(score.notes.map(\.staffTypeToken) == ["regular", "alternate", "regular"])
        #expect(score.notes.map(\.isSoundingNote) == [true, false, true])
        #expect(score.measures.count == 1 && score.measures[0].startTick == score.measures[0].endTick)
        #expect(score.notes.allSatisfy { $0.tick == 0 && $0.durationTicks == 0 })
    }

    @Test(arguments: [false, true])
    func structuralVisitsKeepGraceNotesInTheirZeroLengthMeasure(timewise: Bool) throws {
        let grace = "<note><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type></note>"
        let ordinary = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
        let score = try zeroNotationScore([
            "<attributes><divisions>1</divisions></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>" + grace,
            ordinary + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        ], timewise: timewise, fixture: "repeat")
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
        #expect(result.didExpand && result.approximationReason == nil)
        #expect(result.score.measures.map(\.sourceMeasureID) == score.measures.map(\.sourceMeasureID) + score.measures.map(\.sourceMeasureID))
        #expect(result.score.measures.map(\.startTick) == [0, 0, 3840, 3840])
        #expect(result.score.measures.map(\.endTick) == [0, 3840, 3840, 7680])
        let measureIDs = Set(result.score.measures.map(\.occurrenceID))
        let graceNotes = result.score.notes.filter(\.isGrace)
        #expect(graceNotes.count == 2 && result.score.notes.count == 4)
        for note in graceNotes {
            let id = try #require(note.performedID)
            let source = id.sourceID
            let owner = MusicXMLMeasureOccurrenceID(sourceMeasureID: .init(partID: source.partID,
                sourceMeasureIndex: source.sourceMeasureIndex, sourceNumberToken: source.sourceMeasureNumberToken),
                occurrenceIndex: id.occurrenceIndex)
            #expect(measureIDs.contains(owner))
            #expect(result.score.measures.first { $0.occurrenceID == owner }?.measureNumber == note.measureNumber)
        }
        #expect(graceNotes.compactMap { $0.performedID?.occurrenceIndex } == [0, 2])
        #expect(graceNotes.map(\.tick) == [0, 3840])
        print("ZERO_STRUCTURAL_VISITS|timewise=\(timewise)|notes=\(result.score.notes.compactMap(\.performedID))|measures=\(result.score.measures.map(\.occurrenceID))")
    }

    @Test(arguments: [false, true], [1, 2])
    func simultaneousPartsKeepGraceNotesWhenOnlyOneLocalMeasureIsZero(timewise: Bool, pointPartCount: Int) throws {
        let attributes = "<attributes><divisions>1</divisions><staves>4</staves></attributes>"
        let ordinary = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
        let grace = [1, 4].map { staff in
            "<note><grace/><pitch><step>G</step><octave>3</octave></pitch><type>eighth</type><staff>\(staff)</staff></note>"
        }.joined()
        let forward = "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
        let backward = "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        let partIDs = (1...(pointPartCount + 1)).map { "P\($0)" }
        let list = "<part-list>" + partIDs.map { "<score-part id=\"\($0)\"><part-name>Piano</part-name></score-part>" }.joined() + "</part-list>"
        let bodies = partIDs.map { id in (id, attributes + forward + (id == "P1" ? ordinary : grace) + backward) }
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise
            ? "<measure number=\"1\" implicit=\"yes\">" + bodies.map { "<part id=\"\($0.0)\">\($0.1)</part>" }.joined() + "</measure>"
            : bodies.map { "<part id=\"\($0.0)\"><measure number=\"1\" implicit=\"yes\">\($0.1)</measure></part>" }.joined()
        let data = Data("<\(root) version=\"4.0\">\(list)\(body)</\(root)>".utf8)
        if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_STAFF_LAYOUT_EVIDENCE"] {
            try data.write(to: URL(fileURLWithPath: directory).appending(path: "zero-parts-\(pointPartCount)-\(timewise).musicxml"))
        }
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        #expect(score.measures.map { $0.endTick - $0.startTick } == [3840] + Array(repeating: 0, count: pointPartCount))
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score, includedPartIDs: Set(partIDs))
        print("ZERO_SPLIT_PARTS|timewise=\(timewise)|expanded=\(result.didExpand)|reason=\(String(describing: result.approximationReason))|notes=\(result.score.notes.compactMap(\.performedID))|measures=\(result.score.measures.map(\.occurrenceID))")
        #expect(result.didExpand && result.approximationReason == nil)
        #expect(result.score.notes.count == 2 * (1 + 2 * pointPartCount))
        #expect(result.score.notes.filter(\.isGrace).count == 4 * pointPartCount)
        for visit in 0..<2 {
            let notes = result.score.notes.filter { $0.performedID?.occurrenceIndex == visit }
            #expect(notes.compactMap(\.sourceID) == score.notes.compactMap(\.sourceID))
            #expect(notes.map(\.staff) == score.notes.map(\.staff))
            #expect(notes.map(\.sourceReference) == score.notes.map(\.sourceReference))
            #expect(notes.map(\.writtenPitch) == score.notes.map(\.writtenPitch))
            #expect(notes.map(\.writtenRhythm) == score.notes.map(\.writtenRhythm))
            #expect(notes.map(\.tick) == Array(repeating: visit * 3840, count: score.notes.count))
            for note in notes {
                let owner = result.score.measures.first { $0.partID == note.partID && $0.occurrenceIndex == visit }
                #expect(owner?.sourceMeasureID == note.sourceID?.measureID)
                #expect(owner?.measureNumber == note.measureNumber)
            }
        }
    }

    @Test(arguments: [false, true])
    func lowResolutionOrdinaryDurationUsesExistingParserAdmission(timewise: Bool) throws {
        let body = "<attributes><divisions>256</divisions></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>1024th</type></note>"
        #expect(throws: MusicXMLParserError.invalidWrittenRhythm(.invalidDuration)) {
            try zeroNotationScore([body], timewise: timewise, fixture: "low-tpq", ticksPerQuarter: 1)
        }
        let admitted = try zeroNotationScore([body], timewise: timewise, fixture: "normal-tpq")
        #expect(admitted.notes.count == 1 && admitted.notes[0].durationTicks == 15 && !admitted.notes[0].isGrace)
    }

    @Test(arguments: [false, true])
    func zeroLengthVisitsComposeThroughCurrentRepeatAndJumpTraversals(timewise: Bool) throws {
        let grace = "<note><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type></note>"
        func ordinary(_ step: String) -> String {
            "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
        }
        let score = try zeroNotationScore([
            "<attributes><divisions>1</divisions></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>" + grace,
            ordinary("D") + "<barline><repeat direction=\"backward\" after-jump=\"no\"/></barline>",
            ordinary("E") + "<sound dacapo=\"yes\"/>", ordinary("F") + "<sound fine=\"yes\"/>"
        ], timewise: timewise, fixture: "composed-visits")
        let expander = MusicXMLStructureExpander()
        let repeats = expander.expandRepeatAndEndingIfPossible(score: score)
        #expect(repeats.notes.compactMap(\.writtenPitch?.step) == ["G", "D", "G", "D", "E", "F"])
        let composed = expander.expandSoundJumpsIfPossible(score: repeats)
        #expect(composed.didExpand && composed.approximationReason == nil)
        #expect(composed.score.notes.compactMap(\.writtenPitch?.step) == ["G", "D", "G", "D", "E", "G", "D", "G", "D", "E", "F"])
        #expect(Set(composed.score.notes.compactMap(\.performedID)).count == composed.score.notes.count)
        #expect(composed.score.source == score.source)
        let twice = expander.expandStructureIfPossible(score: composed.score)
        #expect(!twice.didExpand && twice.score == composed.score)
        print("ZERO_COMPOSED|timewise=\(timewise)|notes=\(composed.score.notes.compactMap(\.performedID))")
    }

    @Test(arguments: [false, true])
    func zeroLengthTransposeQueriesKeepTheirWrittenOwner(timewise: Bool) throws {
        let score = try zeroNotationScore([
            "<attributes><divisions>1</divisions><transpose><chromatic>-12</chromatic></transpose></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline><note><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type></note>",
            "<attributes><transpose><chromatic>0</chromatic></transpose></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note><barline><repeat direction=\"backward\"/></barline>"
        ], timewise: timewise, fixture: "transpose")
        #expect(score.notes.map { score.effectiveTranspose(for: $0)?.chromatic } == [-12, 0])
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
        #expect(result.didExpand && result.approximationReason == nil)
        #expect(result.score.notes.map { result.score.effectiveTranspose(for: $0)?.chromatic } == [-12, 0, -12, 0])
        #expect(result.score.notes.map(\.writtenPitch) == score.notes.map(\.writtenPitch) + score.notes.map(\.writtenPitch))
        print("ZERO_TRANSPOSE|timewise=\(timewise)|sourceWritten=\(score.notes.map(\.writtenPitch))|performedWritten=\(result.score.notes.map(\.writtenPitch))")
    }

    @Test(arguments: [false, true])
    func zeroLengthDirectionAndAttributeVisitsKeepTheirActualOwner(timewise: Bool) throws {
        let first = """
        <attributes><divisions>1</divisions><key><fifths>-3</fifths></key><time><beats>3</beats><beat-type>8</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <direction placement="above"><direction-type><words color="#FF0000">zero</words></direction-type>
        <direction-type><wedge type="crescendo" number="1" color="#FF0000"/></direction-type>
        <direction-type><octave-shift type="up" size="8" number="1"/></direction-type>
        <direction-type><dynamics><f/></dynamics></direction-type><sound tempo="90"/></direction>
        <note><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type><notations><fermata/></notations></note>
        """
        let second = """
        <attributes><key><fifths>2</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
        <note><rest/><duration>1</duration><type>quarter</type></note>
        <direction><direction-type><wedge type="stop" number="1" color="#FF0000"/></direction-type>
        <direction-type><octave-shift type="stop" size="8" number="1"/></direction-type></direction>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <barline location="right"><repeat direction="backward"/></barline>
        """
        let score = try zeroNotationScore([first, second], timewise: timewise, fixture: "directions")
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
        #expect(result.didExpand && result.approximationReason == nil)
        let actual = result.score
        let measure = score.measures[0].sourceMeasureID
        let originals = score.writtenDirections.filter { $0.sourceID.sourceMeasureIndex == measure.sourceMeasureIndex }
        let expectedDirections = [(0, 0), (2, 7680)].flatMap { occurrence, tick in
            originals.map { original in
                var visit = original
                visit.performedOccurrenceIndex = occurrence
                visit.tick = tick
                visit.measureStartTick = tick
                return visit
            }
        }
        #expect(actual.writtenDirections.filter { $0.sourceID.sourceMeasureIndex == measure.sourceMeasureIndex } == expectedDirections)
        #expect(actual.tempoEvents.map(\.performedOccurrenceIndex) == [0, 2])
        #expect(actual.wordsEvents.map(\.performedOccurrenceIndex) == [0, 2])
        #expect(actual.dynamicEvents.map(\.performedOccurrenceIndex) == [0, 2])
        #expect(actual.writtenFermataEvents.map(\.performedOccurrenceIndex) == [0, 2])
        #expect(actual.octaveShiftEvents.filter { $0.kind == .up }.map(\.performedOccurrenceIndex) == [0, 2])
        #expect(actual.writtenWedgeEvents.filter { $0.kind == .crescendoStart }.map(\.performedOccurrenceIndex) == [0, 2])
        let ownerIDs = actual.measures.filter { $0.sourceMeasureID == measure }.map(\.occurrenceID)
        #expect(actual.clefEvents.filter { $0.signToken == "F" }.compactMap(\.measureOccurrenceID) == ownerIDs)
        #expect(actual.keySignatureEvents.filter { $0.fifths == -3 }.compactMap(\.measureOccurrenceID) == ownerIDs)
        #expect(actual.timeSignatureEvents.filter { $0.meter.components[0].beatType == 8 }.compactMap(\.measureOccurrenceID) == ownerIDs)
        #expect(actual.notes.filter(\.isGrace).map(\.tick) == [0, 7680])
        print("ZERO_DIRECTION_OWNERS|timewise=\(timewise)|tempo=\(actual.tempoEvents.map(\.performedOccurrenceIndex))|words=\(actual.wordsEvents.map(\.performedOccurrenceIndex))|dynamics=\(actual.dynamicEvents.map(\.performedOccurrenceIndex))|fermata=\(actual.writtenFermataEvents.map(\.performedOccurrenceIndex))|wedge=\(actual.writtenWedgeEvents.map(\.performedOccurrenceIndex))")
    }
}

private func zeroNotationScore(_ bodies: [String], timewise: Bool, fixture: String, ticksPerQuarter: Int = 3840) throws -> MusicXMLScore {
    let root = timewise ? "score-timewise" : "score-partwise"
    let list = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let measures = bodies.enumerated().map { index, body in
        let content = timewise ? "<part id=\"P1\">\(body)</part>" : body
        return "<measure number=\"\(index + 1)\" implicit=\"yes\">\(content)</measure>"
    }.joined()
    let body = timewise ? measures : "<part id=\"P1\">\(measures)</part>"
    let data = Data("<\(root) version=\"4.0\">\(list)\(body)</\(root)>".utf8)
    if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_STAFF_LAYOUT_EVIDENCE"] {
        try data.write(to: URL(fileURLWithPath: directory).appending(path: "zero-\(fixture)-\(timewise ? "timewise" : "partwise").musicxml"))
    }
    let score = try MusicXMLParser(ticksPerQuarter: ticksPerQuarter).parse(data: data)
    #expect(score.source?.originalData == data)
    return score
}

extension MusicXMLZeroDurationNotationTests {
    @Test(arguments: [false, true])
    func missingLocalPartVisitDoesNotRestoreUnownedAttributes(timewise: Bool) throws {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
        func attributes(_ sign: String, _ fifths: Int) -> String {
            "<attributes><divisions>1</divisions><key><fifths>\(fifths)</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>\(sign)</sign><line>\(sign == "F" ? 4 : 2)</line></clef></attributes>"
        }
        let upper = [attributes("G", 0) + note,
            note + "<sound tocoda=\"C\"/>", note + "<sound dacapo=\"yes\"/>", "<sound coda=\"C\"/>" + note]
        let lower = [attributes("F", -3) + "<note><grace/><pitch><step>G</step><octave>3</octave></pitch><type>eighth</type></note>",
            attributes("G", 2) + note, attributes("C", 4) + note]
        let source = try localVisitParts([upper, lower], timewise: timewise, fixture: "missing-local")
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source, primaryPartID: "R", includedPartIDs: ["R", "L"])
        #expect(result.didExpand && result.approximationReason == nil)
        let actual = result.score
        let visits = actual.measures.filter { $0.partID == "R" }
        #expect(visits.map(\.sourceMeasureIndex) == [1, 2, 3, 1, 2, 4])
        let last = try #require(visits.last)
        #expect(!actual.measures.contains { $0.partID == "L" && $0.occurrenceIndex == last.occurrenceIndex })
        #expect(actual.notes.allSatisfy { $0.partID != "L" || $0.performedOccurrenceIndex != last.occurrenceIndex })
        #expect(actual.clefEvents.filter { $0.scope.partID == "L" && $0.tick >= last.startTick }.isEmpty)
        #expect(actual.keySignatureEvents.filter { $0.scope.partID == "L" && $0.tick >= last.startTick }.isEmpty)
        #expect(actual.timeSignatureEvents.filter { $0.scope.partID == "L" && $0.tick >= last.startTick }.isEmpty)
        print("ZERO_MISSING_LOCAL|\(timewise)|visits=\(visits.map(\.sourceMeasureIndex))|leftClefs=\(actual.clefEvents.filter { $0.scope.partID == "L" }.map { "\($0.tick):\(String(describing: $0.measureOccurrenceID))" })")
    }

    @Test(arguments: [false, true])
    func localPartCurrentMeasureNumbersOwnPedalsAndSoundDirectives(timewise: Bool) throws {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
        let attributes = "<attributes><divisions>1</divisions></attributes>"
        let upper = [attributes + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
            note + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"]
        let lower = [attributes + "<sound segno=\"L1\" damper-pedal=\"yes\"/>" + note,
            "<sound segno=\"L2\" damper-pedal=\"no\"/>" + note]
        var current = try localVisitParts([upper, lower], timewise: timewise, fixture: "edited-local-numbers")
        let retainedSource = current.source
        let sourcePedals = current.pedalEvents.filter { $0.partID == "L" }
        let sourceSounds = current.soundDirectives.filter { $0.partID == "L" }
        #expect(sourcePedals.count == 2 && sourceSounds.count == 2)
        current.measures = current.measures.map { m in
            guard m.partID == "L" else { return m }
            return .init(partID: m.partID, measureNumber: m.measureNumber + 40,
                sourceMeasureIndex: m.sourceMeasureIndex, sourceMeasureNumberToken: m.sourceMeasureNumberToken,
                occurrenceIndex: m.occurrenceIndex, startTick: m.startTick, endTick: m.endTick,
                repeatPass: m.repeatPass, sourceReference: m.sourceReference)
        }
        current.soundDirectives = current.soundDirectives.map {
            var event = $0; if event.partID == "L" { event.measureNumber += 40 }; return event
        }
        current.pedalEvents = current.pedalEvents.map { event in
            guard event.partID == "L" else { return event }
            return .init(sourceID: event.sourceID, performedOccurrenceIndex: event.performedOccurrenceIndex,
                partID: event.partID, measureNumber: event.measureNumber + 40, tick: event.tick,
                kind: event.kind, controller: event.controller, value: event.value, timeOnlyPasses: event.timeOnlyPasses,
                staff: event.staff, placementToken: event.placementToken)
        }
        let actual = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: current,
            primaryPartID: "R", includedPartIDs: ["R", "L"])
        #expect(actual.source == retainedSource)
        #expect(actual.measures.filter { $0.partID == "R" }.map(\.sourceMeasureIndex) == [1, 2, 1, 2])
        let pedals = actual.pedalEvents.filter { $0.partID == "L" }
        let sounds = actual.soundDirectives.filter { $0.partID == "L" }
        #expect(pedals.map(\.sourceID) == (sourcePedals + sourcePedals).map(\.sourceID))
        #expect(sounds.map(\.sourceID) == (sourceSounds + sourceSounds).map(\.sourceID))
        #expect(pedals.map(\.measureNumber) == [1, 2, 3, 4] && pedals.map(\.tick) == [0, 4, 8, 12])
        #expect(sounds.map(\.measureNumber) == [1, 2, 3, 4] && sounds.map(\.tick) == [0, 4, 8, 12])
    }
}

private func localVisitParts(_ parts: [[String]], timewise: Bool, fixture: String) throws -> MusicXMLScore {
    let ids = ["R", "L"]
    let root = timewise ? "score-timewise" : "score-partwise"
    let list = "<part-list>" + ids.map { "<score-part id=\"\($0)\"><part-name>Piano \($0)</part-name></score-part>" }.joined() + "</part-list>"
    let content: String
    if timewise {
        content = (0..<(parts.map(\.count).max() ?? 0)).map { index in
            "<measure number=\"\(index + 1)\" implicit=\"yes\">" + parts.indices.compactMap { part in
                parts[part].indices.contains(index) ? "<part id=\"\(ids[part])\">\(parts[part][index])</part>" : nil
            }.joined() + "</measure>"
        }.joined()
    } else {
        content = parts.indices.map { part in
            "<part id=\"\(ids[part])\">" + parts[part].enumerated().map {
                "<measure number=\"\($0.offset + 1)\" implicit=\"yes\">\($0.element)</measure>"
            }.joined() + "</part>"
        }.joined()
    }
    let data = Data("<\(root) version=\"4.0\">\(list)\(content)</\(root)>".utf8)
    if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_STAFF_LAYOUT_EVIDENCE"] {
        try data.write(to: URL(fileURLWithPath: directory).appending(path: "zero-\(fixture)-\(timewise).musicxml"))
    }
    return try MusicXMLParser(ticksPerQuarter: 4).parse(data: data)
}

extension MusicXMLZeroDurationNotationTests {
    @Test(arguments: [false, true])
    func sourceLessCurrentWedgesUseTheActualLocalPartRange(timewise: Bool) throws {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
        let attributes = "<attributes><divisions>1</divisions></attributes>"
        let upper = [attributes + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
            note + note + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"]
        let lower = [attributes + "<note><grace/><pitch><step>C</step><octave>3</octave></pitch><type>eighth</type></note>",
            "<direction><direction-type><wedge type=\"crescendo\"/></direction-type></direction>" + note
                + "<direction><direction-type><wedge type=\"stop\"/></direction-type></direction>" + note]
        var current = try localVisitParts([upper, lower], timewise: timewise, fixture: "local-current-wedge")
        let retainedSource = current.source
        #expect(current.wedgeEvents.count == 2 && current.wedgeEvents.map(\.tick) == [0, 4])
        current.wedgeEvents = current.wedgeEvents.map { event in
            .init(sourceID: nil, performedOccurrenceIndex: event.performedOccurrenceIndex,
                sourceElementOrdinal: event.sourceElementOrdinal, performedSpanGroup: event.performedSpanGroup,
                tick: event.tick, writtenTick: event.writtenTick, kind: event.kind, numberToken: event.numberToken,
                scope: event.scope, voiceToken: event.voiceToken, appearance: event.appearance, editorial: event.editorial)
        }
        let actual = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: current,
            primaryPartID: "R", includedPartIDs: ["R", "L"])
        #expect(actual.source == retainedSource)
        #expect(actual.measures.filter { $0.partID == "R" }.map(\.sourceMeasureIndex) == [1, 2, 1, 2])
        #expect(actual.wedgeEvents.count == 4)
        #expect(actual.wedgeEvents.map(\.tick) == [4, 8, 16, 20])
        #expect(actual.wedgeEvents.map(\.writtenTick) == [4, 8, 16, 20])
        #expect(actual.wedgeEvents.allSatisfy { $0.sourceID == nil })
    }
}

extension MusicXMLZeroDurationNotationTests {
    @Test(arguments: [false, true])
    func tailGraceVisitsKeepCurrentOwnersAndOrderedTranspose(timewise: Bool) throws {
        func transpose(_ value: Int) -> String {
            "<attributes><transpose><chromatic>\(value)</chromatic></transpose></attributes>"
        }
        func note(_ step: String, grace: Bool) -> String {
            "<note>\(grace ? "<grace/>" : "")<pitch><step>\(step)</step><octave>4</octave></pitch>"
                + (grace ? "" : "<duration>1</duration>") + "<type>\(grace ? "eighth" : "quarter")</type></note>"
        }
        let source = try zeroNotationScore([
            "<attributes><divisions>1</divisions><transpose><chromatic>0</chromatic></transpose></attributes>"
                + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
                + note("C", grace: false) + transpose(-12) + note("G", grace: true)
                + transpose(12) + note("A", grace: true) + transpose(0),
            transpose(24) + note("D", grace: false)
                + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        ], timewise: timewise, fixture: "tail-transpose")
        let first = try #require(source.measures.first)
        #expect(first.endTick == 3840)
        let grace = source.notes.filter(\.isGrace)
        #expect(grace.count == 2 && grace.allSatisfy { $0.tick == first.endTick })
        #expect(grace.map { $0.currentMeasure(in: source.measures)?.occurrenceID } == [first.occurrenceID, first.occurrenceID])
        #expect(source.notes.map { source.effectiveTranspose(for: $0)?.chromatic } == [0, -12, 12, 24])
        let moved = MusicXMLNoteEvent(sourceID: grace[0].sourceID, partID: grace[0].partID,
            measureNumber: source.measures[1].measureNumber, tick: source.measures[1].startTick,
            durationTicks: 0, hasExplicitDuration: false, writtenPitch: grace[0].writtenPitch,
            writtenRhythm: grace[0].writtenRhythm, sourceReference: grace[0].sourceReference,
            isRest: false, isChord: false, isGrace: true, staff: grace[0].staff, voice: grace[0].voice)
        #expect(moved.currentMeasure(in: source.measures)?.occurrenceID == source.measures[1].occurrenceID)
        #expect(source.effectiveTranspose(for: moved)?.chromatic == 24)
        let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
        #expect(expanded.didExpand && expanded.approximationReason == nil)
        let actual = expanded.score
        #expect(actual.notes.map(\.writtenPitch) == source.notes.map(\.writtenPitch) + source.notes.map(\.writtenPitch))
        #expect(actual.notes.map(\.sourceReference) == source.notes.map(\.sourceReference) + source.notes.map(\.sourceReference))
        #expect(actual.notes.map { actual.effectiveTranspose(for: $0)?.chromatic } == [0, -12, 12, 24, 0, -12, 12, 24])
        let visits = actual.notes.filter(\.isGrace)
        #expect(visits.map(\.tick) == [3840, 3840, 11520, 11520])
        #expect(visits.compactMap { $0.currentMeasure(in: actual.measures)?.occurrenceIndex } == [0, 0, 2, 2])
        #expect(visits.compactMap { $0.performedID?.occurrenceIndex } == [0, 0, 2, 2])
        #expect(Set(actual.notes.compactMap(\.performedID)).count == actual.notes.count)
        print("ZERO_TAIL_TRANSPOSE|timewise=\(timewise)|written=\(source.notes.map { source.effectiveTranspose(for: $0)?.chromatic })|performed=\(actual.notes.map { actual.effectiveTranspose(for: $0)?.chromatic })|owners=\(visits.compactMap { $0.currentMeasure(in: actual.measures)?.occurrenceID })")
    }
}
