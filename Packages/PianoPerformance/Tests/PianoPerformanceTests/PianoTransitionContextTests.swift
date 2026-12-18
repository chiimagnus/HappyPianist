import MusicCore
import ScorePerformance
@testable import PianoPerformance
import Testing

private func transitionNote(
    _ id: String, _ midi: Int, hand: ScoreHand, staff: Int? = nil, start: Double, end: Double,
    digit: Int? = nil, provenance: ScoreHandAssignmentProvenance = .score
) -> PianoKeyContactTimeline.Contact {
    .init(occurrenceID: id, midiNote: midi, staff: staff ?? (hand == .left ? 2 : 1),
          handAssignment: .init(hand: hand, provenance: provenance),
          fingerings: digit.map { [.init(text: String($0), provenance: .score)] } ?? [],
          velocity: 80, carriedIn: false, timing: .scheduled(onsetSeconds: start, releaseSeconds: end))
}

private func transitionKeyboard(_ keys: [(Int, Double)]) -> PianoFingeringKeyboardLayout {
    .init(keys: keys.map { pitch, x in
        .init(midiNote: pitch, kind: [1, 3, 6, 8, 10].contains(pitch % 12) ? .black : .white,
              localX: x, contactHalfWidth: 0.008)
    })
}

private func selected(_ search: PianoFingeringPlanner.JointSearchResult, _ id: String) throws
-> (ScoreHand, Int, PianoFingeringSource) {
    #expect(search.status == .complete)
    let plan = try #require(search.candidates.first)
    let result = try #require(plan.result(forOccurrenceID: id))
    guard case let .planned(hand, digit, source) = result.resolution else {
        throw MissingTransitionDecision()
    }
    return (hand, digit, source)
}

private struct MissingTransitionDecision: Error {}

@Test(arguments: [ScoreHand.left, .right])
func fastReattackPrefersAnAvailableAlternateButSlowAndExplicitReuseRemainLegal(hand: ScoreHand) throws {
    let planner = PianoFingeringPlanner()
    let key = transitionKeyboard([(61, 0)])
    let contexts: [(Double, Double, Int?, Bool)] = [
        (0.120, 0.120, nil, false),   // no recovery interval
        (0.600, 0.600, nil, true),    // slow, despite the same boundary
        (0.150, 0.110, nil, true),    // released and enough recovery
        (0.120, 0.120, 3, true),      // an explicit same-digit stroke remains valid
    ]
    for (onset, release, manual, same) in contexts {
        let events = [
            transitionNote("start", 61, hand: hand, start: 0, end: release, digit: 3),
            transitionNote("reattack", 61, hand: hand, start: onset, end: onset + 0.15, digit: manual)
        ]
        for budget in [PianoFingeringSearchOptions(), .init(maximumStatesPerHandConfiguration: 1)] {
            let result = try planner.jointPlans(contacts: .init(contacts: events), keyboardLayout: key, options: budget)
            let (actualHand, digit, provenance) = try selected(result, "reattack")
            #expect(actualHand == hand)
            #expect((digit == 3) == same, Comment(rawValue: "attack=\(onset) release=\(release)"))
            #expect(provenance == (manual == nil ? .planned : .score))
            #expect(try planner.jointPlans(contacts: .init(contacts: events.reversed()),
                                           keyboardLayout: key, options: budget) == result)
        }
    }
}

@Test(arguments: [ScoreHand.left, .right])
func zeroTimeRearmPermitsSameKeyButCannotTeleportAFixedFinger(hand: ScoreHand) throws {
    let planner = PianoFingeringPlanner()
    let keyboard = transitionKeyboard([(61, 0), (62, 0.0235)])
    let first = transitionNote("first", 61, hand: hand, start: 0, end: 0.15, digit: 3)
    let one = PianoFingeringSearchOptions(maximumStatesPerHandConfiguration: 1)
    let rearm = transitionNote("second", 61, hand: hand, start: 0.15, end: 0.3, digit: 3)
    let same = try planner.jointPlans(contacts: .init(contacts: [first, rearm]), keyboardLayout: keyboard, options: one)
    #expect(try selected(same, "second").1 == 3)
    let fixed = transitionNote("second", 62, hand: hand, start: 0.15, end: 0.3, digit: 3)
    let cannotMove = try planner.jointPlans(contacts: .init(contacts: [first, fixed]), keyboardLayout: keyboard, options: one)
    #expect(cannotMove.candidates.isEmpty)
    let free = transitionNote("second", 62, hand: hand, start: 0.15, end: 0.3)
    let prepared = try planner.jointPlans(contacts: .init(contacts: [first, free]), keyboardLayout: keyboard, options: one)
    #expect(try selected(prepared, "second").1 != 3)
}

@Test(arguments: [ScoreHand.left, .right], [0.070, 0.125])
func fastReattackDoesNotStealAnOccupiedDigitOrRequireAHandChange(hand: ScoreHand, onset: Double) throws {
    let keys = [55, 57, 60, 64, 67]
    let keyboard = transitionKeyboard(keys.enumerated().map { ($0.element, Double($0.offset) * 0.025) })
    var events = keys.enumerated().map { index, midi in
        transitionNote("hold-\(index)", midi, hand: hand, start: 0,
                       end: index == 2 ? onset : 0.3, digit: hand == .right ? index + 1 : 5 - index)
    }
    events.append(transitionNote("again", 60, hand: hand, start: onset, end: 0.2))
    let planner = PianoFingeringPlanner()
    let result = try planner.jointPlans(contacts: .init(contacts: events), keyboardLayout: keyboard)
    let choice = try selected(result, "again")
    #expect(choice.0 == hand && choice.1 == 3)
    var overlap = events
    overlap[4] = transitionNote("hold-4",67,hand:hand,start:0,end:0.3,digit:hand == .right ? 5 : 1)
    overlap[5] = transitionNote("again", 60, hand: hand, start: onset - 0.001, end: 0.2)
    let corrupt = try planner.jointPlans(contacts: .init(contacts: overlap), keyboardLayout: keyboard)
    #expect(corrupt.status == .invalidInput)
}

@Test(arguments: [ScoreHand.left, .right])
func contextUsesTheEarlierSameKeyAfterAnUnrelatedAttack(hand: ScoreHand) throws {
    let planner = PianoFingeringPlanner()
    let other = hand == .left ? ScoreHand.right : .left
    let unchangedKey = 60
    let intervening = hand == .right ? 64 : 56
    let key = transitionKeyboard([(unchangedKey, 0), (intervening, hand == .right ? 0.047 : -0.047), (72, 0.160)])
    let events = [
        transitionNote("before", unchangedKey, hand: hand, start: 0, end: 0.120, digit: 3),
        transitionNote("gap", intervening, hand: hand, start: 0.1201, end: 0.25, digit: 4),
        transitionNote("other-voice", 72, hand: other, start: 0.1202, end: 0.28, digit: 2),
        transitionNote("after", unchangedKey, hand: hand, start: 0.1203, end: 0.24),
    ]
    let candidate = try planner.jointPlans(contacts: .init(contacts: events), keyboardLayout: key)
    let (_, finger, _) = try selected(candidate, "after")
    #expect(finger != 3)
    #expect(try selected(candidate, "gap").1 == 4)
}

@Test(arguments: [ScoreHand.left, .right])
func aConnectedVoiceCanCrossStaffWithoutAnUnnecessaryHandoff(hand: ScoreHand) throws {
    let opposite = hand == .left ? ScoreHand.right : .left
    let usualStaff = hand == .left ? 2 : 1
    let crossStaff = 3 - usualStaff
    let planner = PianoFingeringPlanner()
    let keys = transitionKeyboard([(60, 0), (62, 0.0235), (64, 0.047), (79, 0.26)])
    let voice = "01"
    let unrelated = "1"
    let entry = transitionNote("entry",60,hand:hand,staff:usualStaff,start:0,end:0.30,digit:3)
    let tail = transitionNote("tail",64,hand:hand,staff:usualStaff,start:0.52,end:0.75,digit:5)
    func decide(_ n: PianoKeyContactTimeline.Contact, _ midVoice: String = voice,
                modern: Bool = true) throws -> (ScoreHand, Int, PianoFingeringSource) {
        let timeline = PianoKeyContactTimeline(contacts: [entry, n, tail])
        let attacks: [String: [PianoFingeringPlanner.JointVoiceAttack]] = [
            "entry": [.init(part: "piano", voice: voice, noteOn: 0.035)],
            n.id: [.init(part: "piano", voice: midVoice, noteOn: (n.onsetSeconds ?? 0) + 0.035)],
            "tail": [.init(part: "piano", voice: voice, noteOn: 0.555)]
        ]
        let result = try planner.jointPlans(contacts: timeline, keyboardLayout: keys, hardOwnerHands: [:],
            options: .init(), retaining: nil, voiceByOccurrence: attacks, usesTransitionContext: modern)
        return try selected(result, n.id)
    }
    let near = transitionNote("near",62,hand:opposite,staff:crossStaff,start:0.25,end:0.56,provenance:.heuristic)
    #expect(try decide(near, modern: false).0 == opposite)
    #expect(try decide(near).0 == hand)
    #expect(try decide(near, unrelated).0 == opposite)
    let explicit = transitionNote("explicit",62,hand:opposite,staff:crossStaff,start:0.25,end:0.56,digit:2)
    let authored = try decide(explicit)
    #expect(authored.0 == opposite && authored.1 == 2 && authored.2 == .score)
    let leap = transitionNote("leap",79,hand:opposite,staff:crossStaff,start:0.25,end:0.56,provenance:.heuristic)
    #expect(try decide(leap).0 == opposite)
    let separated = transitionNote("separated",62,hand:opposite,staff:crossStaff,start:0.40,end:0.425,provenance:.heuristic)
    #expect(try decide(separated).0 == opposite)
}

@Test
func chordsAndOverlappingInferredVoicesDoNotBecomeHandContinuity() throws {
    let keyboard = transitionKeyboard([(60,0),(62,0.0235),(64,0.047),(67,0.094)])
    let planner = PianoFingeringPlanner()
    let entry=transitionNote("entry",60,hand:.left,start:0,end:0.45,digit:4)
    let overlapping=transitionNote("overlap",62,hand:.right,start:0.25,end:0.52,provenance:.heuristic)
    let parallelRight=transitionNote("right-chord",64,hand:.right,start:0.55,end:0.9,provenance:.heuristic)
    let parallelLeft=transitionNote("left-chord",67,hand:.left,start:0.55,end:0.9,provenance:.heuristic)
    let contacts=[entry,overlapping,parallelRight,parallelLeft]
    let search = try planner.jointPlans(contacts:.init(contacts:contacts),keyboardLayout:keyboard,
        hardOwnerHands:[:],options:.init(),retaining:nil,
        voiceByOccurrence:Dictionary(uniqueKeysWithValues:contacts.map { c in
            (c.id, [.init(part: "piano", voice: "1", noteOn: (c.onsetSeconds ?? 0) + 0.035)])
        }))
    #expect(try selected(search,"overlap").0 == .right)
    #expect(try selected(search,"right-chord").0 == .right)
    #expect(try selected(search,"left-chord").0 == .left)
}

@Test
func rearmCompressionDoesNotTurnAnAuthoritativeChordIntoSingleVoiceHandoffs() throws {
    let planner = PianoFingeringPlanner()
    let keyboard = transitionKeyboard([(60,0),(62,0.0235),(64,0.047)])
    let first=transitionNote("entry",60,hand:.left,start:0,end:0.28,digit:3)
    let a=transitionNote("uncompressed",62,hand:.right,start:0.25,end:0.5,provenance:.heuristic)
    let b=transitionNote("compressed",64,hand:.right,start:0.269,end:0.5,provenance:.heuristic)
    let contacts = PianoKeyContactTimeline(contacts:[first,a,b])
    let attacks: [String: [PianoFingeringPlanner.JointVoiceAttack]] = [
        "entry": [.init(part: "piano", voice: "1", noteOn: 0.035)],
        "uncompressed": [.init(part: "piano", voice: "1", noteOn: 0.285)],
        "compressed": [.init(part: "piano", voice: "1", noteOn: 0.285)]

    ]
    let result=try planner.jointPlans(contacts:contacts,keyboardLayout:keyboard,hardOwnerHands:[:],
        options:.init(),retaining:nil,voiceByOccurrence:attacks)
    #expect(try selected(result,"uncompressed").0 == .right)
    #expect(try selected(result,"compressed").0 == .right)

    var sharedAttacks = attacks
    sharedAttacks["compressed"] = [
        .init(part: "piano", voice: "1", noteOn: 0.285, allowsContinuity: false),
        .init(part: "piano", voice: "2", noteOn: 0.285, allowsContinuity: false)
    ]
    let shared = try planner.jointPlans(contacts: contacts, keyboardLayout: keyboard, hardOwnerHands: [:],
        options: .init(), retaining: nil, voiceByOccurrence: sharedAttacks)
    #expect(try selected(shared, "uncompressed").0 == .right)
    #expect(try selected(shared, "compressed").0 == .right)
}
