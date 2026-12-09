@testable import HappyPianistAVP
import MusicCore
import Foundation
import MusicXML
@testable import Practice
import simd
import Testing

@Test
func builderCreatesOneDeterministicClipPerPlannedHandOffMain() async throws {
    let keyboardGeometry = try productionKeyboardGeometry()
    let input = PianoHandMotionClipBuilder.Input(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "left", midiNote: 48, onset: 0.1),
            contact(id: "right", midiNote: 60, onset: 0.2),
            contact(id: "right-chord", midiNote: 64, onset: 0.2),
            contact(id: "right-next", midiNote: 62, onset: 0.4),
        ]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "left", resolution: .planned(hand: .left, finger: 5, source: .planned)),
            .init(occurrenceID: "right", resolution: .planned(hand: .right, finger: 1, source: .planned)),
            .init(occurrenceID: "right-chord", resolution: .planned(hand: .right, finger: 2, source: .planned)),
            .init(occurrenceID: "right-next", resolution: .planned(hand: .right, finger: 2, source: .planned)),
        ]),
        keyboardLayout: .init(keyboardGeometry: keyboardGeometry),
        scoreRevision: "test-score"
    )

    let result = try await PianoHandMotionClipBuilder().buildOffMain(input: input)

    #expect(result.rejectedOccurrenceIDs.isEmpty)
    #expect(result.clips.count == 2)
    let leftClip = try #require(result.clips.first { $0.hand == .left })
    let rightClip = try #require(result.clips.first { $0.hand == .right })
    #expect(leftClip.coverage.map(\.occurrenceID) == ["left"])
    #expect(rightClip.coverage.map(\.finger) == [1, 2, 2])
    #expect(rightClip.frames.map(\.timeSeconds).contains(0.2))
    #expect(rightClip.frames.map(\.timeSeconds).contains(0.4))
    #expect(try #require(rightClip.frames.first).timeSeconds < 0.2)
    #expect(rightClip.frames.allSatisfy {
        $0.rootTransform.rotation != SIMD4<Float>(0, 0, 0, 1)
    })
    #expect(try #require(rightClip.frames.first {
        $0.timeSeconds == 0.2
    }).jointRotations[1].z != 0)
    #expect(result.clips.allSatisfy { clip in
        clip.frames.allSatisfy { $0.jointRotations.count == PianoHandMotionClip.jointCount }
    })
}

@Test
func builderKeepsHeldFingertipsOnTheirKeysDuringTheNextAttack() throws {
    let keyboardGeometry = try productionKeyboardGeometry()
    let heldKey = try contactPosition(midiNote: 60, in: keyboardGeometry)
    let attackKey = try contactPosition(midiNote: 62, in: keyboardGeometry)
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: .init(contacts: [
            contact(id: "held", midiNote: 60, onset: 0.2, release: 0.6),
            contact(id: "attack", midiNote: 62, onset: 0.4, release: 0.5),
        ]),
        fingeringPlan: .init(results: [
            .init(occurrenceID: "held", resolution: .planned(hand: .right, finger: 2, source: .planned)),
            .init(occurrenceID: "attack", resolution: .planned(hand: .right, finger: 3, source: .planned)),
        ]),
        keyboardLayout: .init(keyboardGeometry: keyboardGeometry),
        scoreRevision: "test-score"
    ))

    #expect(result.rejectedOccurrenceIDs.isEmpty)
    let clip = try #require(result.clips.first)
    let attackFrame = try #require(clip.frames.first { $0.timeSeconds == 0.4 })
    let heldTip = try #require(PianoDemonstrationHandSkeleton.fingerJointPositions(
        finger: 2,
        hand: .right,
        rootTransform: attackFrame.rootTransform,
        jointRotations: attackFrame.jointRotations
    )?.last)
    #expect(simd_distance(heldTip, heldKey) <= 0.005)
}

@Test
func builderAddsAValidatedPreparationFrameBeforeTheFirstOnset() throws {
    let keyboardGeometry = try productionKeyboardGeometry()
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: .init(contacts: [contact(id: "first", midiNote: 60, onset: 0.4)]),
        fingeringPlan: .init(results: [
            .init(occurrenceID: "first", resolution: .planned(hand: .right, finger: 2, source: .planned)),
        ]),
        keyboardLayout: .init(keyboardGeometry: keyboardGeometry),
        scoreRevision: "test-score"
    ))

    let frames = try #require(result.clips.first?.frames)
    #expect(try #require(frames.first).timeSeconds == 0.2)
    #expect(frames.contains { $0.timeSeconds == 0.4 })
}

@Test
func builderValidatesThePublishedSkeletonAtTheContactPoint() throws {
    let keyboardGeometry = try productionKeyboardGeometry()
    let target = try contactPosition(midiNote: 60, in: keyboardGeometry)
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: .init(contacts: [contact(id: "contact", midiNote: 60, onset: 0)]),
        fingeringPlan: .init(results: [
            .init(occurrenceID: "contact", resolution: .planned(hand: .right, finger: 2, source: .planned)),
        ]),
        keyboardLayout: .init(keyboardGeometry: keyboardGeometry),
        scoreRevision: "test-score"
    ))

    #expect(result.rejectedOccurrenceIDs.isEmpty)
    let frame = try #require(result.clips.first?.frames.first { $0.timeSeconds == 0 })
    let joints = try #require(PianoDemonstrationHandSkeleton.fingerJointPositions(
        finger: 2,
        hand: .right,
        rootTransform: frame.rootTransform,
        jointRotations: frame.jointRotations
    ))
    #expect(simd_distance(try #require(joints.last), target) <= 0.005)
}

@Test
func builderRejectsAnImpossibleHandPoseInsteadOfClampingIt() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "low", midiNote: 48, onset: 0),
            contact(id: "high", midiNote: 72, onset: 0),
        ]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "low", resolution: .planned(hand: .right, finger: 1, source: .planned)),
            .init(occurrenceID: "high", resolution: .planned(hand: .right, finger: 2, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 48, position: [-0.20, 0, -0.07]),
            key(midiNote: 72, position: [0.20, 0, -0.07]),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["high", "low"])
}

@Test
func builderRejectsAHandPoseThatWouldExceedJointVelocityLimit() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "first-thumb", midiNote: 60, onset: 0),
            contact(id: "first-index", midiNote: 62, onset: 0),
            contact(id: "next-thumb", midiNote: 61, onset: 0.001),
        ]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "first-thumb", resolution: .planned(hand: .right, finger: 1, source: .planned)),
            .init(occurrenceID: "first-index", resolution: .planned(hand: .right, finger: 2, source: .planned)),
            .init(occurrenceID: "next-thumb", resolution: .planned(hand: .right, finger: 1, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 60, position: [0, 0, -0.07]),
            key(midiNote: 61, position: [-0.10, 0, -0.07]),
            key(midiNote: 62, position: [0.08, 0, -0.07]),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["first-index", "first-thumb", "next-thumb"])
}

@Test
func builderRejectsWristTravelThatCannotFinishBeforeTheNextOnset() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "near", midiNote: 60, onset: 0),
            contact(id: "far", midiNote: 72, onset: 0.1),
        ]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "near", resolution: .planned(hand: .right, finger: 1, source: .planned)),
            .init(occurrenceID: "far", resolution: .planned(hand: .right, finger: 1, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 60, position: [0, 0, -0.07]),
            key(midiNote: 72, position: [0.60, 0, -0.07]),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["far", "near"])
}

@Test
func builderReturnsUnplayableOccurrencesInsteadOfInventingGeometry() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [contact(id: "missing", midiNote: 60, onset: 0)]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "missing", resolution: .planned(hand: .right, finger: 1, source: .planned)),
        ]),
        keyboardLayout: .init(keys: []),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["missing"])
}

@Test
func builderRejectsAmbiguousKeyboardGeometry() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [contact(id: "ambiguous", midiNote: 60, onset: 0)]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "ambiguous", resolution: .planned(hand: .right, finger: 1, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 60, position: [0.10, 0, -0.07]),
            key(midiNote: 60, position: [0.12, 0, -0.07]),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["ambiguous"])
}

@Test
func builderRejectsAChordWhoseFingerCapsulesIntersect() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [
            contact(id: "first", midiNote: 60, onset: 0),
            contact(id: "second", midiNote: 61, onset: 0),
        ]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "first", resolution: .planned(hand: .right, finger: 2, source: .planned)),
            .init(occurrenceID: "second", resolution: .planned(hand: .right, finger: 3, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 60, position: [0, 0, -0.07], topSurfaceSizeLocal: [0.002, 0.160]),
            key(midiNote: 61, position: [0.001, 0, -0.07], topSurfaceSizeLocal: [0.002, 0.160]),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["first", "second"])
}

@Test
func builderRejectsAContactThatPenetratesPastTheKeySurfaceAllowance() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [contact(id: "sunken", midiNote: 60, onset: 0)]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "sunken", resolution: .planned(hand: .right, finger: 2, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 60, position: [0, -0.004, -0.07], surfaceLocalY: 0),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.clips.isEmpty)
    #expect(result.rejectedOccurrenceIDs == ["sunken"])
}

@Test
func builderLiftsThePalmByOnlyTheRequiredKeyboardClearance() throws {
    let result = try PianoHandMotionClipBuilder().build(input: .init(
        contacts: PianoKeyContactTimeline(contacts: [contact(id: "target", midiNote: 60, onset: 0)]),
        fingeringPlan: PianoFingeringPlanner.Plan(results: [
            .init(occurrenceID: "target", resolution: .planned(hand: .right, finger: 2, source: .planned)),
        ]),
        keyboardLayout: .init(keys: [
            key(midiNote: 60, position: [0, 0, -0.07], topSurfaceSizeLocal: [0.010, 0.010]),
            key(midiNote: 61, position: [0.015, 0.031, -0.030], topSurfaceSizeLocal: [0.010, 0.010]),
        ]),
        scoreRevision: "test-score"
    ))

    #expect(result.rejectedOccurrenceIDs.isEmpty)
    #expect(result.clips[0].frames[0].rootTransform.translation.y > 0.045)
}

private func productionKeyboardGeometry() throws -> PianoKeyboardGeometry {
    let frame = KeyboardFrame(worldFromKeyboard: matrix_identity_float4x4)
    return try #require(VirtualPianoKeyGeometryService().generateKeyboardGeometry(from: frame))
}

private func contactPosition(
    midiNote: Int,
    in geometry: PianoKeyboardGeometry
) throws -> SIMD3<Float> {
    let layout = PianoHandMotionClipBuilder.KeyboardLayout(keyboardGeometry: geometry)
    return try #require(layout.keys.first { $0.midiNote == midiNote }).contactPositionLocal
}

private func contact(
    id: String,
    midiNote: Int,
    onset: TimeInterval,
    release: TimeInterval? = nil
) -> PianoKeyContactTimeline.Contact {
    PianoKeyContactTimeline.Contact(
        occurrenceID: id,
        midiNote: midiNote,
        staff: midiNote < 60 ? 2 : 1,
        handAssignment: ScoreHandAssignment(hand: .unknown, provenance: .unresolved),
        fingerings: [],
        velocity: 96,
        guideID: nil,
        stepIndex: nil,
        carriedIn: false,
        timing: .scheduled(onsetSeconds: onset, releaseSeconds: release ?? onset + 0.1)
    )
}

private func key(
    midiNote: Int,
    position: SIMD3<Float>,
    surfaceLocalY: Float? = nil,
    topSurfaceSizeLocal: SIMD2<Float> = [0.022, 0.160]
) -> PianoHandMotionClipBuilder.KeyboardLayout.Key {
    .init(
        midiNote: midiNote,
        contactPositionLocal: position,
        surfaceLocalY: surfaceLocalY ?? position.y,
        topSurfaceSizeLocal: topSurfaceSizeLocal
    )
}
