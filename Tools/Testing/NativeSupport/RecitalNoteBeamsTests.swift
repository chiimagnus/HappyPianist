import Foundation
import ScorePreparation
import RealityKit
import simd
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

@MainActor
@Suite(.serialized)
struct RecitalNoteBeamsTests {
    @Test func realKeyboardLanesTrackAttackReleaseAndRandomAccess() async throws {
        let stage = try await RecitalStageResources.bundled()
        let keys = stage.geometry.keys
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let entities = try keys.map { key in try #require(piano.findEntity(named: key.node)) }
        let beams = RecitalNoteBeams(keys: Array(zip(entities, keys)))
        let strokes = keys.map { key in
            RecitalPianoMotion.Stroke(midi: key.midi, start: 4.95, strike: 5,
                                      leftHand: key.midi < 60, release: 6, end: 6.05)
        }
        func show(_ time: Double) -> [Entity] {
            beams.apply(strokes, at: time, until: 9)
            return beams.root.children.filter(\.isEnabled)
        }
        #expect(show(1.7).isEmpty)
        let approaching = show(4)
        try #require(approaching.count == 88)
        for (beam, key) in zip(approaching, keys) {
            let bounds = beam.visualBounds(relativeTo: beams.root)
            #expect(abs(bounds.center.x - key.x) < 0.00001)
            #expect(abs(bounds.min.y - key.top - 0.11) < 0.00001)
            #expect(abs(bounds.extents.y - 0.11) < 0.00001)
            #expect(bounds.min.z > key.back)
            #expect(bounds.extents.x <= key.width + 0.00001)
            #expect(beam.name == (key.midi < 60 ? "left" : "right"))
        }
        let key = keys[0]
        entities[0].orientation = simd_quatf(angle: key.maxAngle, axis: [1, 0, 0])
        let pressed = try #require(show(5).first)
        let contact = entities[0].convert(position: SIMD3<Float>(key.x, key.top, key.back + 0.011)
            - SIMD3<Float>(key.pivot), to: piano)
        #expect(contact.y < key.top)
        #expect(abs(pressed.visualBounds(relativeTo: beams.root).min.y - contact.y) < 0.00001)
        #expect(pressed.components[OpacityComponent.self]?.opacity == 1)
        let held = try #require(show(5.5).first)
        #expect(abs(held.visualBounds(relativeTo: beams.root).extents.y - 0.055) < 0.00001)
        #expect(show(6).isEmpty)
        #expect(show(9).isEmpty)
        #expect(show(4).first === pressed)
        #expect(show(4).count == 88)
        #expect(beams.root.children.count == 88)
    }

    @Test func repeatedNotesRespectShortPlaybackWindow() async throws {
        let stage = try await RecitalStageResources.bundled()
        let beams = RecitalNoteBeams(keys: stage.geometry.keys.map { (Entity(), $0) })
        let strokes: [RecitalPianoMotion.Stroke] = [
            .init(midi: 60, start: 0.9, strike: 1, leftHand: true, release: 1.4, end: 1.41),
            .init(midi: 60, start: 1.45, strike: 1.5, leftHand: false, release: 2, end: 2.01),
            .init(midi: 60, start: 2.1, strike: 2.2, leftHand: false, release: 3, end: 3.01)
        ]
        beams.apply(strokes, at: 1, until: 1.8)
        let first = beams.root.children.filter(\.isEnabled)
        try #require(first.count == 2)
        #expect(first[0].name == "left")
        #expect(abs(first[1].visualBounds(relativeTo: beams.root).extents.y - 0.033) < 0.00001)
        beams.apply(strokes, at: 1.5, until: 1.8)
        #expect(beams.root.children.filter(\.isEnabled).map(\.name) == ["right"])
        beams.apply(strokes, at: 1.8, until: 1.8)
        #expect(beams.root.children.allSatisfy { !$0.isEnabled })
    }

    @Test func togglePersistsWithoutRebindingAndClearsOnHandoff() async throws {
        let suite = "RecitalNoteBeamsTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appending(path: "recital-beams-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let opening = root.appending(path: "opening")
        let alternate = root.appending(path: "alternate")
        for directory in [opening, alternate] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let loader = RecitalArchiveLoader(rootURL: nil,
            preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let first = try await makeRecitalLibraryFixture(at: opening, using: loader, withPedal: true)
        let second = try await makeRecitalLibraryFixture(at: alternate, using: loader, alternate: true, withPedal: false)
        func newSession() -> RecitalSession {
            RecitalSession(loader: loader, initiallyMuted: true, defaults: defaults)
        }
        let session = newSession(), owner = UUID()
        let stage = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let program = try await loader.load(first.entry)
        try first.requireFrozenPlan(in: program)
        let time = try #require(program.performance.notes.first?.time)
        try stage.bind(program, id: UUID(), at: time)
        func beams() -> Entity? { stage.root.findEntity(named: "RecitalNoteBeams") }
        #expect(!session.noteBeamsEnabled)
        #expect(beams() == nil)
        let key = try #require(stage.root.findEntity(named: "key_60"))
        let transform = key.transform.matrix
        session.setNoteBeamsEnabled(true)
        let firstRoot = try #require(beams())
        #expect(newSession().noteBeamsEnabled)
        #expect(key.transform.matrix == transform)
        session.setNoteBeamsEnabled(false)
        #expect(firstRoot.parent == nil)
        #expect(!newSession().noteBeamsEnabled)
        session.setNoteBeamsEnabled(true)
        let old = try #require(beams())
        let replacement = try await loader.load(second.entry)
        try second.requireFrozenPlan(in: replacement)
        #expect(program.performance.notes.map(\.midi) == [60, 62])
        #expect(program.performance.pedals.map(\.value) == [1, 0])
        #expect(replacement.performance.notes.map(\.midi) == [67, 62])
        #expect(replacement.performance.pedals.isEmpty)
        try stage.bind(replacement, id: UUID(), at: 0)
        #expect(old.parent == nil)
        let lanes = try #require(beams()).children.filter(\.isEnabled).map { $0.position.x }.sorted()
        let keys = try await RecitalStageResources.bundled().geometry.keys
        try #require(lanes.count == 2)
        #expect(abs(lanes[0] - keys[62 - 21].x) < 0.00001)
        #expect(abs(lanes[1] - keys[67 - 21].x) < 0.00001)
        #expect(key === stage.root.findEntity(named: "key_60"))
        session.releaseStage(owner: owner, transferring: true)
        #expect(beams() == nil)
    }
}
