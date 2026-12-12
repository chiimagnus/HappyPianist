import Foundation
import MusicCore
import ScorePerformance
import HappyPianistTestFixtures
import MusicXML
@testable import Practice
import Testing

private func jointContact(_ id: String, _ midi: Int, _ hand: ScoreHand, _ on: Double, _ off: Double,
                          provenance: ScoreHandAssignmentProvenance = .heuristic,
                          fingerings: [ScoreFingering] = []) -> PianoKeyContactTimeline.Contact {
    .init(occurrenceID: id, midiNote: midi, staff: hand == .left ? 2 : 1,
          handAssignment: .init(hand: hand, provenance: provenance), fingerings: fingerings,
          velocity: 80, guideID: nil, stepIndex: nil, carriedIn: false,
          timing: .scheduled(onsetSeconds: on, releaseSeconds: off))
}

private func jointLayout(_ keys: [(Int, Double)]) -> PianoFingeringKeyboardLayout {
    .init(keys: keys.map { .init(midiNote: $0.0,
        kind: [1, 3, 6, 8, 10].contains($0.0 % 12) ? .black : .white, localX: $0.1) })
}

@Test(arguments: [1, 2, 4, 8, 16])
func jointPlanningKeepsExploredHandAllocationsAheadOfFingerVariants(_ limit: Int) throws {
    let ids = ["chord-low", "chord-middle", "chord-high"]
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact(ids[0], 59, .left, 1, 2),
        jointContact(ids[1], 62, .left, 1, 2),
        jointContact(ids[2], 66, .left, 1, 2),
        jointContact("later", 72, .right, 3, 4, provenance: .teacher,
                     fingerings: [.init(text: "3", hand: .right, provenance: .teacher)]),
    ])
    let layout = jointLayout([(59, 0), (62, 0.047), (66, 0.094), (72, 0.176)])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(maximumCandidates: limit, explorationOccurrenceIDs: ids))
    #expect(result.status == .complete)
    #expect(result.candidates.count == limit)
    let handAllocations = result.candidates.map { plan in
        ids.map { id in
            guard case let .planned(hand, _, _) = plan.result(forOccurrenceID: id)?.resolution else {
                Issue.record("An explored contact disappeared")
                return "missing"
            }
            return hand.rawValue
        }.joined(separator: "/")
    }
    // Three unconstrained notes fit either hand: all eight allocations are distinct alternatives.
    #expect(Set(handAllocations.prefix(8)).count == min(limit, 8))
    if limit >= 8 {
        #expect(Set(handAllocations.prefix(8)) == Set([
            "left/left/left", "left/left/right", "left/right/left", "left/right/right",
            "right/left/left", "right/left/right", "right/right/left", "right/right/right",
        ]))
    }
    for candidate in result.candidates {
        #expect(candidate.results.count == contacts.contacts.count)
        #expect(candidate.result(forOccurrenceID: "later")?.resolution == .planned(hand: .right, finger: 3, source: .score))
    }
    #expect(try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(maximumCandidates: limit, explorationOccurrenceIDs: ids)) == result)
}

@Test(arguments: [ScoreHandAssignmentProvenance.score, .user, .teacher])
func jointPlanningExplorationRetainsHardHandsAndFingers(_ provenance: ScoreHandAssignmentProvenance) throws {
    let ids = ["low", "fixed-middle", "high"]
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact(ids[0], 59, .left, 1, 2),
        jointContact(ids[1], 62, .left, 1, 2, provenance: provenance,
                     fingerings: [.init(text: "3", hand: .left, provenance: .score)]),
        jointContact(ids[2], 66, .left, 1, 2),
    ])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts,
        keyboardLayout: jointLayout([(59, 0), (62, 0.047), (66, 0.094)]),
        options: .init(explorationOccurrenceIDs: ids))
    #expect(result.status == .complete)
    let allocations = result.candidates.map { plan in
        #expect(plan.result(forOccurrenceID: ids[1])?.resolution == .planned(hand: .left, finger: 3, source: .score))
        return ids.map { id in
            guard case let .planned(hand, _, _) = plan.result(forOccurrenceID: id)?.resolution else { return "missing" }
            return hand.rawValue
        }.joined(separator: "/")
    }
    #expect(Set(allocations.prefix(4)) == Set([
        "left/left/left", "left/left/right", "right/left/left", "right/left/right",
    ]))
}

@Test(arguments: [1.0, 1.5])
func jointPlanningExplorationSpansHeldContactsAndSeparateOnsets(_ secondOnset: Double) throws {
    let ids = ["low", "middle", "high"]
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("held-owner", 53, .left, 0.5, 1.8, provenance: .teacher,
                     fingerings: [.init(text: "5", hand: .left, provenance: .teacher)]),
        jointContact(ids[0], 59, .left, 1, 2),
        jointContact(ids[1], 62, .left, secondOnset, 2.5),
        jointContact(ids[2], 66, .left, secondOnset, 2.5),
        jointContact("later", 72, .right, 3, 4, provenance: .user,
                     fingerings: [.init(text: "3", hand: .right, provenance: .user)]),
    ])
    let layout = jointLayout([(53, -0.094), (59, 0), (62, 0.047), (66, 0.094), (72, 0.176)])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(explorationOccurrenceIDs: ids))
    #expect(result.status == .complete)
    #expect(result.candidates.count == 8)
    let allocations = result.candidates.map { plan in
        #expect(plan.results.count == contacts.contacts.count)
        #expect(plan.result(forOccurrenceID: "held-owner")?.resolution == .planned(hand: .left, finger: 5, source: .score))
        #expect(plan.result(forOccurrenceID: "later")?.resolution == .planned(hand: .right, finger: 3, source: .score))
        return ids.map { id in
            guard case let .planned(hand, _, _) = plan.result(forOccurrenceID: id)?.resolution else { return "missing" }
            return hand.rawValue
        }.joined(separator: "/")
    }
    #expect(Set(allocations).count == 8)
}

@Test(arguments: [8, 128])
func jointPlanningExplorationSurvivesLaterAllocationPressure(_ stateLimit: Int) throws {
    let ids = ["early-low", "early-middle", "early-high"]
    var values = [
        jointContact(ids[0], 59, .left, 1, 1.2),
        jointContact(ids[1], 62, .left, 1, 1.2),
        jointContact(ids[2], 66, .left, 1, 1.2),
    ]
    // Ten new notes require five fingers per hand and offer 252 active allocations.
    // They must not erase the requested earlier hand histories from a smaller beam.
    values += (48...57).map { jointContact("dense-" + String($0), $0, .left, 2, 2.3) }
    let keys = (48...57).map { ($0, Double($0 - 48) * 0.01) }
        + [(59, 0.11), (62, 0.14), (66, 0.18)]
    let result = try PianoFingeringPlanner().jointPlans(contacts: .init(contacts: values),
        keyboardLayout: jointLayout(keys),
        options: .init(maximumStates: stateLimit, maximumStatesPerHandConfiguration: stateLimit == 8 ? 1 : 16,
                       explorationOccurrenceIDs: ids))
    #expect(result.status == .complete)
    #expect(result.candidates.count == 8)
    let allocations = result.candidates.map { plan in
        #expect(plan.results.count == values.count)
        return ids.map { id in
            guard case let .planned(hand, _, _) = plan.result(forOccurrenceID: id)?.resolution else { return "missing" }
            return hand.rawValue
        }.joined(separator: "/")
    }
    #expect(Set(allocations).count == 8)
}

@Test
func jointPlanningExplorationKeepsFailureAndCancellationSemantics() async throws {
    let planner = PianoFingeringPlanner()
    let layout = jointLayout([(60, 0), (62, 0.0235)])
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("one", 60, .right, 1, 1.2), jointContact("two", 62, .right, 1.1, 1.3),
    ])
    let exhausted = try planner.jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(maximumTransitions: 1, explorationOccurrenceIDs: ["one"]))
    #expect(exhausted.status == .searchBudgetExhausted)
    #expect(exhausted.examinedTransitions == 2)
    #expect(exhausted.candidates.isEmpty && exhausted.constraintWitness == nil)
    let invalid = try planner.jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(explorationOccurrenceIDs: ["absent"]))
    #expect(invalid.status == .invalidInput && invalid.examinedTransitions == 0)
    let explicit: [ScoreFingering] = [.init(text: "2", hand: .right, provenance: .score)]
    let impossible = PianoKeyContactTimeline(contacts: [
        jointContact("one", 60, .right, 1, 1.2, fingerings: explicit),
        jointContact("two", 62, .right, 1.2, 1.4, fingerings: explicit),
    ])
    let noSolution = try planner.jointPlans(contacts: impossible, keyboardLayout: layout,
        options: .init(explorationOccurrenceIDs: ["one"]))
    #expect(noSolution.status == .noDiscreteSolution && noSolution.candidates.isEmpty)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try planner.jointPlans(contacts: contacts, keyboardLayout: layout,
            options: .init(explorationOccurrenceIDs: ["one"]))
    }
    await #expect(throws: CancellationError.self) { _ = try await task.value }
}

@Test
func jointPlanningUsesCompleteMechanicalOverlapAndPreservesTheSource() throws {
    // Deliberately degenerate point domains reproduce the retired center-only model; real caps are tested below.
    let layout = jointLayout([(43, -0.29375), (59, -0.08225), (67, 0.03525)])
    let source = PianoKeyContactTimeline(contacts: [
        jointContact("upper", 67, .right, 0, 0.15625),
        jointContact("bass", 43, .left, 0, 0.3125),
        jointContact("incoming", 59, .left, 0.3125, 0.46875),
    ])
    let original = source
    let planner = PianoFingeringPlanner()
    #expect(try planner.plan(contacts: source, keyboardLayout: layout).results.allSatisfy {
        if case .planned = $0.resolution { true } else { false }
    })
    let mechanical = try PianoMechanicalContactTimeline(nativeContacts: source, leadInSeconds: 1)
    #expect(try planner.plan(contacts: mechanical.contacts, keyboardLayout: layout).results.contains {
        $0.resolution == .unplanned(.spanExceeded)
    })
    let result = try planner.jointPlans(contacts: mechanical.contacts, keyboardLayout: layout)
    #expect(result.status == .complete)
    let selected = try #require(result.candidates.first)
    #expect(selected.results.count == 3)
    if case let .planned(hand, _, _) = selected.result(forOccurrenceID: "incoming")?.resolution {
        #expect(hand == .right)
    } else { Issue.record("The incoming physical stroke needs a resolved hand and finger") }
    #expect(source == original)
    #expect(try planner.jointPlans(contacts: mechanical.contacts, keyboardLayout: layout) == result)
}

@Test(arguments: [ScoreHand.left, .right], [ScoreHandAssignmentProvenance.score, .user, .teacher])
func jointPlanningCannotChangeEitherExplicitHandAndMirror(_ hand: ScoreHand,
                                                         _ provenance: ScoreHandAssignmentProvenance) throws {
    let sign = hand == .left ? 1.0 : -1.0
    let layout = jointLayout([(43, -0.29375 * sign), (59, -0.08225 * sign)])
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("held", 43, hand, 0.965, 1.3575, provenance: provenance),
        jointContact("incoming", 59, hand, 1.2775, 1.51375, provenance: provenance),
    ])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout)
    #expect(result.candidates.isEmpty)
    #expect(result.status == .noDiscreteSolution || result.status == .searchBudgetExhausted)
    // A single fixed hand remains fixed even though the other soft note may move.
    let mixed = PianoKeyContactTimeline(contacts: [
        jointContact("held", 43, hand, 0.965, 1.3575),
        contacts.contacts[1],
    ])
    let alternatives = try PianoFingeringPlanner().jointPlans(contacts: mixed, keyboardLayout: layout)
    #expect(alternatives.status == .complete)
    for plan in alternatives.candidates {
        if case let .planned(actual, _, _) = plan.result(forOccurrenceID: "incoming")?.resolution {
            #expect(actual == hand)
        } else { Issue.record("An explicit hand disappeared") }
    }
}

@Test
func jointPlanningHonorsAllLogicalOwnersAndLaterManualFingers() throws {
    let layout = jointLayout([(60, 0), (62, 0.0235), (64, 0.047)])
    let shared = PianoKeyContactTimeline(contacts: [jointContact("shared", 60, .left, 1, 2)])
    let conflict = try PianoFingeringPlanner().jointPlans(contacts: shared, keyboardLayout: layout,
                                                        hardOwnerHands: ["shared": [.left, .right]])
    #expect(conflict.status == .invalidInput)
    #expect(conflict.issues.first?.resolution == .unplanned(.manualHandConflict))
    let owner = try PianoFingeringPlanner().jointPlans(contacts: shared, keyboardLayout: layout,
                                                     hardOwnerHands: ["shared": [.right]])
    #expect(owner.status == .complete)
    for plan in owner.candidates {
        if case let .planned(hand, _, _) = plan.results[0].resolution { #expect(hand == .right) }
        else { Issue.record("The retained owner's hard hand was lost") }
    }
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("held", 60, .right, 1, 2, fingerings: [.init(text: "1", provenance: .teacher)]),
        jointContact("later", 62, .right, 1.3, 1.6, fingerings: [.init(text: "1", provenance: .user)]),
        jointContact("tail", 64, .right, 1.7, 1.9, fingerings: [.init(text: "3", hand: .right, provenance: .score)]),
    ])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
                                                      hardOwnerHands: ["held": [.right]])
    #expect(result.status == .complete)
    for plan in result.candidates {
        #expect(plan.result(forOccurrenceID: "held")?.resolution == .planned(hand: .right, finger: 1, source: .score))
        #expect(plan.result(forOccurrenceID: "later")?.resolution == .planned(hand: .left, finger: 1, source: .score))
        #expect(plan.result(forOccurrenceID: "tail")?.resolution == .planned(hand: .right, finger: 3, source: .score))
    }
}

@Test
func jointPlanningBudgetFailureDoesNotClaimAnatomicalInfeasibility() throws {
    let layout = jointLayout([(60, 0), (62, 0.0235)])
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("one", 60, .right, 1, 1.2), jointContact("two", 62, .right, 1.1, 1.3),
    ])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(maximumTransitions: 1))
    #expect(result.status == .searchBudgetExhausted)
    #expect(result.candidates.isEmpty)
    #expect(result.examinedTransitions > 1)
    #expect(!result.failedOccurrenceIDs.isEmpty)
    let invalid = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(maximumStates: 0))
    #expect(invalid.status == .invalidInput)
}

@Test
func jointPlanningRejectsSameKeyDoubleOccupationAndZeroTimeFingerRelocation() throws {
    let layout = jointLayout([(60, 0), (62, 0.0235)])
    let overlaps = PianoKeyContactTimeline(contacts: [
        jointContact("one", 60, .right, 1, 1.3), jointContact("two", 60, .left, 1.1, 1.4),
    ])
    #expect(try PianoFingeringPlanner().jointPlans(contacts: overlaps, keyboardLayout: layout).status == .invalidInput)
    let explicit: [ScoreFingering] = [.init(text: "2", hand: .right, provenance: .score)]
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("one", 60, .right, 1, 1.2, fingerings: explicit),
        jointContact("two", 62, .right, 1.2, 1.4, fingerings: explicit),
    ])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout)
    #expect(result.status == .noDiscreteSolution)
    #expect(result.candidates.isEmpty)
}

@Test
func jointPlanningProvesCapacityOnlyWithinTheFullKeyGateOccupancyModel() throws {
    let layout = jointLayout([(40, -0.34075), (55, -0.12925), (76, 0.15275), (78, 0.18392)])
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("E2", 40, .left, 20.965, 21.3575),
        jointContact("F#5", 78, .right, 21.12125, 21.3575),
        jointContact("E5", 76, .right, 21.2775, 21.51375),
        jointContact("G3", 55, .left, 21.2775, 21.67),
    ])
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: layout,
        options: .init(maximumStates: 1, maximumStatesPerHandConfiguration: 1, maximumCandidates: 1))
    #expect(result.status == .noDiscreteSolution)
    #expect(result.examinedTransitions == 0)
    #expect(result.prunedStates == 0)
    let witness = try #require(result.constraintWitness)
    #expect(witness.modelID == "r1-full-key-gate-key-footprint-occupancy-v1")
    #expect(witness.start == 21.2775 && witness.end == 21.3575)
    #expect(witness.minimumRequiredHands == 3 && witness.availableHands == 2)
    #expect(witness.contacts.map(\.midi) == [40, 55, 76, 78])
    // The witness is geometric and independent of the staff preferences.
    let reversed = PianoKeyContactTimeline(contacts: contacts.contacts.map {
        jointContact($0.occurrenceID, $0.midiNote, $0.hand == .left ? .right : .left,
                     $0.onsetSeconds!, $0.releaseSeconds!)
    })
    #expect(try PianoFingeringPlanner().jointPlans(contacts: reversed, keyboardLayout: layout).constraintWitness?.minimumRequiredHands == 3)
}

@Test
func jointPlanningExploresRequestedEarlierChoicesWithoutLosingLaterHardFacts() throws {
    let layout = jointLayout([(60, 0), (62, 0.0235)])
    var values = (0..<55).map {
        jointContact("event-\($0)", $0 % 2 == 0 ? 60 : 62, .right,
                     1 + Double($0) * 0.25, 1.1 + Double($0) * 0.25)
    }
    values.append(jointContact("hard-tail", 60, .right, 15, 15.2,
        fingerings: [.init(text: "3", hand: .right, provenance: .teacher)]))
    let result = try PianoFingeringPlanner().jointPlans(contacts: .init(contacts: values),
        keyboardLayout: layout, options: .init(explorationOccurrenceIDs: ["event-0"]))
    #expect(result.status == .complete)
    #expect(result.candidates.count > 1)
    var choices = Set<String>()
    for candidate in result.candidates {
        #expect(candidate.results.count == values.count)
        #expect(candidate.result(forOccurrenceID: "hard-tail")?.resolution == .planned(hand: .right, finger: 3, source: .score))
        if case let .planned(hand, finger, _) = candidate.result(forOccurrenceID: "event-0")?.resolution {
            choices.insert(hand.rawValue + String(finger))
        }
    }
    #expect(choices.count == result.candidates.count)
}

@Test
func jointPlanningUsesActualFiniteKeyFootprintsForBothGoldbergCounterexamples() throws {
    let geometry = try Data(contentsOf: HappyPianistTestFixtures.url(named: "R1PianoGeometry.json"))
    let layout = try PianoFingeringKeyboardLayout.fromPianoGeometry(geometry)
    let cases = [
        [jointContact("A2", 45, .left, 5.965, 6.3575, provenance: .score),
         jointContact("E5", 76, .right, 6.12125, 6.3575, provenance: .score),
         jointContact("C#4", 61, .right, 6.2775, 6.67, provenance: .score),
         jointContact("A4", 69, .right, 6.2775, 6.51375, provenance: .score)],
        [jointContact("E2", 40, .left, 20.965, 21.3575, provenance: .score),
         jointContact("F#5", 78, .right, 21.12125, 21.3575, provenance: .score),
         jointContact("E5", 76, .right, 21.2775, 21.51375, provenance: .score),
         jointContact("G3", 55, .left, 21.2775, 21.67, provenance: .score)],
    ]
    // Independently verified on the actual GLB by finite-cap query + Three Raycaster at depths 0/.5/1.
    let finitePoints: [(Int, Double)] = [(45, -0.27025), (61, -0.04682), (69, 0.05875),
                                       (76, 0.14975), (40, -0.33475), (55, -0.13525)]
    for (midi, x) in finitePoints {
        let key = try #require(layout.key(forMIDINote: midi))
        #expect(key.minimumContactX <= x && x <= key.maximumContactX)
    }
    let centers = jointLayout(layout.keys.map { ($0.midiNote, $0.localX) })
    for contacts in cases {
        let timeline = PianoKeyContactTimeline(contacts: contacts), planner = PianoFingeringPlanner()
        #expect(try planner.jointPlans(contacts: timeline, keyboardLayout: centers).constraintWitness != nil)
        let result = try planner.jointPlans(contacts: timeline, keyboardLayout: layout)
        #expect(result.status == .complete)
        #expect(result.constraintWitness == nil)
        for candidate in result.candidates {
            #expect(candidate.results.count == contacts.count)
            for contact in contacts {
                if case let .planned(hand, _, _) = candidate.result(forOccurrenceID: contact.occurrenceID)?.resolution {
                    #expect(hand == contact.hand)
                } else { Issue.record("Finite-key candidate lost a hard hand fact") }
            }
        }
    }
}

@Test
func jointPlanningRejectsOnlyProvenFootprintOrFingerCapacity() throws {
    let layout = try PianoFingeringKeyboardLayout.fromPianoGeometry(
        Data(contentsOf: HappyPianistTestFixtures.url(named: "R1PianoGeometry.json")))
    for midis in [[21, 60, 108], Array(60...70)] {
        let contacts = midis.map { jointContact("key-\($0)", $0, .right, 1, 2) }
        let result = try PianoFingeringPlanner().jointPlans(contacts: .init(contacts: contacts), keyboardLayout: layout)
        #expect(result.status == .noDiscreteSolution && result.examinedTransitions == 0 && result.prunedStates == 0)
        let witness = try #require(result.constraintWitness)
        #expect(witness.minimumRequiredHands == 3 && witness.availableHands == 2)
        #expect(witness.contacts.allSatisfy { $0.minimumContactX < $0.localX && $0.localX < $0.maximumContactX })
    }
}

@Test
func jointPlanningDoesNotUseNeutralFingerOffsetAsAWristSpeedProof() throws {
    let manual: [ScoreFingering] = [.init(text: "3", hand: .right, provenance: .score)]
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("start", 60, .right, 1, 1.05, fingerings: manual),
        jointContact("end", 62, .right, 1.1, 1.2, fingerings: manual),
    ])
    func layout(_ target: Double, _ halfWidth: Double) -> PianoFingeringKeyboardLayout {
        .init(keys: [.init(midiNote: 60, kind: .white, localX: 0, contactHalfWidth: halfWidth),
                     .init(midiNote: 62, kind: .white, localX: target, contactHalfWidth: halfWidth)])
    }
    let planner = PianoFingeringPlanner()
    #expect(try planner.jointPlans(contacts: contacts, keyboardLayout: layout(0.13, 0)).status == .complete)
    #expect(try planner.jointPlans(contacts: contacts, keyboardLayout: layout(0.13, 0.01)).status == .complete)
    // This is only a complete discrete assignment. The actual FK path still has to pass its unchanged speed gate.
    #expect(try planner.jointPlans(contacts: contacts, keyboardLayout: layout(0.15, 0.01)).status == .complete)
}

@Test
func jointPlannerAndFixedHandPlannerIgnoreEmptyFingeringText() throws {
    let planner = PianoFingeringPlanner()
    let layout = jointLayout([(60, 0)])
    for hand in [ScoreHand.left, .right] {
        let other: ScoreFingeringHand = hand == .left ? .right : .left
        for hasManualFinger in [false, true] {
            var fingerings: [ScoreFingering] = [.init(text: "", hand: other, provenance: .teacher)]
            if hasManualFinger { fingerings.append(.init(text: "3", provenance: .user)) }
            let timeline = PianoKeyContactTimeline(contacts: [
                jointContact("empty-notation", 60, hand, 1, 2, provenance: .score, fingerings: fingerings),
            ])
            #expect(ScorePhysicalKeyPlan.fingeringsAreCompatible(fingerings, with: hand))
            let fixed = try planner.plan(contacts: timeline, keyboardLayout: layout)
            let joint = try planner.jointPlans(contacts: timeline, keyboardLayout: layout)
            #expect(joint.status == .complete)
            #expect(!joint.candidates.isEmpty)
            for plan in [fixed] + joint.candidates {
                guard case let .planned(selectedHand, finger, source) = plan.result(forOccurrenceID: "empty-notation")?.resolution
                else { Issue.record("An empty notation created a hand or finger constraint"); continue }
                #expect(selectedHand == hand)
                #expect(source == (hasManualFinger ? .score : .planned))
                if hasManualFinger { #expect(finger == 3) }
            }
        }
    }
}

@Test
func jointPlannerUsesThePhysicalOwnersExactSourceFingeringNumberGrammar() throws {
    let accepted = Set(["", "3", "+3", "03", "+0003"])
    for text in ["", "3", "+3", "03", "+0003", " 3", "3 ", "٣", "３", "-3", "0", "6", "3.0", "1_0"] {
        // Source construction trims XML text. Decode the actual wire value to test forged/un-normalized metadata.
        var wire = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ScoreFingering(text: "3", provenance: .score))) as! [String: Any]
        wire["text"] = text
        let fingerings = [try JSONDecoder().decode(ScoreFingering.self, from: JSONSerialization.data(withJSONObject: wire))]
        #expect(fingerings[0].text == text)
        let timeline = PianoKeyContactTimeline(contacts: [
            jointContact("number-grammar", 60, .right, 1, 2, provenance: .score, fingerings: fingerings),
        ])
        let result = try PianoFingeringPlanner().jointPlans(contacts: timeline, keyboardLayout: jointLayout([(60, 0)]))
        #expect(ScorePhysicalKeyPlan.fingeringsAreCompatible(fingerings, with: .right) == accepted.contains(text))
        #expect(result.status == (accepted.contains(text) ? .complete : .invalidInput))
        if accepted.contains(text), !text.isEmpty {
            #expect(result.candidates.allSatisfy {
                $0.result(forOccurrenceID: "number-grammar")?.resolution == .planned(hand: .right, finger: 3, source: .score)
            })
        }
    }
}

@Test
func mechanicalProjectionPreservesNativeFactsAndSharesARealRearmBoundary() throws {
    let source = PianoKeyContactTimeline(contacts: [
        jointContact("one", 60, .right, 0, 0.05), jointContact("two", 60, .right, 0.075, 0.15),
    ])
    let result = try PianoMechanicalContactTimeline(nativeContacts: source, leadInSeconds: 1)
    #expect(result.gates[0].noteOn == 1)
    #expect(result.gates[0].noteOff == 1.05)
    #expect(result.gates[0].releaseEnd == result.gates[1].attackStart)
    #expect(result.gates[0].noteOff < result.gates[0].releaseEnd)
    #expect(result.gates[1].attackStart < result.gates[1].noteOn)
    #expect(source.contacts[0].releaseSeconds == 0.05)
}

@Test(arguments: [ScoreHand.left, .right], [1.2, 1.8])
func jointPlanningKeepsCompleteCandidateOrderAndLogicalBudget(_ hand: ScoreHand, _ heldRelease: Double) throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        jointContact("a;b", 60, hand, 1, heldRelease),
        jointContact("c", 62, hand, 1.2, 1.6),
        jointContact("a", 64, hand, 1.2, 1.4),
        jointContact("b;c", 65, hand, 1.4, 1.7),
        jointContact("tail", 67, hand, 2, 2.2,
            fingerings: [.init(text: "3", hand: hand == .left ? .left : .right, provenance: .teacher)]),
    ])
    let layout = jointLayout([(60, 0), (62, 0.0235), (64, 0.047), (65, 0.05875), (67, 0.08225)])
    let planner = PianoFingeringPlanner()
    for budget in [1, 128] {
        let exhausted = try planner.jointPlans(contacts: contacts, keyboardLayout: layout,
                                              options: .init(maximumTransitions: budget))
        #expect(exhausted.status == .searchBudgetExhausted && exhausted.candidates.isEmpty)
        #expect(exhausted.examinedTransitions == budget + 1 && exhausted.prunedStates == 0)
        #expect(exhausted.failedOccurrenceIDs == (budget == 1 ? ["a;b"] : ["a", "c"]))
    }
    let result = try planner.jointPlans(contacts: contacts, keyboardLayout: layout)
    #expect(result.status == .complete && result.issues.isEmpty && result.failedOccurrenceIDs.isEmpty)
    #expect(result.constraintWitness == nil)
    #expect(result.examinedTransitions == (heldRelease == 1.2 ? 1146 : 1594))
    #expect(result.prunedStates == (heldRelease == 1.2 ? 350 : 1094) + (hand == .left ? 10 : 0))
    // Frozen original output: l/r is hand, * retains the explicit source fingering.
    let expected: [String]
    switch (hand, heldRelease == 1.8) {
    case (.left, false):
        expected = [
            "l2 l4 l1 l3 l3*",
            "l2 l3 l1 r1 l3*",
            "l2 l3 l1 r2 l3*",
            "l2 l3 l1 r3 l3*",
            "l2 l3 l1 r4 l3*",
            "l2 l3 l1 r5 l3*",
            "r1 l3 l1 l2 l3*",
            "r2 l3 l1 l2 l3*",
        ]
    case (.left, true):
        expected = [
            "l2 l4 l1 l3 l3*",
            "r1 l3 l1 l2 l3*",
            "r2 l3 l1 l2 l3*",
            "r3 l3 l1 l2 l3*",
            "r4 l3 l1 l2 l3*",
            "r5 l3 l1 l2 l3*",
            "l2 l3 l1 r1 l3*",
            "l2 l3 l1 r2 l3*",
        ]
    case (.right, false):
        expected = [
            "r3 r2 r2 r1 r3*",
            "r2 r1 r3 l1 r3*",
            "r2 r1 r3 l2 r3*",
            "r2 r1 r3 l3 r3*",
            "r2 r1 r3 l4 r3*",
            "l1 r1 r3 r2 r3*",
            "l2 r1 r3 r2 r3*",
            "l3 r1 r3 r2 r3*",
        ]
    case (.right, true):
        expected = [
            "r3 r1 r4 r2 r3*",
            "l1 r1 r3 r2 r3*",
            "l2 r1 r3 r2 r3*",
            "l3 r1 r3 r2 r3*",
            "l4 r1 r3 r2 r3*",
            "r2 r1 r3 l1 r3*",
            "r2 r1 r3 l2 r3*",
            "r2 r1 r3 l3 r3*",
        ]
    default: Issue.record("Unsupported test hand"); return
    }
    var actual: [String] = []
    for plan in result.candidates {
        #expect(plan.results.map(\.occurrenceID) == ["a", "a;b", "b;c", "c", "tail"])
        actual.append(plan.results.map { value in
            guard case let .planned(hand, finger, source) = value.resolution else { return "unplanned" }
            return (hand == .left ? "l" : "r") + String(finger) + (source == .score ? "*" : "")
        }.joined(separator: " "))
    }
    #expect(actual == expected)
}
