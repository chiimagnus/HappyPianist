import AVFAudio
import Foundation
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalAudioPlayerTests {
    @Test func filePlaybackPauseSeekRateAndCloseUseSourceSamples() async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        await player.setVolume(0)
        try await player.play()
        try await Task.sleep(for: .milliseconds(250))
        let playing = await player.snapshot()
        #expect(playing.playing)
        #expect(playing.renderedSeconds > 0)
        #expect(playing.renderedSeconds < 1)
        await player.pause()
        let paused = await player.snapshot()
        #expect(paused.renderedSeconds >= playing.renderedSeconds)
        #expect(paused.seconds >= playing.seconds)
        try await Task.sleep(for: .milliseconds(150))
        let stillPaused = await player.snapshot()
        #expect(!stillPaused.playing)
        #expect(stillPaused.renderedSeconds == paused.renderedSeconds)
        #expect(stillPaused.seconds == paused.seconds)
        try await player.play()
        try await Task.sleep(for: .milliseconds(150))
        let resumed = await player.snapshot()
        #expect(resumed.renderedSeconds > paused.renderedSeconds)
        await player.pause()
        try await player.seek(to: 8.125)
        let sought = await player.snapshot()
        #expect(abs(sought.seconds - 8.125) <= 1.0 / 48_000)
        #expect(!sought.playing)
        try await player.setRate(0.5)
        try await player.play()
        try await Task.sleep(for: .milliseconds(300))
        let slow = await player.snapshot()
        #expect(slow.rate == 0.5)
        #expect(slow.renderedSeconds > 8.125)
        #expect(slow.renderedSeconds < 8.5)
        try await player.setRate(1.25)
        let changedRate = await player.snapshot()
        #expect(changedRate.seconds >= slow.seconds)
        try await Task.sleep(for: .milliseconds(200))
        let fast = await player.snapshot()
        #expect(fast.rate == 1.25)
        #expect(fast.renderedSeconds > slow.renderedSeconds)
        try await player.seek(to: 1000)
        let end = await player.snapshot()
        #expect(end.finished)
        #expect(!end.playing)
        #expect(end.seconds == 12)
        try await player.play()
        try await Task.sleep(for: .milliseconds(100))
        let replay = await player.snapshot()
        #expect(replay.playing)
        #expect(replay.renderedSeconds < 1)
        await player.close()
        let closed = await player.snapshot()
        #expect(!closed.playing)
        #expect(closed.seconds == 0)
    }

    @Test func tailCanPauseSeekAndFinishNaturallyBeforeReplay() async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        await player.setVolume(0)
        try await player.seek(to: 11.5)
        try await player.play()
        try await Task.sleep(for: .milliseconds(120))
        await player.pause()
        let pausedTail = await player.snapshot()
        #expect(pausedTail.seconds >= 11.5)
        #expect(!pausedTail.finished)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await player.snapshot().seconds == pausedTail.seconds)
        try await player.play()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        while !(await player.snapshot().finished), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        let ended = await player.snapshot()
        #expect(ended.finished)
        #expect(!ended.playing)
        #expect(ended.seconds == 12)
        try await player.play()
        try await Task.sleep(for: .milliseconds(100))
        let replayed = await player.snapshot()
        #expect(replayed.playing)
        #expect(replayed.seconds < 1)
        await player.close()
    }

    @Test func mismatchedAudioMetadataCannotPlay() async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        await #expect(throws: RecitalAudioError.self) {
            try await player.load(url: url, expected: .init(sampleRate: 44_100, channels: 2, frameCount: 576_000))
        }
        await #expect(throws: RecitalAudioError.self) { try await player.play() }
        await player.close()
    }

    @Test(arguments: [-1.0, Double.nan, Double.infinity])
    func invalidSeekDoesNotMoveThePlayer(_ seconds: Double) async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        try await player.seek(to: 4)
        await #expect(throws: RecitalAudioError.self) { try await player.seek(to: seconds) }
        let state = await player.snapshot()
        #expect(state.seconds == 4)
        await player.close()
    }
}

func makeRecitalTestAudio() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("recital-test-\(UUID().uuidString).caf")
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 576_000))
    buffer.frameLength = 576_000
    let channels = try #require(buffer.floatChannelData)
    for frame in 0..<576_000 {
        let seconds = Double(frame) / 48_000
        let value = Float(sin(2 * .pi * 440 * seconds) * exp(-seconds / 4) * 0.15)
        channels[0][frame] = value
        channels[1][frame] = value
    }
    try file.write(from: buffer)
    return url
}
