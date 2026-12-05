import Foundation
import MusicXML
@testable import Practice
import Testing

@Test
func plannerUsesWholeShortPhraseWithoutUnnecessaryCrossovers() throws {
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
    #expect(plan.results.map(finger) == [1, 2, 3, 4, 5])
    #expect(plan.results.map(\.resolution) == [
        .planned(hand: .right, finger: 1, source: .planned),
        .planned(hand: .right, finger: 2, source: .planned),
        .planned(hand: .right, finger: 3, source: .planned),
        .planned(hand: .right, finger: 4, source: .planned),
        .planned(hand: .right, finger: 5, source: .planned),
    ])
}

@Test
func plannerUsesAdjacentChordContextForFirstAndLastSingleAttacks() throws {
    let keyboard = layout([(48, .white, -0.1645), (60, .white, 0),
                           (64, .white, 0.047), (67, .white, 0.094), (79, .white, 0.2585)])
    let provenances: [MusicXMLFingeringProvenance] = [.score, .teacher, .user]
    let choices: [MusicXMLFingering?] = [nil] + provenances.flatMap { provenance in
        (1 ... 5).map { MusicXMLFingering(text: String($0), provenance: provenance) }
    }
    for hand in [ScoreHand.left, .right] {
        for singleFirst in [false, true] {
            for below in [false, true] {
                for explicit in choices {
                    let singleOnset = singleFirst ? 0.0 : 0.8
                    let chordOnset = singleFirst ? 0.8 : 0.0
                    let values = [contact(id: "single", midi: below ? 48 : 79, hand: hand,
                                          onset: singleOnset, release: singleOnset + 0.2,
                                          fingerings: explicit.map { [$0] } ?? [])]
                        + [60, 64, 67].map { midi in
                            contact(id: "chord-\(midi)", midi: midi, hand: hand,
                                    onset: chordOnset, release: chordOnset + 0.3)
                        }
                    let contacts = PianoKeyContactTimeline(contacts: values)
                    let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
                    let selected = try #require(plan.result(forOccurrenceID: "single"))
                    let contextFinger = (hand == .left) == below ? 5 : 1
                    let expected = explicit.flatMap { Int($0.text) } ?? contextFinger
                    #expect(selected.resolution == .planned(
                        hand: hand, finger: expected, source: explicit == nil ? .planned : .score
                    ))
                    try expectUniqueActiveFingers(contacts: contacts, plan: plan)
                }
            }
        }
    }
}

@Test
func plannerKeepsDeterministicSingleKeyTieBreaksWithoutPhraseContext() throws {
    for hand in [ScoreHand.left, .right] {
        for black in [false, true] {
            let midi = black ? 61 : 60
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "single", midi: midi, hand: hand, onset: 0),
            ])
            let keyboard = layout([(midi, black ? .black : .white, 0)])
            let planner = PianoFingeringPlanner()
            let plan = try planner.plan(contacts: contacts, keyboardLayout: keyboard)
            let selected = try #require(plan.result(forOccurrenceID: "single"))
            #expect(selected.resolution == .planned(hand: hand, finger: black ? 2 : 1, source: .planned))
            #expect(try planner.plan(contacts: contacts, keyboardLayout: keyboard) == plan)
        }
    }
}



@Test
func plannerKeepsSlowConnectedMelodiesInOnePhrase() throws {
    let pitches = [60, 62, 64, 65, 67]
    let keyboard = layout(pitches.enumerated().map { index, midi in
        (midi, .white, Double(index) * 0.024)
    })
    for hand in [ScoreHand.left, .right] {
        func plan(at interval: Double) throws -> [Int?] {
            let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                let onset = Double(index) * interval
                return contact(id: "scale-\(index)", midi: midi, hand: hand,
                               onset: onset, release: onset + interval - 0.15)
            })
            return try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
                .results.map(finger)
        }
        let connected = try plan(at: 0.2)
        for interval in [60.0 / 72.0, 1.25, 2.0] {
            #expect(try plan(at: interval) == connected)
        }
    }
}

@Test
func plannerUsesSequentialFingersForSlowDescendingMelody() throws {
    let pitches = [74, 72, 71]
    let keyboard = layout([(71, .white, 0), (72, .white, 0.024), (74, .white, 0.048)])
    for hand in [ScoreHand.left, .right] {
        let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
            let onset = Double(index) * 60.0 / 72.0
            return contact(id: "descending-\(index)", midi: midi, hand: hand,
                           onset: onset, release: onset + 0.65)
        })
        let result = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
        #expect(result.results.map(finger) == (hand == .right ? [3, 2, 1] : [1, 2, 3]))
    }
}

@Test
func plannerUsesLatestPendingReleaseAcrossOverlappingVoicesForPhraseBreaks() throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        contact(id: "held-upper", midi: 64, onset: 0, release: 2, fingerings: [fingering("3")]),
        contact(id: "short-lower", midi: 60, onset: 0.25, release: 0.35, fingerings: [fingering("1")]),
        contact(id: "next-lower", midi: 62, onset: 1.5, release: 1.7),
    ])
    let result = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout([(60, .white, 0), (62, .white, 0.024), (64, .white, 0.048)])
    )
    let next = try #require(result.result(forOccurrenceID: "next-lower"))
    #expect(finger(next) == 2)
}

@Test
func plannerStillSeparatesTrueHandSilenceAtTheReleaseGapThreshold() throws {
    for offset in [0.0, 17.0, 100.0] {
        for gap in [0.799999, 0.8, 0.800001, 2.0] {
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "first", midi: 60, onset: offset, release: offset + 0.2,
                        fingerings: [fingering("3")]),
                contact(id: "next", midi: 60, onset: offset + 0.2 + gap, release: offset + 0.4 + gap),
            ])
            let result = try PianoFingeringPlanner().plan(
                contacts: contacts, keyboardLayout: layout([(60, .white, 0)])
            )
            let next = try #require(result.result(forOccurrenceID: "next"))
            #expect(finger(next) == (gap > 0.8 ? 1 : 3))
        }
    }
}

@Test
func plannerKeepsTheFortyEightGroupBoundWhenNotesRemainConnected() throws {
    let contacts = PianoKeyContactTimeline(contacts: (0 ..< 49).map { index in
        let onset = Double(index) * 0.1
        return contact(id: String(format: "bounded-%02d", index), midi: 60,
                       onset: onset, release: onset + 0.09,
                       fingerings: index < 48 ? [fingering("3")] : [])
    })
    let result = try PianoFingeringPlanner().plan(
        contacts: contacts, keyboardLayout: layout([(60, .white, 0)])
    )
    #expect(result.results.prefix(48).map(finger) == Array(repeating: 3, count: 48))
    let last = try #require(result.results.last)
    #expect(finger(last) == 1)
}


@Test
func plannerRewardsOnlyActualThumbCrossingsInBothDirectionsAndHands() throws {
    let diatonic = [48, 50, 52, 53, 55, 57, 59, 60, 62, 64, 65, 67, 69, 71, 72]
    let keyboard = layout(diatonic.enumerated().map { index, midi in
        (midi, .white, Double(index) * 0.024)
    })
    for hand in [ScoreHand.left, .right] {
        for ascending in [true, false] {
            for length in [8, 15] {
                let ordered = ascending ? diatonic : Array(diatonic.reversed())
                let pitches = Array(ordered.prefix(length))
                let firstFinger = hand == .right ? (ascending ? 1 : 5) : (ascending ? 5 : 1)
                let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                    contact(id: String(format: "scale-%02d", index), midi: midi, hand: hand,
                            onset: Double(index) * 0.2, release: Double(index) * 0.2 + 0.18,
                            fingerings: index == 0 ? [fingering(String(firstFinger))] : [])
                })
                let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
                let fingers = try plan.results.map { result in try #require(finger(result)) }
                #expect(Set(fingers).count > 2)
                let outward = (hand == .right) == ascending
                for (previous, current) in zip(fingers, fingers.dropFirst()) {
                    if outward ? current < previous : current > previous {
                        #expect(outward ? current == 1 && [3, 4].contains(previous)
                            : previous == 1 && [3, 4].contains(current))
                    }
                }
                let first = try #require(plan.results.first)
                #expect(first.resolution == .planned(hand: hand, finger: firstFinger, source: .score))
            }
        }
    }
}

@Test
func plannerKeepsExplicitSequentialNonThumbCrossingsAuthoritative() throws {
    for hand in [ScoreHand.left, .right] {
        let pitches = hand == .right ? [72, 71] : [60, 62]
        let contacts = PianoKeyContactTimeline(contacts: [
            contact(id: "first", midi: pitches[0], hand: hand, onset: 0, release: 0.18,
                    fingerings: [fingering("2")]),
            contact(id: "next", midi: pitches[1], hand: hand, onset: 0.2, release: 0.38,
                    fingerings: [fingering("5")]),
        ])
        let keyboard = layout(pitches.sorted().enumerated().map { index, midi in
            (midi, .white, Double(index) * 0.024)
        })
        let result = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
        #expect(result.results.map(\.resolution) == [
            .planned(hand: hand, finger: 2, source: .score),
            .planned(hand: hand, finger: 5, source: .score),
        ])
    }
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

@Test(arguments: [511, 512, 513, 1908, 2520], [ScoreHand.left, .right])
func plannerPlansCompleteContactLinesAcrossWindowBoundaries(count: Int, hand: ScoreHand) throws {
    let pitches = hand == .right ? [60, 62, 64, 65, 67, 65, 64, 62] : [67, 65, 64, 62, 60, 62, 64, 65]
    let contacts = PianoKeyContactTimeline(contacts: (0 ..< count).map { index in
        let onset = Double(index) * 0.15
        return contact(id: String(format: "complete-%04d", index), midi: pitches[index % pitches.count],
                       hand: hand, onset: onset, release: onset + 0.12,
                       fingerings: index == 0 ? [fingering("1")] : [])
    })
    let keyboard = layout([60, 62, 64, 65, 67].enumerated().map {
        ($0.element, .white, Double($0.offset) * 0.024)
    })
    let planner = PianoFingeringPlanner()
    let plan = try planner.plan(contacts: contacts, keyboardLayout: keyboard)
    let replay = try planner.plan(contacts: contacts, keyboardLayout: keyboard)

    #expect(plan.results.count == count)
    #expect(Set(plan.results.map(\.occurrenceID)) == Set(contacts.contacts.map(\.occurrenceID)))
    #expect(plan == replay)
    #expect(plan.results.allSatisfy {
        if case let .planned(actualHand, _, _) = $0.resolution { return actualHand == hand }
        return false
    })
    let first = try #require(plan.result(forOccurrenceID: "complete-0000"))
    #expect(first.resolution == .planned(hand: hand, finger: 1, source: .score))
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



@Test
func plannerPrefersSpreadFingersForTheHeldE4C5B4Figure() throws {
    for hand in [ScoreHand.left, .right] {
        let pitches = hand == .right ? [64, 72, 71] : [72, 64, 65]
        let positions = hand == .right ? [-0.01175, 0.10575, 0.08225] : [0.01175, -0.10575, -0.08225]
        let contacts = PianoKeyContactTimeline(contacts: [
            contact(id: "held", midi: pitches[0], hand: hand,
                    onset: 59.44887955182074, release: 60.69727698771817),
            contact(id: "melody", midi: pitches[1], hand: hand,
                    onset: 59.44887955182074, release: 60.13762955182073),
            contact(id: "next", midi: pitches[2], hand: hand,
                    onset: 60.28221288515407, release: 60.951379551820736),
        ])
        let plan = try PianoFingeringPlanner().plan(
            contacts: contacts,
            keyboardLayout: layout(zip(pitches, positions).map { ($0.0, .white, $0.1) })
        )
        let held = try plannedFinger(plan, id: "held")
        let melody = try plannedFinger(plan, id: "melody")
        let next = try plannedFinger(plan, id: "next")
        #expect(held == 1)
        #expect(melody >= 4)
        #expect(next >= 3)
        try expectUniqueActiveFingers(contacts: contacts, plan: plan)
    }
}

@Test
func plannerPricesHeldAndNewFingerPairsAtEveryAttack() throws {
    for hand in [ScoreHand.left, .right] {
        for lowHeld in [false, true] {
            let heldFinger = lowHeld ? (hand == .right ? 1 : 5) : (hand == .right ? 5 : 1)
            let expectedNewFinger = lowHeld ? (hand == .right ? 5 : 1) : (hand == .right ? 1 : 5)
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "held", midi: lowHeld ? 60 : 72, hand: hand, onset: 0, release: 2,
                        fingerings: [fingering(String(heldFinger))]),
                contact(id: "new", midi: lowHeld ? 72 : 60, hand: hand, onset: 1, release: 1.5),
            ])
            let plan = try PianoFingeringPlanner().plan(
                contacts: contacts,
                keyboardLayout: layout([(60, .white, 0), (72, .white, 0.1175)])
            )
            #expect(try plannedFinger(plan, id: "held") == heldFinger)
            #expect(try plannedFinger(plan, id: "new") == expectedNewFinger)
            try expectUniqueActiveFingers(contacts: contacts, plan: plan)
        }
    }
}

@Test
func plannerPairPreferenceHasNoFormerWideChordThresholdCliff() throws {
    for hand in [ScoreHand.left, .right] {
        for span in [0.1175, 0.119999, 0.12, 0.120001] {
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "low", midi: 60, hand: hand, onset: 0),
                contact(id: "high", midi: 72, hand: hand, onset: 0),
            ])
            let plan = try PianoFingeringPlanner().plan(
                contacts: contacts, keyboardLayout: layout([(60, .white, 0), (72, .white, span)])
            )
            #expect(try plannedFinger(plan, id: "low") == (hand == .right ? 1 : 5))
            #expect(try plannedFinger(plan, id: "high") == (hand == .right ? 5 : 1))
        }
    }
}

@Test
func plannerPairPreferenceIncludesInternalPairsWithFixedOuterFingers() throws {
    let pitches = [60, 62, 71, 72]
    let positions = [0.0, 0.02, 0.14, 0.16]
    for hand in [ScoreHand.left, .right] {
        let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
            let explicit = index == 0 ? (hand == .right ? 1 : 5)
                : index == 3 ? (hand == .right ? 5 : 1) : nil
            return contact(id: "pair-\(index)", midi: midi, hand: hand, onset: 0,
                           fingerings: explicit.map { [fingering(String($0))] } ?? [])
        })
        let plan = try PianoFingeringPlanner().plan(
            contacts: contacts,
            keyboardLayout: layout(zip(pitches, positions).map { ($0.0, .white, $0.1) })
        )
        #expect(try plannedFinger(plan, id: "pair-1") == (hand == .right ? 2 : 4))
        #expect(try plannedFinger(plan, id: "pair-2") == (hand == .right ? 4 : 2))
        try expectUniqueActiveFingers(contacts: contacts, plan: plan)
    }
}

@Test
func plannerSpreadsAutomaticFingersAcrossHeldUpperAndLaterLowerVoices() throws {
    for hand in [ScoreHand.left, .right] {
        let upper = hand == .right ? 74 : 50
        let lower = 62
        let contacts = PianoKeyContactTimeline(contacts: (0 ..< 2).flatMap { index in
            let onset = Double(index) * 2.5
            return [
                contact(id: "upper-\(index)", midi: upper, hand: hand,
                        onset: onset, release: onset + 2.375),
                contact(id: "lower-\(index)", midi: lower, hand: hand,
                        onset: onset + 5.0 / 6.0, release: onset + 2.101),
            ]
        })
        let keyboard = hand == .right
            ? layout([(lower, .white, 0), (upper, .white, 0.1645)])
            : layout([(upper, .white, -0.1645), (lower, .white, 0)])
        let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
        for index in 0 ..< 2 {
            #expect(try plannedFinger(plan, id: "upper-\(index)") == 5)
            #expect(try plannedFinger(plan, id: "lower-\(index)") == 1)
        }
        try expectUniqueActiveFingers(contacts: contacts, plan: plan)
    }
}

@Test
func plannerPairPreferenceKeepsCompactChordsSequential() throws {
    let pitches = [60, 62, 64]
    for hand in [ScoreHand.left, .right] {
        let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
            contact(id: "compact-\(index)", midi: midi, hand: hand, onset: 0)
        })
        let plan = try PianoFingeringPlanner().plan(
            contacts: contacts,
            keyboardLayout: layout(pitches.enumerated().map { ($0.element, .white, Double($0.offset) * 0.0235) })
        )
        let fingers = try pitches.indices.map { try plannedFinger(plan, id: "compact-\($0)") }
        #expect(fingers == (hand == .right ? [1, 2, 3] : [3, 2, 1]))
    }
}

@Test
func plannerPairPreferenceKeepsExplicitStretchedAndCrossedFingerings() throws {
    for hand in [ScoreHand.left, .right] {
        for staggered in [false, true] {
            let pitches = hand == .right ? [60, 72] : [72, 60]
            let secondFinger = staggered ? 1 : 3
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "first", midi: pitches[0], hand: hand, onset: 0, release: 2,
                        fingerings: [fingering("2")]),
                contact(id: "second", midi: pitches[1], hand: hand, onset: staggered ? 1 : 0, release: 1.5,
                        fingerings: [fingering(String(secondFinger))]),
            ])
            let plan = try PianoFingeringPlanner().plan(
                contacts: contacts, keyboardLayout: layout([(60, .white, 0), (72, .white, 0.1175)])
            )
            let first = try #require(plan.result(forOccurrenceID: "first"))
            let second = try #require(plan.result(forOccurrenceID: "second"))
            #expect(first.resolution == .planned(hand: hand, finger: 2, source: .score))
            #expect(second.resolution == .planned(hand: hand, finger: secondFinger, source: .score))
            try expectUniqueActiveFingers(contacts: contacts, plan: plan)
        }
    }
}

@Test
func plannerReservesFingersForTheHeldE4BeforeTheNextB4() throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        contact(id: "held-e4", midi: 64, onset: 59.44887955182074, release: 60.69727698771817),
        contact(id: "c5", midi: 72, onset: 59.44887955182074, release: 60.13762955182073),
        contact(id: "next-b4", midi: 71, onset: 60.28221288515407, release: 60.951379551820736),
    ])
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout([(64, .white, 0), (71, .white, 0.094), (72, .white, 0.1175)])
    )
    let held = try plannedFinger(plan, id: "held-e4")
    let next = try plannedFinger(plan, id: "next-b4")
    #expect(held != next)
    try expectUniqueActiveFingers(contacts: contacts, plan: plan)
}

@Test
func plannerReservesAnEarlierHeldFingerAcrossIntermediateOnsets() throws {
    for hand in [ScoreHand.left, .right] {
        let pitches = hand == .right ? [60, 65, 64] : [72, 67, 69]
        let contacts = PianoKeyContactTimeline(contacts: [
            contact(id: "early-held", midi: pitches[0], hand: hand, onset: 0, release: 2,
                    fingerings: [fingering("1")]),
            contact(id: "middle", midi: pitches[1], hand: hand, onset: 0.5, release: 0.7,
                    fingerings: [fingering("2")]),
            contact(id: "later", midi: pitches[2], hand: hand, onset: 1, release: 1.2),
        ])
        let keyboard = layout(pitches.sorted().enumerated().map {
            ($0.element, .white, Double($0.offset) * 0.024)
        })
        let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
        #expect(try plannedFinger(plan, id: "early-held") == 1)
        #expect(try plannedFinger(plan, id: "later") != 1)
        try expectUniqueActiveFingers(contacts: contacts, plan: plan)
    }
}

@Test
func plannerAllowsExactReleaseReuseAndRejectsAnExplicitOverlappingFinger() throws {
    for hand in [ScoreHand.left, .right] {
        for overlap in [0.0, 0.000001, 0.415] {
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "first", midi: 60, hand: hand, onset: 0, release: 1 + overlap,
                        fingerings: [fingering("1")]),
                contact(id: "next", midi: 62, hand: hand, onset: 1, release: 1.5,
                        fingerings: [fingering("1")]),
            ])
            let plan = try PianoFingeringPlanner().plan(
                contacts: contacts, keyboardLayout: layout([(60, .white, 0), (62, .white, 0.024)])
            )
            for result in plan.results {
                #expect(result.resolution == (overlap == 0
                    ? .planned(hand: hand, finger: 1, source: .score)
                    : .unplanned(.fingeringConflict)))
            }
        }
    }
}

@Test
func plannerAllowsOverlappingSequentialCrossoversButKeepsChordOrder() throws {
    for hand in [ScoreHand.left, .right] {
        for nextOnset in [0.0, 0.5] {
            let nextPitch = hand == .right ? 65 : 62
            let contacts = PianoKeyContactTimeline(contacts: [
                contact(id: "held", midi: 64, hand: hand, onset: 0, release: 1,
                        fingerings: [fingering("3")]),
                contact(id: "cross", midi: nextPitch, hand: hand, onset: nextOnset, release: 0.75,
                        fingerings: [fingering("1")]),
            ])
            let keyboard = layout([64, nextPitch].sorted().enumerated().map {
                ($0.element, .white, Double($0.offset) * 0.024)
            })
            let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
            if nextOnset == 0 {
                #expect(plan.results.allSatisfy { $0.resolution == .unplanned(.fingeringConflict) })
            } else {
                let held = try #require(plan.result(forOccurrenceID: "held"))
                let cross = try #require(plan.result(forOccurrenceID: "cross"))
                #expect(held.resolution == .planned(hand: hand, finger: 3, source: .score))
                #expect(cross.resolution == .planned(hand: hand, finger: 1, source: .score))
                try expectUniqueActiveFingers(contacts: contacts, plan: plan)
            }
        }
    }
}

@Test
func plannerRejectsSixActiveContactsAcrossDifferentOnsets() throws {
    let pitches = [60, 62, 64, 65, 67, 69]
    let contacts = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
        contact(id: "active-\(index)", midi: midi, onset: index < 5 ? 0 : 1, release: 2,
                fingerings: index < 5 ? [fingering(String(index + 1))] : [])
    })
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout(pitches.enumerated().map { ($0.element, .white, Double($0.offset) * 0.024) })
    )
    #expect(plan.results.count == 6)
    #expect(plan.results.allSatisfy { $0.resolution == .unplanned(.tooManySimultaneousNotes) })
}

@Test
func plannerChecksTheSpanOfHeldAndNewContactsTogether() throws {
    for span in [0.2, 0.200001] {
        let contacts = PianoKeyContactTimeline(contacts: [
            contact(id: "low", midi: 60, onset: 0, release: 2, fingerings: [fingering("1")]),
            contact(id: "high", midi: 72, onset: 1, release: 1.5, fingerings: [fingering("5")]),
        ])
        let plan = try PianoFingeringPlanner().plan(
            contacts: contacts, keyboardLayout: layout([(60, .white, 0), (72, .white, span)])
        )
        if span == 0.2 {
            try expectUniqueActiveFingers(contacts: contacts, plan: plan)
        } else {
            #expect(plan.results.allSatisfy { $0.resolution == .unplanned(.spanExceeded) })
        }
    }
}

@Test(arguments: [48, 49, 96, 97], [ScoreHand.left, .right])
func plannerKeepsHeldFingerOccupancyAcrossFortyEightGroupWindows(count: Int, hand: ScoreHand) throws {
    let heldPitch = hand == .right ? 60 : 72
    let movingPitch = hand == .right ? 64 : 67
    var values = [contact(id: "held", midi: heldPitch, hand: hand,
                          onset: 0, release: Double(count) * 0.1 + 1,
                          fingerings: [fingering("1")])]
    values += (1 ..< count).map { index in
        contact(id: String(format: "next-%03d", index), midi: movingPitch, hand: hand,
                onset: Double(index) * 0.1, release: Double(index) * 0.1 + 0.05,
                fingerings: index == count - 1 ? [] : [fingering("2")])
    }
    let contacts = PianoKeyContactTimeline(contacts: values)
    let keyboard = layout([heldPitch, movingPitch].sorted().enumerated().map {
        ($0.element, .white, Double($0.offset) * 0.048)
    })
    let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
    let held = try #require(plan.result(forOccurrenceID: "held"))
    #expect(held.resolution == .planned(hand: hand, finger: 1, source: .score))
    #expect(try plannedFinger(plan, id: String(format: "next-%03d", count - 1)) != 1)
    try expectUniqueActiveFingers(contacts: contacts, plan: plan)
}

@Test
func plannerDoesNotReviveAnUnplannedHeldContactAtLaterOnsets() throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        contact(id: "held", midi: 60, onset: 0, release: 3, fingerings: [fingering("1")]),
        contact(id: "conflict", midi: 62, onset: 1, release: 1.2, fingerings: [fingering("1")]),
        contact(id: "later", midi: 64, onset: 2, release: 2.5),
        contact(id: "recovered", midi: 65, onset: 3, release: 3.2),
    ])
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout([(60, .white, 0), (62, .white, 0.024), (64, .white, 0.048), (65, .white, 0.072)])
    )
    for id in ["held", "conflict"] {
        let result = try #require(plan.result(forOccurrenceID: id))
        #expect(result.resolution == .unplanned(.fingeringConflict))
    }
    let later = try #require(plan.result(forOccurrenceID: "later"))
    #expect(later.resolution == .unplanned(.noSolution))
    let recovered = try #require(plan.result(forOccurrenceID: "recovered"))
    #expect(finger(recovered) != nil)
}

@Test
func plannerRejectsExplicitHeldFingerConflictAcrossAWindowBoundary() throws {
    var values = [contact(id: "held", midi: 60, onset: 0, release: 10,
                          fingerings: [fingering("1")])]
    values += (1 ..< 48).map { index in
        contact(id: String(format: "middle-%02d", index), midi: 64,
                onset: Double(index) * 0.1, release: Double(index) * 0.1 + 0.05,
                fingerings: [fingering("2")])
    }
    values.append(contact(id: "conflict", midi: 62, onset: 4.8, release: 5,
                          fingerings: [fingering("1")]))
    let plan = try PianoFingeringPlanner().plan(
        contacts: PianoKeyContactTimeline(contacts: values),
        keyboardLayout: layout([(60, .white, 0), (62, .white, 0.024), (64, .white, 0.048)])
    )
    for id in ["held", "conflict"] {
        let result = try #require(plan.result(forOccurrenceID: id))
        #expect(result.resolution == .unplanned(.fingeringConflict))
    }
}

@Test
func plannerReleasesEachFingerAtItsOwnContactEnd() throws {
    let contacts = PianoKeyContactTimeline(contacts: [
        contact(id: "long", midi: 60, onset: 0, release: 2, fingerings: [fingering("1")]),
        contact(id: "short", midi: 67, onset: 0, release: 0.5, fingerings: [fingering("5")]),
        contact(id: "reuse", midi: 64, onset: 0.5, release: 1, fingerings: [fingering("5")]),
    ])
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts,
        keyboardLayout: layout([(60, .white, 0), (64, .white, 0.048), (67, .white, 0.096)])
    )
    try expectUniqueActiveFingers(contacts: contacts, plan: plan)
    let reused = try #require(plan.result(forOccurrenceID: "reuse"))
    #expect(reused.resolution == .planned(hand: .right, finger: 5, source: .score))
}

@Test
func plannerRejectsOverlappingReattacksOfTheSamePhysicalKey() throws {
    for onset in [0.5, 1.0] {
        let contacts = PianoKeyContactTimeline(contacts: [
            contact(id: "first", midi: 60, onset: 0, release: 1, fingerings: [fingering("1")]),
            contact(id: "reattack", midi: 60, onset: onset, release: 1.5, fingerings: [fingering("1")]),
        ])
        let plan = try PianoFingeringPlanner().plan(
            contacts: contacts, keyboardLayout: layout([(60, .white, 0)])
        )
        #expect(plan.results.allSatisfy {
            $0.resolution == (onset == 1 ? .planned(hand: .right, finger: 1, source: .score)
                : .unplanned(.fingeringConflict))
        })
    }
}

@Test
func plannerAcceptsLongHeldContactLinesAndHonorsCancellation() async throws {
    let count = 2520
    var values = [contact(id: "held", midi: 60, onset: 0, release: Double(count) * 0.1 + 1,
                          fingerings: [fingering("1")])]
    values += (1 ..< count).map { index in
        contact(id: String(format: "note-%04d", index), midi: 64,
                onset: Double(index) * 0.1, release: Double(index) * 0.1 + 0.05,
                fingerings: index % 48 == 0 ? [] : [fingering("2")])
    }
    let contacts = PianoKeyContactTimeline(contacts: values)
    let keyboard = layout([(60, .white, 0), (64, .white, 0.048)])
    let planner = PianoFingeringPlanner()
    let plan = try planner.plan(contacts: contacts, keyboardLayout: keyboard)
    #expect(plan.results.count == count)
    try expectUniqueActiveFingers(contacts: contacts, plan: plan)
    #expect(try await planner.planOffMain(contacts: contacts, keyboardLayout: keyboard) == plan)
    for offMain in [false, true] {
        let task = Task<PianoFingeringPlanner.Plan, Error> {
            withUnsafeCurrentTask { $0?.cancel() }
            if offMain { return try await planner.planOffMain(contacts: contacts, keyboardLayout: keyboard) }
            return try planner.plan(contacts: contacts, keyboardLayout: keyboard)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
    }
}

@Test
func plannerRejectsNonFiniteAndReversedPhysicalContactTimes() throws {
    let times: [(Double, Double)] = [(.nan, 1), (0, .nan), (.infinity, .infinity), (1, 0.5)]
    let contacts = PianoKeyContactTimeline(contacts: times.enumerated().map { index, pair in
        contact(id: "invalid-\(index)", midi: 60, onset: pair.0, release: pair.1)
    })
    let plan = try PianoFingeringPlanner().plan(
        contacts: contacts, keyboardLayout: layout([(60, .white, 0)])
    )
    #expect(plan.results.allSatisfy { $0.resolution == .unplanned(.missingTiming) })
}

@Test
func plannerPrefersLessCompressedHeldPairsInTheirPhraseContext() throws {
    // 同一持音下的回转和后续重奏保留前后文；所有指号都交给规划，未添加终点指号锁。
    let phrase: [(midi: Int, onset: Double, release: Double)] = [
        (81, 12.631666666666666, 13.545),
        (79, 13.465, 14.378333333333334),
        (78, 14.298333333333334, 15.211666666666666),
        (73, 15.131666666666666, 16.045),
        (71, 15.965, 16.878333333333337),
        (73, 16.798333333333336, 17.71166666666667),
        (74, 17.631666666666668, 18.545),
        (69, 18.465, 21.116428571428575),
        (66, 21.036428571428573, 21.869683779761907),
        (66, 21.869761904761905, 24.369683779761907),
        (66, 24.369761904761905, 26.869683779761907),
        (66, 26.869761904761905, 29.41858849789916),
        (66, 29.418781512605044, 31.263487394957988),
        (78, 32.01682072829132, 32.930154061624656),
        (79, 33.68348739495799, 34.59682072829132),
        (78, 34.51682072829132, 35.430154061624656),
        (73, 35.35015406162466, 36.26348739495799),
        (73, 37.01682072829132, 37.930154061624656),
        (74, 37.85015406162466, 38.76348739495799),
        (69, 38.68348739495799, 41.26348739495799),
        (73, 41.18348739495799, 43.76348739495799),
        (78, 43.68348739495799, 46.26348739495799),
        (64, 46.18348739495799, 53.910546218487404),
    ]
    let keyboard = layout([
        (63, .black, -0.02068),
        (64, .white, -0.01175),
        (65, .white, 0.01175),
        (66, .black, 0.01942),
        (67, .white, 0.03525),
        (68, .black, 0.047),
        (69, .white, 0.05875),
        (70, .black, 0.07458),
        (71, .white, 0.08225),
        (72, .white, 0.10575),
        (73, .black, 0.11468),
        (74, .white, 0.12925),
        (75, .black, 0.14382),
        (76, .white, 0.15275),
        (77, .white, 0.17625),
        (78, .black, 0.18392),
        (79, .white, 0.19975),
        (80, .black, 0.2115),
        (81, .white, 0.22325),
        (82, .black, 0.23908),
        (83, .white, 0.24675),
        (84, .white, 0.27025),
        (85, .black, 0.27918),
    ])
    for hand in [ScoreHand.left, .right] {
        // 原黑白邻键、半音移调后的白黑邻键，以及白白邻键对照。
        for pitchCase in 0 ... 2 {
            func makeContacts(heldRelease: Double?) -> PianoKeyContactTimeline {
                .init(contacts: phrase.enumerated().map { index, note in
                    let pitch = pitchCase == 1 ? note.midi - 1
                        : (pitchCase == 2 && note.midi == 73 ? 72 : note.midi)
                    return contact(id: "phrase-\(index)", midi: hand == .right ? pitch : 148 - pitch, hand: hand,
                                   onset: note.onset, release: index == 5 ? heldRelease ?? note.release : note.release)
                })
            }
            let planner = PianoFingeringPlanner()
            let exactRelease = try planner.plan(
                contacts: makeContacts(heldRelease: phrase[6].onset), keyboardLayout: keyboard
            )
            let earlierRelease = try planner.plan(
                contacts: makeContacts(heldRelease: phrase[6].onset - 0.000001), keyboardLayout: keyboard
            )
            #expect(exactRelease == earlierRelease)
            let contacts = makeContacts(heldRelease: nil)
            let heldPlan = try planner.plan(contacts: contacts, keyboardLayout: keyboard)
            let heldFinger = try plannedFinger(heldPlan, id: "phrase-5")
            let nearFinger = try plannedFinger(heldPlan, id: "phrase-6")
            let freeHeldFinger = try plannedFinger(exactRelease, id: "phrase-5")
            let freeNearFinger = try plannedFinger(exactRelease, id: "phrase-6")
            #expect(heldFinger == 2 && freeHeldFinger == heldFinger)
            if pitchCase == 1 {
                #expect(abs(nearFinger - heldFinger) == 1)
            } else {
                #expect(abs(nearFinger - heldFinger) < abs(freeNearFinger - freeHeldFinger))
            }
            #expect(heldPlan.results.allSatisfy {
                if case .planned(_, _, .planned) = $0.resolution { return true }
                return false
            })
            #expect(try planner.plan(contacts: contacts, keyboardLayout: keyboard) == heldPlan)
            try expectUniqueActiveFingers(contacts: contacts, plan: heldPlan)
        }
    }
}

@Test
func plannerCompressionPreferencePreservesExplicitCloseKeyFingerings() throws {
    let provenances: [MusicXMLFingeringProvenance] = [.score, .teacher, .user]
    for hand in [ScoreHand.left, .right] {
        for keyPair in 0 ... 2 {
            let direction = hand == .right ? 1.0 : -1.0
            let heldBlack = keyPair == 2
            let heldPitch = hand == .right ? (heldBlack ? 63 : 60) : (heldBlack ? 61 : 64)
            let step = keyPair == 0 ? 2 : 1
            let nearPitch = heldPitch + (hand == .right ? step : -step)
            let nearBlack = keyPair == 1
            let span = keyPair == 0 ? 0.0235 : 0.00893
            let keyboard = layout([
                (heldPitch, heldBlack ? .black : .white, 0),
                (nearPitch, nearBlack ? .black : .white, direction * span),
            ])
            for provenance in provenances {
                for requestedFinger in 1 ... 5 {
                    let contacts = PianoKeyContactTimeline(contacts: [
                        contact(id: "held", midi: heldPitch, hand: hand, onset: 0, release: 2,
                                fingerings: [fingering("1")]),
                        contact(id: "near", midi: nearPitch, hand: hand, onset: 1, release: 1.5,
                                fingerings: [.init(text: String(requestedFinger), provenance: provenance)]),
                    ])
                    let plan = try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: keyboard)
                    let near = try #require(plan.result(forOccurrenceID: "near"))
                    if requestedFinger == 1 {
                        #expect(near.resolution == .unplanned(.fingeringConflict))
                    } else {
                        #expect(near.resolution == .planned(hand: hand, finger: requestedFinger, source: .score))
                        #expect(plan.result(forOccurrenceID: "held")?.resolution == .planned(hand: hand, finger: 1, source: .score))
                        try expectUniqueActiveFingers(contacts: contacts, plan: plan)
                    }
                }
            }
        }
    }
}

private func plannedFinger(_ plan: PianoFingeringPlanner.Plan, id: String) throws -> Int {
    let result = try #require(plan.result(forOccurrenceID: id))
    return try #require(finger(result))
}

private func expectUniqueActiveFingers(
    contacts: PianoKeyContactTimeline,
    plan: PianoFingeringPlanner.Plan
) throws {
    for onset in Set(contacts.contacts.compactMap(\.onsetSeconds)) {
        for hand in [ScoreHand.left, .right] {
            let active = contacts.contacts.filter {
                $0.hand == hand && ($0.onsetSeconds ?? .infinity) <= onset
                    && ($0.releaseSeconds ?? -.infinity) > onset
            }
            let fingers = try active.map { try plannedFinger(plan, id: $0.occurrenceID) }
            #expect(Set(fingers).count == fingers.count)
        }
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
