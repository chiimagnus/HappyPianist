import MusicCore
import ScorePerformance
import Testing
@testable import PianoPerformance

@Test func twoHandsPayForOneWindowAcrossSameOrDifferentAttacks() {
    let ledger = PianoDamperWindowLedger(lastAttackByWindow: [0.40, 1.40])
    let bothAtOnce = ledger.advance(paidWindows: [], left: 0, right: 0, onset: 0.40)
    #expect(abs(bothAtOnce.benefit - 0.045) < 1e-12)
    #expect(bothAtOnce.stillOpen.isEmpty)
    let first = ledger.advance(paidWindows: [], left: nil, right: 0, onset: 0.36)
    #expect(first.benefit == bothAtOnce.benefit && first.stillOpen == [0])
    let through = ledger.advance(paidWindows: first.stillOpen, left: nil, right: nil, onset: 0.38)
    #expect(through.benefit == 0 && through.stillOpen == [0])
    let later = ledger.advance(paidWindows: through.stillOpen, left: 0, right: nil, onset: 0.40)
    #expect(later.benefit == 0 && later.stillOpen.isEmpty)

    // 反复展开到下一段时，这是独立的声音动作，不共享上一遍的状态。
    let repeated = ledger.advance(paidWindows: later.stillOpen, left: 1, right: 1, onset: 1.35)
    #expect(repeated.benefit == bothAtOnce.benefit && repeated.stillOpen == [1])
    #expect(ledger.advance(paidWindows: repeated.stillOpen, left: nil, right: nil, onset: 1.40).stillOpen.isEmpty)
}

@Test(arguments: [false, true])
func aDamperBridgeDoesNotReleaseAFingerThatStillOwnsAnotherKey(authored: Bool) throws {
    func note(_ id: String, _ pitch: Int, _ enter: Double, _ exit: Double, finger: String)
        -> PianoKeyContactTimeline.Contact {
        .init(occurrenceID: id, midiNote: pitch, staff: 1,
              handAssignment: .init(hand: .right, provenance: .score),
              fingerings: [.init(text: finger, provenance: .score)], velocity: 88, carriedIn: false,
              timing: .scheduled(onsetSeconds: enter, releaseSeconds: exit))
    }
    let contacts = PianoKeyContactTimeline(contacts: [
        note("held", 60, 0.05, 0.40, finger: "1"),
        note("intervening", 62, 0.12, 0.24, finger: "2"),
        note("next", 64, 0.35, 0.70, finger: "1"),
    ])
    let keys = PianoFingeringKeyboardLayout(keys: [60, 62, 64].enumerated().map {
        .init(midiNote: $1, kind: .white, localX: Double($0) * 0.024, contactHalfWidth: 0.01)
    })
    let bridge = PianoFingerDamperBridge(from: "held", to: "next", window: 0.10...0.80,
                                      authoredSupport: authored ? .fullSustain : nil)
    let result = try PianoFingeringPlanner().jointPlans(contacts: contacts, keyboardLayout: keys,
        hardOwnerHands: [:], options: .init(), retaining: nil, damperBridges: ["next": bridge])
    #expect(result.status == .noDiscreteSolution)
    #expect(result.candidates.isEmpty)
}
