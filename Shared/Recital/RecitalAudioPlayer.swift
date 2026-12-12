import AVFAudio
import Dispatch
import Foundation

struct RecitalAudioSnapshot: Sendable {
    let seconds: Double
    let renderedSeconds: Double
    let playing: Bool
    let finished: Bool
    let issue: String?
}

enum RecitalAudioError: LocalizedError {
    case invalidFormat
    case notLoaded
    case invalidPosition

    var errorDescription: String? {
        switch self {
        case .invalidFormat: "演奏音频的格式或长度与渲染结果不一致。"
        case .notLoaded: "尚未加载演奏音频。"
        case .invalidPosition: "播放位置无效。"
        }
    }
}

/// Synchronous AVAudio file, graph and RPC work must not occupy the cooperative
/// executor or inherit the priority of a UI/frame request.
private final class RecitalAudioExecutor: SerialExecutor {
    private let queue = DispatchQueue(label: "HappyPianist.RecitalAudio", qos: .default)

    func enqueue(_ job: consuming ExecutorJob) {
        let work = UnownedJob(job)
        queue.async(execute: DispatchWorkItem(qos: .default, flags: .detached) { [self] in
            work.runSynchronously(on: asUnownedSerialExecutor())
        })
    }
}

/// Owns one file and the output graph only while playing. The source-sample
/// timeline is the only performance clock at the rendered audio's speed.
actor RecitalAudioPlayer {
    nonisolated private let execution = RecitalAudioExecutor()
    nonisolated var unownedExecutor: UnownedSerialExecutor {
        execution.asUnownedSerialExecutor()
    }
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var file: AVAudioFile?
    private var fileURL: URL?
    private var ownedRenderURL: URL?
    private var format: PianoAudioFormat?
    private var playbackFrames: ClosedRange<Int64> = 0...0
    private var segmentStart: Int64 = 0
    private var pausedFrame: Int64 = 0
    private var pausedPresentationSeconds = 0.0
    private var isPlaying = false
    private var isFinished = false
    private var volume: Float = 1
    private var generation = 0
    private var issue: String?
    private var lifecycleTasks: [Task<Void, Never>] = []

    var hasOutputGraph: Bool { engine != nil }

    isolated deinit {
        lifecycleTasks.forEach { $0.cancel() }
        player?.stop()
        engine?.stop()
        if let ownedRenderURL { try? FileManager.default.removeItem(at: ownedRenderURL) }
    }

    func prepare(midiData: Data, minimumDuration: Double) throws -> PianoAudioFormat {
        close()
        guard let soundFontURL = PianoSamplerGraph.soundFontURL() else {
            throw PianoOfflineRenderError.missingSoundFont
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("recital-render-\(UUID().uuidString).caf")
        let pendingURL = url.deletingPathExtension().appendingPathExtension("pending.caf")
        defer { try? FileManager.default.removeItem(at: pendingURL) }
        do {
            let format = try PianoOfflineRenderer.render(midiData: midiData, minimumDuration: minimumDuration,
                                                        soundFontURL: soundFontURL, outputURL: pendingURL)
            try Task.checkCancellation()
            try FileManager.default.moveItem(at: pendingURL, to: url)
            try load(url: url, expected: format)
            ownedRenderURL = url
            return format
        } catch {
            close()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    func load(url: URL, expected: PianoAudioFormat) throws {
        close()
        guard expected.sampleRate.isFinite, expected.sampleRate > 0,
              (1...2).contains(expected.channels), expected.frameCount > 0,
              expected.frameCount <= Int64(UInt32.max) else { throw RecitalAudioError.invalidFormat }
        let opened = try AVAudioFile(forReading: url)
        guard opened.length == expected.frameCount,
              opened.processingFormat.channelCount == expected.channels,
              opened.processingFormat.sampleRate == expected.sampleRate else {
            throw RecitalAudioError.invalidFormat
        }
        fileURL = url
        file = opened
        format = expected
        playbackFrames = 0...expected.frameCount
        schedule(from: 0)
        observeLifecycle()
    }

    /// Schedule only the authored source-sample interval. The audio callback ends
    /// the clip; UI polling never decides how much of the score is audible.
    func setPlaybackRange(_ range: ClosedRange<Double>?) throws -> ClosedRange<Double> {
        guard let format else { throw RecitalAudioError.notLoaded }
        let duration = Double(format.frameCount) / format.sampleRate
        guard let range else {
            playbackFrames = 0...format.frameCount
            releaseOutputGraph()
            schedule(from: 0)
            return 0...duration
        }
        guard range.lowerBound.isFinite, range.upperBound.isFinite,
              range.lowerBound >= 0, range.lowerBound < range.upperBound,
              range.upperBound <= duration else { throw RecitalAudioError.invalidPosition }
        let start = Int64((range.lowerBound * format.sampleRate).rounded(.up))
        let end = min(format.frameCount, Int64((range.upperBound * format.sampleRate).rounded(.down)))
        guard start < end else { throw RecitalAudioError.invalidPosition }
        playbackFrames = start...end
        releaseOutputGraph()
        schedule(from: start)
        return Double(start) / format.sampleRate...Double(end) / format.sampleRate
    }

    func play() throws {
        guard let format, let fileURL else { throw RecitalAudioError.notLoaded }
        guard !isPlaying else { return }
        let frame: Int64
        if isFinished || pausedFrame >= playbackFrames.upperBound {
            frame = playbackFrames.lowerBound
        } else if pausedPresentationSeconds == Double(pausedFrame) / format.sampleRate {
            frame = pausedFrame
        } else {
            // A stopped graph has no buffered tail. Resume from the last heard
            // source sample, not the render cursor ahead of the loudspeaker.
            frame = max(playbackFrames.lowerBound,
                        Int64((pausedPresentationSeconds * format.sampleRate).rounded(.down)))
        }
        do {
            if engine == nil {
                #if os(visionOS)
                let session = AVAudioSession.sharedInstance()
                if session.category != .playback || session.mode != .default
                    || session.categoryOptions != [.mixWithOthers] {
                    try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                }
                try session.setActive(true)
                #endif
                file = try AVAudioFile(forReading: fileURL)
                try makeGraph()
                schedule(from: frame)
            }
            guard let engine, let player else { throw RecitalAudioError.notLoaded }
            if !engine.isRunning { try engine.start() }
            player.play()
            isPlaying = true
            isFinished = false
            issue = nil
        } catch {
            releaseOutputGraph()
            throw error
        }
    }

    func pause() {
        guard isPlaying, let player else { return }
        pausedFrame = renderedFrame()
        pausedPresentationSeconds = presentationSeconds(for: pausedFrame,
            outputLatency: max(0, player.outputPresentationLatency))
        releaseOutputGraph()
    }

    func seek(to seconds: Double) throws {
        guard let format else { throw RecitalAudioError.notLoaded }
        guard seconds.isFinite, seconds >= 0 else { throw RecitalAudioError.invalidPosition }
        let wasPlaying = isPlaying
        let duration = Double(playbackFrames.upperBound) / format.sampleRate
        // The seconds-to-frames round trip can round to either side of the last sample.
        let frame = seconds >= duration ? playbackFrames.upperBound
            : max(playbackFrames.lowerBound,
                  min(playbackFrames.upperBound - 1, Int64((seconds * format.sampleRate).rounded(.down))))
        if wasPlaying, frame < playbackFrames.upperBound {
            schedule(from: frame)
            try play()
        } else {
            releaseOutputGraph()
            schedule(from: frame)
        }
    }

    func setVolume(_ value: Float) {
        guard value.isFinite else { return }
        volume = min(1, max(0, value))
        engine?.mainMixerNode.outputVolume = volume
    }

    func snapshot() -> RecitalAudioSnapshot {
        let sampleRate = format?.sampleRate ?? 1
        let rendered = isPlaying ? renderedFrame() : pausedFrame
        let latency = isPlaying ? max(0, player?.outputPresentationLatency ?? 0) : 0
        let renderedSeconds = Double(rendered) / sampleRate
        let heardSeconds = isPlaying
            ? presentationSeconds(for: rendered, outputLatency: latency)
            : pausedPresentationSeconds
        return RecitalAudioSnapshot(seconds: isFinished ? Double(playbackFrames.upperBound) / sampleRate : heardSeconds,
                                    renderedSeconds: renderedSeconds,
                                    playing: isPlaying, finished: isFinished, issue: issue)
    }

    func close() {
        lifecycleTasks.forEach { $0.cancel() }
        lifecycleTasks.removeAll()
        releaseOutputGraph()
        file = nil
        fileURL = nil
        if let ownedRenderURL { try? FileManager.default.removeItem(at: ownedRenderURL) }
        ownedRenderURL = nil
        format = nil
        playbackFrames = 0...0
        segmentStart = 0
        pausedFrame = 0
        pausedPresentationSeconds = 0
        isPlaying = false
        isFinished = false
        issue = nil
    }

    private func releaseOutputGraph() {
        generation &+= 1
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        isPlaying = false
    }

    private func makeGraph() throws {
        guard let file else { throw RecitalAudioError.notLoaded }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        // The mixer converts to the route format; the player stays on source samples.
        engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
        engine.mainMixerNode.outputVolume = volume
        engine.prepare()
        self.engine = engine
        self.player = player
    }

    private func schedule(from frame: Int64) {
        generation &+= 1
        let currentGeneration = generation
        player?.stop()
        segmentStart = frame
        pausedFrame = frame
        pausedPresentationSeconds = Double(frame) / (format?.sampleRate ?? 1)
        isPlaying = false
        isFinished = frame == playbackFrames.upperBound
        guard let player, let file, format != nil, frame < playbackFrames.upperBound else { return }
        player.scheduleSegment(file, startingFrame: frame,
                               frameCount: AVAudioFrameCount(playbackFrames.upperBound - frame), at: nil,
                               completionCallbackType: .dataPlayedBack) { [weak self] _ in
            // AVAudioPlayerNode forbids stop() inside its render completion callback.
            Task { await self?.didFinish(generation: currentGeneration) }
        }
    }

    private func presentationSeconds(for renderedFrame: Int64, outputLatency: Double) -> Double {
        guard let format else { return 0 }
        return max(Double(segmentStart), Double(renderedFrame) - outputLatency * format.sampleRate)
            / format.sampleRate
    }

    private func renderedFrame() -> Int64 {
        guard let player, let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.isSampleTimeValid, format != nil else { return pausedFrame }
        return min(playbackFrames.upperBound, max(segmentStart, segmentStart + playerTime.sampleTime))
    }

    private func didFinish(generation: Int) {
        guard generation == self.generation, let format else { return }
        pausedFrame = playbackFrames.upperBound
        pausedPresentationSeconds = Double(playbackFrames.upperBound) / format.sampleRate
        releaseOutputGraph()
        isFinished = true
    }

    private func suspendForAudioChange(message: String) {
        guard fileURL != nil else { return }
        pause()
        issue = message
    }

    private func observeLifecycle() {
        #if os(visionOS)
        lifecycleTasks = [
            Task { [weak self] in
                for await notification in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                    guard !Task.isCancelled else { return }
                    let began = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if began == AVAudioSession.InterruptionType.began.rawValue {
                        await self?.suspendForAudioChange(message: "声音已中断，请在准备好后继续播放。")
                    }
                }
            },
            Task { [weak self] in
                for await notification in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification) {
                    guard !Task.isCancelled else { return }
                    let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                    guard let rawReason, let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
                          reason == .oldDeviceUnavailable || reason == .newDeviceAvailable
                            || reason == .noSuitableRouteForCategory || reason == .routeConfigurationChange else { continue }
                    await self?.suspendForAudioChange(message: "声音输出设备已改变，请继续播放。")
                }
            },
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification) {
                    guard !Task.isCancelled else { return }
                    await self?.suspendForAudioChange(message: "声音服务已重新启动，请继续播放。")
                }
            },
        ]
        #endif
    }
}
