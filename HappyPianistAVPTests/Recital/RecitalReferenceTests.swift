import AVFAudio
import MusicCore
import Foundation
import Library
import ScorePreparation
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalReferenceTests {
    @Test func bundledReferenceResolvesSameScoreAndNativeAudio() async throws {
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let resources = try #require(Bundle.main.resourceURL)
        let library = BundledSongLibraryProvider(seedRootURLs: [
            root.appending(path: "SeedScores"), resources.appending(path: "SeedScores")
        ])
        let first = try #require(library.bundledEntries().first)
        #expect(first.displayName == "Gymnopédie n° 1")
        let score = try #require(library.musicXMLURL(fileName: first.musicXMLFileName))
        #expect(first.audioFileName == nil)
        let loader = RecitalArchiveLoader(rootURL: root, preparation: ScorePreparationService())
        let matches = try await loader.catalog(matching: score)
        #expect(matches.count == 1)
        let entry = try #require(matches.first)
        let program = try await loader.load(entry)
        #expect(!FileManager.default.fileExists(atPath: score.deletingPathExtension().appendingPathExtension("wav").path))
        let soundFont = try #require(PianoSamplerGraph.soundFontURL())
        let waveform = FileManager.default.temporaryDirectory.appendingPathComponent("r1-reference-\(UUID()).caf")
        defer { try? FileManager.default.removeItem(at: waveform) }
        let rendered = try PianoOfflineRenderer.render(midiData: program.audioSequence.midiData,
            minimumDuration: program.duration, soundFontURL: soundFont, outputURL: waveform)
        #expect(program.entry.composer == "Erik Satie")
        #expect(program.performance.notes.count == 455)
        #expect(program.performance.pedals.count == 157)
        #expect(program.performance.measures.count == 78)
        #expect(program.duration == program.performance.duration)
        #expect(rendered.duration > program.duration)
        #expect(program.spatial == nil)
        let audio = try AVAudioFile(forReading: waveform)
        #expect(audio.length == rendered.frameCount)
        #expect(audio.processingFormat.sampleRate == 48_000)
        #expect(audio.processingFormat.channelCount == 2)
        // The generated audio must contain a real attack after the one-second lead-in.
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 96_000))
        try audio.read(into: buffer, frameCount: 96_000)
        let samples = try #require(buffer.floatChannelData)
        let prefix = (0..<47_900).map { abs(samples[0][$0]) }.max() ?? 0
        let attack = (48_000..<96_000).map { abs(samples[0][$0]) }.max() ?? 0
        #expect(prefix < 0.00001)
        #expect(attack > 0.035, "The opening piano phrase must not be globally attenuated")
        var peak: Float = attack
        while audio.framePosition < audio.length {
            try audio.read(into: buffer)
            for channel in 0..<Int(audio.processingFormat.channelCount) {
                for frame in 0..<Int(buffer.frameLength) {
                    peak = max(peak, abs(samples[channel][frame]))
                }
            }
        }
        #expect(peak < 0.95, "Full recital must retain output headroom")
        #expect(program.activeKeys(at: 0).isEmpty)
        for note in program.performance.notes {
            #expect(program.activeKeys(at: note.time).contains(note.midi))
        }
        #expect(program.activeKeys(at: program.duration).isEmpty)
        #expect(program.notationOverlay(at: 0).activeEventIDs.isEmpty)
        let firstNote = try #require(program.performance.notes.first)
        #expect(!program.notationOverlay(at: firstNote.time).activeEventIDs.isEmpty)
    }

    @MainActor @Test func actualPianoSupportsEveryHintAndRestoresMaterials() async throws {
        let stage = try await RecitalStageResources.bundled()
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let root = Entity()
        root.addChild(piano)
        func models(in entity: Entity) -> [Entity] {
            (entity.components[ModelComponent.self] != nil ? [entity] : []) + entity.children.flatMap { models(in: $0) }
        }
        let keys = try (21...108).map { try #require(piano.findEntity(named: "key_\($0)")) }
        let recitals = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let geometry = try JSONDecoder().decode(PianoGeometry.self, from: Data(contentsOf:
            recitals.appending(path: "SeedScores/R1Reference/piano-geometry.json")))
        try geometry.validate()
        let nodes = geometry.keys.map { ($0.node, $0.pivot) }
            + [(geometry.sustain.node, geometry.sustain.pivot)]
            + geometry.dampers.action.map { ($0.node, $0.restPosition) }
        for (name, point) in nodes {
            let entity = try #require(piano.findEntity(named: name))
            #expect(!models(in: entity).isEmpty)
            #expect(simd_distance(entity.position(relativeTo: piano), SIMD3<Float>(point)) < 0.000001)
        }
        let transforms = keys.map(\.transform)
        let originalTypes = keys.map { key in models(in: key).flatMap {
            $0.components[ModelComponent.self]?.materials.map { String(reflecting: type(of: $0)) } ?? []
        }}
        let presentation = try RecitalKeyHighlights(root: root)
        #expect(piano.findEntity(named: "reference_score_paper") == nil)
        #expect(piano.findEntity(named: RecitalScorePaper.entityName) == nil)
        for active in [Set(21...108), Set([21, 60, 108]), Set<Int>()] {
            presentation.apply(activeKeys: active)
            #expect(presentation.activeKeys == active)
            for (index, key) in keys.enumerated() {
                let materials = models(in: key).flatMap { $0.components[ModelComponent.self]?.materials ?? [] }
                if active.contains(index + 21) {
                    #expect(!materials.isEmpty)
                    #expect(materials.allSatisfy { $0 is UnlitMaterial })
                } else {
                    #expect(materials.map { String(reflecting: type(of: $0)) } == originalTypes[index])
                }
                #expect(key.transform.matrix == transforms[index].matrix)
            }
        }
        for (low, high): (RecitalKeyCue, RecitalKeyCue) in [(.left, .right), (.right, .left)] {
            presentation.apply(cues: [21: low, 108: high])
            #expect(presentation.activeKeys == [21, 108])
            for (key, cue) in [(keys[0], low), (keys[87], high)] {
                let materials = models(in: key).flatMap { $0.components[ModelComponent.self]?.materials ?? [] }
                #expect(!materials.isEmpty)
                #expect(materials.allSatisfy { ($0 as? UnlitMaterial)?.color.tint == cue.material.color.tint })
            }
        }
        presentation.apply(activeKeys: [])
        #expect(presentation.activeKeys.isEmpty)
    }
}
