import AVFAudio
import Diagnostics
import Foundation
import Library
import MusicCore
import Practice
import Testing
@testable import HappyPianistAVP

/// Runs against the resources actually installed in the native visionOS test host.
@Suite(.serialized)
struct RecitalCorpusTests {
    struct Piece: Sendable {
        let id: String
        let notes: Int
        let measures: Int
        let pedals: Int
        let duration: Double
    }

    static var pieces: [Piece] {
        var values = [
            Piece(id: "local-9afe4269324911fb", notes: 455, measures: 78, pedals: 157, duration: 199.61665689362002),
            Piece(id: "local-69da25df5759cfd1", notes: 549, measures: 35, pedals: 0, duration: 131.13590909090908),
            Piece(id: "local-415c7e0d025d0c8f", notes: 480, measures: 55, pedals: 0, duration: 61.50928571428572),
            Piece(id: "local-b832a20d007c94a8", notes: 176, measures: 32, pedals: 0, duration: 54.545)
        ]
        #if DEBUG
        values.append(Piece(id: "local-387a7a9f2b5d1b05", notes: 291, measures: 28, pedals: 0, duration: 69.2))
        #endif
        return values
    }

    @Test(arguments: pieces)
    func completeNativeMusicHasOneLibrarySourceAndAudibleOpeningAndEnding(expected: Piece) async throws {
        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let resources = try #require(Bundle.main.resourceURL)
        let loader = RecitalArchiveLoader(rootURL: root,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()))
        let catalog = try await loader.catalog()
        #expect(Set(catalog.map(\.id)) == Set(Self.pieces.map(\.id)))
        let entry = try #require(catalog.first { $0.id == expected.id })
        let library = BundledSongLibraryProvider(seedRootURLs: [
            root.appending(path: "SeedScores"), resources.appending(path: "SeedScores")
        ])
        var sourceMatches = 0
        for item in library.bundledEntries() {
            let source = try #require(library.musicXMLURL(fileName: item.musicXMLFileName))
            if try await loader.catalog(matching: source).contains(where: { $0.id == expected.id }) {
                sourceMatches += 1
                #expect(item.audioFileName == nil)
            }
        }
        #expect(sourceMatches == 1, "Each complete archive must resolve from exactly one library source")
        let program = try await loader.load(entry)
        #expect(program.prepared.performancePlan.noteEvents.count == expected.notes)
        #expect(program.performance.notes.count == expected.notes)
        #expect(program.performance.measures.count == expected.measures)
        #expect(program.performance.pedals.count == expected.pedals)
        #expect(abs(program.duration - expected.duration) < 0.000001)
        #expect(program.activeKeys(at: 0).isEmpty)
        #expect(program.notationOverlay(at: 0).activeEventIDs.isEmpty)
        for note in program.performance.notes {
            let time = note.time + min(0.0001, (note.release - note.time) / 2)
            #expect(program.activeKeys(at: time).contains(note.midi))
            let notation = Set(program.notationOverlay(at: time).activeEventIDs.map(\.description))
            #expect(Set(note.attackEventIDs).isSubset(of: notation))
        }
        #expect(program.activeKeys(at: program.duration).isEmpty)
        #expect(program.notationOverlay(at: program.duration).activeEventIDs.isEmpty)
        #expect(program.performance.measures.allSatisfy { $0.end <= program.duration })

        let soundFont = try #require(PianoSamplerGraph.soundFontURL())
        let waveform = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1-corpus-\(expected.id)-\(UUID()).caf")
        defer { try? FileManager.default.removeItem(at: waveform) }
        let rendered = try PianoOfflineRenderer.render(midiData: program.audioSequence.midiData,
            minimumDuration: program.duration, soundFontURL: soundFont, outputURL: waveform)
        let audio = try AVAudioFile(forReading: waveform)
        #expect(audio.length == rendered.frameCount)
        #expect(rendered.duration >= program.duration)
        #expect(audio.processingFormat.sampleRate == 48_000)
        #expect(audio.processingFormat.channelCount == 2)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 48_000))
        let firstAttack = try #require(program.performance.notes.map(\.time).min())
        let finalAttack = try #require(program.performance.notes.map(\.time).max())
        let sampleRate = audio.processingFormat.sampleRate
        var peak: Float = 0
        var openingPeak: Float = 0
        var endingPeak: Float = 0
        var allFinite = true
        while audio.framePosition < audio.length {
            let start = audio.framePosition
            try audio.read(into: buffer)
            let samples = try #require(buffer.floatChannelData)
            for frame in 0..<Int(buffer.frameLength) {
                let time = Double(start + Int64(frame)) / sampleRate
                for channel in 0..<Int(audio.processingFormat.channelCount) {
                    let sample = abs(samples[channel][frame])
                    allFinite = allFinite && sample.isFinite
                    peak = max(peak, sample)
                    if (firstAttack..<(firstAttack + 0.5)).contains(time) { openingPeak = max(openingPeak, sample) }
                    if (finalAttack..<(finalAttack + 0.5)).contains(time) { endingPeak = max(endingPeak, sample) }
                }
            }
        }
        #expect(allFinite)
        #expect(peak < 1)
        #expect(openingPeak > 0.001)
        #expect(endingPeak > 0.001)
        // Reuse this complete render for native transport checks; do not render a second time.
        let player = RecitalAudioPlayer()
        do {
            try await player.load(url: waveform, expected: rendered)
            await player.setVolume(0)
            try await player.play()
            _ = try await playback(player) { $0.playing && $0.renderedSeconds > 0.05 }
            await player.pause()
            let paused = await player.snapshot()
            try await Task.sleep(for: .milliseconds(100))
            let stillPaused = await player.snapshot()
            #expect(!stillPaused.playing)
            #expect(stillPaused.seconds == paused.seconds)
            #expect(stillPaused.renderedSeconds == paused.renderedSeconds)
            try await player.seek(to: firstAttack)
            let firstPosition = await player.snapshot()
            #expect(abs(firstPosition.seconds - firstAttack) <= 1 / sampleRate)
            try await player.play()
            _ = try await playback(player) { $0.playing && $0.renderedSeconds > firstAttack + 0.05 }
            await player.pause()
            let tailStart = rendered.duration - 0.2
            try await player.seek(to: tailStart)
            let tail = await player.snapshot()
            #expect(!tail.playing && !tail.finished)
            #expect(abs(tail.seconds - tailStart) <= 1 / sampleRate)
            try await player.play()
            let ended = try await playback(player) { $0.finished }
            #expect(!ended.playing)
            #expect(abs(ended.seconds - rendered.duration) <= 1 / sampleRate)
            try await player.play()
            let replay = try await playback(player) { $0.playing && $0.renderedSeconds > 0.05 }
            #expect(!replay.finished && replay.seconds < 1)
            await player.close()
            let closed = await player.snapshot()
            #expect(!closed.playing && !closed.finished && closed.seconds == 0 && closed.issue == nil)
            await #expect(throws: RecitalAudioError.self) { try await player.play() }
        } catch {
            await player.close()
            throw error
        }
        print("R1 corpus \(expected.id): \(expected.notes) complete notes; \(rendered.frameCount) frames; opening peak \(openingPeak); ending peak \(endingPeak); full peak \(peak); native transport checks completed")
    }

    private func playback(_ player: RecitalAudioPlayer, until predicate: (RecitalAudioSnapshot) -> Bool)
        async throws -> RecitalAudioSnapshot {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        var current = await player.snapshot()
        while !predicate(current), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            current = await player.snapshot()
        }
        try #require(predicate(current), "Complete corpus audio did not reach the expected playback state")
        return current
    }
}
