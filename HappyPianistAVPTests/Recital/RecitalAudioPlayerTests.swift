import AVFAudio
import Foundation
import Synchronization
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalAudioPlayerTests {
    @Test(arguments: [48_000.0, 44_100.0], [AVAudioChannelCount(1), AVAudioChannelCount(2)])
    func filePlaybackPauseSeekAndCloseUseSourceSamples(_ sampleRate: Double, channels: AVAudioChannelCount) async throws {
        let url = try makeRecitalTestAudio(sampleRate: sampleRate, channels: channels)
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: sampleRate, channels: channels,
                                                       frameCount: Int64(12 * sampleRate)))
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
        #expect(abs(sought.seconds - 8.125) <= 1.0 / sampleRate)
        #expect(!sought.playing)
        try await player.play()
        try await Task.sleep(for: .milliseconds(150))
        let afterSeek = await player.snapshot()
        #expect(afterSeek.playing)
        #expect(afterSeek.renderedSeconds > 8.125)
        #expect(afterSeek.seconds >= sought.seconds)
        // Ending the short old segment must not finish the new, longer one.
        try await player.seek(to: 11.8)
        try await player.seek(to: 4.5)
        let soughtWhilePlaying = try await snapshot(player) { $0.renderedSeconds > 4.85 }
        #expect(soughtWhilePlaying.playing && !soughtWhilePlaying.finished)
        #expect(soughtWhilePlaying.seconds >= 4.5 && soughtWhilePlaying.seconds < 8.125)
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

    @Test func idleSelectionAndSeekNeverOwnAnOutputGraph() async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        #expect(!(await player.hasOutputGraph))
        try await player.seek(to: 5.125)
        #expect(!(await player.hasOutputGraph))
        #expect(await player.snapshot().seconds == 5.125)
        await player.setVolume(0)
        try await player.play()
        #expect(await player.hasOutputGraph)
        let before = try await snapshot(player) { $0.playing && $0.seconds > 5.15 }
        await player.pause()
        let paused = await player.snapshot()
        #expect(!(await player.hasOutputGraph))
        #expect(!paused.playing && paused.seconds >= before.seconds)
        try await player.play()
        let resumed = try await snapshot(player) { $0.playing && $0.seconds > paused.seconds }
        #expect(resumed.seconds >= 5.125)
        _ = try await player.setPlaybackRange(11.5...12)
        #expect(!(await player.hasOutputGraph))
        try await player.play()
        _ = try await snapshot(player) { $0.finished }
        #expect(!(await player.hasOutputGraph))
        try await player.play()
        #expect(await player.hasOutputGraph)
        try await player.seek(to: 12)
        #expect(!(await player.hasOutputGraph))
        await player.close()
        #expect(!(await player.hasOutputGraph))
    }

    @Test(arguments: [false, true])
    func realStoppedGraphKeepsItsLastPresentation(_ stopPlayerNode: Bool) async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let engines = RecitalTestEngines()
        let player = RecitalAudioPlayer(makeEngine: { engines.make() })
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        await player.setVolume(0)
        try await player.seek(to: 5.125)
        try await player.play()
        _ = try await snapshot(player) { $0.playing && $0.seconds > 5.35 }
        let engine = try #require(engines.latest)
        try await player.seek(to: 6.125)
        #expect(engines.latest === engine)
        let before = try await snapshot(player) { $0.playing && $0.seconds > 6.35 }
        engine.stop()
        #expect(!engine.isRunning)
        let invalidTime = await player.snapshot()
        #expect(invalidTime.renderedSeconds == before.renderedSeconds)
        #expect(invalidTime.seconds == before.seconds)
        #expect(!invalidTime.finished)

        // Both are real SDK stops. The notification below is explicitly synthetic.
        // Stopping a node can deliver dataPlayedBack without reaching the source end.
        if stopPlayerNode {
            let node = try #require(engine.attachedNodes.compactMap { $0 as? AVAudioPlayerNode }.first)
            node.stop()
        }
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
        let suspended = try await snapshot(player) { !$0.playing && $0.issue != nil }
        #expect(!suspended.finished)
        #expect(suspended.renderedSeconds == before.renderedSeconds)
        #expect(suspended.seconds == before.seconds)
        #expect(!(await player.hasOutputGraph))
        try await player.play()
        let resumed = try await snapshot(player) { $0.playing && $0.seconds > suspended.seconds }
        #expect(resumed.issue == nil && !resumed.finished)
        #expect(resumed.seconds >= 6.125 && resumed.seconds < 12)
        let replacement = try #require(engines.latest)
        #expect(replacement !== engine)
        // An old graph's notification cannot interrupt the replacement graph.
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
        try await Task.sleep(for: .milliseconds(100))
        let afterOldEvent = await player.snapshot()
        #expect(afterOldEvent.playing && afterOldEvent.issue == nil && !afterOldEvent.finished)
        await player.close()
        let closedHasGraph = await player.hasOutputGraph
        #expect(!replacement.isRunning && !closedHasGraph)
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

    @Test(arguments: AudioChange.allCases)
    func audioChangeRequiresExplicitResume(_ change: AudioChange) async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        await player.setVolume(0)
        try await player.seek(to: 5.125)
        try await player.play()
        let before = try await snapshot(player) { $0.playing && $0.seconds > 5.2 }

        // These exercise the actual observer/graph ownership path, not a physical route change.
        switch change {
        case .route:
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
                userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        case .mediaReset:
            NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        }
        let suspended = try await snapshot(player) { !$0.playing && $0.issue != nil }
        #expect(!suspended.finished)
        #expect(suspended.seconds >= before.seconds)
        try await Task.sleep(for: .milliseconds(100))
        let stillSuspended = await player.snapshot()
        #expect(!stillSuspended.playing)
        #expect(stillSuspended.seconds == suspended.seconds)

        try await player.play()
        let resumed = try await snapshot(player) { $0.playing && $0.seconds > suspended.seconds }
        #expect(resumed.issue == nil)
        #expect(resumed.seconds >= 5.125 && resumed.seconds < 12)
        await player.close()
        let closed = await player.snapshot()
        #expect(!closed.playing && closed.seconds == 0 && closed.issue == nil)
    }

    @Test func ownedOutputIsReleasedAndPlayingSeekKeepsTheGraph() async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let engines = RecitalTestEngines()
        let player = RecitalAudioPlayer(makeEngine: { engines.make() })
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        await player.setVolume(0)
        try await player.play()
        _ = try await snapshot(player) { $0.playing && $0.seconds > 0 }
        let firstGraph = try #require(engines.latest)
        await player.pause()
        let paused = await player.snapshot()
        // Successful play owns activation; release reports SDK deactivation errors here.
        #expect(!paused.playing && !paused.finished && paused.issue == nil)
        #expect(!firstGraph.isRunning)
        #expect(!(await player.hasOutputGraph))
        try await player.play()
        let resumed = try await snapshot(player) { $0.playing && $0.seconds > 0.15 }
        #expect(resumed.issue == nil)
        let graph = try #require(engines.latest)
        #expect(graph !== firstGraph)
        try await player.seek(to: 4.5)
        let sought = try await snapshot(player) { $0.playing && $0.seconds > 4.65 }
        #expect(engines.latest === graph)
        #expect(sought.issue == nil && !sought.finished)
        await player.close()
        let closed = await player.snapshot()
        #expect(!closed.playing && closed.issue == nil)
        #expect(!graph.isRunning)
        #expect(!(await player.hasOutputGraph))

        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        try await player.seek(to: 11.7)
        try await player.play()
        let ended = try await snapshot(player) { $0.finished }
        #expect(ended.seconds == 12 && !ended.playing && ended.issue == nil)
        #expect(!(await player.hasOutputGraph))
        await player.close()
        #expect(await player.snapshot().issue == nil)
    }

    @Test func failedOutputStartupReleasesOutputBeforeRetry() async throws {
        let url = try makeRecitalTestAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = try Data(contentsOf: url)
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: 48_000, channels: 2, frameCount: 576_000))
        await player.setVolume(0)
        try FileManager.default.removeItem(at: url)
        var missingFileError: NSError?
        do { _ = try AVAudioFile(forReading: url) }
        catch { missingFileError = error as NSError }
        let expectedError = try #require(missingFileError, "The deleted fixture must fail to open")
        await #expect(throws: (any Error).self) {
            do { try await player.play() }
            catch {
                let actual = error as NSError
                #expect(actual.domain == expectedError.domain)
                #expect(actual.code == expectedError.code)
                throw error
            }
        }
        #expect(!(await player.hasOutputGraph))
        let failed = await player.snapshot()
        #expect(!failed.playing && failed.issue == nil)
        try bytes.write(to: url, options: .withoutOverwriting)
        try await player.play()
        let recovered = try await snapshot(player) { $0.playing && $0.seconds > 0 }
        #expect(recovered.issue == nil && !recovered.finished)
        await player.close()
        #expect(await player.snapshot().issue == nil)
    }

    @Test(arguments: [48_000.0, 44_100.0])
    func researchRangeUsesSourceSamplesAndStopsBeforeLaterMusic(_ sampleRate: Double) async throws {
        let url = try makeRecitalTestAudio(sampleRate: sampleRate, channels: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: sampleRate, channels: 1,
                                                       frameCount: Int64(12 * sampleRate)))
        await player.setVolume(0)
        let range = try await player.setPlaybackRange(2.12502...2.45)
        let initial = await player.snapshot()
        #expect(initial.seconds == range.lowerBound && !initial.playing)
        #expect(range.lowerBound >= 2.12502 && range.upperBound <= 2.45)
        for invalid in [0.0...13.0, 1.0...1.0, -1.0...1.0, 0.0...Double.infinity] {
            await #expect(throws: RecitalAudioError.self) { try await player.setPlaybackRange(invalid) }
            #expect(await player.snapshot().seconds == range.lowerBound)
        }
        try await player.seek(to: 0)
        #expect(await player.snapshot().seconds == range.lowerBound)
        try await player.play()
        let running = try await snapshot(player) { $0.playing && $0.seconds > range.lowerBound }
        #expect(running.seconds <= range.upperBound)
        await player.pause()
        let paused = await player.snapshot()
        try await Task.sleep(for: .milliseconds(40))
        #expect(await player.snapshot().seconds == paused.seconds)
        try await player.play()
        let ended = try await snapshot(player) { $0.finished }
        #expect(!ended.playing && ended.seconds == range.upperBound)
        #expect(ended.renderedSeconds == range.upperBound)
        try await player.play()
        let replay = try await snapshot(player) { $0.playing && $0.renderedSeconds > range.lowerBound }
        #expect(replay.seconds >= range.lowerBound && replay.seconds < range.upperBound)
        try await player.seek(to: 1000)
        #expect(await player.snapshot().seconds == range.upperBound)
        let replacement = try await player.setPlaybackRange(4.0...5.0)
        try await player.play()
        let next = try await snapshot(player) { $0.renderedSeconds > replacement.lowerBound + 0.15 }
        #expect(next.playing && !next.finished)
        #expect(next.seconds >= replacement.lowerBound && next.seconds < replacement.upperBound)
        let whole = try await player.setPlaybackRange(nil)
        #expect(whole == 0...12)
        #expect(await player.snapshot().seconds == 0)
        #expect(!(await player.snapshot().playing))
        try await player.seek(to: 11)
        #expect(await player.snapshot().seconds == 11)
        await player.close()
        let closed = await player.snapshot()
        #expect(closed.seconds == 0 && !closed.playing && !closed.finished)
    }

    @Test func researchRangeQuantizesBothBoundsInwardOnTheSourceClock() async throws {
        for (rate, first, last) in [(48_000.0, 65_543.0, 83_280.0), (44_100.0, 65_543.0, 65_559.0)] {
            let url = try makeRecitalTestAudio(sampleRate: rate, channels: 1)
            defer { try? FileManager.default.removeItem(at: url) }
            let player = RecitalAudioPlayer()
            try await player.load(url: url, expected: .init(sampleRate: rate, channels: 1,
                                                           frameCount: Int64(12 * rate)))
            // 48 kHz 的结尾来自实际萨蒂研究轨；另一采样率也覆盖乘法舍入。
            let authored = (first / rate).nextUp...(last / rate).nextDown
            let range = try await player.setPlaybackRange(authored)
            #expect(range == (first + 1) / rate...(last - 1) / rate)
            #expect(authored.contains(await player.snapshot().seconds))
            try await player.seek(to: 12)
            let end = await player.snapshot()
            #expect(end.finished && !end.playing && end.seconds == range.upperBound)
            #expect(authored.contains(end.seconds))
            #expect(!(await player.hasOutputGraph))

            let exact = first / rate...(first + 2) / rate
            #expect(try await player.setPlaybackRange(exact) == exact)
            let shorterThanTwoSourceSamples = exact.lowerBound.nextUp...exact.upperBound.nextDown
            await #expect(throws: RecitalAudioError.self) {
                try await player.setPlaybackRange(shorterThanTwoSourceSamples)
            }
            #expect(await player.snapshot().seconds == exact.lowerBound)
            #expect(try await player.setPlaybackRange(nil) == 0...12)
            try await player.seek(to: 12)
            #expect(await player.snapshot().seconds == 12)
            await player.close()
        }
    }

    @Test func researchRangeSurvivesMediaResetAtItsFirstSample() async throws {
        let sampleRate = 44_100.0
        let url = try makeRecitalTestAudio(sampleRate: sampleRate, channels: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: sampleRate, channels: 1,
                                                       frameCount: Int64(12 * sampleRate)))
        await player.setVolume(0)
        let range = try await player.setPlaybackRange(2.12502...3.0)
        NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        let suspended = try await snapshot(player) { $0.issue != nil }
        #expect(suspended.seconds == range.lowerBound && !suspended.playing)
        try await player.play()
        let resumed = try await snapshot(player) { $0.playing && $0.renderedSeconds > range.lowerBound }
        #expect(resumed.seconds >= range.lowerBound && resumed.renderedSeconds <= range.upperBound)
        await player.close()
    }

    enum AudioChange: CaseIterable, Sendable { case route, mediaReset }

    private func snapshot(_ player: RecitalAudioPlayer, until predicate: (RecitalAudioSnapshot) -> Bool)
        async throws -> RecitalAudioSnapshot {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        var current = await player.snapshot()
        while !predicate(current), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            current = await player.snapshot()
        }
        try #require(predicate(current), "Audio did not reach the required playback state")
        return current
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

    @Test(arguments: [(48_000.0, 48_005), (44_100.0, 48_002), (48_000.0, 5), (44_100.0, 5)])
    func seekDistinguishesTheEndFromTheLastSample(_ sampleRate: Double, frameCount: AVAudioFrameCount) async throws {
        let url = try makeRecitalTestAudio(sampleRate: sampleRate, channels: 1, frameCount: frameCount)
        defer { try? FileManager.default.removeItem(at: url) }
        let player = RecitalAudioPlayer()
        try await player.load(url: url, expected: .init(sampleRate: sampleRate, channels: 1,
                                                       frameCount: Int64(frameCount)))
        let duration = Double(frameCount) / sampleRate
        for seconds in [duration, duration.nextUp, Double.greatestFiniteMagnitude] {
            try await player.seek(to: seconds)
            let end = await player.snapshot()
            #expect(end.finished && !end.playing)
            #expect(end.seconds == duration && end.renderedSeconds == duration)
        }

        try await player.seek(to: duration.nextDown)
        let last = await player.snapshot()
        let lastSampleSeconds = Double(frameCount - 1) / sampleRate
        #expect(!last.finished && !last.playing)
        #expect(last.seconds == lastSampleSeconds && last.renderedSeconds == lastSampleSeconds)

        try await player.seek(to: 2.5 / sampleRate)
        let interior = await player.snapshot()
        #expect(!interior.finished)
        #expect(interior.renderedSeconds == 2.0 / sampleRate)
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

private final class RecitalTestEngines: Sendable {
    private let engines = Mutex<[AVAudioEngine]>([])
    func make() -> AVAudioEngine {
        let engine = AVAudioEngine()
        engines.withLock { $0.append(engine) }
        return engine
    }
    var latest: AVAudioEngine? { engines.withLock { $0.last } }
}

func makeRecitalTestAudio(sampleRate: Double = 48_000, channels: AVAudioChannelCount = 2,
                          frameCount: AVAudioFrameCount? = nil) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("recital-test-\(UUID().uuidString).caf")
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels))
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let frameCount = frameCount ?? AVAudioFrameCount(12 * sampleRate)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount))
    buffer.frameLength = frameCount
    let channelData = try #require(buffer.floatChannelData)
    for frame in 0..<Int(frameCount) {
        let seconds = Double(frame) / sampleRate
        let value = Float(sin(2 * .pi * 440 * seconds) * exp(-seconds / 4) * 0.15)
        for channel in 0..<Int(channels) { channelData[channel][frame] = value }
    }
    try file.write(from: buffer)
    return url
}
