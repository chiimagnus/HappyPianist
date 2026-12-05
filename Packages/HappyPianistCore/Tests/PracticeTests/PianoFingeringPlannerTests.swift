import Foundation
import MusicXML
@testable import Practice
import Testing

@Test
func plannerUsesDeterministicDPForScaleCrossoverAndPhraseContinuity() throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        contact(id: "c", midi: 60, onset: 0),
        contact(id: "d", midi: 62, onset: 0.20),
        contact(id: "e", midi: 64, onset: 0.40),
        contact(id: "f", midi: 65, onset: 0.60),
        contact(id: "g", midi: 67, onset: 0.80),
    ])
    let layout = layout([
        (60, .white, 0),
        (62, .white, 0.024),
        (64, .white, 0.048),
        (65, .white, 0.072),
        (67, .white, 0.096),
    ])

    let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: layout)

    #expect(plan.results.map(\.occurrenceID) == ["c", "d", "e", "f", "g"])
    #expect(plan.results.map(finger) == [1, 2, 3, 1, 2])
    #expect(plan.results.map(\.resolution) == [
        .planned(hand: .right, finger: 1, source: .planned),
        .planned(hand: .right, finger: 2, source: .planned),
        .planned(hand: .right, finger: 3, source: .planned),
        .planned(hand: .right, finger: 1, source: .planned),
        .planned(hand: .right, finger: 2, source: .planned),
    ])
}

@Test
func plannerKeepsReachableCandidatesWhenSomeOctaveFingeringsExceedTravelLimit() throws {
    for hand in [ScoreHand.left, .right] {
        for pitches in [[60, 72], [72, 60], [60, 72, 60]] {
            let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                contact(id: "jump-\(index)", midi: midi, hand: hand,
                        onset: Double(index) * 0.1, release: Double(index) * 0.1 + 0.05)
            })
            let keyboard = layout([(60, .white, 0), (72, .white, 0.164)])
            let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
            let fingers = try pitches.indices.map { index in
                let result = try #require(plan.result(forOccurrenceID: "jump-\(index)"))
                return try #require(finger(result))
            }
            #expect(plan.results.count == pitches.count)
            // The 164 mm key jump exceeds 120 mm wrist travel, but a different finger can reach it.
            let anchors = zip(pitches, fingers).map { midi, finger in
                let offset = Double(finger - 3) * 0.02 * (hand == .right ? 1.0 : -1.0)
                return (midi == 60 ? 0.0 : 0.164) - offset
            }
            #expect(zip(anchors, anchors.dropFirst()).allSatisfy { a, b in
                abs(b - a) / 0.1 <= 1.2 + 1e-10
            })
        }
    }
}

@Test
func plannerKeepsSimultaneousChordFingersMonotonicDespiteBlackThumbCost() throws {
    for hand in [ScoreHand.left, .right] {
        let pitches = hand == .left ? [59, 62, 66] : [61, 64, 67]
        let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
            contact(id: "chord-\(index)", midi: midi, hand: hand, onset: 0, release: 1.5)
        })
        let plan = try PianoFingeringPlanner().plan(
            contacts: contacts,
            keyboardLayout: layout(pitches.enumerated().map { index, midi in
                (midi, [1, 3, 6, 8, 10].contains(midi % 12) ? .black : .white, Double(index) * 0.047)
            })
        )
        let fingers = try pitches.indices.map { index in
            let result = try #require(plan.result(forOccurrenceID: "chord-\(index)"))
            return try #require(finger(result))
        }
        #expect(Set(fingers).count == pitches.count)
        #expect(zip(fingers, fingers.dropFirst()).allSatisfy { a, b in
            hand == .left ? a > b : a < b
        })
    }
}

@Test
func plannerUsesOuterFingersForWideChordsAndKeepsExplicitScoreChoices() throws {
    for hand in [ScoreHand.left, .right] {
        let pitches = [48, 54, 57, 62]
        let plan = try PianoFingeringPlanner().plan(
            contacts: PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                contact(id: "wide-\(index)", midi: midi, hand: hand, onset: 0)
            }),
            keyboardLayout: layout([(48, .white, 0), (54, .black, 0.082),
                                    (57, .white, 0.117), (62, .white, 0.188)])
        )
        let low = try #require(plan.result(forOccurrenceID: "wide-0"))
        let high = try #require(plan.result(forOccurrenceID: "wide-3"))
        #expect(finger(low) == (hand == .left ? 5 : 1))
        #expect(finger(high) == (hand == .left ? 1 : 5))
    }
    let manual = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "manual-low", midi: 48, hand: .left, onset: 0, fingerings: [fingering("4")]),
            contact(id: "manual-high", midi: 60, hand: .left, onset: 0, fingerings: [fingering("1")]),
        ]),
        keyboardLayout: layout([(48, .white, 0), (60, .white, 0.164)])
    )
    let explicit = try #require(manual.result(forOccurrenceID: "manual-low"))
    #expect(explicit.resolution == .planned(hand: .left, finger: 4, source: .score))
}

@Test
func plannerPreservesLegalManualChordAndRejectsCrossedSimultaneousManualFingers() throws {
    for crossed in [false, true] {
        let values = crossed ? [3, 1, 2] : [5, 3, 1]
        let pitches = [59, 62, 66]
        let plan = try PianoFingeringPlanner().plan(
            contacts: PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                contact(id: "manual-\(index)", midi: midi, hand: .left, onset: 0,
                        fingerings: [fingering(String(values[index]))])
            }),
            keyboardLayout: layout([(59, .white, 0), (62, .white, 0.047), (66, .black, 0.094)])
        )
        for index in pitches.indices {
            let result = try #require(plan.result(forOccurrenceID: "manual-\(index)"))
            #expect(result.resolution == (crossed ? .unplanned(.fingeringConflict)
                : .planned(hand: .left, finger: values[index], source: .score)))
        }
    }
}

@Test
func plannerCanMoveBetweenPedalAssistedRolledTenthAttacks() throws {
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "bass", midi: 47, hand: .left, onset: 0, release: 0.058),
            contact(id: "upper-a", midi: 57, hand: .left, onset: 0.233, release: 0.75),
            contact(id: "upper-d", midi: 62, hand: .left, onset: 0.233, release: 0.75),
        ]),
        keyboardLayout: layout([(47, .white, 0), (57, .white, 0.141), (62, .white, 0.211)])
    )
    #expect(plan.results.allSatisfy { result in
        if case .planned = result.resolution { return true }
        return false
    })
}

@Test
func plannerMotionLimitsRejectNonFiniteValuesConservatively() {
    let limits = PianoFingeringPlanner.MotionLimits(
        maximumHandSpanMeters: .nan,
        maximumHandTravelMetersPerSecond: .infinity
    )

    #expect(limits.maximumHandSpanMeters == 0)
    #expect(limits.maximumHandTravelMetersPerSecond == 0)
}

@Test
func plannerUsesAttackIntervalForAdjacentNoteHandoffs() throws {
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "held", midi: 60, onset: 0, release: 0.5),
            contact(id: "next", midi: 67, onset: 0.5),
        ]),
        keyboardLayout: layout([
            (60, .white, 0),
            (67, .white, 0.096),
        ])
    )

    #expect(plan.results.allSatisfy { result in
        if case .planned = result.resolution { return true }
        return false
    })
}

@Test
func plannerPreservesManualFingeringAndRewardsRepeatedNotes() throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        contact(id: "c", midi: 60, onset: 0),
        contact(id: "e", midi: 64, onset: 0, fingerings: [fingering("3")]),
        contact(id: "repeat-e", midi: 64, onset: 0.20),
    ])
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout([
            (60, .white, 0),
            (64, .white, 0.048),
        ])
    )

    #expect(resolution(try #require(plan.result(forOccurrenceID: "e"))) == .planned(
        hand: .right,
        finger: 3,
        source: .score
    ))
    #expect(finger(try #require(plan.result(forOccurrenceID: "repeat-e"))) == 3)
}

@Test
func plannerAvoidsThumbOnBlackKeysAndUsesStaffOnlyForUnknownHands() throws {
    let black = contact(id: "black", midi: 61, onset: 0)
    let staffFallback = contact(id: "left", midi: 48, hand: .unknown, staff: 2, onset: 0)
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [black, staffFallback]),
        keyboardLayout: layout([
            (48, .white, -0.20),
            (61, .black, 0.01),
        ])
    )

    #expect(finger(try #require(plan.result(forOccurrenceID: "black"))) != 1)
    #expect(resolution(try #require(plan.result(forOccurrenceID: "left"))) == .planned(
        hand: .left,
        finger: 1,
        source: .planned
    ))
}

@Test
func plannerStartsACarriedInOccurrenceAtANewPhraseBoundary() throws {
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "before", midi: 60, onset: 0, release: 0.05),
            contact(id: "carried", midi: 72, onset: 0.06, carriedIn: true),
        ]),
        keyboardLayout: layout([
            (60, .white, 0),
            (72, .white, 0.50),
        ])
    )

    #expect(finger(try #require(plan.result(forOccurrenceID: "before"))) != nil)
    #expect(finger(try #require(plan.result(forOccurrenceID: "carried"))) != nil)
}

@Test
func plannerMakesConflictingOrUnsupportedScoreFingeringsExplicitlyUnplanned() throws {
    let duplicateA = contact(id: "duplicate-a", midi: 65, onset: 0)
    let duplicateB = contact(id: "duplicate-b", midi: 65, onset: 0)
    let invalid = contact(id: "invalid", midi: 60, onset: 0.2, fingerings: [fingering("x")])
    let ambiguous = contact(id: "ambiguous", midi: 61, onset: 0.4, fingerings: [fingering("2"), fingering("3")])
    let incompatibleHand = contact(
        id: "incompatible-hand",
        midi: 62,
        onset: 0.6,
        fingerings: [MusicXMLFingering(text: "2", hand: .left, provenance: .score)]
    )
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [
            duplicateA,
            duplicateB,
            invalid,
            ambiguous,
            incompatibleHand,
        ]),
        keyboardLayout: layout([
            (60, .white, 0),
            (61, .black, 0.01),
            (62, .white, 0.024),
            (65, .white, 0.072),
        ])
    )

    #expect(resolution(try #require(plan.result(forOccurrenceID: "duplicate-a"))) == .unplanned(.fingeringConflict))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "duplicate-b"))) == .unplanned(.fingeringConflict))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "invalid"))) == .unplanned(.invalidManualFingering))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "ambiguous"))) == .unplanned(.ambiguousManualFingering))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "incompatible-hand"))) == .unplanned(.manualHandConflict))
}

@Test
func plannerMarksOversizedContactLinesAsBudgetExceeded() throws {
    let contacts = PianoKeyContactTimeline(contacts: (0 ... 512).map {
        contact(id: "budget-\($0)", midi: 60, onset: TimeInterval($0))
    })
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout([(60, .white, 0)])
    )

    #expect(plan.results.count == 513)
    #expect(plan.results.allSatisfy { resolution($0) == .unplanned(.budgetExceeded) })
}

@Test
func plannerMakesMissingGeometrySpansAndImpossibleTravelExplicitlyUnplanned() throws {
    let missingKey = contact(id: "missing", midi: 61, onset: 0)
    let wideLow = contact(id: "wide-low", midi: 60, onset: 0.20)
    let wideHigh = contact(id: "wide-high", midi: 67, onset: 0.20)
    let jumpStart = contact(id: "jump-start", midi: 62, onset: 0.50, release: 0.55)
    let jumpEnd = contact(id: "jump-end", midi: 69, onset: 0.56)
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: [missingKey, wideLow, wideHigh, jumpStart, jumpEnd]),
        keyboardLayout: layout([
            (60, .white, 0),
            (62, .white, 0),
            (67, .white, 0.30),
            (69, .white, 0.50),
        ])
    )

    #expect(resolution(try #require(plan.result(forOccurrenceID: "missing"))) == .unplanned(.missingKey))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "wide-low"))) == .unplanned(.spanExceeded))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "wide-high"))) == .unplanned(.spanExceeded))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "jump-start"))) == .unplanned(.noSolution))
    #expect(resolution(try #require(plan.result(forOccurrenceID: "jump-end"))) == .unplanned(.noSolution))
}

@Test
func plannerRejectsCancelledOffMainPlanningBeforeItStarts() async {
    let planner = PianoFingeringPlanner()
    let contacts = PianoKeyContactTimeline(contacts: [contact(id: "c", midi: 60, onset: 0)])
    let keyboardLayout = layout([(60, .white, 0)])
    let task = Task<PianoFingeringPlanner.Plan, Error> {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await planner.planOffMain(contacts: contacts, keyboardLayout: keyboardLayout)
    }

    await #expect(throws: CancellationError.self) {
        _ = try await task.value
    }
}

private func contact(
    id: String,
    midi: Int,
    hand: ScoreHand = .right,
    staff: Int = 1,
    onset: TimeInterval,
    release: TimeInterval? = nil,
    carriedIn: Bool = false,
    fingerings: [MusicXMLFingering] = []
) -> PianoKeyContactTimeline.Contact {
    PianoKeyContactTimeline.Contact(
        occurrenceID: id,
        midiNote: midi,
        staff: staff,
        handAssignment: ScoreHandAssignment(
            hand: hand,
            provenance: hand == .unknown ? .unresolved : .score
        ),
        fingerings: fingerings,
        velocity: 96,
        guideID: nil,
        stepIndex: nil,
        carriedIn: carriedIn,
        timing: .scheduled(onsetSeconds: onset, releaseSeconds: release ?? onset + 0.05)
    )
}

private func fingering(_ text: String) -> MusicXMLFingering {
    MusicXMLFingering(text: text, provenance: .score)
}

private func layout(
    _ keys: [(midi: Int, kind: PianoFingeringKeyboardLayout.KeyKind, x: Double)]
) -> PianoFingeringKeyboardLayout {
    PianoFingeringKeyboardLayout(keys: keys.map {
        .init(midiNote: $0.midi, kind: $0.kind, localX: $0.x)
    })
}

private func resolution(_ result: PianoFingeringPlanner.Result) -> PianoFingeringPlanner.Resolution {
    result.resolution
}

private func finger(_ result: PianoFingeringPlanner.Result) -> Int? {
    guard case let .planned(_, finger, _) = result.resolution else { return nil }
    return finger
}
