import AVFAudio
import Foundation

struct RecitalAudioSnapshot: Sendable {
    let seconds: Double
    let renderedSeconds: Double
    let outputLatency: Double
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
        case .invalidFormat: "演奏音频的格式或长度与清单不一致。"
        case .notLoaded: "尚未加载演奏音频。"
        case .invalidPosition: "播放位置无效。"
        }
    }
}

/// Owns one file and one native graph. The player's source-sample timeline is
/// the only performance clock at the source recording's speed.
actor RecitalAudioPlayer {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var file: AVAudioFile?
    private var fileURL: URL?
    private var ownedRenderURL: URL?
    private var format: PianoAudioFormat?
    private var segmentStart: Int64 = 0
    private var pausedFrame: Int64 = 0
    private var pausedPresentationSeconds = 0.0
    private var isPlaying = false
    private var isFinished = false
    private var volume: Float = 1
    private var generation = 0
    private var issue: String?
    private var lifecycleTasks: [Task<Void, Never>] = []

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
        try makeGraph()
        schedule(from: 0)
        observeLifecycle()
    }

    func play() throws {
        guard let format else { throw RecitalAudioError.notLoaded }
        if engine == nil {
            guard let fileURL else { throw RecitalAudioError.notLoaded }
            file = try AVAudioFile(forReading: fileURL)
            try makeGraph()
            schedule(from: pausedFrame)
        }
        guard let engine, let player else { throw RecitalAudioError.notLoaded }
        if pausedFrame >= format.frameCount || isFinished { schedule(from: 0) }
        #if os(visionOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        #endif
        if !engine.isRunning { try engine.start() }
        player.play()
        isPlaying = true
        isFinished = false
        issue = nil
    }

    func pause() {
        guard let player else { return }
        guard isPlaying else { return }
        // playerTime(forNodeTime:) may become nil as soon as pause() returns.
        // Capture both render and presentation positions while the node is running.
        pausedFrame = renderedFrame()
        pausedPresentationSeconds = presentationSeconds(for: pausedFrame,
            outputLatency: max(0, player.outputPresentationLatency))
        player.pause()
        engine?.pause()
        isPlaying = false
    }

    func seek(to seconds: Double) throws {
        guard let format else { throw RecitalAudioError.notLoaded }
        guard seconds.isFinite, seconds >= 0 else { throw RecitalAudioError.invalidPosition }
        let wasPlaying = isPlaying
        let duration = Double(format.frameCount) / format.sampleRate
        // The seconds-to-frames round trip can round to either side of the last sample.
        let frame = seconds >= duration ? format.frameCount
            : min(format.frameCount - 1, Int64((seconds * format.sampleRate).rounded(.down)))
        if engine == nil {
            guard let fileURL else { throw RecitalAudioError.notLoaded }
            file = try AVAudioFile(forReading: fileURL)
            try makeGraph()
        }
        schedule(from: frame)
        if wasPlaying, frame < format.frameCount { try play() }
        else { engine?.pause() }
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
        return RecitalAudioSnapshot(seconds: isFinished ? Double(format?.frameCount ?? 0) / sampleRate : heardSeconds,
                                    renderedSeconds: renderedSeconds, outputLatency: latency,
                                    playing: isPlaying, finished: isFinished, issue: issue)
    }

    func close() {
        generation &+= 1
        lifecycleTasks.forEach { $0.cancel() }
        lifecycleTasks.removeAll()
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        file = nil
        fileURL = nil
        if let ownedRenderURL { try? FileManager.default.removeItem(at: ownedRenderURL) }
        ownedRenderURL = nil
        format = nil
        segmentStart = 0
        pausedFrame = 0
        pausedPresentationSeconds = 0
        isPlaying = false
        isFinished = false
        issue = nil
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
        isFinished = frame == format?.frameCount
        guard let player, let file, let format, frame < format.frameCount else { return }
        player.scheduleSegment(file, startingFrame: frame,
                               frameCount: AVAudioFrameCount(format.frameCount - frame), at: nil,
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
              playerTime.isSampleTimeValid, let format else { return pausedFrame }
        return min(format.frameCount, max(segmentStart, segmentStart + playerTime.sampleTime))
    }

    private func didFinish(generation: Int) {
        guard generation == self.generation, let format else { return }
        pausedFrame = format.frameCount
        pausedPresentationSeconds = Double(format.frameCount) / format.sampleRate
        isPlaying = false
        isFinished = true
        engine?.pause()
    }

    private func suspendForAudioChange(rebuild: Bool, message: String) {
        guard fileURL != nil else { return }
        pause()
        issue = message
        if rebuild {
            if let format {
                // A new graph discards buffered output; restart from the last
                // presentation position rather than skipping the buffered tail.
                pausedFrame = Int64((pausedPresentationSeconds * format.sampleRate).rounded(.down))
            }
            generation &+= 1
            player?.stop()
            engine?.stop()
            player = nil
            engine = nil
        }
    }

    private func observeLifecycle() {
        #if os(visionOS)
        lifecycleTasks = [
            Task { [weak self] in
                for await notification in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                    guard !Task.isCancelled else { return }
                    let began = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if began == AVAudioSession.InterruptionType.began.rawValue {
                        await self?.suspendForAudioChange(rebuild: false, message: "声音已中断，请在准备好后继续播放。")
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
                    await self?.suspendForAudioChange(rebuild: true, message: "声音输出设备已改变，请继续播放。")
                }
            },
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification) {
                    guard !Task.isCancelled else { return }
                    await self?.suspendForAudioChange(rebuild: true, message: "声音服务已重新启动，请继续播放。")
                }
            },
        ]
        #endif
    }
}
