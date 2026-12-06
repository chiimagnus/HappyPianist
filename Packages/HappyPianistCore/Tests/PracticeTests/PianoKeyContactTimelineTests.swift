import Foundation
import MusicXML
@testable import Practice
import Testing

@Test
func contactTimelineUsesScheduledEventSecondsForChordsRepeatsLeadInAndPause() throws {
    let first = performanceNote(
        ordinal: 0,
        midiNote: 60,
        onTick: 100,
        offTick: 200,
        fingerings: [MusicXMLFingering(text: "3", provenance: .score)]
    )
    let chord = performanceNote(ordinal: 1, midiNote: 64, onTick: 100, offTick: 200)
    let repeated = performanceNote(ordinal: 2, midiNote: 60, onTick: 300, offTick: 400)
    let plan = performancePlan(notes: [first, chord, repeated])
    let firstGuide = guide(
        id: 10,
        tick: 100,
        stepIndex: 0,
        triggered: [highlightNote(for: first), highlightNote(for: chord)]
    )
    let repeatedGuide = guide(
        id: 20,
        tick: 300,
        stepIndex: 1,
        triggered: [highlightNote(for: repeated)]
    )
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, tick: 100, kind: .pauseSeconds(0.4)),
        .init(id: 1, sourceEventID: first.id.description, tick: 100, kind: .noteOn(midi: 60, velocity: 96)),
        .init(id: 2, sourceEventID: chord.id.description, tick: 100, kind: .noteOn(midi: 64, velocity: 96)),
        .init(id: 3, tick: 100, kind: .advanceStep(index: 0)),
        .init(id: 4, tick: 100, kind: .advanceGuide(index: 0, guideID: 10)),
        .init(id: 5, sourceEventID: first.id.description, tick: 200, kind: .noteOff(midi: 60)),
        .init(id: 6, sourceEventID: chord.id.description, tick: 200, kind: .noteOff(midi: 64)),
        .init(id: 7, sourceEventID: repeated.id.description, tick: 300, kind: .noteOn(midi: 60, velocity: 96)),
        .init(id: 8, tick: 300, kind: .advanceStep(index: 1)),
        .init(id: 9, tick: 300, kind: .advanceGuide(index: 1, guideID: 20)),
        .init(id: 10, sourceEventID: repeated.id.description, tick: 400, kind: .noteOff(midi: 60)),
    ])
    let schedule = schedule(for: timeline, leadInSeconds: 0.25)

    let contacts = PianoKeyContactTimeline(
        plan: plan,
        timeline: timeline,
        schedule: schedule,
        guideProjection: [firstGuide, repeatedGuide],
        stepProjection: [PracticeStep(tick: 100, notes: []), PracticeStep(tick: 300, notes: [])]
    )

    #expect(contacts.contacts.count == 3)
    let firstContact = try #require(contacts.contact(forOccurrenceID: first.id.description))
    let chordContact = try #require(contacts.contact(forOccurrenceID: chord.id.description))
    let repeatedContact = try #require(contacts.contact(forOccurrenceID: repeated.id.description))
    #expect(abs(try #require(firstContact.onsetSeconds) - 1.65) < 0.000_001)
    #expect(abs(try #require(firstContact.releaseSeconds) - 2.65) < 0.000_001)
    #expect(chordContact.onsetSeconds == firstContact.onsetSeconds)
    #expect(firstContact.guideID == 10)
    #expect(firstContact.stepIndex == 0)
    #expect(firstContact.staff == 1)
    #expect(firstContact.fingerings.map(\.text) == ["3"])
    #expect(repeatedContact.guideID == 20)
    #expect(repeatedContact.stepIndex == 1)
    #expect(repeatedContact.occurrenceID != firstContact.occurrenceID)
    #expect(repeatedContact.midiNote == firstContact.midiNote)
}

@Test
func contactTimelineMarksRangeStartHeldNotesWithoutRecomputingTheirOriginalOnset() throws {
    let held = performanceNote(ordinal: 0, midiNote: 48, onTick: 0, offTick: 300, hand: .left)
    let plan = performancePlan(notes: [held])
    let heldGuide = guide(
        id: 42,
        tick: 100,
        stepIndex: 0,
        active: [highlightNote(for: held)]
    )
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, sourceEventID: held.id.description, tick: 100, kind: .noteOn(midi: 48, velocity: 96)),
        .init(id: 1, tick: 100, kind: .advanceStep(index: 0)),
        .init(id: 2, tick: 100, kind: .advanceGuide(index: 0, guideID: 42)),
        .init(id: 3, sourceEventID: held.id.description, tick: 300, kind: .noteOff(midi: 48)),
    ])

    let contacts = PianoKeyContactTimeline(
        plan: plan,
        timeline: timeline,
        schedule: schedule(for: timeline, leadInSeconds: 0.1),
        guideProjection: [heldGuide],
        stepProjection: [PracticeStep(tick: 100, notes: [])]
    )
    let contact = try #require(contacts.contacts.first)

    #expect(contact.carriedIn)
    #expect(contact.staff == 2)
    #expect(contact.guideID == 42)
    #expect(contact.stepIndex == 0)
    #expect(abs(try #require(contact.onsetSeconds) - 1.1) < 0.000_001)
    #expect(abs(try #require(contact.releaseSeconds) - 3.1) < 0.000_001)
}

@Test
func contactTimelineKeepsIncompleteTimelinePairsExplicitlyUnplannable() throws {
    let missingOff = performanceNote(ordinal: 0, midiNote: 60, onTick: 100, offTick: 200)
    let missingOn = performanceNote(ordinal: 1, midiNote: 64, onTick: 100, offTick: 200)
    let plan = performancePlan(notes: [missingOff, missingOn])
    let timeline = AutoplayPerformanceTimeline(events: [
        .init(id: 0, sourceEventID: missingOff.id.description, tick: 100, kind: .noteOn(midi: 60, velocity: 96)),
        .init(id: 1, sourceEventID: missingOn.id.description, tick: 200, kind: .noteOff(midi: 64)),
    ])

    let contacts = PianoKeyContactTimeline(
        plan: plan,
        timeline: timeline,
        schedule: schedule(for: timeline),
        guideProjection: [],
        stepProjection: []
    )
    let missingOffContact = try #require(contacts.contact(forOccurrenceID: missingOff.id.description))
    let missingOnContact = try #require(contacts.contact(forOccurrenceID: missingOn.id.description))

    #expect(missingOffContact.timing == .unplannable(.missingNoteOff))
    #expect(missingOnContact.timing == .unplannable(.missingNoteOn))
    #expect(missingOffContact.onsetSeconds == nil)
    #expect(missingOnContact.releaseSeconds == nil)
}

@Test
func explicitPhysicalStrokesDriveTransportAndContactsWithoutChangingLogicalOwners() throws {
    let plan = try physicalPlanFixture()
    #expect(plan.noteEvents.map(\.performedOffTick) == [1200, 700, 1100])
    #expect(plan.physicalKeyValidationIssues.isEmpty)
    let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: [], stepProjection: [],
        tempoMap: MusicXMLTempoMap(tempoEvents: []), practiceHandMode: .both)
    #expect(timeline.transportMetrics == .empty)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline,
        schedule: schedule(for: timeline, leadInSeconds: 0.25), guideProjection: [], stepProjection: [])
    #expect(contacts.contacts.count == 3)
    for (index, note) in plan.noteEvents.enumerated() {
        let expectedOff = [360, 760, 1200][index]
        let ons = timeline.events.filter {
            $0.sourceEventID == note.id.description && $0.kind == .noteOn(midi: 66, velocity: 96)
        }
        let offs = timeline.events.filter {
            $0.sourceEventID == note.id.description && $0.kind == .noteOff(midi: 66)
        }
        #expect(ons.count == 1 && ons.first?.tick == note.performedOnTick)
        #expect(offs.count == 1 && offs.first?.tick == expectedOff)
        let contact = try #require(contacts.contact(forOccurrenceID: note.id.description))
        #expect(contact.hand == .right)
        #expect(contact.staff == note.staff)
        #expect(contact.releaseSeconds == 0.25 + Double(expectedOff) / 100)
    }
    #expect(!timeline.events.contains { $0.kind == .noteOff(midi: 66) && [700, 1100].contains($0.tick) })
    let controls = timeline.events.compactMap { event -> Int? in
        if case .controlChange = event.kind { return event.tick }
        return nil
    }
    #expect(controls == [0, 720, 730, 1120, 1130, 1300])
}

@Test
func physicalPlanRoundTripRetainsOwnerIntervalsAndIndependentLogicalReleases() throws {
    let plan = try physicalPlanFixture()
    let encoded = try JSONEncoder().encode(plan)
    let root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    let physical = try #require(root["physicalKeyPlan"] as? [String: Any])
    let strokes = try #require(physical["strokes"] as? [[String: Any]])
    #expect(strokes.count == 3)
    #expect(strokes[1]["physicalReleaseTick"] as? Int == 760)
    let owners = try #require(strokes[1]["owners"] as? [[String: Any]])
    #expect(owners.map { $0["endTick"] as? Int } == [760, 700])
    let notes = try #require(root["noteEvents"] as? [[String: Any]])
    #expect(notes[1]["performedOffTick"] as? Int == 700)
    #expect(try JSONDecoder().decode(ScorePerformancePlan.self, from: encoded) == plan)
}

@Test(arguments: [0, 360, 380, 399, 400, 500, 700, 750, 760, 780, 799, 800, 1000, 1100, 1199, 1200])
func physicalRangeResumeNeverLetsOldSamePitchTailCutTheCurrentStroke(start: Int) throws {
    let plan = try physicalPlanFixture()
    let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: [], stepProjection: [],
        tempoMap: MusicXMLTempoMap(tempoEvents: []), practiceHandMode: .both, transportStartTick: start)
    #expect(timeline.transportMetrics == .empty)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule(for: timeline),
        guideProjection: [], stepProjection: [])
    let physicalOffs = [360, 760, 1200]
    let expectedIDs = plan.noteEvents.enumerated().filter { physicalOffs[$0.offset] > start }.map { $0.element.id.description }
    #expect(contacts.contacts.map(\.occurrenceID) == expectedIDs)
    for (index, note) in plan.noteEvents.enumerated() where physicalOffs[index] > start {
        let contact = try #require(contacts.contact(forOccurrenceID: note.id.description))
        #expect(contact.hand == .right)
        #expect(contact.carriedIn == (note.performedOnTick < start))
        #expect(contact.onsetSeconds == Double(max(start, note.performedOnTick)) / 100)
        #expect(contact.releaseSeconds == Double(physicalOffs[index]) / 100)
    }
    let current = plan.noteEvents.enumerated().first {
        $0.element.performedOnTick <= start && start < physicalOffs[$0.offset]
    }
    if let current {
        let startOns = timeline.events.filter {
            if case .noteOn(midi: 66, velocity: 96) = $0.kind { return $0.tick == start }
            return false
        }
        #expect(startOns.count == 1 && startOns.first?.sourceEventID == current.element.id.description)
    } else if start > 0 {
        let resumed = timeline.rangeStartApproximations.compactMap { approximation -> String? in
            if case let .reattackedSustainedNote(id) = approximation { return id.description }
            return nil
        }
        #expect(resumed.count == 1)
        let off = try #require(timeline.events.first {
            $0.sourceEventID == resumed.first && $0.kind == .noteOff(midi: 66)
        })
        #expect(off.tick == start + 1)
        #expect(!contacts.contacts.contains { resumed.contains($0.occurrenceID) })
    }
}

@Test
func physicalActiveRangeClampsTheCurrentStrokeAndPreservesControllerReset() throws {
    let plan = try physicalPlanFixture()
    let source = PracticeSourceMeasureID(partID: "P1", sourceMeasureIndex: 0)
    let occurrence = PracticeMeasureOccurrenceID(sourceMeasureID: source, occurrenceIndex: 0)
    let passage = try #require(PracticePassage(start: occurrence, end: occurrence))
    let range = PracticeActiveRange(passage: passage,
        occurrenceRange: 0..<1, stepRange: 0..<1, tickRange: 500..<900, measureSpans: [])
    let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: [], stepProjection: [],
        tempoMap: MusicXMLTempoMap(tempoEvents: []), practiceHandMode: .both, activeRange: range)
    #expect(timeline.transportMetrics == .empty)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule(for: timeline),
        guideProjection: [], stepProjection: [])
    #expect(contacts.contacts.map(\.occurrenceID) == Array(plan.noteEvents.dropFirst()).map { $0.id.description })
    #expect(contacts.contacts.map(\.onsetSeconds) == [5, 8])
    #expect(contacts.contacts.map(\.releaseSeconds) == [7.6, 9])
    #expect(timeline.events.contains { $0.tick == 900 && $0.kind == .controlChange(controller: 64, value: 0) })
    #expect(!timeline.events.contains { $0.tick > 900 })
}

@Test(arguments: [PracticeHandMode.right, .left])
func genericSingleHandSustainResumeKeepsTheWholePlansEnd(mode: PracticeHandMode) throws {
    let hand: ScoreHand = mode == .right ? .right : .left
    let short = performanceNote(ordinal: 0, midiNote: 60, onTick: 0, offTick: 100, hand: hand)
    let long = performanceNote(ordinal: 1, midiNote: 48, onTick: 0, offTick: 900,
        hand: hand == .right ? .left : .right)
    let base = performancePlan(notes: [short, long])
    let plan = ScorePerformancePlan(id: base.id, sourceScoreIdentity: base.sourceScoreIdentity,
        order: base.order, resolution: base.resolution, noteEvents: base.noteEvents,
        tempoEvents: [], controllerEvents: [
            .init(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: 0,
                controllerNumber: 64, value: 127, outputCapabilityRequirement: .continuousControlChange)
        ], annotations: [], approximations: [])
    let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: [], stepProjection: [],
        tempoMap: MusicXMLTempoMap(tempoEvents: []), practiceHandMode: mode, transportStartTick: 200)
    #expect(plan.physicalKeyPlan == nil)
    #expect(timeline.transportMetrics == .empty)
    #expect(timeline.rangeStartApproximations == [.reattackedSustainedNote(eventID: short.id)])
    let off = try #require(timeline.events.first { $0.kind == .noteOff(midi: 60) })
    #expect(off.tick == 900 && off.sourceEventID == short.id.description)
    #expect(!timeline.events.contains { $0.sourceEventID == long.id.description })
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule(for: timeline),
        guideProjection: [], stepProjection: [])
    #expect(contacts.contacts.count == 1)
    #expect(contacts.contacts.first?.releaseSeconds == 9)
}

@Test(arguments: [
    "declared-unresolved", "missing-plan", "missing-stroke", "duplicate-stroke", "invalid-duration",
    "owner-explicit-off", "missing-owner", "unmarked-rearm", "wrong-rearm-target", "no-pedal",
    "pedal-break", "wrong-hand-source", "explicit-hand-conflict", "changed-velocity",
    "overlap", "zero-gap", "unknown-owner", "schema", "profile", "forged-fingering",
    "missing-attacks", "duplicate-attacks", "foreign-attack", "wrong-onset-attack", "stale-schema"
])
func invalidExplicitPhysicalPlanNeverFallsBackToLogicalPlayback(defect: String) throws {
    let plan = try physicalPlanFixture(defect: defect)
    #expect(!plan.physicalKeyValidationIssues.isEmpty)
    let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: [], stepProjection: [],
        tempoMap: MusicXMLTempoMap(tempoEvents: []), practiceHandMode: .both)
    #expect(timeline.events.isEmpty)
    #expect(timeline.physicalKeyPlanIssues == plan.physicalKeyValidationIssues)
    let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule(for: timeline),
        guideProjection: [], stepProjection: [])
    #expect(contacts.contacts.isEmpty)
}

private func physicalPlanFixture(defect: String? = nil) throws -> ScorePerformancePlan {
    let notes = [
        performanceNote(ordinal: 0, midiNote: 66, onTick: 0, offTick: 1200, assignment: .unknown),
        performanceNote(ordinal: 1, midiNote: 66, onTick: 400, offTick: 700, hand: .left, assignment: .unknown),
        performanceNote(ordinal: 2, midiNote: 66, onTick: 800, offTick: 1100, hand: .left, assignment: .unknown)
    ]
    let idObjects = try notes.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0.id)) }
    func owner(_ index: Int, _ start: Int, _ end: Int) -> [String: Any] {
        ["noteEventID": idObjects[index], "startTick": start, "endTick": end]
    }
    let ownerRows = [
        [owner(0, 0, 360)],
        [owner(0, 400, 760), owner(1, 400, 700)],
        [owner(0, 800, 1200), owner(2, 800, 1100)]
    ]
    var strokes: [[String: Any]] = notes.enumerated().map { index, note in
        var stroke: [String: Any] = [
            "id": idObjects[index], "attackEventIDs": [idObjects[index]], "midiNote": 66, "velocity": 96, "onTick": note.performedOnTick,
            "physicalReleaseTick": [360, 760, 1200][index], "owners": ownerRows[index],
            "handAssignment": ["hand": "right", "provenance": "heuristic"],
            "sourceHandAssignment": ["hand": "right", "provenance": "heuristic"],
            "handSourceEventID": idObjects[0], "fingerings": [],
            "provenance": [["kind": "interpretationProfile", "sourceIdentity": notes[0].id.description,
                "detail": "retained-key-owner:r1-piano-physical-ownership-v6"]]
        ]
        if index < 2 { stroke["rearmForEventID"] = idObjects[index + 1] }
        return stroke
    }
    var root = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(performancePlan(notes: notes))) as? [String: Any])
    root["id"] = ["rawValue": "physical-consumer-fixture|r1-piano-physical-ownership-v6"]
    root["controllerEvents"] = try [0, 720, 730, 1120, 1130, 1300].enumerated().map { index, tick in
        let event = ScorePerformanceControllerEvent(sourceDirectionID: nil, performedOccurrenceIndex: 0,
            tick: tick, controllerNumber: 64, value: index.isMultiple(of: 2) ? 127 : 0,
            outputCapabilityRequirement: .continuousControlChange)
        return try JSONSerialization.jsonObject(with: JSONEncoder().encode(event))
    }
    var physical: [String: Any] = ["schemaVersion": 3,
        "interpretationProfileID": "r1-piano-physical-ownership-v6", "issues": []]
    switch defect {
    case "declared-unresolved":
        physical["issues"] = [["scope": "plan", "reason": "r1-physical-unresolved"]]
    case "missing-stroke": strokes.removeLast()
    case "duplicate-stroke": strokes.append(strokes[0])
    case "invalid-duration": strokes[1]["physicalReleaseTick"] = 400
    case "owner-explicit-off": strokes[1]["owners"] = [owner(0, 400, 760), owner(1, 400, 760)]
    case "missing-owner": strokes[1]["owners"] = [owner(1, 400, 700)]
    case "unmarked-rearm": strokes[0].removeValue(forKey: "rearmForEventID")
    case "wrong-rearm-target": strokes[0]["rearmForEventID"] = idObjects[2]
    case "no-pedal": root["controllerEvents"] = []
    case "pedal-break":
        var controllers = try #require(root["controllerEvents"] as? [[String: Any]])
        controllers.append(["performedOccurrenceIndex": 0, "tick": 380, "controllerNumber": 64,
            "value": 0, "outputCapabilityRequirement": "continuousControlChange"])
        root["controllerEvents"] = controllers
    case "wrong-hand-source": strokes[1]["handSourceEventID"] = idObjects[2]
    case "explicit-hand-conflict":
        var logical = try #require(root["noteEvents"] as? [[String: Any]])
        logical[1]["handAssignment"] = ["hand": "left", "provenance": "score"]
        root["noteEvents"] = logical
    case "changed-velocity": strokes[1]["velocity"] = 45
    case "forged-fingering":
        let fingering = MusicXMLFingering(text: "5", placementToken: "above", provenance: .score)
        var encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(fingering)) as? [String: Any])
        encoded["sourceID"] = [
            "sourceNoteID": try JSONSerialization.jsonObject(with: JSONEncoder().encode(notes[0].sourceNoteID)),
            "sourceOrdinal": 0
        ]
        strokes[1]["fingerings"] = [encoded]
    case "overlap":
        strokes[0]["physicalReleaseTick"] = 410
        strokes[0]["owners"] = [owner(0, 0, 410), owner(1, 400, 410)]
    case "zero-gap":
        strokes[0]["physicalReleaseTick"] = 400
        strokes[0]["owners"] = [owner(0, 0, 400)]
    case "unknown-owner": strokes[1]["owners"] = [owner(0, 400, 760), owner(2, 400, 700)]
    case "missing-attacks": strokes[0]["attackEventIDs"] = [] as [[String: Any]]
    case "duplicate-attacks": strokes[0]["attackEventIDs"] = [idObjects[0], idObjects[0]]
    case "foreign-attack": strokes[0]["attackEventIDs"] = [] as [[String: Any]]; strokes[1]["attackEventIDs"] = [idObjects[0], idObjects[1]]
    case "wrong-onset-attack": strokes[0]["attackEventIDs"] = [idObjects[1]]
    case "stale-schema": physical["schemaVersion"] = 1
    case "schema": physical["schemaVersion"] = 999
    case "profile": physical["interpretationProfileID"] = "r1-piano-rearticulation-v3"
    default: break
    }
    physical["strokes"] = strokes
    if defect != "missing-plan" { root["physicalKeyPlan"] = physical }
    return try JSONDecoder().decode(ScorePerformancePlan.self, from: JSONSerialization.data(withJSONObject: root))
}

private func schedule(
    for timeline: AutoplayPerformanceTimeline,
    leadInSeconds: TimeInterval = 0
) -> AutoplayTimelineTimeSchedule {
    AutoplayTimelineTimeSchedule(
        timeline: timeline,
        tickToSeconds: { Double($0) / 100 },
        startTick: 0,
        leadInSeconds: leadInSeconds
    )
}

private func performancePlan(notes: [ScorePerformanceNoteEvent]) -> ScorePerformancePlan {
    ScorePerformancePlan(
        id: ScorePerformancePlanID(rawValue: "piano-key-contact-timeline"),
        sourceScoreIdentity: ScorePerformanceSourceIdentity(
            songID: UUID(),
            scoreRevision: "test",
            logicalInstrumentID: "piano"
        ),
        order: MusicXMLOrderSelection(requested: .written, applied: .written),
        resolution: ScorePerformanceTickResolution(ticksPerQuarter: 480),
        noteEvents: notes,
        tempoEvents: [],
        controllerEvents: [],
        annotations: [],
        approximations: []
    )
}

private func performanceNote(
    ordinal: Int,
    midiNote: Int,
    onTick: Int,
    offTick: Int,
    hand: ScoreHand = .right,
    fingerings: [MusicXMLFingering] = [],
    assignment: ScoreHandAssignment? = nil
) -> ScorePerformanceNoteEvent {
    let sourceNoteID = MusicXMLSourceNoteID(
        partID: "P1",
        sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1",
        staff: hand == .left ? 2 : 1,
        voice: 1,
        sourceOrdinal: ordinal
    )
    let performedNoteID = MusicXMLPerformedNoteID(sourceID: sourceNoteID, occurrenceIndex: 0)
    return ScorePerformanceNoteEvent(
        id: ScorePerformanceNoteEventID(performedNoteID: performedNoteID, generatedOrdinal: nil),
        sourceNoteID: sourceNoteID,
        performedNoteID: performedNoteID,
        contributingSourceNoteIDs: [sourceNoteID],
        contributingPerformedNoteIDs: [performedNoteID],
        purpose: .source,
        writtenOnTick: onTick,
        writtenOffTick: offTick,
        performedOnTick: onTick,
        performedOffTick: offTick,
        writtenPitch: nil,
        midiNote: midiNote,
        velocityResolution: ScorePerformanceVelocityResolution(
            baseVelocity: 96,
            curveVelocity: nil,
            articulationDelta: 0,
            unclampedVelocity: 96,
            velocity: 96,
            usesGenericDynamicBaseline: false
        ),
        staff: hand == .left ? 2 : 1,
        voice: 1,
        handAssignment: assignment ?? ScoreHandAssignment(hand: hand, provenance: .score),
        fingerings: fingerings,
        timingProvenance: []
    )
}

private func highlightNote(for event: ScorePerformanceNoteEvent) -> PianoHighlightNote {
    PianoHighlightNote(
        occurrenceID: event.id.description,
        midiNote: event.midiNote,
        staff: event.staff,
        voice: event.voice,
        velocity: event.velocity,
        onTick: event.performedOnTick,
        offTick: event.performedOffTick,
        fingerings: event.fingerings,
        handAssignment: event.handAssignment
    )
}

private func guide(
    id: Int,
    tick: Int,
    stepIndex: Int,
    active: [PianoHighlightNote] = [],
    triggered: [PianoHighlightNote] = []
) -> PianoHighlightGuide {
    PianoHighlightGuide(
        id: id,
        kind: triggered.isEmpty ? .sustain : .trigger,
        tick: tick,
        durationTicks: nil,
        practiceStepIndex: stepIndex,
        activeNotes: active,
        triggeredNotes: triggered,
        releasedMIDINotes: []
    )
}
