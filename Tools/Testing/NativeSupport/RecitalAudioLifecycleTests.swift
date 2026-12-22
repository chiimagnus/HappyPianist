import AVFAudio
import Foundation
import MusicCore
import ScorePerformance
import ScorePreparation
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

/// Exercises the complete audio pipeline with a small native score.
@Suite(.serialized)
struct RecitalAudioLifecycleTests {

    @Test func samplerFollowsPedalAndNoteOffOrderWithinTheSameRenderBlock() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let soundFont = try #require(PianoSamplerGraph.soundFontURL())

        func render(_ name: String, release: Double, pedalDown: Double? = nil) throws -> [Float] {
            var events: [ScorePerformanceChannelEvent] = [
                .init(timeSeconds: 0.30, kind: .noteOn(midi: 41, velocity: 96)),
                .init(timeSeconds: release, kind: .noteOff(midi: 41))
            ]
            if let pedalDown {
                events += [
                    .init(timeSeconds: pedalDown, kind: .controlChange(controller: 64, value: 127)),
                    .init(timeSeconds: 1.20, kind: .controlChange(controller: 64, value: 0))
                ]
            }
            let sequence = try RecitalMIDISequenceBuilder().buildSequence(from: events)
            let url = directory.appending(path: "\(name).caf")
            let format = try PianoOfflineRenderer.render(midiData: sequence.midiData, minimumDuration: 1.6,
                                                         soundFontURL: soundFont, outputURL: url)
            let audio = try AVAudioFile(forReading: url)
            #expect(audio.length == format.frameCount)
            #expect(audio.length >= 2 * 48_000)
            let count = AVAudioFrameCount(0.35 * format.sampleRate)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: count))
            audio.framePosition = AVAudioFramePosition(0.75 * format.sampleRate)
            try audio.read(into: buffer, frameCount: count)
            try #require(buffer.frameLength == count)
            let channels = try #require(buffer.floatChannelData)
            return (0..<Int(format.channels)).flatMap {
                Array(UnsafeBufferPointer(start: channels[$0], count: Int(count)))
            }
        }

        // Both events fit within the same 1024-frame output block. Do not
        // move either to a previous block or change the raw MIDI ordering.
        let release = 2_342.0 / 3_840.0
        let unpedaled = try render("dry", release: release)
        let physicallyHeld = try render("held", release: 1.20)
        let underPedal = try render("short-pedal", release: release, pedalDown: 0.601)
        let oneTickBefore = try render("one-tick", release: release, pedalDown: 2_341.0 / 3_840.0)
        let sameTick = try render("same-tick", release: release, pedalDown: release)
        #expect(underPedal == physicallyHeld)
        #expect(oneTickBefore == physicallyHeld)
        #expect(sameTick == unpedaled)
        #expect(physicallyHeld.reduce(0.0) { $0 + Double($1 * $1) } >
                10 * unpedaled.reduce(0.0) { $0 + Double($1 * $1) })
    }
    @Test func nativeMusicHasOneSourceAndAudibleOpeningAndEnding() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let fixture = try await makeRecitalLibraryFixture(at: directory, using: loader, withPedal: true)
        let program = try await loader.load(fixture.entry)
        try fixture.requireFrozenPlan(in: program)
        #expect(program.prepared.performancePlan.noteEvents.count == 2)
        #expect(program.performance.notes.map(\.midi) == [60, 62])
        #expect(program.performance.notes.map(\.time) == [1, 1.5])
        #expect(program.performance.measures.count == 1)
        #expect(program.performance.pedals.count == 2)
        #expect(program.duration == 4)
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
            .appendingPathComponent("native-piano-\(UUID()).caf")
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
            for rate in [RecitalPlaybackRate.half, .reduced, .normal] {
                try await player.setPlaybackRate(rate)
                try await player.seek(to: firstAttack)
                let firstPosition = await player.snapshot()
                #expect(abs(firstPosition.seconds - firstAttack) <= 1 / sampleRate)
                try await player.play()
                _ = try await playback(player) { $0.playing && $0.renderedSeconds > firstAttack + 0.05 }
                await player.pause()
            }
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
        print("R1 native audio: \(program.performance.notes.count) complete notes; \(rendered.frameCount) frames; opening peak \(openingPeak); ending peak \(endingPeak); full peak \(peak); native transport checks completed")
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
