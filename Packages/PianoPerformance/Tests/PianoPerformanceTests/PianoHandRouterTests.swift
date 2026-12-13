import MusicCore
import PianoPerformance
import ScorePerformance
import Testing

@Suite struct PianoHandRouterTests {
    @Test func emptyInputHasNoAssignments() {
        #expect(PianoHandRouter().assignments(
            for: .init(notes: [], defaultHandsByPartID: ["P1": .right])
        ).isEmpty)
    }

    @Test func registerSpanAndSplitGapKeepTheirExactThresholds() throws {
        #expect(route([48, 59]).isEmpty)
        #expect(route([48, 52, 56, 60]).isEmpty)

        let spanBoundary = route([48, 60])
        #expect(spanBoundary[id(0)]?.hand == .left)
        #expect(spanBoundary[id(1)]?.hand == .right)
        #expect(try #require(spanBoundary[id(0)]?.confidence).bitPattern == Double(0.8).bitPattern)
        #expect(try #require(spanBoundary[id(1)]?.confidence).bitPattern == Double(0.8).bitPattern)

        let gapBoundary = route([48, 53, 57, 60])
        #expect(gapBoundary.count == 4)
        #expect(gapBoundary[id(0)]?.hand == .left)
        for ordinal in 1 ... 3 {
            #expect(gapBoundary[id(ordinal)]?.hand == .right)
        }
    }

    @Test func equalLargestGapsChooseTheHigherBoundary() throws {
        let assignments = route([40, 46, 52, 58])
        #expect(assignments[id(0)]?.hand == .left)
        #expect(assignments[id(1)]?.hand == .left)
        #expect(assignments[id(2)]?.hand == .left)
        #expect(assignments[id(3)]?.hand == .right)
        #expect(try #require(assignments[id(2)]?.confidence).bitPattern == Double(0.675).bitPattern)
    }

    @Test func centralUncertaintyIncludesItsOneSemitoneBoundary() {
        let assignments = route([48, 59, 60, 61, 72])
        #expect(assignments[id(0)]?.hand == .left)
        #expect(assignments[id(4)]?.hand == .right)
        for ordinal in 1 ... 3 {
            #expect(assignments[id(ordinal)] == .unknown)
        }

        let outside = route([48, 58, 60, 62, 72])
        #expect(outside[id(1)]?.hand == .left)
        #expect(outside[id(2)] == .unknown)
        #expect(outside[id(3)]?.hand == .left)
    }

    @Test func explicitHandsOverridePartDefaultsAndConflictsStayUnassigned() {
        let notes = [
            note(0, pitch: 0, partID: "upper", hands: [.left]),
            note(1, pitch: 127, partID: "upper"),
            note(2, pitch: 127, partID: "lower", hands: [.right]),
            note(3, pitch: 0, partID: "lower"),
            note(4, pitch: 64, partID: "upper", hands: [.left, .right]),
            note(5, pitch: 64, partID: "lower", hands: [.unknown]),
        ]
        let input = ScoreHandRoutingInput(
            notes: notes, defaultHandsByPartID: ["upper": .right, "lower": .left]
        )
        let assignments = PianoHandRouter().assignments(for: input)
        #expect(assignments[id(0, partID: "upper")] == .init(hand: .left, provenance: .score))
        #expect(assignments[id(1, partID: "upper")] == .init(hand: .right, provenance: .heuristic))
        #expect(assignments[id(2, partID: "lower")] == .init(hand: .right, provenance: .score))
        #expect(assignments[id(3, partID: "lower")] == .init(hand: .left, provenance: .heuristic))
        #expect(assignments[id(4, partID: "upper")] == nil)
        #expect(assignments[id(5, partID: "lower")] == .init(hand: .left, provenance: .heuristic))
    }

    @Test(arguments: [2, 3])
    func multipleStavesReturnOnlyExplicitEvidenceBeforePartDefaults(staff: Int) {
        let input = ScoreHandRoutingInput(
            notes: [
                note(0, pitch: 72, hands: [.left]),
                note(1, pitch: 48, staff: staff),
                note(2, pitch: 0, hands: [.left, .right]),
                note(3, pitch: 127, staff: staff, hands: [.right]),
            ],
            defaultHandsByPartID: ["P1": .right]
        )
        let assignments = PianoHandRouter().assignments(for: input)
        #expect(assignments.count == 2)
        #expect(assignments[id(0)] == .init(hand: .left, provenance: .score))
        #expect(assignments[id(3, staff: staff)] == .init(hand: .right, provenance: .score))
        #expect(assignments[id(1, staff: staff)] == nil)
        #expect(assignments[id(2)] == nil)
    }

    @Test func absentStaffUsesTheExistingSingleStaffInterpretation() {
        let notes = [note(0, pitch: 48, staff: nil), note(1, pitch: 72, staff: nil)]
        let assignments = PianoHandRouter().assignments(for: .init(notes: notes))
        #expect(assignments[id(0, staff: nil)]?.hand == .left)
        #expect(assignments[id(1, staff: nil)]?.hand == .right)
    }

    @Test func assignedPartsDoNotChangeOtherPartsRegisterDistribution() {
        let notes = [
            note(0, pitch: 127, partID: "upper"),
            note(1, pitch: 48, partID: "other"),
            note(2, pitch: 49, partID: "other"),
        ]
        let assignments = PianoHandRouter().assignments(for: .init(
            notes: notes, defaultHandsByPartID: ["upper": .right]
        ))
        #expect(assignments == [id(0, partID: "upper"): .init(hand: .right, provenance: .heuristic)])
    }

    @Test func explicitNotesStillContributeToTheRegisterDistribution() {
        let notes = [note(0, pitch: 48, hands: [.right]), note(1, pitch: 60)]
        let assignments = PianoHandRouter().assignments(for: .init(notes: notes))
        #expect(assignments[id(0)] == .init(hand: .right, provenance: .score))
        #expect(assignments[id(1)] == .init(hand: .right, provenance: .heuristic, confidence: 0.8))
    }

    @Test func conflictingHandsBlockHeuristicsWhileUnknownDoesNot() {
        let notes = [
            note(0, pitch: 0, hands: [.left, .right]),
            note(1, pitch: 48, hands: [.unknown]),
            note(2, pitch: 72, hands: [.right, .unknown]),
        ]
        let assignments = PianoHandRouter().assignments(for: .init(notes: notes))
        #expect(assignments[id(0)] == nil)
        #expect(assignments[id(1)] == .unknown)
        #expect(assignments[id(2)] == .init(hand: .right, provenance: .score))
    }

    @Test func unidentifiedNotesAffectTheDistributionWithoutCreatingAssignments() {
        let notes = [note(0, pitch: 0), note(nil, pitch: 127)]
        let assignments = PianoHandRouter().assignments(for: .init(notes: notes))
        #expect(assignments == [id(0): .init(hand: .left, provenance: .heuristic, confidence: 0.98)])
    }

    @Test func unidentifiedSecondStaffStillPreventsRegisterAndDefaultInference() {
        let notes = [
            note(0, pitch: 0),
            note(1, pitch: 127, hands: [.left]),
            note(nil, pitch: 60, staff: 2),
        ]
        let assignments = PianoHandRouter().assignments(for: .init(
            notes: notes, defaultHandsByPartID: ["P1": .right]
        ))
        #expect(assignments == [id(1): .init(hand: .left, provenance: .score)])
    }

    @Test func duplicatePitchesDoNotWeightTheMedianAndUniqueIdentitiesIgnoreInputOrder() {
        let notes = [note(0, pitch: 72)] + (1 ... 32).map { note($0, pitch: 48) }
        let router = PianoHandRouter()
        let first = router.assignments(for: .init(notes: notes))
        let reverse = router.assignments(for: .init(notes: Array(notes.reversed())))
        #expect(first == reverse)
        #expect(first.count == 33)
        #expect(first[id(0)] == .init(hand: .right, provenance: .heuristic, confidence: 0.98))
        for ordinal in 1 ... 32 {
            #expect(first[id(ordinal)] == .init(hand: .left, provenance: .heuristic, confidence: 0.98))
        }
    }

    @Test func repeatedSourceIdentityKeepsTheExistingTraversalOverwriteRules() {
        let router = PianoHandRouter()
        let low = note(0, pitch: 48)
        let high = note(0, pitch: 72)
        #expect(router.assignments(for: .init(notes: [low, high]))[id(0)]?.hand == .right)
        #expect(router.assignments(for: .init(notes: [high, low]))[id(0)]?.hand == .left)

        let left = note(0, pitch: 48, hands: [.left])
        let right = note(0, pitch: 72, hands: [.right])
        let conflict = note(0, pitch: 60, hands: [.left, .right])
        #expect(router.assignments(for: .init(notes: [left, right]))[id(0)]
            == .init(hand: .right, provenance: .score))
        #expect(router.assignments(for: .init(notes: [right, left]))[id(0)]
            == .init(hand: .left, provenance: .score))
        #expect(router.assignments(for: .init(notes: [left, conflict]))[id(0)]
            == .init(hand: .left, provenance: .score))
        #expect(router.assignments(for: .init(notes: [left, high]))[id(0)]
            == .init(hand: .right, provenance: .heuristic, confidence: 0.98))
    }

    @Test func everyLegalTwoPitchRegisterPreservesTheTwelveSemitoneBoundary() {
        for lower in 0 ... 127 {
            for upper in lower ... 127 {
                let assignments = route([lower, upper])
                if upper - lower < 12 {
                    #expect(assignments.isEmpty)
                } else {
                    #expect(assignments.count == 2)
                    #expect(assignments[id(0)]?.hand == .left)
                    #expect(assignments[id(1)]?.hand == .right)
                    #expect(assignments.values.allSatisfy { $0.provenance == .heuristic })
                }
            }
        }
    }

    private func route(_ pitches: [Int]) -> [ScoreSourceNoteID: ScoreHandAssignment] {
        PianoHandRouter().assignments(for: .init(notes: pitches.enumerated().map {
            note($0.offset, pitch: $0.element)
        }))
    }

    private func note(
        _ ordinal: Int?,
        pitch: Int,
        partID: String = "P1",
        staff: Int? = 1,
        hands: Set<ScoreHand> = []
    ) -> ScoreHandRoutingInput.Note {
        .init(
            sourceID: ordinal.map { id($0, partID: partID, staff: staff) },
            partID: partID, midiNote: pitch, staff: staff, explicitHands: hands
        )
    }

    private func id(_ ordinal: Int, partID: String = "P1", staff: Int? = 1) -> ScoreSourceNoteID {
        .init(
            partID: partID, sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
            staff: staff, voice: 1, sourceOrdinal: ordinal
        )
    }
}
