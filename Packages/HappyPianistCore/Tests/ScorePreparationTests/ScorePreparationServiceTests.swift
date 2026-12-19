import CryptoKit
import MusicCore
@testable import ScorePerformance
import HappyPianistTestFixtures
import Foundation
@testable import MusicXML
import PianoPerformance
@testable import ScorePreparation
import Testing

private let preparationFixture = """
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
  <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note><barline location="right"><repeat direction="backward"/></barline></measure></part>
</score-partwise>
"""

@Test(arguments: [true, false])
func hairpinReachesTheWrittenDynamicBeforeTheClosingMark(isCrescendo: Bool) async throws {
    let kind = isCrescendo ? "crescendo" : "diminuendo"
    let opening = isCrescendo ? "pp" : "mf"
    let noteNames = ["C", "D", "E", "F", "G", "A", "B"]
    let notes = noteNames.map {
        "<note><pitch><step>\($0)</step><octave>4</octave></pitch><duration>8</duration><type>quarter</type><staff>1</staff></note>"
    }
    func dynamic(_ token: String, staff: Int = 1) -> String {
        "<direction><direction-type><dynamics><\(token)/></dynamics></direction-type><staff>\(staff)</staff></direction>"
    }
    func wedge(_ token: String) -> String {
        "<direction><direction-type><wedge type=\"\(token)\"/></direction-type><staff>1</staff></direction>"
    }
    let openingMeasure = dynamic(opening) + wedge(kind) + notes[0] + dynamic("fff", staff: 2) + notes[1] + notes[2]
    let endingMeasure = dynamic("p") + notes[3] + notes[4] + wedge("stop") + notes[5] + dynamic(opening) + notes[6]
    let fixture = preparationMeasuresFixture([openingMeasure, endingMeasure])
        .replacing("<divisions>8</divisions>", with: "<divisions>8</divisions><staves>2</staves>")
    let url = try writePreparationFixture(named: "hairpin-with-interior-dynamic", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }

    let prepared = try await preparePerformanceForTest(songID: UUID(), from: url, options: .r1ReferencePlayback)
    let plan = prepared.performancePlan
    let expected: [UInt8] = isCrescendo ? [40, 43, 47, 50, 50, 50, 40] : [75, 67, 58, 50, 50, 50, 75]
    #expect(plan.noteEvents.map(\.velocityResolution.velocity) == expected)
    #expect(plan.noteEvents.map(\.performedOnTick) == noteNames.indices.map { $0 * ScoreTimebase.ticksPerQuarter })
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
    let channelEvents = schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:))
    #expect(channelEvents.compactMap { event -> UInt8? in
        guard case let .noteOn(_, velocity) = event.kind else { return nil }
        return velocity
    } == expected)
}

@Test
func preparationKeepsSongIdentityAndChangesRevisionWithScoreBytes() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let url = directory.appending(path: "score.musicxml")
    try Data(preparationFixture.utf8).write(to: url)
    let songID = UUID()
    let service = ScorePreparationService()

    let first = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .written)
    let second = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .written)

    #expect(first.identity.songID == songID)
    #expect(first.identity.scoreRevision == second.identity.scoreRevision)
    #expect(first.performancePlan.noteEvents.isEmpty == false)
    #expect(first.measureSpans.isEmpty == false)

    try Data(preparationFixture.replacing("<step>C</step>", with: "<step>D</step>").utf8).write(to: url)
    let replaced = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .written)
    #expect(replaced.identity.scoreRevision != first.identity.scoreRevision)
}

@Test
func preparationKeepsAllFourteenStandardWrittenRhythms() async throws {
    let url = try writePreparationFixture(named: "fourteen-rhythms", contents: fourteenRhythmFixture)
    defer { try? FileManager.default.removeItem(at: url) }

    let prepared = try await preparePerformanceForTest(
        songID: UUID(),
        from: url,
        options: .written
    )

    #expect(prepared.notationProjection.sourceNotes.compactMap { $0.writtenRhythm?.noteType } == ScoreNoteType.allCases)
    #expect(prepared.scoreContext.sourceScore.notes.first?.durationTicks == 15)
    #expect(prepared.performancePlan.noteEvents.count == ScoreNoteType.allCases.count)
}

@Test
func preparationAcceptsExactlyRecoverableOmittedType() async throws {
    let url = try writePreparationFixture(named: "omitted-type", contents: preparationFixture.replacing("<type>quarter</type>", with: ""))
    defer { try? FileManager.default.removeItem(at: url) }
    let prepared = try await preparePerformanceForTest(
        songID: UUID(), from: url,
        options: .written)
    #expect(prepared.scoreContext.sourceScore.notes.first?.writtenRhythm?.noteType == nil)
    #expect(prepared.notationProjection.sourceNotes.first?.writtenRhythm?.resolvedNoteType == .quarter)
    #expect(!prepared.performancePlan.noteEvents.isEmpty)
}

@Test(arguments: [false, true])
func ordinaryRestUsesItsDurationWithoutInventingAWrittenType(explicitType: Bool) async throws {
    let shape = explicitType ? "<type>quarter</type><dot/>" : ""
    let fixture = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>24</divisions><time><beats>6</beats><beat-type>8</beat-type></time><staves>2</staves></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>24</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>48</duration><voice>1</voice><type>half</type><staff>1</staff></note>
    <backup><duration>72</duration></backup>
    <note><rest/><duration>36</duration><voice>5</voice>\(shape)<staff>2</staff></note>
    <note><pitch><step>G</step><octave>2</octave></pitch><duration>36</duration><voice>5</voice><type>quarter</type><dot/><staff>2</staff></note>
    </measure></part></score-partwise>
    """
    let url = try writePreparationFixture(named: "ordinary-rest-playback", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = ScorePreparationService()
    let identity = UUID()
    let written = try await service.prepareWritten(songID: identity, from: url)
    let restNote = written.sourceScore.notes.first(where: \.isRest)
    let originalRest = try #require(restNote)
    let restID = try #require(originalRest.sourceID)
    let projectedRest = try #require(written.notationProjection.sourceNotes.first {
        $0.id == MusicXMLCoreMapping.noteID(restID)
    })
    let quarter = ScoreTimebase.ticksPerQuarter
    #expect(!originalRest.isMeasureRest)
    #expect(originalRest.durationTicks == quarter * 3 / 2)
    #expect(projectedRest.writtenRhythm?.resolvedNoteType == (explicitType ? .quarter : nil))

    let prepared = try await preparePerformanceForTest(service: service, songID: identity, from: url,
        options: .r1ReferencePlayback)
    #expect(prepared.scoreContext.sourceScore.source?.originalData == Data(fixture.utf8))
    #expect(prepared.scoreContext.sourceScore.notes == written.sourceScore.notes)
    let plan = prepared.performancePlan
    #expect(plan.noteEvents.map(\.midiNote) == [60, 62, 43])
    #expect(plan.noteEvents.map(\.performedOnTick) == [0, quarter, quarter * 3 / 2])
    #expect(plan.noteEvents.map(\.performedOffTick) == [quarter, quarter * 3, quarter * 3])
    #expect(plan.controllerEvents.isEmpty)
    try expectPlanReleasesReachPlaybackAndContacts(prepared)
}

@Test(arguments: [
    ("", MusicXMLWrittenRhythmFailure.missingDuration),
    ("<duration>0</duration>", .invalidDuration),
    ("<duration>9223372036854775807</duration>", .invalidDuration),
    ("<duration>3</duration><type>future</type>", .unsupportedType),
])
func ordinaryRestDoesNotMaskInvalidTimingOrExplicitType(contents: String, failure: MusicXMLWrittenRhythmFailure) async throws {
    let fixture = preparationFixture.replacing("<barline location=\"right\"><repeat direction=\"backward\"/></barline>",
        with: "<note><rest/>\(contents)</note>")
    let url = try writePreparationFixture(named: "invalid-ordinary-rest", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = ScorePreparationService()
    await #expect(throws: ScorePreparationError.invalidWrittenRhythm(failure)) {
        _ = try await service.preparePerformanceSource(songID: UUID(), from: url, options: .r1ReferencePlayback)
    }
    await #expect(throws: ScorePreparationError.invalidWrittenRhythm(failure)) {
        _ = try await service.prepareWritten(songID: UUID(), from: url)
    }
}

@Test
func preparationMapsInvalidWrittenRhythmToTypedFailure() async throws {
    let invalidFixture = preparationFixture.replacing("<type>quarter</type>", with: "")
        .replacing("<duration>1</duration>", with: "<duration>3</duration>")
    let url = try writePreparationFixture(named: "missing-rhythm", contents: invalidFixture)
    defer { try? FileManager.default.removeItem(at: url) }

    await #expect(throws: ScorePreparationError.invalidWrittenRhythm(.missingType)) {
        _ = try await preparePerformanceForTest(
            songID: UUID(),
            from: url,
            options: .written
        )
    }
}

@Test
func cancelledPreparationDoesNotProducePreparedScorePerformance() async throws {
    let url = try writePreparationFixture(named: "cancelled")
    defer { try? FileManager.default.removeItem(at: url) }

    let task = Task {
        try await preparePerformanceForTest(
            songID: UUID(),
            from: url,
            options: .written
        )
    }
    task.cancel()

    await #expect(throws: CancellationError.self) {
        _ = try await task.value
    }
}

@Test
func preparationRejectsNotesOutsidePianoRange() async throws {
    let url = try writePreparationFixture(named: "outside-piano",
        contents: preparationFixture.replacing("<octave>4</octave>", with: "<octave>0</octave>"))
    defer { try? FileManager.default.removeItem(at: url) }

    let service = ScorePreparationService()

    await #expect(throws: ScorePreparationError.noPlayableNotes) {
        _ = try await preparePerformanceForTest(service: service,
            songID: UUID(),
            from: url,
            options: .written
        )
    }
}

@Test(arguments: [MusicXMLScoreOrder.written, .performed])
func preparationRejectsMissingMeasureStructure(order: MusicXMLScoreOrder) async throws {
    let fixture = preparationFixture
        .replacing("<measure number=\"1\">", with: "")
        .replacing("</measure>", with: "")
    let url = try writePreparationFixture(named: "missing-measures", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }

    await #expect(throws: ScorePreparationError.missingMeasureStructure) {
        _ = try await preparePerformanceForTest(
            songID: UUID(),
            from: url,
            options: .init(scoreOrder: order)
        )
    }
}

@Test(arguments: [MusicXMLScoreOrder.written, .performed])
func preparationBindsSplitPartAttributesToTheSameWrittenAndPerformedStaffRoles(order: MusicXMLScoreOrder) async throws {
    let fixture = HappyPianistTestFixtures.url(named: "SplitPartGrandStaffPiano.musicxml")
    let original = try String(contentsOf: fixture, encoding: .utf8)
    let xml = original
        .replacingOccurrences(of: "<divisions>1</divisions><clef><sign>G</sign>",
            with: "<divisions>1</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign>")
        .replacingOccurrences(of: "<divisions>1</divisions><clef><sign>F</sign>",
            with: "<divisions>1</divisions><key><fifths>-2</fifths></key><time><beats>2</beats><beat-type>8</beat-type></time><clef><sign>F</sign>")
    let url = try writePreparationFixture(named: "split-part-attributes", contents: xml)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = ScorePreparationService()
    let prepared = try await preparePerformanceForTest(service: service, songID: UUID(), from: url,
        options: .init(scoreOrder: order))
    let timeline = try #require(prepared.attributeTimeline)
    let sourceTimeline = try prepared.scoreContext.logicalInstrument.attributeTimeline(for: prepared.scoreContext.sourceScore)
    let upper = ScoreEventScope(partID: "RH", staff: 1, voice: nil)
    let lower = ScoreEventScope(partID: "LH", staff: 1, voice: nil)
    #expect(timeline.displayStaffScopes == [1: upper, 2: lower])
    #expect(sourceTimeline.displayStaffScopes == timeline.displayStaffScopes)
    #expect(prepared.measureSpans.count == (order == .written ? 2 : 4))
    #expect(Set(prepared.notationProjection.sourceNotes.map(\.staff)) == [1, 2])
    for visit in prepared.measureSpans {
        #expect(timeline.keySignature(atTick: visit.startTick, partID: "RH", staffNumber: 1)?.signature.fifths == 2)
        #expect(timeline.keySignature(atTick: visit.startTick, partID: "LH", staffNumber: 1)?.signature.fifths == -2)
        #expect(timeline.meter(atTick: visit.startTick, partID: "RH", staffNumber: 1)?.displayText == "1/4")
        #expect(timeline.meter(atTick: visit.startTick, partID: "LH", staffNumber: 1)?.displayText == "2/8")
        #expect(timeline.clef(atTick: visit.startTick, partID: "RH", staffNumber: 1)?.signToken == "G")
        #expect(timeline.clef(atTick: visit.startTick, partID: "LH", staffNumber: 1)?.signToken == "F")
    }
}

@Test
func r1JointPreparationSelectsPerformanceFactsWithoutRewritingTheScore() async throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <direction><sound tempo="192"/></direction>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>eighth</type><staff>1</staff>
      <notations><technical><fingering hand="right">3</fingering></technical></notations></note>
    <note><rest/><duration>7</duration><voice>1</voice><type>half</type><dot/><dot/><staff>1</staff></note>
    <backup><duration>8</duration></backup>
    <note><pitch><step>G</step><octave>2</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
    <note><rest/><duration>4</duration><voice>2</voice><type>half</type><staff>2</staff></note>
    </measure></part></score-partwise>
    """
    let url = try writePreparationFixture(named: "joint-performance", contents: xml)
    defer { try? FileManager.default.removeItem(at: url) }
    let geometry = try Data(contentsOf: HappyPianistTestFixtures.url(named: "R1PianoGeometry.json"))
    let hash = SHA256.hash(data: geometry).map { String(format: "%02x", $0) }.joined()
    let layout = try PianoFingeringKeyboardLayout.fromPianoGeometry(geometry)
    let request = PianoPerformancePlanningRequest(keyboardLayout: layout, keyboardSHA256: hash)
    let service = ScorePreparationService()
    let songID = UUID()
    let raw = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .r1ReferencePlayback)
    let options = ScorePreparationOptions(scoreOrder: .performed, interpretationProfile: .r1PianoReference)
    let selected = try await preparePerformanceForTest(
        service: service, songID: songID, from: url, options: options, planning: request)
    let replay = try await preparePerformanceForTest(
        service: service, songID: songID, from: url, options: options, planning: request)
    let plan = selected.performancePlan, physical = try #require(plan.physicalKeyPlan)
    #expect(plan == replay.performancePlan)
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    #expect(plan.noteEvents == raw.performancePlan.noteEvents)
    #expect(plan.tempoEvents == raw.performancePlan.tempoEvents && plan.controllerEvents == raw.performancePlan.controllerEvents)
    #expect(selected.scoreContext.sourceScore.notes == raw.scoreContext.sourceScore.notes)
    #expect(physical.planning?.configuration == request.configuration)
    #expect(plan.id != raw.performancePlan.id)
    for (before, after) in zip(try #require(raw.performancePlan.physicalKeyPlan).strokes, physical.strokes) {
        #expect(before.id == after.id && before.owners == after.owners && before.attackEventIDs == after.attackEventIDs)
        #expect(before.onTick == after.onTick && before.physicalReleaseTick == after.physicalReleaseTick)
        #expect(before.velocity == after.velocity && before.fingerings == after.fingerings)
        #expect(before.handAssignment == after.sourceHandAssignment)
        #expect(after.performance != nil)
    }
    let transferred = try #require(physical.strokes.first { $0.midiNote == 60 })
    #expect(transferred.sourceHandAssignment.hand == .left)
    #expect(transferred.handAssignment.hand == .right)
    #expect(transferred.fingerings.isEmpty)
    #expect(transferred.performance?.fingeringSource == .planned)
    let encoded = try JSONEncoder().encode(plan)
    #expect(try JSONDecoder().decode(ScorePerformancePlan.self, from: encoded) == plan)
    var obsolete = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    var obsoletePhysical = obsolete["physicalKeyPlan"] as! [String: Any]
    obsoletePhysical["schemaVersion"] = 2
    obsolete["physicalKeyPlan"] = obsoletePhysical
    let stale = try JSONDecoder().decode(ScorePerformancePlan.self, from: JSONSerialization.data(withJSONObject: obsolete))
    #expect(stale.physicalKeyValidationIssues.contains { $0.reason == "physical-key-schema-unsupported" })
    var retiredAlgorithm = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    var retiredPhysical = retiredAlgorithm["physicalKeyPlan"] as! [String: Any]
    var retiredPlanning = retiredPhysical["planning"] as! [String: Any]
    var retiredConfiguration = retiredPlanning["configuration"] as! [String: Any]
    retiredConfiguration["algorithmID"] = "r1-bimanual-fingering-v1"
    retiredPlanning["configuration"] = retiredConfiguration
    retiredPhysical["planning"] = retiredPlanning
    retiredAlgorithm["physicalKeyPlan"] = retiredPhysical
    let retired = try JSONDecoder().decode(ScorePerformancePlan.self,
        from: JSONSerialization.data(withJSONObject: retiredAlgorithm))
    #expect(retired.physicalKeyPlan?.planning?.configuration.isValid == false)
    #expect(retired.physicalKeyValidationIssues.contains { $0.reason == "physical-key-planning-input-invalid" })
}

@Test
func r1JointPlanningInputsRejectRelaxedLimitsAndIncompleteGeometry() throws {
    let bytes = try Data(contentsOf: HappyPianistTestFixtures.url(named: "R1PianoGeometry.json"))
    let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    #expect(!PianoPerformancePlanningConfiguration(keyboardSHA256: hash,
        mechanicalTiming: .init(attackSeconds: 0.035, releaseSeconds: 0.04)).isValid)
    #expect(!PianoPerformancePlanningConfiguration(keyboardSHA256: hash,
        motionLimits: .init(maximumHandSpanMeters: 0.201)).isValid)
    for mutation in ["missing-width", "negative-width", "wrong-axis", "missing-key", "foreign-pivot"] {
        var object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        var keys = object["keys"] as! [[String: Any]]
        switch mutation {
        case "missing-width": keys[0].removeValue(forKey: "width")
        case "negative-width": keys[0]["width"] = -0.02
        case "wrong-axis": keys[0]["rotationAxis"] = [0, 0, 1]
        case "missing-key": keys.removeLast()
        default: keys[0]["pivot"] = [999, 0, 0]
        }
        object["keys"] = keys
        let changed = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { _ = try PianoFingeringKeyboardLayout.fromPianoGeometry(changed) }
    }
}

@Test(arguments: [false, true], [false, true])
func tiesBindToTheirWrittenEndpointAcrossVoices(crossStaff: Bool, repeated: Bool) async throws {
    let fixture = crossVoiceTieFixture(crossStaff: crossStaff, repeated: repeated)
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    let plan = recital.performancePlan
    let physical = try #require(plan.physicalKeyPlan)
    let expectedVisits = repeated ? 2 : 1
    #expect(plan == replay.performancePlan)
    #expect(plan.noteEvents == baseline.performancePlan.noteEvents)
    #expect(plan.controllerEvents == baseline.performancePlan.controllerEvents)
    #expect(plan.controllerEvents.isEmpty)
    #expect(plan.noteEvents.count == expectedVisits)
    #expect(physical.strokes.count == expectedVisits)
    for event in plan.noteEvents {
        #expect(event.contributingPerformedNoteIDs.count == 2)
        #expect(event.contributingSourceNoteIDs.count == 2)
        #expect(event.voice == 5)
        #expect(event.staff == (crossStaff ? 2 : 1))
        #expect(event.performedOnTick == event.writtenOnTick)
        #expect(event.performedOffTick == event.writtenOffTick)
        #expect(event.writtenOffTick - event.writtenOnTick == 2 * plan.resolution.ticksPerQuarter)
        let stroke = try #require(physical.strokes.first { $0.id == event.id })
        #expect(stroke.physicalReleaseTick == event.performedOffTick)
        #expect(stroke.rearmForEventID == nil)
    }
    try expectPhysicalStrokesReachPlaybackAndContacts(recital)
}

@Test
func mismatchedCrossVoiceTieNumbersDoNotInventAConnection() async throws {
    let fixture = crossVoiceTieFixture(stopNumber: 2)
    let url = try writePreparationFixture(named: "mismatched-cross-voice-ties", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let songID = UUID()
    let baseline = try await preparePerformanceForTest(songID: songID, from: url, options: .referencePlayback)
    #expect(baseline.performancePlan.noteEvents.count == 2)
    #expect(baseline.performancePlan.noteEvents.allSatisfy { $0.contributingPerformedNoteIDs.count == 1 })
    await #expect(throws: ScorePreparationError.self) {
        _ = try await preparePerformanceForTest(songID: songID, from: url, options: .r1ReferencePlayback)
    }
}

@Test(arguments: [false, true])
func crossVoiceTieDoesNotStealAWrittenSameVoiceEndpoint(cue: Bool) async throws {
    let fixture = crossVoiceTieFixture(stopNumber: nil, sameVoiceVisualStop: true, visualStopIsCue: cue)
    let url = try writePreparationFixture(named: "ambiguous-cross-voice-tie", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let baseline = try await preparePerformanceForTest(songID: UUID(), from: url, options: .referencePlayback)
    let plan = baseline.performancePlan
    let origin = try #require(plan.noteEvents.first { $0.voice == 5 })
    #expect(origin.contributingSourceNoteIDs.map(\.voice) == (cue ? [5] : [5, 5]))
    let other = try #require(plan.noteEvents.first { $0.voice == 1 })
    #expect(other.contributingSourceNoteIDs.count == 1)
}

@Test
func conflictingWrittenTieRoutesDoNotRouteToTheOtherVoice() async throws {
    let fixture = crossVoiceTieFixture(stopNumber: 2, sameVoiceVisualStop: true)
        .replacingOccurrences(of: "<tied type=\"start\" number=\"1\"/>",
            with: "<tied type=\"start\" number=\"1\"/><tied type=\"start\" number=\"2\"/>")
        .replacingOccurrences(of: "<tied type=\"stop\"/>", with: "<tied type=\"stop\" number=\"1\"/>")
    let url = try writePreparationFixture(named: "competing-written-ties", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let baseline = try await preparePerformanceForTest(songID: UUID(), from: url, options: .referencePlayback)
    let plan = baseline.performancePlan
    let origin = try #require(plan.noteEvents.first { $0.voice == 5 })
    #expect(origin.contributingSourceNoteIDs.map(\.voice) == [5, 5])
    #expect(plan.noteEvents.contains { $0.voice == 1 && $0.contributingSourceNoteIDs.count == 1 })
}

@Test
func conditionalCrossVoiceTieDoesNotTieAllRepeatVisits() async throws {
    let fixture = crossVoiceTieFixture(repeated: true)
        .replacingOccurrences(of: "<tie type=\"start\"/>", with: "<tie type=\"start\" time-only=\"2\"/>")
        .replacingOccurrences(of: "<tie type=\"stop\"/>", with: "<tie type=\"stop\" time-only=\"2\"/>")
    let url = try writePreparationFixture(named: "conditional-cross-voice-ties", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let baseline = try await preparePerformanceForTest(songID: UUID(), from: url, options: .referencePlayback)
    #expect(baseline.performancePlan.noteEvents.count == 4)
    #expect(baseline.performancePlan.noteEvents.allSatisfy { $0.contributingPerformedNoteIDs.count == 1 })
}

private func crossVoiceTieFixture(crossStaff: Bool = false, repeated: Bool = false, stopNumber: Int? = 1,
                                  sameVoiceVisualStop: Bool = false, visualStopIsCue: Bool = false) -> String {
    let lower = crossStaff ? 2 : 1
    let startNumberAttribute = stopNumber.map { _ in " number=\"1\"" } ?? ""
    let stopNumberAttribute = stopNumber.map { " number=\"\($0)\"" } ?? ""
    let cue = visualStopIsCue ? "<cue/>" : ""
    let tail = sameVoiceVisualStop
        ? """
          <note>\(cue)<pitch><step>A</step><alter>-1</alter><octave>4</octave></pitch><duration>1</duration><voice>5</voice><type>quarter</type><staff>\(lower)</staff><notations><tied type="stop"/></notations></note>
          <note><rest/><duration>1</duration><voice>5</voice><type>quarter</type><staff>\(lower)</staff></note>
          """
        : "<note><rest/><duration>2</duration><voice>5</voice><type>half</type><staff>\(lower)</staff></note>"
    let repeatStart = repeated ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : ""
    let repeatStop = repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : ""
    return """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
    <attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves>
    <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    \(repeatStart)
    <note><rest/><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <note><pitch><step>A</step><alter>-1</alter><octave>4</octave></pitch><duration>1</duration><tie type="stop"/><voice>1</voice><type>quarter</type><staff>1</staff><notations><tied type="stop"\(stopNumberAttribute)/></notations></note>
    <note><rest/><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <backup><duration>3</duration></backup>
    <note><pitch><step>A</step><alter>-1</alter><octave>4</octave></pitch><duration>1</duration><tie type="start"/><voice>5</voice><type>quarter</type><staff>\(lower)</staff><notations><tied type="start"\(startNumberAttribute)/></notations></note>
    \(tail)
    \(repeatStop)
    </measure></part></score-partwise>
    """
}

@Test(arguments: [30, 100, 240], [false, true])
func r1PhysicalStrokesPreserveLongTieOwnersAcrossIndependentAttacks(tempoBPM: Int, repeated: Bool) async throws {
    let fixture = physicalOwnershipFixture(tempoBPM: tempoBPM, repeated: repeated)
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    let plan = recital.performancePlan
    #expect(MusicXMLInterpretationProfile.r1PianoReference.id == "r1-piano-physical-ownership-v6")
    let physical = try #require(plan.physicalKeyPlan)
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    #expect(plan == replay.performancePlan)
    #expect(plan.noteEvents == baseline.performancePlan.noteEvents)
    #expect(recital.scoreContext.sourceScore.notes == baseline.scoreContext.sourceScore.notes)
    #expect(baseline.performancePlan.physicalKeyPlan == nil)
    #expect(physical.strokes.count == plan.noteEvents.count)
    #expect(Set(physical.strokes.map(\.id)) == Set(plan.noteEvents.map(\.id)))
    let logicalByID = Dictionary(uniqueKeysWithValues: plan.noteEvents.map { ($0.id, $0) })
    let heldNotes = plan.noteEvents.filter { $0.midiNote == 66 && $0.contributingPerformedNoteIDs.count == 4 }
    #expect(heldNotes.count == (repeated ? 2 : 1))
    let rearmed = physical.strokes.filter { $0.rearmForEventID != nil }
    #expect(rearmed.count == 4 * heldNotes.count)
    #expect(Set(plan.noteEvents.filter { $0.midiNote == 66 }.map(\.velocity)).count > 1)
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    for stroke in physical.strokes {
        let attack = try #require(logicalByID[stroke.id])
        #expect(stroke.onTick == attack.performedOnTick && stroke.velocity == attack.velocity)
        #expect(stroke.midiNote == attack.midiNote)
        if stroke.midiNote != 66 {
            #expect(stroke.handSourceEventID == stroke.id)
            #expect(stroke.physicalReleaseTick == attack.performedOffTick)
            #expect(stroke.owners == [.init(noteEventID: attack.id,
                startTick: attack.performedOnTick, endTick: attack.performedOffTick)])
            continue
        }
        let handSource = try #require(logicalByID[stroke.handSourceEventID])
        #expect(handSource.contributingPerformedNoteIDs.count == 4 && handSource.staff == 1)
        #expect(stroke.handAssignment.hand == .right)
        if stroke.id != handSource.id {
            #expect(attack.staff == 2 && attack.contributingPerformedNoteIDs.count == 1)
            let logicalOwner = try #require(stroke.owners.first { $0.noteEventID == attack.id })
            #expect(logicalOwner.endTick == attack.performedOffTick)
            #expect(stroke.physicalReleaseTick > logicalOwner.endTick)
        }
        if let nextID = stroke.rearmForEventID {
            let next = try #require(logicalByID[nextID])
            let gap = tempo.timeSeconds(atTick: next.performedOnTick) - tempo.timeSeconds(atTick: stroke.physicalReleaseTick)
            let expectedGap = min(0.080,
                (tempo.timeSeconds(atTick: next.performedOnTick) - tempo.timeSeconds(atTick: stroke.onTick)) / 2)
            let oneTick = tempo.timeSeconds(atTick: stroke.physicalReleaseTick + 1)
                - tempo.timeSeconds(atTick: stroke.physicalReleaseTick)
            #expect(gap >= expectedGap - 1e-8 && gap <= expectedGap + oneTick + 1e-8)
        }
    }
    for held in heldNotes {
        let final = try #require(physical.strokes.last { $0.handSourceEventID == held.id })
        #expect(held.performedOffTick == held.writtenOffTick)
        #expect(final.physicalReleaseTick == held.performedOffTick)
        #expect(final.id != held.id)
    }
    let crossingRefresh = physical.strokes.contains { stroke in
        guard let attack = logicalByID[stroke.id], stroke.id != stroke.handSourceEventID else { return false }
        return plan.controllerEvents.contains {
            $0.controllerNumber == 64 && $0.value == 0
                && attack.performedOffTick < $0.tick && $0.tick < stroke.physicalReleaseTick
        }
    }
    #expect(crossingRefresh)
    try expectPhysicalStrokesReachPlaybackAndContacts(recital)
}

@Test(arguments: [-2, 0, 1])
func r1PhysicalOwnershipKeepsIndependentExplicitLogicalRelease(offset: Int) async throws {
    let fixture = physicalOwnershipFixture(firstAttackRelease: offset)
    let (baseline, recital, _) = try await prepareR1Pair(fixture)
    #expect(recital.performancePlan.noteEvents == baseline.performancePlan.noteEvents)
    let plan = recital.performancePlan
    let physical = try #require(plan.physicalKeyPlan)
    let attack = try #require(plan.noteEvents.first { $0.midiNote == 66 && $0.staff == 2 })
    let stroke = try #require(physical.strokes.first { $0.id == attack.id })
    #expect(attack.performedOffTick == attack.writtenOffTick + offset * ScoreTimebase.ticksPerQuarter / 8)
    #expect(stroke.physicalReleaseTick > attack.performedOffTick)
    #expect(stroke.owners.first { $0.noteEventID == attack.id }?.endTick == attack.performedOffTick)
    try expectPhysicalStrokesReachPlaybackAndContacts(recital)
}

@Test(arguments: [
    "no-pedal", "pedal-break", "singleton-owner", "incomplete-owner",
    "manual-hand-conflict", "extra-continuation-fingering", "owner-release",
    "owner-articulation", "attack-articulation", "finger-conflict", "multiple-long-owners", "insufficient-ticks"
])
func r1PreparationRejectsUnsupportedPhysicalOwnershipWithoutAPlayableFallback(defect: String) async throws {
    let fixture = physicalOwnershipFixture(defect: defect)
    let url = try writePreparationFixture(named: "r1-physical-rejected", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = ScorePreparationService()
    let songID = UUID()
    let generic = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .referencePlayback)
    #expect(!generic.performancePlan.noteEvents.isEmpty)
    #expect(generic.performancePlan.physicalKeyPlan == nil)
    do {
        _ = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .r1ReferencePlayback)
        Issue.record("R1 must reject unsupported physical ownership: \(defect)")
    } catch let error as ScorePreparationError {
        guard case let .unexpected(stage, reason) = error else {
            Issue.record("Expected an explicit physical-key-plan rejection, got \(error)")
            return
        }
        let expectedReasons = [
            "no-pedal": "physical-key-rearm-sustain-uncovered",
            "pedal-break": "physical-key-rearm-sustain-uncovered",
            "singleton-owner": "physical-key-overlapping-logical-owners-unsupported",
            "incomplete-owner": "physical-key-overlapping-logical-owners-unsupported",
            "manual-hand-conflict": "physical-key-owner-hand-or-fingering-conflict",
            "extra-continuation-fingering": "physical-key-continuation-fingering-unrepresented",
            "owner-release": "physical-key-tie-start-release-conflict",
            "owner-articulation": "physical-key-overlapping-logical-owners-unsupported",
            "attack-articulation": "physical-key-overlapping-logical-owners-unsupported",
            "finger-conflict": "physical-key-owner-hand-or-fingering-conflict",
            "multiple-long-owners": "physical-key-overlapping-logical-owners-unsupported",
            "insufficient-ticks": "physical-key-rearm-timing-unsupported"
        ]
        #expect(stage == "physicalKeyPlan")
        #expect(reason.contains(try #require(expectedReasons[defect])))
    }
    #expect(try String(contentsOf: url, encoding: .utf8) == fixture)
}

@Test(arguments: [ScoreHandAssignmentProvenance.score, .user, .teacher], [ScoreHand.left, .right])
func r1PhysicalOwnershipHonorsExplicitHandAssignments(provenance: ScoreHandAssignmentProvenance, hand: ScoreHand) async throws {
    let (baseline, _) = try await prepareR1PlanReview(physicalOwnershipFixture(), playable: true)
    let attack = try #require(baseline.performancePlan.noteEvents.first { $0.staff == 2 && $0.midiNote == 66 })
    var assignments = baseline.scoreContext.handAssignments
    assignments[attack.sourceNoteID] = .init(hand: hand, provenance: provenance)
    let plan = try buildR1ReviewPlan(from: baseline, handAssignments: assignments)
    #expect(plan.noteEvents.first { $0.id == attack.id }?.handAssignment == assignments[attack.sourceNoteID])
    if hand == .left {
        #expect(plan.physicalKeyValidationIssues.contains { $0.reason == "physical-key-owner-hand-or-fingering-conflict" })
        #expect(ScorePerformanceTimeline.build(plan: plan,
            tempoMap: ScoreTempoMap(performanceEvents: plan.tempoEvents), handSelection: .both).events.isEmpty)
    } else {
        #expect(plan.physicalKeyValidationIssues.isEmpty)
        let stroke = try #require(plan.physicalKeyPlan?.strokes.first { $0.id == attack.id })
        #expect(stroke.handAssignment.hand == .right && stroke.handSourceEventID != attack.id)
    }
}

@Test
func r1PhysicalOwnershipPreservesCompatibleExplicitFingerings() async throws {
    let (_, prepared, _) = try await prepareR1Pair(physicalOwnershipFixture(defect: "matching-fingering"))
    let plan = prepared.performancePlan
    let attack = try #require(plan.noteEvents.first { $0.staff == 2 && $0.midiNote == 66 })
    let stroke = try #require(plan.physicalKeyPlan?.strokes.first { $0.id == attack.id })
    #expect(stroke.fingerings.count == 2)
    #expect(Set(stroke.fingerings.map(\.text)) == ["1"])
    #expect(Set(stroke.fingerings.compactMap(\.sourceID)).count == 2)
    try expectPhysicalStrokesReachPlaybackAndContacts(prepared)
}

@Test
func r1PhysicalRearmUsesCanonicalTempoChangesAndHalfIOI() async throws {
    let chain = r1Note(tie: "start") + "<direction><sound tempo=\"200\"/></direction>"
        + tieMiddleNote() + tieMiddleNote() + r1Note(tie: "stop")
    let attack = r1Note(attributes: " release=\"-0.25\"")
        .replacing("<voice>1</voice>", with: "<voice>2</voice>")
        .replacing("<staff>1</staff>", with: "<staff>2</staff>")
    let secondVoiceRest = tieFixtureRest.replacing("<voice>1</voice>", with: "<voice>2</voice>")
        .replacing("<staff>1</staff>", with: "<staff>2</staff>")
    let fixture = r1Fixture(notes: "<direction><sound damper-pedal=\"yes\"/></direction>"
        + chain + "<backup><duration>3</duration></backup>" + attack + secondVoiceRest + attack + attack)
    let (_, prepared, _) = try await prepareR1Pair(fixture)
    let plan = prepared.performancePlan, physical = try #require(plan.physicalKeyPlan)
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    #expect(plan.tempoEvents.count == 2 && physical.strokes.count == 4)
    let held = try #require(plan.noteEvents.first)
    let carrier = physical.strokes[2], following = physical.strokes[3]
    #expect(held.performedOffTick == held.writtenOffTick && held.performedOffTick == following.onTick)
    #expect(carrier.handSourceEventID == held.id && carrier.rearmForEventID == following.id)
    #expect(carrier.physicalReleaseTick < held.performedOffTick)
    #expect(following.handSourceEventID == following.id && following.handAssignment.hand == .left)
    for stroke in physical.strokes where stroke.rearmForEventID != nil {
        let next = try #require(physical.strokes.first { $0.id == stroke.rearmForEventID })
        let expected = (tempo.timeSeconds(atTick: next.onTick) - tempo.timeSeconds(atTick: stroke.onTick)) / 2
        let actual = tempo.timeSeconds(atTick: next.onTick) - tempo.timeSeconds(atTick: stroke.physicalReleaseTick)
        #expect(expected < 0.080)
        #expect(abs(actual - expected) < 1e-9)
    }
    try expectPhysicalStrokesReachPlaybackAndContacts(prepared)
}

@Test(arguments: [30, 100, 240], ["equal", "unequal", "explicit-left", "explicit-right", "enharmonic", "repeat"])
func r1SharedUnisonKeepsLogicalVoicesAndOnePhysicalStrike(tempo: Int, variant: String) async throws {
    let fixture = sharedUnisonSource(tempo: tempo, variant: variant)
    let (baseline, prepared, replay) = try await prepareR1Pair(fixture)
    let plan = prepared.performancePlan, physical = try #require(plan.physicalKeyPlan)
    let count = variant == "repeat" ? 2 : 1
    #expect(plan.noteEvents == baseline.performancePlan.noteEvents)
    #expect(plan == replay.performancePlan)
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    #expect(physical.schemaVersion == 3 && physical.strokes.count == count)
    #expect(plan.noteEvents.count == count * 2)
    #expect(Set(physical.strokes.flatMap(\.attackEventIDs)) == Set(plan.noteEvents.map(\.id)))
    #expect(physical.strokes.flatMap(\.attackEventIDs).count == plan.noteEvents.count)
    #expect(Set(prepared.notationProjection.performedOccurrences.flatMap(\.performanceEventIDs)) == Set(plan.noteEvents.map(\.id)))
    for stroke in physical.strokes {
        let logical = plan.noteEvents.filter { stroke.attackEventIDs.contains($0.id) }
        #expect(logical.count == 2 && Set(logical.map(\.voice)).count == 2)
        #expect(stroke.velocity == logical.map(\.velocity).max())
        #expect(stroke.velocity == logical.first { $0.id == stroke.id }?.velocity)
        #expect(stroke.physicalReleaseTick == logical.map(\.performedOffTick).max())
        #expect(Set(stroke.owners.map(\.endTick)) == Set(logical.map(\.performedOffTick)))
        #expect(stroke.provenance.contains { $0.detail == "shared-unison-attack:\(ScorePhysicalKeyPlan.r1PhysicalOwnershipID);velocity=maximum-source" })
        if variant.hasPrefix("explicit") {
            #expect(stroke.handAssignment.hand == (variant == "explicit-left" ? .left : .right))
            #expect(stroke.fingerings.map(\.text) == ["2"])
            #expect(stroke.handSourceEventID != stroke.id, "The louder voice must not erase the other voice's explicit hand.")
        }
        let tempoMap = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        for start in Set(logical.map(\.performedOffTick) + [stroke.onTick, stroke.onTick + 1]) where start < stroke.physicalReleaseTick {
            let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempoMap, handSelection: .both, transportStartTick: start)
            let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
                tickToSeconds: { tempoMap.timeSeconds(atTick: $0) }, startTick: start)
            let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
            let current = try #require(contacts.contact(forOccurrenceID: stroke.id.description))
            #expect(current.carriedIn == (start > stroke.onTick))
            #expect(current.velocity == stroke.velocity)
            #expect(current.releaseSeconds == schedule.timeSeconds(atTick: stroke.physicalReleaseTick, tickToSeconds: tempoMap.timeSeconds(atTick:)))
            #expect(contacts.contacts.filter { $0.occurrenceID == stroke.id.description }.count == 1)
            #expect(timeline.events.filter { $0.tick == start && $0.kind == .noteOn(midi: stroke.midiNote, velocity: stroke.velocity) }.count == 1)
        }
    }
    try expectPhysicalStrokesReachPlaybackAndContacts(prepared)
}

@Test(arguments: [false, true])
func r1SharedUnisonWithinPedalledCompleteTiePreservesEveryLogicalOwner(repeated: Bool) async throws {
    let (baseline, prepared, _) = try await prepareR1Pair(physicalOwnershipFixture(repeated: repeated, defect: "unison-attack"))
    let plan = prepared.performancePlan, physical = try #require(plan.physicalKeyPlan)
    #expect(plan.noteEvents == baseline.performancePlan.noteEvents)
    #expect(physical.strokes.filter { $0.attackEventIDs.count == 2 }.count == (repeated ? 2 : 1))
    #expect(plan.noteEvents.count - physical.strokes.count == (repeated ? 2 : 1))
    #expect(physical.strokes.contains { $0.attackEventIDs.count == 2 && $0.owners.count == 3 && $0.rearmForEventID != nil })
    try expectPhysicalStrokesReachPlaybackAndContacts(prepared)
}

@Test(arguments: ["conflicting-hand", "conflicting-finger"])
func r1SharedUnisonRejectsContradictoryExplicitConstraints(variant: String) async throws {
    let (_, plan) = try await prepareR1PlanReview(sharedUnisonSource(tempo: 100, variant: variant), playable: false)
    #expect(plan.physicalKeyValidationIssues.contains { $0.reason == "physical-key-unison-hand-or-fingering-conflict" })
    #expect(ScorePerformanceTimeline.build(plan: plan,
        tempoMap: ScoreTempoMap(performanceEvents: plan.tempoEvents), handSelection: .both).events.isEmpty)
}

@Test(arguments: ["missing-field", "missing-member", "duplicate-member", "wrong-representative", "lower-velocity", "split-group", "missing-provenance"])
func r1SharedUnisonWirePlanRejectsIncompleteOrForgedGroups(defect: String) async throws {
    let (_, prepared, _) = try await prepareR1Pair(sharedUnisonSource(tempo: 100, variant: "unequal"))
    var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(prepared.performancePlan)) as? [String: Any])
    let events = try #require(object["noteEvents"] as? [[String: Any]])
    var physical = try #require(object["physicalKeyPlan"] as? [String: Any])
    var strokes = try #require(physical["strokes"] as? [[String: Any]])
    let quieter = try #require(prepared.performancePlan.noteEvents.enumerated().min { $0.element.velocity < $1.element.velocity })
    let quietID = try #require(events[quieter.offset]["id"])
    switch defect {
    case "missing-field": strokes[0].removeValue(forKey: "attackEventIDs")
    case "missing-member": strokes[0]["attackEventIDs"] = [strokes[0]["id"]!]
    case "duplicate-member": strokes[0]["attackEventIDs"] = [strokes[0]["id"]!, strokes[0]["id"]!]
    case "wrong-representative": strokes[0]["id"] = quietID
    case "lower-velocity": strokes[0]["id"] = quietID; strokes[0]["velocity"] = Int(quieter.element.velocity)
    case "split-group":
        var duplicate = strokes[0]
        duplicate["id"] = quietID; duplicate["attackEventIDs"] = [quietID]
        strokes[0]["attackEventIDs"] = [strokes[0]["id"]!]
        strokes.append(duplicate)
    default:
        var provenance = try #require(strokes[0]["provenance"] as? [[String: Any]])
        provenance.removeAll { ($0["detail"] as? String)?.hasPrefix("shared-unison-attack:") == true }
        strokes[0]["provenance"] = provenance
    }
    physical["strokes"] = strokes; object["physicalKeyPlan"] = physical
    let bytes = try JSONSerialization.data(withJSONObject: object)
    if defect == "missing-field" {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ScorePerformancePlan.self, from: bytes) }
        return
    }
    let invalid = try JSONDecoder().decode(ScorePerformancePlan.self, from: bytes)
    #expect(!invalid.physicalKeyValidationIssues.isEmpty)
    let timeline = ScorePerformanceTimeline.build(plan: invalid, tempoMap: ScoreTempoMap(performanceEvents: invalid.tempoEvents), handSelection: .both)
    #expect(timeline.events.isEmpty)
    #expect(PianoKeyContactTimeline(plan: invalid, timeline: timeline,
        schedule: ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: { Double($0) }, startTick: 0)).contacts.isEmpty)
}

private func sharedUnisonSource(tempo: Int, variant: String) -> String {
    let repeated = variant == "repeat"
    let duration = variant == "equal" || repeated ? 16 : 8
    let explicit = variant.hasPrefix("explicit") || variant.hasPrefix("conflicting")
    let hand = variant == "explicit-right" ? "right" : "left"
    let firstFingering = explicit ? "<notations><technical><fingering hand=\"\(hand)\">2</fingering></technical></notations>" : ""
    let secondFingering = variant == "conflicting-hand" ? "<notations><technical><fingering hand=\"right\">2</fingering></technical></notations>"
        : variant == "conflicting-finger" ? "<notations><technical><fingering hand=\"left\">3</fingering></technical></notations>" : ""
    let secondPitch = variant == "enharmonic" ? "<step>G</step><alter>-1</alter>" : "<step>F</step><alter>1</alter>"
    return """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <direction><sound tempo="\(tempo)"/></direction>\(repeated ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
    <note dynamics="40"><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>16</duration><voice>1</voice><type>half</type><staff>1</staff>\(firstFingering)</note>
    <note><rest/><duration>16</duration><voice>1</voice><type>half</type><staff>1</staff></note><backup><duration>32</duration></backup>
    <note dynamics="\(variant == "equal" ? 40 : 80)"><pitch>\(secondPitch)<octave>4</octave></pitch><duration>\(duration)</duration><voice>2</voice><type>\(duration == 16 ? "half" : "quarter")</type><staff>2</staff>\(secondFingering)</note>
    <note><rest/><duration>\(32 - duration)</duration><voice>2</voice><type>half</type><staff>2</staff></note>
    \(repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")</measure></part></score-partwise>
    """
}

private func physicalOwnershipFixture(
    tempoBPM: Int = 100, repeated: Bool = false, firstAttackRelease: Int = -2, defect: String? = nil
) -> String {
    func pitch(_ note: String) -> String {
        note.replacing("<step>C</step>", with: "<step>F</step><alter>1</alter>")
    }
    func rest(_ duration: Int, voice: Int, staff: Int) -> String {
        "<note><rest/><duration>\(duration)</duration><voice>\(voice)</voice><type>quarter</type><staff>\(staff)</staff></note>"
    }
    if defect == "multiple-long-owners" || defect == "insufficient-ticks" {
        let chain = r1Note(tie: "start") + tieMiddleNote() + tieMiddleNote() + r1Note(tie: "stop")
        let other = (defect == "multiple-long-owners" ? chain : r1Note())
            .replacing("<voice>1</voice>", with: "<voice>2</voice>")
            .replacing("<staff>1</staff>", with: "<staff>2</staff>")
        var fixture = r1Fixture(notes: "<direction><sound damper-pedal=\"yes\"/></direction>"
            + chain + "<backup><duration>3</duration></backup>" + other)
        if defect == "insufficient-ticks" {
            fixture = fixture.replacing("<divisions>8</divisions>", with: "<divisions>\(ScoreTimebase.ticksPerQuarter)</divisions>")
        }
        return fixture
    }
    var measures: [String] = []
    for index in 0..<4 {
        var held = index == 0 ? r1Note(attributes: " dynamics=\"75\"", tie: "start")
            : (index == 3 ? r1Note(tie: "stop") : tieMiddleNote())
        if defect == "singleton-owner" {
            held = r1Note()
        } else if defect == "incomplete-owner" && index == 3 {
            held = tieMiddleNote()
        } else if defect == "extra-continuation-fingering" && index == 1 {
            held = held.replacing("<notations>", with: "<notations><technical><fingering>2</fingering></technical>")
        } else if defect == "owner-release" && index == 1 {
            held = held.replacing("<note>", with: "<note release=\"0\">")
        } else if defect == "owner-articulation" && index == 1 {
            held = held.replacing("<notations>", with: "<notations><articulations><tenuto/></articulations>")
        }
        if (defect == "finger-conflict" || defect == "matching-fingering") && index == 0 {
            held = held.replacing("<notations>", with: "<notations><technical><fingering>1</fingering></technical>")
        }
        held = pitch(held).replacing("<duration>1</duration>", with: "<duration>32</duration>")
            .replacing("<type>32nd</type>", with: "<type>whole</type>")
        let attackNotation: String
        if index == 0 && (defect == "finger-conflict" || defect == "matching-fingering") {
            attackNotation = "<technical><fingering>\(defect == "finger-conflict" ? 2 : 1)</fingering></technical>"
        } else if index == 0 && defect == "manual-hand-conflict" {
            attackNotation = "<technical><fingering hand=\"left\">1</fingering></technical>"
        } else {
            attackNotation = defect == "attack-articulation" && index == 0 ? "<articulations><staccato/></articulations>" : ""
        }
        var attack = pitch(r1Note(
            attributes: " release=\"\(index == 0 ? firstAttackRelease : -2)\" dynamics=\"\(40 + index * 10)\"",
            notations: attackNotation
        )).replacing("<duration>1</duration>", with: "<duration>24</duration>")
            .replacing("<type>32nd</type>", with: "<type>half</type><dot/>")
            .replacing("<voice>1</voice>", with: "<voice>2</voice>")
            .replacing("<staff>1</staff>", with: "<staff>2</staff>")
        if defect == "unison-attack" && index == 0 {
            attack += attack.replacing("<pitch>", with: "<chord/><pitch>")
        }
        let pedal = defect == "no-pedal" ? "" : (
            index == 0 ? "<direction><sound damper-pedal=\"yes\"/></direction>"
                : "<direction><sound damper-pedal=\"no\"/></direction><direction><offset>1</offset><sound damper-pedal=\"yes\"/></direction>"
        )
        let breakPedal = defect == "pedal-break" && index == 0
            ? "<direction><offset>7.5</offset><sound damper-pedal=\"no\"/></direction>" : ""
        measures.append(pedal + breakPedal + held + "<backup><duration>32</duration></backup>"
            + rest(8, voice: 2, staff: 2) + attack)
    }
    let ordinary = r1Note().replacing("<step>C</step>", with: "<step>D</step>")
        .replacing("<duration>1</duration>", with: "<duration>8</duration>")
        .replacing("<type>32nd</type>", with: "<type>quarter</type>")
    measures.append(rest(8, voice: 1, staff: 1) + ordinary
        + "<direction><sound damper-pedal=\"no\"/></direction>"
        + (repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : ""))
    return preparationMeasuresFixture(measures)
        .replacing("</attributes>", with: "<staves>2</staves></attributes>")
        .replacing("tempo=\"100\"", with: "tempo=\"\(tempoBPM)\"")
}

private func expectPhysicalStrokesReachPlaybackAndContacts(_ prepared: PreparedScorePerformance) throws {
    let plan = prepared.performancePlan
    let physical = try #require(plan.physicalKeyPlan)
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
    #expect(timeline.physicalKeyPlanIssues.isEmpty)
    #expect(timeline.transportMetrics == .empty)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
    #expect(contacts.contacts.count == physical.strokes.count)
    for stroke in physical.strokes {
        let ons = timeline.events.filter {
            $0.sourceEventID == stroke.id.description && $0.kind == .noteOn(midi: stroke.midiNote, velocity: stroke.velocity)
        }
        let offs = timeline.events.filter {
            $0.sourceEventID == stroke.id.description && $0.kind == .noteOff(midi: stroke.midiNote)
        }
        #expect(ons.count == 1 && ons.first?.tick == stroke.onTick)
        #expect(offs.count == 1 && offs.first?.tick == stroke.physicalReleaseTick)
        let contact = try #require(contacts.contact(forOccurrenceID: stroke.id.description))
        #expect(contact.handAssignment == stroke.handAssignment && contact.fingerings == stroke.fingerings)
        #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: try #require(offs.first).id))
        #expect(contact.releaseSeconds == tempo.timeSeconds(atTick: stroke.physicalReleaseTick))
    }
}

@Test(arguments: [30, 60, 100, 240], [false, true])
func r1RearticulationChangesOnlyTheUniquePerformedRelease(tempoBPM: Int, slurred: Bool) async throws {
    let markers = slurred ? ["start", "", "stop", ""] : Array(repeating: "", count: 4)
    let notes = markers.map { marker in
        r1Note(notations: marker.isEmpty ? "" : "<slur type=\"\(marker)\" number=\"1\"/>")
    }.joined()
    let fixture = r1Fixture(notes: notes, tempoBPM: tempoBPM)
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    let original = baseline.performancePlan.noteEvents, events = recital.performancePlan.noteEvents
    #expect(events.count == 4)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.identity == baseline.identity)
    #expect(recital.performancePlan.id != baseline.performancePlan.id)
    #expect(recital.performancePlan.id.rawValue.hasSuffix(MusicXMLInterpretationProfile.r1PianoReference.id))
    #expect(recital.performancePlan.tempoEvents == baseline.performancePlan.tempoEvents)
    #expect(recital.performancePlan.controllerEvents == baseline.performancePlan.controllerEvents)
    #expect(recital.scoreContext.sourceScore.notes.flatMap(\.slurs).map(\.typeToken) == (slurred ? ["start", "stop"] : []))
    #expect(recital.scoreContext.sourceScore.notes.map(\.slurs) == baseline.scoreContext.sourceScore.notes.map(\.slurs))
    #expect(recital.scoreContext.sourceScore.notes.map(\.durationTicks) == baseline.scoreContext.sourceScore.notes.map(\.durationTicks))
    #expect(recital.scoreContext.sourceScore.notes.map(\.writtenRhythm) == baseline.scoreContext.sourceScore.notes.map(\.writtenRhythm))
    for (index, pair) in zip(original, events).enumerated() {
        let (before, after) = pair
        #expect(after.id == before.id)
        #expect(after.sourceNoteID == before.sourceNoteID)
        #expect(after.performedOnTick == before.performedOnTick)
        #expect(after.writtenOnTick == before.writtenOnTick)
        #expect(after.writtenOffTick == before.writtenOffTick)
        #expect(after.velocityResolution == before.velocityResolution)
        #expect(after.staff == before.staff && after.voice == before.voice)
        let expectedProvenance = before.timingProvenance.map { provenance in
            guard provenance.kind == .performanceNotation,
                  provenance.detail == "slur:\(MusicXMLInterpretationProfile.generic.id)" else { return provenance }
            return ScorePerformanceProvenance(kind: .performanceNotation, sourceIdentity: provenance.sourceIdentity,
                detail: "slur:\(MusicXMLInterpretationProfile.r1PianoReference.id)")
        }
        #expect(after.timingProvenance.starts(with: expectedProvenance))
        if index < events.count - 1 {
            #expect(after.performedOffTick > after.performedOnTick)
            #expect(after.performedOffTick < before.performedOffTick)
            #expect(after.timingProvenance.contains {
                $0.kind == .interpretationProfile
                    && $0.detail?.contains("originalOffTick=\(before.performedOffTick)") == true
                    && $0.detail?.contains(MusicXMLInterpretationProfile.r1PianoReference.id) == true
            })
        } else {
            #expect(after == before)
        }
    }

    let tempo = ScoreTempoMap(performanceEvents: recital.performancePlan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: recital.performancePlan, tempoMap: tempo, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
    let contacts = PianoKeyContactTimeline(plan: recital.performancePlan, timeline: timeline, schedule: schedule)
    #expect(contacts.contacts.count == events.count)
    for event in events {
        let contact = try #require(contacts.contact(forOccurrenceID: event.id.description))
        let noteOff = try #require(timeline.events.first {
            if case .noteOff = $0.kind { return $0.sourceEventID == event.id.description }
            return false
        })
        #expect(noteOff.tick == event.performedOffTick)
        #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: noteOff.id))
        #expect(contact.releaseSeconds == tempo.timeSeconds(atTick: event.performedOffTick))
    }
    let interval = 60.0 / Double(tempoBPM) / 8
    let first = try #require(contacts.contacts.first)
    let expectedGap = min(0.080, interval / 2)
    #expect(abs((interval - first.releaseSeconds!) - expectedGap) <= 60.0 / Double(tempoBPM) / Double(ScoreTimebase.ticksPerQuarter) + 1e-8)
}

private let r1ProtectedSourceTimingFixtures: [String] = [
    r1Note(notations: "<articulations><tenuto/></articulations>") + r1Note(),
    r1Note(attributes: " release=\"0\"") + r1Note(),
    r1Note(notations: "<slur type=\"start\" number=\"1\"/>")
        + r1Note().replacing("<step>C</step>", with: "<step>D</step>")
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>E</step>"),
    r1Note(notations: "<slur type=\"start\" number=\"1\"/><articulations><tenuto/></articulations>")
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>"),
    r1Note(notations: "<fermata/>") + r1Note(),
    r1Note(notations: "<articulations><staccato/></articulations>") + r1Note()
]

@Test(arguments: r1ProtectedSourceTimingFixtures)
func r1RearticulationPreservesExplicitSourceTiming(notes: String) async throws {
    let playable = notes.contains("<staccato/>") || notes.contains("<step>D</step>")
    let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: notes), playable: playable)
    #expect(plan.noteEvents.map(\.performedOffTick) == baseline.performancePlan.noteEvents.map(\.performedOffTick))
    if notes.contains("release=\"0\"") {
        #expect(baseline.scoreContext.sourceScore.notes.first?.releaseTicks == 0)
    }
    #expect(!plan.noteEvents.contains { event in
        event.timingProvenance.contains { $0.detail?.hasPrefix("piano-rearticulation:") == true }
    })
}

@Test
func r1RearticulationHandlesSharedUnisonAndPreservesEarlierOverlapAndExistingGaps() async throws {
    let cases = [
        r1Note(notations: "<slur type=\"start\" number=\"1\"/>") + r1Note(chord: true)
            + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>"),
        r1Note().replacing("<duration>1</duration>", with: "<duration>4</duration>")
            .replacing("<type>32nd</type>", with: "<type>eighth</type>").replacing("<voice>1</voice>", with: "<voice>2</voice>")
            + "<backup><duration>3</duration></backup>"
            + r1Note(notations: "<slur type=\"start\" number=\"1\"/>") + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>"),
        r1Note() + "<note><rest/><duration>1</duration><type>32nd</type></note>" + r1Note(),
        r1Note() + r1Note(chord: true) + r1Note(),
        r1Note().replacingOccurrences(of: "<duration>1</duration>", with: "<duration>4</duration>")
            .replacingOccurrences(of: "<type>32nd</type>", with: "<type>eighth</type>")
            + "<backup><duration>4</duration></backup>" + r1Note() + r1Note() + r1Note()
    ]
    for (index, notes) in cases.enumerated() {
        let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: notes), playable: [0, 2, 3].contains(index))
        if [0, 3].contains(index) {
            #expect(plan.physicalKeyPlan?.strokes.first?.attackEventIDs.count == 2)
            #expect(plan.noteEvents.prefix(2).allSatisfy { $0.performedOffTick < $0.writtenOffTick })
            #expect(plan.noteEvents.map(\.writtenOffTick) == baseline.performancePlan.noteEvents.map(\.writtenOffTick))
        } else {
            #expect(plan.noteEvents.map(\.performedOffTick) == baseline.performancePlan.noteEvents.map(\.performedOffTick))
        }
        #expect(plan.noteEvents.map(\.contributingPerformedNoteIDs) == baseline.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs))
    }
}

@Test
func r1RearticulationUsesTheCanonicalTempoMapAndKeepsPedalEvents() async throws {
    let notes = "<direction><sound damper-pedal=\"yes\"/></direction>" + r1Note(tie: "start")
        + "<direction><sound tempo=\"200\"/></direction>" + r1Note(tie: "stop") + r1Note() + r1Note()
        + "<direction><sound damper-pedal=\"no\"/></direction>"
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.performancePlan.tempoEvents == baseline.performancePlan.tempoEvents)
    #expect(recital.performancePlan.controllerEvents == baseline.performancePlan.controllerEvents)
    #expect(recital.performancePlan.controllerEvents.count == 2)
    let tempo = ScoreTempoMap(performanceEvents: recital.performancePlan.tempoEvents)
    let events = recital.performancePlan.noteEvents
    for (event, next) in zip(events, events.dropFirst()) {
        let onset = tempo.timeSeconds(atTick: event.performedOnTick)
        let nextOnset = tempo.timeSeconds(atTick: next.performedOnTick)
        let release = tempo.timeSeconds(atTick: event.performedOffTick)
        let expectedGap = min(0.080, (nextOnset - onset) / 2)
        let tickSeconds = tempo.timeSeconds(atTick: event.performedOffTick + 1) - release
        #expect(nextOnset - release >= expectedGap - 1e-8)
        #expect(nextOnset - release <= expectedGap + tickSeconds + 1e-8)
    }
}

@Test
func r1RearticulationKeepsDefaultPreparationAndRepeatedOccurrenceIdentities() async throws {
    let (baseline, recital, _) = try await prepareR1Pair(preparationFixture)
    #expect(ScorePreparationOptions.written.interpretationProfile == .generic)
    #expect(ScorePreparationOptions.referencePlayback.interpretationProfile == .generic)
    #expect(baseline.performancePlan.noteEvents.count == 2)
    #expect(recital.performancePlan.noteEvents.map(\.id) == baseline.performancePlan.noteEvents.map(\.id))
    #expect(recital.performancePlan.noteEvents[0].performedOffTick < baseline.performancePlan.noteEvents[0].performedOffTick)
    #expect(recital.performancePlan.noteEvents[1].performedOffTick == baseline.performancePlan.noteEvents[1].performedOffTick)
}

@Test(arguments: [-0.25, 0.0, 0.25, 1.25], [false, true])
func explicitReleaseSurvivesSlurInPlanPlaybackAndContacts(releaseOffset: Double, repeated: Bool) async throws {
    let notes = r1Note(attributes: " release=\"\(releaseOffset)\"", notations: "<slur type=\"start\" number=\"1\"/>")
        + "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>D</step>")
        + (repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    let divisionTicks = ScoreTimebase.ticksPerQuarter / 8
    let offsetTicks = Int(releaseOffset * Double(divisionTicks))
    let sourceNotes = baseline.scoreContext.sourceScore.notes
    #expect(sourceNotes.first?.releaseTicks == offsetTicks)
    #expect(sourceNotes.map(\.durationTicks) == [divisionTicks, divisionTicks, divisionTicks])
    #expect(sourceNotes.flatMap(\.slurs).map(\.typeToken) == ["start", "stop"])
    #expect(recital.scoreContext.sourceScore.notes == sourceNotes)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.performancePlan.noteEvents.map(\.id) == baseline.performancePlan.noteEvents.map(\.id))
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents.filter { $0.midiNote == 60 }
        #expect(events.count == (repeated ? 2 : 1))
        #expect(Set(events.map(\.id)).count == events.count)
        for event in events {
            #expect(event.performedOffTick == event.writtenOffTick + offsetTicks)
            #expect(event.timingProvenance.contains { $0.kind == .performanceOffset })
            #expect(event.timingProvenance.contains {
                $0.kind == .performanceNotation && $0.detail?.hasPrefix("slur:") == true
            })
        }
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: ["", " attack=\"0.25\"", " release=\"-0.25\"", " release=\"0\"", " release=\"0.25\""])
func slurKeepsDefaultReleaseWhenExplicitPerformanceTimingIsDisabled(attributes: String) async throws {
    let notes = r1Note(attributes: attributes, notations: "<slur type=\"start\" number=\"1\"/>")
        + r1Note(attributes: " attack=\"0.25\"", notations: "<slur type=\"stop\" number=\"1\"/>")
            .replacing("<step>C</step>", with: "<step>D</step>")
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
    let sourceNotes = baseline.scoreContext.sourceScore.notes
    let disabled = try ScoreTimingScheduleBuilder().build(notes: sourceNotes, performanceTimingEnabled: false)
    #expect(disabled[0].performedOffTick == disabled[1].performedOnTick)
    #expect(disabled[0].performedOffTick == disabled[0].writtenOffTick)
    #expect(disabled[0].releasePolicy == .slurLegato)
    #expect(!disabled[0].provenance.contains(.performanceOffset))
    if !attributes.contains("release") {
        for prepared in [baseline, recital] {
            let first = try #require(prepared.performancePlan.noteEvents.first)
            let last = try #require(prepared.performancePlan.noteEvents.last)
            #expect(first.performedOffTick == last.performedOnTick)
            #expect(first.performedOnTick == (attributes.isEmpty ? 0 : ScoreTimebase.ticksPerQuarter / 32))
            try expectPlanReleasesReachPlaybackAndContacts(prepared)
        }
    }
}

@Test(arguments: [false, true])
func slurAcrossWrittenSilenceDoesNotKeepTheKeyDown(useForward: Bool) async throws {
    let silence = useForward ? "<forward><duration>1</duration></forward>"
        : "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"
    let notes = r1Note(notations: "<slur type=\"start\" number=\"1\"/>") + silence
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>D</step>")
    let (baseline, recital, _) = try await prepareR1Pair(r1Fixture(notes: notes))
    let disabled = try ScoreTimingScheduleBuilder().build(notes: baseline.scoreContext.sourceScore.notes,
        performanceTimingEnabled: false)
    #expect(disabled[0].performedOffTick == disabled[0].writtenOffTick)
    #expect(disabled[0].releasePolicy == .writtenDuration)
    for prepared in [baseline, recital] {
        let plan = prepared.performancePlan
        let first = try #require(plan.noteEvents.first)
        let last = try #require(plan.noteEvents.last)
        #expect(plan.noteEvents.count == 2)
        #expect(plan.controllerEvents.isEmpty)
        #expect(first.performedOffTick == first.writtenOffTick)
        #expect(last.performedOnTick - first.performedOffTick == ScoreTimebase.ticksPerQuarter / 8)
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: [false, true], [false, true])
func slurUsesOnlyTheMarkedNotesAtChordBoundaries(startOnFirst: Bool, stopOnFirst: Bool) async throws {
    let starts = "<slur type=\"start\" number=\"1\"/>"
    let stops = "<slur type=\"stop\" number=\"1\"/>"
    let notes = r1Note(notations: startOnFirst ? starts : "")
        + r1Note(notations: startOnFirst ? "" : starts, chord: true)
            .replacing("<step>C</step>", with: "<step>G</step>")
            .replacing("<staff>1</staff>", with: "<staff>2</staff>")
        + r1Note(attributes: " attack=\"0.25\"", notations: stopOnFirst ? stops : "")
            .replacing("<step>C</step>", with: "<step>D</step>")
        + r1Note(attributes: " attack=\"0.5\"", notations: stopOnFirst ? "" : stops, chord: true)
            .replacing("<step>C</step>", with: "<step>F</step>")
            .replacing("<staff>1</staff>", with: "<staff>2</staff>")
    let fixture = r1Fixture(notes: notes).replacing("</divisions>", with: "</divisions><staves>2</staves>")
    let (baseline, recital, _) = try await prepareR1Pair(fixture)
    let q = ScoreTimebase.ticksPerQuarter / 8
    for prepared in [baseline, recital] {
        let byPitch = Dictionary(grouping: prepared.performancePlan.noteEvents, by: \.midiNote)
        let marked = try #require(byPitch[startOnFirst ? 60 : 67]?.first)
        let sibling = try #require(byPitch[startOnFirst ? 67 : 60]?.first)
        let stop = try #require(byPitch[stopOnFirst ? 62 : 65]?.first)
        let otherStop = try #require(byPitch[stopOnFirst ? 65 : 62]?.first)
        #expect(byPitch.count == 4)
        #expect(stop.performedOnTick == (stopOnFirst ? q * 5 / 4 : q * 3 / 2))
        #expect(marked.performedOffTick == stop.performedOnTick)
        #expect(sibling.performedOffTick == q)
        #expect(stop.performedOffTick == q * 2 && otherStop.performedOffTick == q * 2)
        #expect(marked.timingProvenance.contains { $0.kind == .performanceNotation && $0.detail?.hasPrefix("slur:") == true })
        #expect(!sibling.timingProvenance.contains { $0.kind == .performanceNotation && $0.detail?.hasPrefix("slur:") == true })
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: [false, true])
func slurCannotConsumeADifferentPlaybackVoicesStop(upperStopMatches: Bool) async throws {
    func lower(_ xml: String) -> String {
        xml.replacing("<staff>1</staff>", with: "<staff>2</staff>")
            .replacing("<voice>1</voice>", with: "<voice>2</voice>")
    }
    let upperStart = r1Note(notations: "<slur type=\"start\" number=\"01\"/>")
    let lowerStart = lower(r1Note(notations: "<slur type=\"start\" number=\"1\"/>")
        .replacing("<step>C</step>", with: "<step>E</step>"))
    let upperStop = r1Note(attributes: " attack=\"0.25\"",
        notations: "<slur type=\"stop\" number=\"\(upperStopMatches ? "01" : "1")\"/>")
        .replacing("<step>C</step>", with: "<step>D</step>")
    let lowerStop = lower(r1Note(attributes: " attack=\"0.5\"", notations: "<slur type=\"stop\" number=\"1\"/>")
        .replacing("<step>C</step>", with: "<step>F</step>"))
    let backup = "<backup><duration>1</duration></backup>"
    let fixture = r1Fixture(notes: upperStart + backup + lowerStart + upperStop + backup + lowerStop)
        .replacing("</divisions>", with: "</divisions><staves>2</staves>")
    let (baseline, recital, _) = try await prepareR1Pair(fixture)
    let quarterOfWrittenDuration = ScoreTimebase.ticksPerQuarter / 32
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents
        let c = try #require(events.first { $0.midiNote == 60 })
        let d = try #require(events.first { $0.midiNote == 62 })
        let e = try #require(events.first { $0.midiNote == 64 })
        let f = try #require(events.first { $0.midiNote == 65 })
        #expect(events.count == 4)
        #expect(c.performedOffTick == (upperStopMatches ? d.performedOnTick : c.writtenOffTick))
        #expect(f.performedOnTick - e.writtenOffTick == 2 * quarterOfWrittenDuration)
        #expect(e.performedOffTick == f.performedOnTick)
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: [-0.25, 0.0, 0.25])
func explicitTieEndReleaseKeepsOneSoundAndContactInsideSlur(releaseOffset: Double) async throws {
    let notes = r1Note(notations: "<slur type=\"start\" number=\"1\"/>", tie: "start")
        + r1Note(attributes: " release=\"\(releaseOffset)\"", tie: "stop")
        + "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"
        + r1Note(notations: "<slur type=\"stop\" number=\"1\"/>").replacing("<step>C</step>", with: "<step>D</step>")
    let (baseline, recital, replay) = try await prepareR1Pair(r1Fixture(notes: notes))
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes.flatMap(\.slurs).map(\.typeToken) == ["start", "stop"])
    for prepared in [baseline, recital] {
        #expect(prepared.performancePlan.noteEvents.count == 2)
        let tied = try #require(prepared.performancePlan.noteEvents.first)
        #expect(tied.contributingPerformedNoteIDs.count == 2)
        #expect(tied.performedOffTick == tied.writtenOffTick + Int(releaseOffset * Double(ScoreTimebase.ticksPerQuarter / 8)))
        #expect(tied.timingProvenance.contains { $0.kind == .performanceOffset })
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: [-0.25, 0.0, 0.25], [0, 1, 2])
func r1SlurredRepeatedKeysKeepEveryExplicitRelease(releaseOffset: Double, explicitIndex: Int) async throws {
    let notes = ["start", "", "stop", ""].enumerated().map { index, marker in
        r1Note(
            attributes: index == explicitIndex ? " release=\"\(releaseOffset)\"" : "",
            notations: marker.isEmpty ? "" : "<slur type=\"\(marker)\" number=\"1\"/>"
        )
    }.joined()
    let (baseline, r1Plan) = try await prepareR1PlanReview(r1Fixture(notes: notes), playable: releaseOffset < 0)
    #expect(r1Plan.noteEvents.map(\.id) == baseline.performancePlan.noteEvents.map(\.id))
    let offsetTicks = Int(releaseOffset * Double(ScoreTimebase.ticksPerQuarter / 8))
    for plan in [baseline.performancePlan, r1Plan] {
        #expect(plan.noteEvents.count == 4)
        let explicit = plan.noteEvents[explicitIndex]
        #expect(explicit.performedOffTick == explicit.writtenOffTick + offsetTicks)
        #expect(explicit.timingProvenance.contains { $0.kind == .performanceOffset })
        #expect(!explicit.timingProvenance.contains { $0.detail?.hasPrefix("piano-rearticulation:") == true })
    }
    if releaseOffset <= 0 {
        try expectPlanReleasesReachPlaybackAndContacts(baseline)
    } else {
        let plan = baseline.performancePlan, explicit = baseline.performancePlan.noteEvents[explicitIndex]
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        let next = plan.noteEvents[explicitIndex + 1]
        let noteOff = try #require(timeline.events.first {
            if case .noteOff = $0.kind { return $0.sourceEventID == explicit.id.description }
            return false
        })
        let contact = try #require(contacts.contact(forOccurrenceID: explicit.id.description))
        // 通用模式的既有安全归约不变；R1 已在准备阶段明确拒绝这个未解释的重叠。
        #expect(timeline.transportMetrics.retriggeredEventCount == 1)
        #expect(timeline.transportMetrics.preventedStaleOffCount == 1)
        #expect(timeline.transportMetrics.orphanOffCount == 0)
        #expect(noteOff.tick == next.performedOnTick && noteOff.tick < explicit.performedOffTick)
        #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: noteOff.id))
        #expect(contact.releaseSeconds != tempo.timeSeconds(atTick: explicit.performedOffTick))
    }
}

@Test(arguments: [30, 60, 100, 240], [2, 4])
func r1CompletedTieTailKeepsOneAttackAndAllWrittenContributors(tempoBPM: Int, chainLength: Int) async throws {
    var chain = [r1Note(notations: "<slur type=\"start\" number=\"1\"/>", tie: "start")]
    chain += Array(repeating: tieMiddleNote(), count: chainLength - 2)
    chain.append(r1Note(tie: "stop"))
    let following = r1Note(notations: "<slur type=\"stop\" number=\"1\"/>")
        + r1Note(attributes: " release=\"0\"") + tieFixtureRest
        + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    let fixture = preparationMeasuresFixture(chain + [following])
        .replacing("tempo=\"100\"", with: "tempo=\"\(tempoBPM)\"")
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    let original = baseline.performancePlan.noteEvents, events = recital.performancePlan.noteEvents
    #expect(events.count == 6)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes == baseline.scoreContext.sourceScore.notes)
    #expect(recital.performancePlan.id.rawValue.hasSuffix(ScorePhysicalKeyPlan.r1PhysicalOwnershipID))
    #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == 2 * (chainLength + 2))
    let tempo = ScoreTempoMap(performanceEvents: recital.performancePlan.tempoEvents)
    for (index, pair) in zip(original, events).enumerated() {
        let (before, after) = pair
        #expect(after.id == before.id && after.sourceNoteID == before.sourceNoteID)
        #expect(after.performedNoteID == before.performedNoteID)
        #expect(after.contributingSourceNoteIDs == before.contributingSourceNoteIDs)
        #expect(after.contributingPerformedNoteIDs == before.contributingPerformedNoteIDs)
        #expect(after.writtenOnTick == before.writtenOnTick && after.writtenOffTick == before.writtenOffTick)
        #expect(after.performedOnTick == before.performedOnTick)
        #expect(after.velocityResolution == before.velocityResolution)
        #expect(after.handAssignment == before.handAssignment && after.fingerings == before.fingerings)
        #expect(after.staff == before.staff && after.voice == before.voice)
        if index % 3 == 0 {
            #expect(after.contributingSourceNoteIDs.map(\.sourceMeasureIndex) == Array(1...chainLength))
            #expect(after.contributingPerformedNoteIDs.count == chainLength)
        }
        if index % 3 < 2 {
            let next = events[index + 1]
            #expect(before.performedOffTick == next.performedOnTick)
            #expect(after.performedOnTick < after.performedOffTick && after.performedOffTick < next.performedOnTick)
            let nextSeconds = tempo.timeSeconds(atTick: next.performedOnTick)
            let releaseSeconds = tempo.timeSeconds(atTick: after.performedOffTick)
            let expectedGap = min(0.080, (nextSeconds - tempo.timeSeconds(atTick: after.performedOnTick)) / 2)
            let tickSeconds = tempo.timeSeconds(atTick: after.performedOffTick + 1) - releaseSeconds
            #expect(nextSeconds - releaseSeconds >= expectedGap - 1e-8)
            #expect(nextSeconds - releaseSeconds <= expectedGap + tickSeconds + 1e-8)
            #expect(after.timingProvenance.contains {
                $0.kind == .interpretationProfile && $0.sourceIdentity == next.id.description
                    && $0.detail?.contains("originalOffTick=\(before.performedOffTick)") == true
                    && $0.detail?.contains("performedOffTick=\(after.performedOffTick)") == true
            })
        } else {
            #expect(after == before)
        }
    }
    try expectPlanReleasesReachPlaybackAndContacts(recital)
}

@Test(arguments: [-0.25, 0.0, 0.25], [0, 1, 2])
func r1CompletedTieTailPreservesEveryExplicitRelease(releaseOffset: Double, explicitIndex: Int) async throws {
    var chain = [r1Note(tie: "start"), tieMiddleNote(), r1Note(tie: "stop")]
    chain[explicitIndex] = chain[explicitIndex].replacing("<note>", with: "<note release=\"\(releaseOffset)\">")
    let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: chain.joined() + r1Note()),
        playable: explicitIndex == 2 && releaseOffset < 0)
    let before = try #require(baseline.performancePlan.noteEvents.first)
    let after = try #require(plan.noteEvents.first)
    #expect(after == before)
    #expect(after.contributingPerformedNoteIDs.count == 3)
    #expect(after.timingProvenance.contains { $0.kind == .performanceOffset })
    #expect(!after.timingProvenance.contains { $0.detail?.hasPrefix("piano-rearticulation:") == true })
    // 通用模式保持原冲突政策；R1 的无间隙、重叠或 tie 起/中段显式 release 必须拒绝。
    if explicitIndex != 2 || releaseOffset <= 0 {
        try expectPlanReleasesReachPlaybackAndContacts(baseline)
    }
}

@Test(arguments: [0, 1, 2], ["<articulations><tenuto/></articulations>", "<articulations><staccato/></articulations>", "<fermata/>"])
func r1CompletedTieTailProtectsConflictingNotations(index: Int, notation: String) async throws {
    var chain = [r1Note(tie: "start"), tieMiddleNote(), r1Note(tie: "stop")]
    chain[index] = chain[index].replacing("<notations>", with: "<notations>\(notation)")
    let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: chain.joined() + r1Note()),
        playable: index == 2 && notation.contains("<staccato/>"))
    #expect(plan.noteEvents.map(\.performedOffTick) == baseline.performancePlan.noteEvents.map(\.performedOffTick))
    #expect(plan.noteEvents.map(\.contributingPerformedNoteIDs) == baseline.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs))
    #expect(!plan.noteEvents.flatMap(\.timingProvenance).contains {
        $0.detail?.hasPrefix("piano-rearticulation:") == true
    })
}

@Test
func r1CompletedTieTailSupportsSharedUnisonAndProtectsIncompleteChainsEarlierOverlapAndGaps() async throws {
    let complete = r1Note(tie: "start") + r1Note(tie: "stop")
    let otherVoice = r1Note(chord: true).replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let longEarlier = r1Note().replacing("<duration>1</duration>", with: "<duration>8</duration>")
        .replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let cases: [String] = [
        r1Note(tie: "start") + r1Note(),
        r1Note(tie: "stop") + r1Note(),
        tieMiddleNote() + r1Note(),
        r1Note(tie: "start") + tieMiddleNote() + r1Note(),
        tieMiddleNote() + r1Note(tie: "stop") + r1Note(),
        r1Note(tie: "start") + tieFixtureRest + r1Note(tie: "stop") + r1Note(),
        r1Note(tie: "start") + otherVoice + r1Note(tie: "stop") + r1Note(),
        longEarlier + "<backup><duration>7</duration></backup>" + complete + r1Note(),
        complete + tieFixtureRest + r1Note(),
        complete + r1Note(tie: "stop"),
        complete + tieMiddleNote(),
        complete + r1Note().replacing("<step>C</step>", with: "<step>D</step>")
    ]
    for (index, notes) in cases.enumerated() {
        let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: notes), playable: [6, 8, 11].contains(index))
        #expect(plan.noteEvents.map(\.contributingPerformedNoteIDs) == baseline.performancePlan.noteEvents.map(\.contributingPerformedNoteIDs))
        if index == 6 {
            #expect(plan.physicalKeyPlan?.strokes.first?.attackEventIDs.count == 2)
            #expect(plan.noteEvents[0].performedOffTick < baseline.performancePlan.noteEvents[0].performedOffTick)
            #expect(plan.noteEvents.dropFirst() == baseline.performancePlan.noteEvents.dropFirst())
            #expect(plan.noteEvents.map(\.writtenOffTick) == baseline.performancePlan.noteEvents.map(\.writtenOffTick))
        } else {
            #expect(plan.noteEvents.map(\.performedOffTick) == baseline.performancePlan.noteEvents.map(\.performedOffTick))
            #expect(!plan.noteEvents.flatMap(\.timingProvenance).contains {
                $0.detail?.hasPrefix("piano-rearticulation:") == true
            })
        }
    }
}

@Test(arguments: [false, true])
func r1NeverShortensACompleteTieAtAnInteriorIndependentAttack(explicitNextRelease: Bool) async throws {
    let chain = r1Note(tie: "start") + tieMiddleNote() + tieMiddleNote() + r1Note(tie: "stop")
    let next = r1Note(attributes: explicitNextRelease ? " release=\"-0.25\"" : "")
        .replacing("<voice>1</voice>", with: "<voice>2</voice>")
        .replacing("<staff>1</staff>", with: "<staff>2</staff>")
    let notes = chain + "<backup><duration>4</duration></backup>" + tieFixtureRest + next
    let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: notes), playable: false)
    let held = try #require(plan.noteEvents.first)
    #expect(plan.noteEvents == baseline.performancePlan.noteEvents)
    #expect(plan.noteEvents.count == 2 && held.contributingPerformedNoteIDs.count == 4)
    #expect(held.performedOffTick == held.writtenOffTick)
    #expect(plan.physicalKeyValidationIssues.contains { $0.reason == "physical-key-rearm-sustain-uncovered" })
}

@Test
func r1CompletedTieTailKeepsPositiveDurationAtCanonicalTickResolution() async throws {
    let notes = r1Note(tie: "start") + r1Note(tie: "stop") + r1Note() + r1Note()
    let fixture = r1Fixture(notes: notes)
        .replacing("<divisions>8</divisions>", with: "<divisions>\(ScoreTimebase.ticksPerQuarter)</divisions>")
    let (baseline, plan) = try await prepareR1PlanReview(fixture, playable: false)
    let original = baseline.performancePlan.noteEvents, events = plan.noteEvents
    #expect(events.count == 3)
    #expect(original[0].performedOffTick == 2 && events[0].performedOffTick == 1)
    #expect(events[0].performedOnTick == 0 && events[0].contributingPerformedNoteIDs.count == 2)
    #expect(events[1] == original[1])
    #expect(plan.approximations.contains {
        $0.eventIdentity == events[1].id.description && $0.reason == "r1-rearticulation-insufficient-tick-resolution"
    })
    #expect(plan.physicalKeyValidationIssues.contains { $0.reason == "physical-key-rearm-gap-missing" })
    try expectPlanReleasesReachPlaybackAndContacts(baseline)
}

@Test(arguments: [false, true], ["", "-0.25", "0", "0.25"])
func preparationMergesContinuousCrossMeasureTiesAndKeepsTerminalRelease(repeated: Bool, release: String) async throws {
    let finalAttributes = release.isEmpty ? "" : " release=\"\(release)\""
    let fixture = preparationMeasuresFixture([
        r1Note(tie: "start"),
        tieMiddleNote(),
        r1Note(attributes: finalAttributes, tie: "stop") + tieFixtureRest
            + (repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
    ])
    let (baseline, recital, replay) = try await prepareR1Pair(fixture)
    #expect(recital.performancePlan == replay.performancePlan)
    #expect(recital.scoreContext.sourceScore.notes == baseline.scoreContext.sourceScore.notes)
    let division = ScoreTimebase.ticksPerQuarter / 8
    let offset = Int((Double(release) ?? 0) * Double(division))
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents
        #expect(events.count == (repeated ? 2 : 1))
        #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == (repeated ? 6 : 3))
        for (index, event) in events.enumerated() {
            #expect(event.contributingSourceNoteIDs.map(\.sourceMeasureIndex) == [1, 2, 3])
            #expect(event.contributingPerformedNoteIDs.map(\.occurrenceIndex)
                == (repeated ? [index * 3, index * 3 + 1, index * 3 + 2] : [0, 0, 0]))
            #expect(event.writtenOnTick == index * division * 4)
            #expect(event.writtenOffTick == event.writtenOnTick + division * 3)
            #expect(event.performedOnTick == event.writtenOnTick)
            #expect(event.performedOffTick == event.writtenOffTick + offset)
        }
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test(arguments: ["endings", "dal-segno"])
func preparationKeepsTieContributorsSeparateAcrossPerformedRoutes(route: String) async throws {
    let measures: [String]
    let expectedSourceMeasures: [[Int]]
    if route == "endings" {
        measures = [
            "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + r1Note(tie: "start"),
            "<barline location=\"left\"><ending number=\"1\" type=\"start\"/></barline>" + r1Note(tie: "stop")
                + "<barline location=\"right\"><ending number=\"1\" type=\"stop\"/><repeat direction=\"backward\"/></barline>",
            "<barline location=\"left\"><ending number=\"2\" type=\"start\"/></barline>" + r1Note(tie: "stop")
                + "<barline location=\"right\"><ending number=\"2\" type=\"stop\"/></barline>"
        ]
        expectedSourceMeasures = [[1, 2], [1, 3]]
    } else {
        measures = [
            "<direction><sound segno=\"S1\"/></direction>" + r1Note(tie: "start"),
            r1Note(tie: "stop") + "<direction><sound dalsegno=\"S1\"/></direction>"
        ]
        expectedSourceMeasures = [[1, 2], [1, 2]]
    }
    let (baseline, recital, _) = try await prepareR1Pair(preparationMeasuresFixture(measures))
    for prepared in [baseline, recital] {
        let events = prepared.performancePlan.noteEvents
        #expect(events.count == 2)
        #expect(events.map { $0.contributingSourceNoteIDs.map(\.sourceMeasureIndex) } == expectedSourceMeasures)
        #expect(events.map { $0.contributingPerformedNoteIDs.map(\.occurrenceIndex) } == [[0, 1], [2, 3]])
        #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == 4)
        try expectPlanReleasesReachPlaybackAndContacts(prepared)
    }
}

@Test
func preparationNeverCarriesATieAcrossAGapOrAnIndependentSameKeyAttack() async throws {
    let gapFixture = r1Fixture(notes: r1Note(tie: "start") + tieFixtureRest + r1Note(tie: "stop"))
    let interruptedFixture = r1Fixture(notes:
        r1Note(tie: "start").replacing("<duration>1</duration>", with: "<duration>2</duration>")
            .replacing("<type>32nd</type>", with: "<type>16th</type>")
        + "<backup><duration>1</duration></backup>" + r1Note() + r1Note(tie: "stop"))
    let jumpFixture = preparationMeasuresFixture([
        "<direction><sound segno=\"S1\"/></direction>" + r1Note(tie: "start"),
        r1Note().replacing("<step>C</step>", with: "<step>D</step>") + "<direction><sound dalsegno=\"S1\"/></direction>",
        r1Note(tie: "stop")
    ])
    for (fixture, expectedCount) in [(gapFixture, 2), (interruptedFixture, 3), (jumpFixture, 5)] {
        let (baseline, plan) = try await prepareR1PlanReview(fixture, playable: fixture != interruptedFixture)
        for logicalPlan in [baseline.performancePlan, plan] {
            #expect(logicalPlan.noteEvents.count == expectedCount)
            #expect(logicalPlan.noteEvents.allSatisfy { $0.contributingPerformedNoteIDs.count == 1 })
        }
        if fixture != interruptedFixture {
            try expectPlanReleasesReachPlaybackAndContacts(baseline)
        }
    }
}

@Test
func preparationKeepsConcurrentSamePitchTieVoicesSeparateAcrossRepeats() async throws {
    let secondVoiceStart = r1Note(tie: "start").replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let secondVoiceStop = r1Note(tie: "stop").replacing("<voice>1</voice>", with: "<voice>2</voice>")
    let fixture = preparationMeasuresFixture([
        r1Note(tie: "start") + "<backup><duration>1</duration></backup>" + secondVoiceStart,
        r1Note(tie: "stop") + "<backup><duration>1</duration></backup>" + secondVoiceStop
            + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    ])
    let (baseline, plan) = try await prepareR1PlanReview(fixture, playable: true)
    #expect(plan.physicalKeyPlan?.strokes.count == 2)
    #expect(plan.physicalKeyPlan?.strokes.allSatisfy { $0.attackEventIDs.count == 2 } == true)
    for logicalPlan in [baseline.performancePlan, plan] {
        let events = logicalPlan.noteEvents
        #expect(events.count == 4)
        #expect(Set(events.flatMap(\.contributingPerformedNoteIDs)).count == 8)
        for event in events {
            #expect(event.contributingPerformedNoteIDs.count == 2)
            #expect(event.contributingSourceNoteIDs.map(\.sourceMeasureIndex) == [1, 2])
            #expect(event.contributingSourceNoteIDs.allSatisfy { $0.voice == event.voice })
        }
    }
    try expectPlanReleasesReachPlaybackAndContacts(baseline)
}

@Test(arguments: [-0.25, 0.0, 0.25], [0, 1])
func sharedPreparationKeepsItsExistingPolicyForTieStartReleaseConflicts(release: Double, sourceIndex: Int) async throws {
    let attribute = " release=\"\(release)\""
    let notes = r1Note(attributes: sourceIndex == 0 ? attribute : "", tie: "start")
        + tieMiddleNote(attributes: sourceIndex == 1 ? attribute : "")
        + r1Note(tie: "stop")
    let (baseline, plan) = try await prepareR1PlanReview(r1Fixture(notes: notes), playable: false)
    let source = baseline.scoreContext.sourceScore.notes[sourceIndex]
    #expect(source.releaseTicks == Int(release * Double(ScoreTimebase.ticksPerQuarter / 8)))
    #expect(source.startsTie)
    for logicalPlan in [baseline.performancePlan, plan] {
        #expect(logicalPlan.noteEvents.count == 1)
        let event = try #require(logicalPlan.noteEvents.first)
        #expect(event.contributingPerformedNoteIDs.count == 3)
        #expect(event.performedOffTick == event.writtenOffTick)
        #expect(event.timingProvenance.contains { $0.kind == .performanceOffset })
    }
    #expect(plan.physicalKeyValidationIssues.contains { $0.reason == "physical-key-tie-start-release-conflict" })
    try expectPlanReleasesReachPlaybackAndContacts(baseline)
}

private func buildR1ReviewPlan(
    from baseline: PreparedScorePerformance,
    handAssignments: [ScoreSourceNoteID: ScoreHandAssignment]? = nil
) throws -> ScorePerformancePlan {
    let context = baseline.scoreContext, score = context.preparedScore
    let profile = MusicXMLInterpretationProfile.r1PianoReference
    let expressivity = MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true, arpeggiateEnabled: true, wordsSemanticsEnabled: true)
    let words = expressivity.wordsSemanticsEnabled
        ? MusicXMLWordsSemanticsInterpreter().interpret(wordsEvents: score.wordsEvents, tempoEvents: score.tempoEvents) : nil
    let tempo = MusicXMLTempoAdapter.makeMap(tempoEvents: score.tempoEvents + (words?.derivedTempoEvents ?? []),
        tempoRamps: words?.derivedTempoRamps ?? [], partID: context.structuralPartID)
    let timing = try ScoreTimingScheduleBuilder().build(notes: score.notes,
        performanceTimingEnabled: true,
        graceEnabled: expressivity.graceEnabled, logicalInstruments: [context.logicalInstrument],
        arpeggiateEnabled: expressivity.arpeggiateEnabled, interpretationProfile: profile)
    return ScorePerformancePlanBuilder().build(sourceIdentity: baseline.performancePlan.sourceScoreIdentity,
        order: context.orderSelection, logicalInstrument: context.logicalInstrument, notes: score.notes,
        timingSchedule: timing,
        velocityResolver: MusicXMLVelocityResolver(dynamicEvents: score.dynamicEvents, wedgeEvents: score.wedgeEvents,
            wedgeEnabled: expressivity.wedgeEnabled),
        expressivity: expressivity, handAssignments: handAssignments ?? context.handAssignments,
        tempoMap: tempo, pedalTimeline: MusicXMLPedalTimeline(events: score.pedalEvents + (words?.derivedPedalEvents ?? [])),
        tempoAnnotations: words?.tempoAnnotations ?? [],
        fermataTimeline: expressivity.fermataEnabled
            ? MusicXMLFermataTimeline(fermataEvents: score.fermataEvents, notes: score.notes, interpretationProfile: profile) : nil,
        interpretationProfile: profile)
}

private func prepareR1PlanReview(
    _ fixture: String, playable: Bool
) async throws -> (baseline: PreparedScorePerformance, plan: ScorePerformancePlan) {
    let url = try writePreparationFixture(named: "r1-physical-plan-review", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = ScorePreparationService()
    let songID = UUID()
    let baseline = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .referencePlayback)
    let plan = try buildR1ReviewPlan(from: baseline)
    #expect(try plan == buildR1ReviewPlan(from: baseline))
    if playable {
        #expect(plan.physicalKeyValidationIssues.isEmpty)
        let prepared = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .r1ReferencePlayback)
        #expect(prepared.performancePlan == plan)
        try expectPhysicalStrokesReachPlaybackAndContacts(prepared)
    } else {
        #expect(!plan.physicalKeyValidationIssues.isEmpty)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: ScoreTempoMap(performanceEvents: plan.tempoEvents), handSelection: .both)
        #expect(timeline.events.isEmpty && !timeline.physicalKeyPlanIssues.isEmpty)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: { Double($0) }, startTick: 0)
        #expect(PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule).contacts.isEmpty)
        do {
            _ = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .r1ReferencePlayback)
            Issue.record("An invalid physical plan must not become PreparedScorePerformance")
        } catch let error as ScorePreparationError {
            guard case let .unexpected(stage, reason) = error else {
                Issue.record("Unexpected preparation error: \(error)")
                return (baseline, plan)
            }
            #expect(stage == "physicalKeyPlan")
            #expect(reason == plan.physicalKeyValidationIssues.map {
                "\($0.reason):\($0.eventIdentity ?? "plan")"
            }.joined(separator: "; "))
        }
    }
    #expect(try String(contentsOf: url, encoding: .utf8) == fixture)
    return (baseline, plan)
}

private let tieFixtureRest = "<note><rest/><duration>1</duration><voice>1</voice><type>32nd</type><staff>1</staff></note>"

private func tieMiddleNote(attributes: String = "") -> String {
    r1Note(attributes: attributes, tie: "stop")
        .replacing("<voice>", with: "<tie type=\"start\"/><voice>")
        .replacing("</notations>", with: "<tied type=\"start\"/></notations>")
}

private func preparationMeasuresFixture(_ contents: [String]) -> String {
    let measures = contents.enumerated().map { index, content in
        let attributes = index == 0
            ? "<attributes><divisions>8</divisions></attributes><direction><sound tempo=\"100\"/></direction>" : ""
        return "<measure number=\"\(index + 1)\">\(attributes)\(content)</measure>"
    }.joined()
    return "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(measures)</part></score-partwise>"
}

private func expectPlanReleasesReachPlaybackAndContacts(_ prepared: PreparedScorePerformance) throws {
    let plan = prepared.performancePlan
    let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
    let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
    let schedule = ScorePerformanceTimeSchedule(timeline: timeline, tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
    #expect(contacts.contacts.count == plan.noteEvents.count)
    #expect(timeline.transportMetrics.retriggeredEventCount == 0)
    #expect(timeline.transportMetrics.preventedStaleOffCount == 0)
    #expect(timeline.transportMetrics.orphanOffCount == 0)
    let noteOns = timeline.events.filter {
        if case .noteOn = $0.kind { return true }
        return false
    }
    #expect(noteOns.count == plan.noteEvents.count)
    let noteOffs = timeline.events.filter {
        if case .noteOff = $0.kind { return true }
        return false
    }
    #expect(noteOffs.count == plan.noteEvents.count)
    for event in plan.noteEvents {
        let contact = try #require(contacts.contact(forOccurrenceID: event.id.description))
        let matchingOns = noteOns.filter { $0.sourceEventID == event.id.description }
        let matchingOffs = noteOffs.filter { $0.sourceEventID == event.id.description }
        #expect(matchingOns.count == 1 && matchingOns.first?.tick == event.performedOnTick)
        #expect(matchingOffs.count == 1)
        let noteOff = try #require(matchingOffs.first)
        #expect(noteOff.tick == event.performedOffTick)
        #expect(contact.releaseSeconds == schedule.timeSeconds(forEventID: noteOff.id))
        #expect(contact.releaseSeconds == tempo.timeSeconds(atTick: event.performedOffTick))
    }
}

private func r1Fixture(notes: String, tempoBPM: Int = 100) -> String {
    """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>8</divisions></attributes>
    <direction><sound tempo="\(tempoBPM)"/></direction>\(notes)
    </measure></part></score-partwise>
    """
}

private func r1Note(attributes: String = "", notations: String = "", tie: String? = nil, chord: Bool = false) -> String {
    let tieElement = tie.map { "<tie type=\"\($0)\"/>" } ?? ""
    let tiedNotation = tie.map { "<tied type=\"\($0)\"/>" } ?? ""
    return "<note\(attributes)>\(chord ? "<chord/>" : "")<pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>\(tieElement)<voice>1</voice><type>32nd</type><staff>1</staff><notations>\(notations)\(tiedNotation)</notations></note>"
}

private func prepareR1Pair(_ fixture: String) async throws -> (PreparedScorePerformance, PreparedScorePerformance, PreparedScorePerformance) {
    let url = try writePreparationFixture(named: "r1-rearticulation", contents: fixture)
    defer { try? FileManager.default.removeItem(at: url) }
    let service = ScorePreparationService()
    let songID = UUID()
    let baseline = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .referencePlayback)
    let recital = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .r1ReferencePlayback)
    let replay = try await preparePerformanceForTest(service: service, songID: songID, from: url, options: .r1ReferencePlayback)
    #expect(try String(contentsOf: url, encoding: .utf8) == fixture)
    return (baseline, recital, replay)
}

private func preparePerformanceForTest(
    service: ScorePreparationService = ScorePreparationService(),
    songID: UUID,
    from url: URL,
    options: ScorePreparationOptions,
    planning: PianoPerformancePlanningRequest? = nil
) async throws -> PreparedScorePerformance {
    let input = try await service.preparePerformanceSource(songID: songID, from: url, options: options)
    let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
    let facts = try input.preparePerformance(handAssignments: hands)
    var plan = facts.performancePlan
    if let planning {
        guard options.interpretationProfile.id == ScorePhysicalKeyPlan.r1PhysicalOwnershipID else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        plan = try PianoPerformancePlanPreparation.prepare(plan, request: planning, writtenVoices: facts.writtenPlanningVoices)
    }
    return try facts.project(performancePlan: plan)
}

private func writePreparationFixture(named name: String, contents: String = preparationFixture) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString).musicxml")
    try Data(contents.utf8).write(to: url)
    return url
}

private let fourteenRhythmFixture = """
<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>256</divisions></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>1024th</type></note>
<note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><type>512th</type></note>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>256th</type></note>
<note><pitch><step>F</step><octave>4</octave></pitch><duration>8</duration><type>128th</type></note>
<note><pitch><step>G</step><octave>4</octave></pitch><duration>16</duration><type>64th</type></note>
<note><pitch><step>A</step><octave>4</octave></pitch><duration>32</duration><type>32nd</type></note>
<note><pitch><step>B</step><octave>4</octave></pitch><duration>64</duration><type>16th</type></note>
<note><pitch><step>C</step><octave>5</octave></pitch><duration>128</duration><type>eighth</type></note>
<note><pitch><step>D</step><octave>5</octave></pitch><duration>256</duration><type>quarter</type></note>
<note><pitch><step>E</step><octave>5</octave></pitch><duration>512</duration><type>half</type></note>
<note><pitch><step>F</step><octave>5</octave></pitch><duration>1024</duration><type>whole</type></note>
<note><pitch><step>G</step><octave>5</octave></pitch><duration>2048</duration><type>breve</type></note>
<note><pitch><step>A</step><octave>5</octave></pitch><duration>4096</duration><type>long</type></note>
<note><pitch><step>B</step><octave>5</octave></pitch><duration>8192</duration><type>maxima</type></note>
</measure></part></score-partwise>
"""

@Test
func jointPlanningKeepsRawMusicXMLVoicesDistinctAcrossThePianoStaves() async throws {
    let keyboard = planningVoiceKeyboard()
    let request = PianoPerformancePlanningRequest(keyboardLayout: keyboard, keyboardSHA256: String(repeating: "d", count: 64))
    for (middle, assigned) in [("01", ScoreHand.left), ("1", .right)] {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <attributes><divisions>48</divisions><time><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <direction><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>120</per-minute></metronome></direction-type><sound tempo="120"/></direction>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>48</duration><voice>01</voice><type>quarter</type><staff>2</staff><notations><technical><fingering hand="left">3</fingering></technical></notations></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>48</duration><voice>\(middle)</voice><type>quarter</type><staff>1</staff></note>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>48</duration><voice>01</voice><type>quarter</type><staff>2</staff><notations><technical><fingering hand="left">5</fingering></technical></notations></note>
        </measure></part></score-partwise>
        """
        let url = try writePreparationFixture(named: "written-cross-voice", contents: xml)
        defer { try? FileManager.default.removeItem(at: url) }
        let performance = try await preparePerformanceForTest(songID: UUID(), from: url,
            options: .r1ReferencePlayback, planning: request)
        let plan = performance.performancePlan
        let stroke = try #require(plan.physicalKeyPlan?.strokes.first { $0.midiNote == 62 })
        let source = try #require(plan.noteEvents.first { $0.id == stroke.id })
        #expect(source.voice == 1)
        #expect(performance.scoreContext.writtenPlanningVoices[source.sourceNoteID] == middle)
        #expect(stroke.handAssignment.hand == assigned)
        #expect(stroke.performance != nil)
        #expect(plan.physicalKeyValidationIssues.isEmpty)

        if middle == "01" {
            let service = ScorePreparationService()
            let input = try await service.preparePerformanceSource(songID: UUID(), from: url, options: .r1ReferencePlayback)
            let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
            let base = facts.performancePlan
            let writtenVoices = facts.writtenPlanningVoices
            var disconnectedVoices = writtenVoices
            disconnectedVoices[source.sourceNoteID] = "1"
            let linked = try PianoPerformancePlanPreparation.prepare(base, request: request, writtenVoices: writtenVoices)
            let disconnected = try PianoPerformancePlanPreparation.prepare(base, request: request, writtenVoices: disconnectedVoices)
            #expect(linked.id != disconnected.id)
            #expect(linked.noteEvents == disconnected.noteEvents)
            #expect(linked.physicalKeyPlan?.planning?.configuration == disconnected.physicalKeyPlan?.planning?.configuration)
            #expect(linked.physicalKeyPlan?.strokes.first { $0.midiNote == 62 }?.handAssignment.hand == .left)
            #expect(disconnected.physicalKeyPlan?.strokes.first { $0.midiNote == 62 }?.handAssignment.hand == .right)

            let unused = ScoreSourceNoteID(partID: "unknown-part", sourceMeasureIndex: 0, sourceMeasureNumberToken: nil,
                                           staff: nil, voice: nil, sourceOrdinal: 0)
            var withUnusedVoice = writtenVoices
            withUnusedVoice[unused] = "01"
            #expect(try PianoPerformancePlanPreparation.prepare(base, request: request, writtenVoices: withUnusedVoice) == linked)
        }
    }
}

@Test(arguments: [false, true])
func musicXMLRearmCompressionDoesNotSplitAVoiceChordForHandPlanning(sharedKey: Bool) async throws {
    let shared = sharedKey ? """
    <backup><duration>32</duration></backup>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>32</duration><voice>7</voice><type>eighth</type><staff>1</staff></note>
    """ : ""
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
    <attributes><divisions>64</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
    <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <direction><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>120</per-minute></metronome></direction-type><sound tempo="120"/></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>32</duration><voice>01</voice><type>eighth</type><staff>2</staff><notations><technical><fingering hand="left">3</fingering></technical></notations></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>32</duration><voice>01</voice><type>eighth</type><staff>1</staff></note>
    <note><chord/><pitch><step>C</step><octave>4</octave></pitch><duration>32</duration><voice>01</voice><type>eighth</type><staff>1</staff></note>
    <backup><duration>64</duration></backup>
    <forward><duration>31</duration><voice>8</voice><staff>1</staff></forward>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>8</voice><type>256th</type><staff>1</staff></note>
    <note><rest/><duration>32</duration><voice>8</voice><type>eighth</type><staff>1</staff></note>
    \(shared)
    </measure></part></score-partwise>
    """
    let url = try writePreparationFixture(named: "written-compressed-chord", contents: xml)
    defer { try? FileManager.default.removeItem(at: url) }
    let request = PianoPerformancePlanningRequest(keyboardLayout: planningVoiceKeyboard(),
                                                  keyboardSHA256: String(repeating: "d", count: 64))
    let value = try await preparePerformanceForTest(songID: UUID(), from: url,
                                                     options: .r1ReferencePlayback, planning: request)
    let plan = value.performancePlan
    let physical = try #require(plan.physicalKeyPlan)
    let pair = physical.strokes.filter { $0.onTick == ScoreTimebase.ticksPerQuarter / 2 }
    try #require(pair.count == 2)
    let gates = pair.compactMap { $0.performance?.mechanicalGate }
    try #require(gates.count == 2)
    #expect(gates[0].noteOn == gates[1].noteOn)
    #expect(gates[0].attackStart != gates[1].attackStart)
    #expect(pair.allSatisfy { $0.handAssignment.hand == .right })
    #expect(pair.first { $0.midiNote == 60 }?.owners.count == (sharedKey ? 2 : 1))
    #expect(plan.physicalKeyValidationIssues.isEmpty)
}

private func planningVoiceKeyboard() -> PianoFingeringKeyboardLayout {
    .init(keys: (21...108).map { pitch in
        .init(midiNote:pitch, kind:[1,3,6,8,10].contains(pitch % 12) ? .black : .white,
              localX: Double(pitch - 60) * 0.014, contactHalfWidth: 0.006)
    })
}
