import Foundation
import MusicCore
import ScorePerformance
import Testing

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


@Test(arguments: [
    "declared-unresolved", "missing-plan", "missing-stroke", "duplicate-stroke", "invalid-duration",
    "owner-explicit-off", "missing-owner", "unmarked-rearm", "wrong-rearm-target", "no-pedal",
    "pedal-break", "wrong-hand-source", "explicit-hand-conflict", "changed-velocity",
    "overlap", "zero-gap", "unknown-owner", "schema", "profile", "forged-fingering",
    "missing-attacks", "duplicate-attacks", "foreign-attack", "wrong-onset-attack", "stale-schema"
])
func independentPhysicalContractRejectsExistingMalformedPlans(defect: String) throws {
    #expect(!(try physicalPlanFixture(defect: defect)).physicalKeyValidationIssues.isEmpty)
}

@Test(arguments: ["hand", "provenance", "confidence"], [false, true])
func sourceHandTamperingPreservesTheLogicalSourceAndExactIssues(field: String, planned: Bool) throws {
    let original = try planned ? plannedFixture() : physicalPlanFixture()
    let modified = try changing(original) { root in
        var physical = root["physicalKeyPlan"] as! [String: Any]
        var strokes = physical["strokes"] as! [[String: Any]]
        var source = strokes[0]["sourceHandAssignment"] as! [String: Any]
        switch field {
        case "hand": source[field] = "left"
        case "provenance": source[field] = "score"
        default: source[field] = 0.5
        }
        strokes[0]["sourceHandAssignment"] = source
        physical["strokes"] = strokes
        root["physicalKeyPlan"] = physical
    }
    #expect(modified.noteEvents == original.noteEvents)
    let eventID = original.noteEvents[0].id.description
    var expected = [ScorePerformanceApproximation(scope: .note, eventIdentity: eventID,
        reason: "physical-key-hand-source-invalid")]
    if !planned {
        expected.append(.init(scope: .note, eventIdentity: eventID, reason: "physical-key-unplanned-decision-invalid"))
    }
    #expect(modified.physicalKeyValidationIssues == expected)
}

@Test
func plannedHeuristicHandCanChangeWithoutRewritingSourceFacts() throws {
    let unplanned = try physicalPlanFixture()
    let planned = try plannedFixture(finalHand: .left)
    #expect(planned.physicalKeyValidationIssues.isEmpty)
    #expect(planned.noteEvents == unplanned.noteEvents)
    #expect(planned.physicalKeyPlan?.strokes.map(\.sourceHandAssignment)
        == unplanned.physicalKeyPlan?.strokes.map(\.sourceHandAssignment))
    #expect(planned.physicalKeyPlan?.strokes.allSatisfy { $0.handAssignment.hand == .left } == true)
}

@Test
func pureContractDoesNotAuthenticateArchiveTimeOrConfigurationIdentity() throws {
    let plan = try plannedFixture()
    #expect(!plan.id.rawValue.contains(PianoPerformancePlanningConfiguration.currentAlgorithmID))
    #expect(plan.physicalKeyPlan?.strokes[0].performance?.mechanicalGate.noteOn == 1001)
    #expect(plan.noteEvents[0].performedOnTick == 0)
    #expect(plan.physicalKeyValidationIssues.isEmpty)
}

@Test(arguments: ["logical", "stroke", "none"])
func physicalIssueOrderRetainsEarlyReturnsAndOnlyFinallySorts(duplicate: String) throws {
    let plan = try changing(physicalPlanFixture()) { root in
        var physical = root["physicalKeyPlan"] as! [String: Any]
        physical["issues"] = [
            ["scope": "plan", "reason": "seed-z"],
            ["scope": "plan", "reason": "seed-a"],
        ]
        physical["schemaVersion"] = 999
        physical["interpretationProfileID"] = "unsupported"
        physical["planning"] = try wire(PianoPerformancePlanningRecord(
            configuration: .init(keyboardSHA256: String(repeating: "a", count: 64)),
            examinedTransitions: -1, prunedStates: 0, availableCandidates: 0))
        if duplicate == "logical" {
            var notes = root["noteEvents"] as! [[String: Any]]
            notes.append(notes[0])
            root["noteEvents"] = notes
        } else if duplicate == "stroke" {
            var strokes = physical["strokes"] as! [[String: Any]]
            strokes.append(strokes[0])
            physical["strokes"] = strokes
        }
        root["physicalKeyPlan"] = physical
    }
    let prefix: [ScorePerformanceApproximation] = [
        .init(scope: .plan, eventIdentity: nil, reason: "seed-z"),
        .init(scope: .plan, eventIdentity: nil, reason: "seed-a"),
        .init(scope: .plan, eventIdentity: nil, reason: "physical-key-schema-unsupported"),
        .init(scope: .plan, eventIdentity: nil, reason: "physical-key-profile-mismatch"),
    ]
    let expected: [ScorePerformanceApproximation]
    switch duplicate {
    case "logical":
        expected = prefix + [.init(scope: .plan, eventIdentity: nil, reason: "physical-key-logical-identity-duplicate")]
    case "stroke":
        expected = prefix + [
            .init(scope: .plan, eventIdentity: nil, reason: "physical-key-planning-input-invalid"),
            .init(scope: .plan, eventIdentity: nil, reason: "physical-key-stroke-identity-duplicate"),
        ]
    default:
        expected = plan.noteEvents.map {
            .init(scope: .note, eventIdentity: $0.id.description, reason: "physical-key-selected-fingering-missing")
        } + [
            .init(scope: .plan, eventIdentity: nil, reason: "physical-key-planning-input-invalid"),
            .init(scope: .plan, eventIdentity: nil, reason: "physical-key-profile-mismatch"),
            .init(scope: .plan, eventIdentity: nil, reason: "physical-key-schema-unsupported"),
            .init(scope: .plan, eventIdentity: nil, reason: "seed-a"),
            .init(scope: .plan, eventIdentity: nil, reason: "seed-z"),
        ]
    }
    #expect(plan.physicalKeyValidationIssues == expected)
}

private func wire<T: Encodable>(_ value: T) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
}

private func changing(_ plan: ScorePerformancePlan, _ mutate: (inout [String: Any]) throws -> Void) throws -> ScorePerformancePlan {
    var root = try wire(plan)
    try mutate(&root)
    return try JSONDecoder().decode(ScorePerformancePlan.self, from: JSONSerialization.data(withJSONObject: root))
}

private func plannedFixture(finalHand: ScoreHand = .right) throws -> ScorePerformancePlan {
    try changing(physicalPlanFixture()) { root in
        var physical = root["physicalKeyPlan"] as! [String: Any]
        var strokes = physical["strokes"] as! [[String: Any]]
        for index in strokes.indices {
            let id = try JSONDecoder().decode(ScorePerformanceNoteEventID.self,
                from: JSONSerialization.data(withJSONObject: strokes[index]["id"]!))
            strokes[index]["handAssignment"] = ["hand": finalHand.rawValue, "provenance": "heuristic"]
            strokes[index]["performance"] = try wire(ScorePhysicalKeyPerformance(
                finger: 3, fingeringSource: .planned,
                mechanicalGate: .init(occurrenceID: id.description,
                    noteOn: 1001 + Double(index) * 10, noteOff: 1002 + Double(index) * 10,
                    attackStart: 1000 + Double(index) * 10, releaseEnd: 1003 + Double(index) * 10)))
            var provenance = strokes[index]["provenance"] as! [[String: Any]]
            provenance.append(["kind": "interpretationProfile", "sourceIdentity": id.description,
                "detail": "joint-hand-fingering:" + PianoPerformancePlanningConfiguration.currentAlgorithmID])
            strokes[index]["provenance"] = provenance
        }
        physical["strokes"] = strokes
        physical["planning"] = try wire(PianoPerformancePlanningRecord(
            configuration: .init(keyboardSHA256: String(repeating: "a", count: 64)),
            examinedTransitions: 210, prunedStates: 31, availableCandidates: 8))
        root["physicalKeyPlan"] = physical
    }
}


@Test(arguments: [ScoreHand.left, .right],
      [ScoreHandAssignmentProvenance.score, .user, .teacher, .heuristic, .unresolved])
func nonUnknownHandKeepsTheEntireSourceAssignment(hand: ScoreHand, provenance: ScoreHandAssignmentProvenance) {
    let assignment = ScoreHandAssignment(hand: hand, provenance: provenance, confidence: 0.625)
    let note = performanceNote(ordinal: 0, midiNote: 60, onTick: 0, offTick: 100,
        hand: hand == .left ? .right : .left, assignment: assignment)
    #expect(ScorePhysicalKeyPlan.resolvedHandAssignment(for: note) == assignment)
}

@Test(arguments: [ScoreFingeringProvenance.score, .user, .teacher])
func unknownHandUsesTheFirstNonemptyExplicitFingering(provenance: ScoreFingeringProvenance) throws {
    let fingers: [ScoreFingering] = [
        .init(text: "", hand: .right, provenance: .score),
        .init(text: "3", provenance: .score),
        .init(text: "3", hand: .left, provenance: provenance),
        .init(text: "3", hand: .left, provenance: .score),
    ]
    let note = performanceNote(ordinal: 0, midiNote: 60, onTick: 0, offTick: 100,
        hand: .right, fingerings: fingers, assignment: .unknown)
    let expectedProvenance = try #require(ScoreHandAssignmentProvenance(rawValue: provenance.rawValue))
    #expect(ScorePhysicalKeyPlan.resolvedHandAssignment(for: note)
        == .init(hand: .left, provenance: expectedProvenance))
    let conflict = performanceNote(ordinal: 0, midiNote: 60, onTick: 0, offTick: 100,
        fingerings: fingers + [.init(text: "3", hand: .right, provenance: .teacher)], assignment: .unknown)
    #expect(ScorePhysicalKeyPlan.resolvedHandAssignment(for: conflict) == nil)
}

@Test(arguments: [0, 1, 2, 3])
func unknownHandFallsBackOnlyToTheTwoKnownStaves(staff: Int) throws {
    let original = performanceNote(ordinal: 0, midiNote: 60, onTick: 0, offTick: 100, assignment: .unknown)
    var encoded = try wire(original)
    encoded["staff"] = staff
    let note = try JSONDecoder().decode(ScorePerformanceNoteEvent.self,
        from: JSONSerialization.data(withJSONObject: encoded))
    let expected: ScoreHandAssignment? = switch staff {
    case 1: .init(hand: .right, provenance: .heuristic)
    case 2: .init(hand: .left, provenance: .heuristic)
    default: nil
    }
    #expect(ScorePhysicalKeyPlan.resolvedHandAssignment(for: note) == expected)
}

@Test(arguments: ["", "1", "5", "+3", "03", " 3", "3 ", "0", "6", "3.0", "3-4"])
func compatibleFingeringsRetainDecodedNumberGrammar(text: String) throws {
    var encoded = try wire(ScoreFingering(text: "3", provenance: .score))
    encoded["text"] = text
    let fingering = try JSONDecoder().decode(ScoreFingering.self,
        from: JSONSerialization.data(withJSONObject: encoded))
    #expect(fingering.text == text)
    let accepted = ["", "1", "5", "+3", "03"].contains(text)
    for hand in ScoreHand.allCases {
        #expect(ScorePhysicalKeyPlan.fingeringsAreCompatible([fingering], with: hand) == accepted)
    }
}

@Test(arguments: [ScoreFingeringOption.unspecified, .disabled, .enabled, .unsupported(sourceToken: "other")],
      [ScoreFingeringOption.unspecified, .disabled, .enabled, .unsupported(sourceToken: "other")])
func compatibleFingeringsPreserveSubstitutionAndAlternateRules(substitution: ScoreFingeringOption,
                                                               alternate: ScoreFingeringOption) {
    let value = ScoreFingering(text: "3", substitution: substitution, alternate: alternate, provenance: .score)
    let expected = [ScoreFingeringOption.unspecified, .disabled].contains(substitution)
        && [ScoreFingeringOption.unspecified, .disabled].contains(alternate)
    #expect(ScorePhysicalKeyPlan.fingeringsAreCompatible([value], with: .unknown) == expected)
    let empty = ScoreFingering(text: "", substitution: substitution, alternate: alternate,
        hand: .unsupported(sourceToken: "other"), provenance: .score)
    #expect(ScorePhysicalKeyPlan.fingeringsAreCompatible([empty], with: .unknown))
}

@Test
func compatibleFingeringsRetainMultiplicityAndRequireOneFingerAndCompatibleHands() {
    let left = ScoreFingering(text: "3", hand: .left, provenance: .score)
    #expect(ScorePhysicalKeyPlan.fingeringsAreCompatible([left, left], with: .left))
    #expect(!ScorePhysicalKeyPlan.fingeringsAreCompatible([left], with: .right))
    #expect(!ScorePhysicalKeyPlan.fingeringsAreCompatible([left], with: .unknown))
    #expect(!ScorePhysicalKeyPlan.fingeringsAreCompatible([left, .init(text: "4", hand: .left, provenance: .score)], with: .left))
    #expect(!ScorePhysicalKeyPlan.fingeringsAreCompatible([
        .init(text: "3", hand: .unsupported(sourceToken: "other"), provenance: .score)], with: .left))
}

@Test
func rearmCoverageUsesThePreviousPedalStateAndHalfOpenStableControlOrder() {
    func cc(_ tick: Int, _ value: UInt8, controller: UInt8 = 64) -> ScorePerformanceControllerEvent {
        .init(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: tick,
            controllerNumber: controller, value: value, outputCapabilityRequirement: .continuousControlChange)
    }
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(10, 127)]))
    #expect(ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 64), cc(20, 0)]))
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 63)]))
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 127), cc(10, 0)]))
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 0), cc(0, 127), cc(15, 0)]))
    #expect(ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 0), cc(0, 127)]))
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 127), cc(0, 0)]))
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 20, events: [cc(0, 127, controller: 66)]))
    #expect(!ScorePhysicalKeyPlan.pedalCoversRearm(from: 10, to: 10, events: [cc(0, 127)]))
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
        let fingering = ScoreFingering(text: "5", placementToken: "above", provenance: .score)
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

private func performancePlan(notes: [ScorePerformanceNoteEvent]) -> ScorePerformancePlan {
    ScorePerformancePlan(
        id: ScorePerformancePlanID(rawValue: "piano-key-contact-timeline"),
        sourceScoreIdentity: ScorePerformanceSourceIdentity(
            songID: UUID(),
            scoreRevision: "test",
            logicalInstrumentID: "piano"
        ),
        order: ScorePerformanceOrderSelection(requested: .written, applied: .written),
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
    fingerings: [ScoreFingering] = [],
    assignment: ScoreHandAssignment? = nil
) -> ScorePerformanceNoteEvent {
    let sourceNoteID = ScoreSourceNoteID(
        partID: "P1",
        sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1",
        staff: hand == .left ? 2 : 1,
        voice: 1,
        sourceOrdinal: ordinal
    )
    let performedNoteID = ScoreNoteOccurrenceID(sourceID: sourceNoteID, occurrenceIndex: 0)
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
