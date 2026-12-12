@testable import HappyPianistAVP
import MusicCore
import MusicXML
import Practice
import RealityKit
import simd
import Testing

@MainActor
struct PianoGuideOverlayControllerTests {
    @Test func missingGuideStillAlignsTheKeyboard() throws {
        let keyboardRoot = Entity()
        let controller = PianoGuideOverlayController(keyboardRootEntity: keyboardRoot)
        let frame = try #require(KeyboardFrame(
            a0World: SIMD3<Float>(0, 0.5, 0),
            c8World: SIMD3<Float>(1, 0.5, 0),
            planeHeight: 0.5
        ))

        controller.updateHighlights(
            highlightGuide: nil,
            keyboardGeometry: PianoKeyboardGeometry(frame: frame, keys: []),
            content: nil
        )

        #expect(abs(keyboardRoot.position.y - 0.5) < 0.0001)
    }

    @Test func allGuidedChordNotesRemainVisible() throws {
        let keyboardRoot = Entity()
        let controller = PianoGuideOverlayController(keyboardRootEntity: keyboardRoot)
        let geometry = try makeGeometry(notes: [60, 64, 67])
        let guide = PianoHighlightGuide(
            id: 1,
            kind: .trigger,
            tick: 0,
            durationTicks: 1,
            practiceStepIndex: 0,
            activeNotes: [],
            triggeredNotes: [60, 64, 67].map { midiNote in
                PianoHighlightNote(
                    occurrenceID: "note-\(midiNote)",
                    midiNote: midiNote,
                    staff: 1,
                    voice: nil,
                    velocity: 96,
                    onTick: 0,
                    offTick: 1,
                    fingerings: midiNote == 64 ? [ScoreFingering(text: "3", provenance: .score)] : [],
                    handAssignment: ScoreHandAssignment(hand: .right, provenance: .score)
                )
            },
            releasedMIDINotes: []
        )

        controller.updateHighlights(
            highlightGuide: guide,
            keyboardGeometry: geometry,
            content: nil
        )
        #expect(guide.fingeringByMIDINote == [64: "3"])
        let positions = keyboardRoot.children.map { $0.position.x }.sorted()
        #expect(positions.count == 3)
        for (index, position) in positions.enumerated() {
            #expect(abs(position - Float(index) * 0.024) < 0.0001)
        }
    }

    private func makeGeometry(notes: [Int]) throws -> PianoKeyboardGeometry {
        let frame = try #require(KeyboardFrame(
            a0World: SIMD3<Float>(0, 0.5, 0),
            c8World: SIMD3<Float>(1, 0.5, 0),
            planeHeight: 0.5
        ))
        let keys = notes.enumerated().map { index, midiNote in
            PianoKeyGeometry(
                midiNote: midiNote,
                kind: .white,
                localCenter: SIMD3<Float>(Float(index) * 0.024, -0.015, -0.07),
                localSize: SIMD3<Float>(0.022, 0.03, 0.14),
                surfaceLocalY: 0,
                hitCenterLocal: SIMD3<Float>(Float(index) * 0.024, -0.015, -0.07),
                hitSizeLocal: SIMD3<Float>(0.022, 0.03, 0.14),
                beamFootprintCenterLocal: SIMD3<Float>(Float(index) * 0.024, 0, -0.07),
                beamFootprintSizeLocal: SIMD2<Float>(0.022, 0.14)
            )
        }
        return PianoKeyboardGeometry(frame: frame, keys: keys)
    }
}
