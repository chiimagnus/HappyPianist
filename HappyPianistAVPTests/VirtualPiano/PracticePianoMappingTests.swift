import Foundation
@testable import HappyPianistAVP
import Practice
import RealityKit
import simd
import Testing

func practiceGeometry() throws -> RecitalPianoGeometry {
    let url = try #require(RecitalStageResources.bundledConfigurationURL)
    let (config, _) = try RecitalStageResources.configuration(at: url, allowResearch: RecitalStageResources.allowsResearch)
    let geometryURL = try RecitalStageResources.validated(config.piano.geometry, root: url.deletingLastPathComponent(), limit: 1_048_576)
    let geometry = try JSONDecoder().decode(RecitalPianoGeometry.self, from: Data(contentsOf: geometryURL))
    try geometry.validate()
    return geometry
}

func practiceTestKeyboard(
    frame: KeyboardFrame = KeyboardFrame(worldFromKeyboard: matrix_identity_float4x4)
) throws -> PianoKeyboardGeometry {
    var keyboard = try PracticePianoMapping(geometry: practiceGeometry()).keyboard
    keyboard.frame = frame
    return keyboard
}

@Test
func practiceUsesAllAuthoredKeySurfacesInActualVolumePose() throws {
    let geometry = try practiceGeometry()
    var mapping = try PracticePianoMapping(geometry: geometry)
    let transform = Transform(scale: SIMD3(repeating: 0.83), rotation: simd_quatf(angle: -1.1, axis: [0, 1, 0]),
                              translation: [0.2, -0.3, -0.6]).matrix
    let keyboardPose = mapping.located(in: transform)
    let keyboard = try #require(keyboardPose)
    let index = PianoKeyHitTestIndex(keyboardGeometry: keyboard)
    #expect(keyboard.keys.count == 88)
    #expect(keyboard.keys.count { $0.kind == .white } == 52)
    #expect(keyboard.keys.count { $0.kind == .black } == 36)
    for source in geometry.keys {
        let key = try #require(keyboard.key(for: source.midi))
        #expect(key.kind == PianoKeyboardTopology.keyKind(for: source.midi))
        #expect(key.hitSizeLocal.x == source.width)
        let center = SIMD4<Float>(source.x, source.top, (source.front + source.back) / 2, 1)
        let local = keyboard.frame.keyboardFromWorld * (transform * center)
        let hit = SIMD3<Float>(local.x, local.y, local.z)
        #expect(simd_distance(hit, key.beamFootprintCenterLocal) < 0.00001)
        #expect(index.firstRegion(containingXZ: hit)?.midiNote == source.midi)
    }
    let a0 = try #require(keyboard.key(for: 21))
    let c8 = try #require(keyboard.key(for: 108))
    #expect(abs(c8.localCenter.x - a0.localCenter.x - 1.1985) < 0.00001)
}

@Test
func movingAndLosingTheVolumeNeverRebuildsOrInventsAKeyPose() throws {
    var mapping = try PracticePianoMapping(geometry: practiceGeometry())
    let initialPose = mapping.located(in: matrix_identity_float4x4)
    let initial = try #require(initialPose)
    var moved = matrix_identity_float4x4
    moved.columns.3.x = 0.00003
    #expect(mapping.located(in: moved)?.frame == initial.frame)
    moved.columns.3.x = 0.30
    let updatedPose = mapping.located(in: moved)
    let updated = try #require(updatedPose)
    #expect(updated.cacheID == initial.cacheID)
    #expect(updated.frame != initial.frame)
    #expect(mapping.located(in: nil) == nil)
    moved.columns.2 = .zero
    #expect(mapping.located(in: moved) == nil)
    moved.columns.3.x = .nan
    #expect(mapping.located(in: moved) == nil)
}

@MainActor
@Test
func virtualPianoSeparatesBilateralSamplesAndDropsLostContacts() throws {
    let keyboard = try practiceTestKeyboard()
    let c4 = try #require(keyboard.key(for: 60))
    let g4 = try #require(keyboard.key(for: 67))
    let detector = KeyContactDetectionService()
    var tips = FingerTipsSnapshot.empty
    func sample(_ hand: TrackedHandSide, _ key: PianoKeyGeometry, _ y: Float?, _ time: Double) -> [PianoKeyContactObservation] {
        let point = y.map { SIMD3(key.localCenter.x, $0, key.localCenter.z) }
        _ = tips.receive(HandTips(index: point), hand: hand, at: time)
        return detector.detect(fingerTips: tips, keyboardGeometry: keyboard, at: .init(seconds: time))
    }
    #expect(sample(.left, c4, 0.02, 1).isEmpty)
    #expect(sample(.right, g4, 0.02, 1.001).isEmpty)
    #expect(sample(.left, c4, 0, 1.05).startedMIDINotes == [60])
    let both = sample(.right, g4, 0, 1.051)
    #expect(both.startedMIDINotes == [67])
    #expect(both.activeMIDINotes == [60, 67])
    #expect(sample(.left, c4, nil, 1.10).activeMIDINotes == [67])
    #expect(sample(.right, g4, nil, 1.101).activeMIDINotes.isEmpty)
    #expect(sample(.left, c4, 0, 1.2).isEmpty)
    detector.reset()
    _ = sample(.left, c4, 0.02, 1.30)
    _ = sample(.right, g4, 0.02, 1.301)
    _ = sample(.left, c4, 0, 1.35)
    #expect(sample(.right, g4, 0, 1.351).activeMIDINotes == [60, 67])
    #expect(sample(.right, g4, 0, 1.45).activeMIDINotes == [60, 67])
    let expired = sample(.right, g4, 0, 1.56)
    #expect(expired.activeMIDINotes == [67])
    #expect(expired.filter { $0.phase == .ended }.count == 1)
    #expect(sample(.left, c4, 0, 1.60).startedMIDINotes.isEmpty)
    detector.reset()
    #expect(sample(.left, c4, -0.06, 2.0).isEmpty)
    #expect(sample(.left, c4, -0.09, 2.05).isEmpty)
}

@MainActor
@Test
func practiceBindsPackagedGrandWithoutARecitalSession() async throws {
    let source = try await RecitalStageResources.bundledPiano()
    let entity = try await Entity(contentsOf: source.modelURL)
    let piano = try GrandPiano(entity: entity, geometry: source.geometry)
    let held = [21, 60, 61, 108]
    let depths: [Float] = piano.keys.map { held.contains($0.1.midi) ? 1 : 0 }
    piano.applyMechanics(depths: depths, sustain: 0)
    for (key, spec) in piano.keys {
        let target: Float = held.contains(spec.midi) ? spec.maxAngle : 0
        #expect(abs(key.orientation.angle - target) < 0.0001)
    }
    let damper = try #require(source.geometry.dampers.action.first { $0.midi == 60 })
    let damperNode = try #require(entity.findEntity(named: damper.node))
    #expect(damperNode.position.y > damper.restPosition[1])
    let rest = [Float](repeating: 0, count: 88)
    piano.applyMechanics(depths: rest, sustain: 1)
    #expect(damperNode.position.y > damper.restPosition[1])
    piano.applyMechanics(depths: rest, sustain: 0)
    #expect(abs(damperNode.position.y - damper.restPosition[1]) < 0.00001)
    #expect(piano.keys.allSatisfy { abs($0.0.orientation.angle) < 0.0001 })
}

@Test
func practiceMechanicsFollowTransportRewindPauseAndManualSwitch() {
    var piano = PracticePianoSequence([
        .init(timeSeconds: 0.05, kind: .noteOn(midi: 60, velocity: 90)),
        .init(timeSeconds: 0.2, kind: .controlChange(controller: 64, value: 127)),
        .init(timeSeconds: 0.3, kind: .noteOff(midi: 60)),
        .init(timeSeconds: 0.3, kind: .noteOn(midi: 61, velocity: 80)),
        .init(timeSeconds: 0.5, kind: .noteOn(midi: 61, velocity: 0)),
    ])
    piano.advance(to: 0.05)
    #expect(piano.output.notes == [60])
    piano.advance(to: 0.3)
    piano.advance(to: 0.3)
    #expect(piano.output.notes == [61])
    #expect(piano.output.sustain)
    piano.advance(to: 0.5)
    #expect(piano.output.notes.isEmpty)
    #expect(piano.output.sustain)
    piano.advance(to: 0.1)
    #expect(piano.output.notes == [60])
    #expect(!piano.output.sustain)
    piano = .init()
    #expect(piano.output == .init())
}
