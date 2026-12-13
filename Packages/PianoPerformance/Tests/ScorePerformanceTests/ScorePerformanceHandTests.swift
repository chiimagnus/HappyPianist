import MusicCore
import ScorePerformance
import Testing

@Test
func handAssignmentPreservesProvenanceAndClampsConfidence() {
    let assignment = ScoreHandAssignment(hand: .left, provenance: .teacher, confidence: 1.4)
    #expect(assignment.hand == .left)
    #expect(assignment.provenance == .teacher)
    #expect(assignment.confidence == 1)
    #expect(ScoreHandAssignment(hand: .right, provenance: .heuristic, confidence: .nan).confidence == nil)
    #expect(ScoreHandAssignment.unknown.hand == .unknown)
}

@Test
func staffDoesNotImplicitlyAssignAContactHand() {
    for staff in [1, 2, 3] {
        #expect(handContact(staff: staff, assignment: .unknown).hand == .unknown)
    }
}

@Test
func explicitContactAssignmentCanCrossStaff() {
    let left = handContact(staff: 1, assignment: .init(hand: .left, provenance: .teacher))
    let right = handContact(staff: 2, assignment: .init(hand: .right, provenance: .score))
    #expect(left.hand == .left && right.hand == .right)
    #expect(left.handAssignment.provenance == .teacher)
    #expect(right.handAssignment.provenance == .score)
}

@Test
func contactHandRequiresAnExplicitAssignment() {
    #expect(handContact(staff: 1, assignment: .unknown).hand == .unknown)
    #expect(ScorePerformanceHandSelection.both.allows(hand: .unknown))
    #expect(!ScorePerformanceHandSelection.left.allows(hand: .unknown))
    #expect(!ScorePerformanceHandSelection.right.allows(hand: .unknown))
}

private func handContact(staff: Int, assignment: ScoreHandAssignment) -> PianoKeyContactTimeline.Contact {
    .init(occurrenceID: "n1", midiNote: 60, staff: staff, handAssignment: assignment,
          fingerings: [], velocity: 96, carriedIn: false, timing: .scheduled(onsetSeconds: 0, releaseSeconds: 1))
}
