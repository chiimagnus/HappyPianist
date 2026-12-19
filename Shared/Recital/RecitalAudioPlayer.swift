import AVFAudio
import Dispatch
import Foundation

enum RecitalPlaybackRate: Int, CaseIterable {
    case half = 5
    case reduced = 7
    case normal = 10

    var multiplier: Double { Double(rawValue) / 10 }
}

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

/// An immutable render can outlive its playback graph during a selection change.
final class RecitalAudioRender: Sendable {
    fileprivate struct Input: Equatable, Sendable {
        struct SoundBank: Equatable, Sendable {
            let url: URL
            let device: UInt64
            let file: UInt64
            let size: UInt64
            let modified: Date

            init?(_ url: URL) {
                let values = try? FileManager.default.attributesOfItem(atPath: url.path)
                guard let device = values?[.systemNumber] as? NSNumber,
                      let file = values?[.systemFileNumber] as? NSNumber,
                      let size = values?[.size] as? NSNumber,
                      let modified = values?[.modificationDate] as? Date else { return nil }
                self.url = url
                self.device = device.uint64Value
                self.file = file.uint64Value
                self.size = size.uint64Value
                self.modified = modified
            }
        }

        let midiData: Data
        let minimumDuration: Double
        let independentTracks: Int
        let soundBank: SoundBank
    }

    let url: URL
    fileprivate let format: PianoAudioFormat
    fileprivate let input: Input?

    fileprivate init(url: URL, format: PianoAudioFormat, input: Input?) {
        self.url = url
        self.format = format
        self.input = input
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Owns one file and the output graph only while playing. The source-sample
/// timeline is the only performance clock at every playback rate.
actor RecitalAudioPlayer {
    nonisolated private let execution = RecitalAudioExecutor()
    nonisolated var unownedExecutor: UnownedSerialExecutor {
        execution.asUnownedSerialExecutor()
    }
    private let makeEngine: @Sendable () -> AVAudioEngine
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var file: AVAudioFile?
    private var fileURL: URL?
    private(set) var preparedRender: RecitalAudioRender?
    private var format: PianoAudioFormat?
    private var playbackFrames: ClosedRange<Int64> = 0...0
    private var segmentStart: Int64 = 0
    private var pausedFrame: Int64 = 0
    private var pausedPresentationSeconds = 0.0
    private var isPlaying = false
    private var isFinished = false
    private var playbackRate: RecitalPlaybackRate
    private var volume: Float = 1
    private var generation = 0
    private var issue: String?
    private var graphObservers: [any NSObjectProtocol] = []
    #if os(visionOS)
    private var mediaResetTask: Task<Void, Never>?
    private var ownsAudioSession = false
    #endif

    init(playbackRate: RecitalPlaybackRate = .normal, makeEngine: @escaping @Sendable () -> AVAudioEngine = { AVAudioEngine() }) {
        self.playbackRate = playbackRate
        self.makeEngine = makeEngine
    }

    var hasOutputGraph: Bool { engine != nil }

    isolated deinit {
        #if os(visionOS)
        mediaResetTask?.cancel()
        #endif
        releaseOutputGraph()
        file = nil
    }

    func prepare(midiData: Data, minimumDuration: Double, independentTracks: Int = 1,
                 reusing previous: RecitalAudioRender? = nil) throws -> PianoAudioFormat {
        close()
        try Task.checkCancellation()
        guard let soundFontURL = PianoSamplerGraph.soundFontURL() else {
            throw PianoOfflineRenderError.missingSoundFont
        }
        let input = RecitalAudioRender.Input.SoundBank(soundFontURL).map {
            RecitalAudioRender.Input(midiData: midiData, minimumDuration: minimumDuration,
                                     independentTracks: independentTracks, soundBank: $0)
        }
        if let input, let previous, previous.input == input {
            do {
                try load(url: previous.url, expected: previous.format)
                try Task.checkCancellation()
                preparedRender = previous
                return previous.format
            } catch {
                // The temporary file may have been reclaimed; render normally.
                close()
                try Task.checkCancellation()
            }
        }
        // The UUID file isn't shared until the renderer and reader both verify it.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("recital-render-\(UUID().uuidString).caf")
        do {
            let format = try PianoOfflineRenderer.render(midiData: midiData, minimumDuration: minimumDuration,
                                                        soundFontURL: soundFontURL, outputURL: url,
                                                        independentTracks: independentTracks)
            try Task.checkCancellation()
            try load(url: url, expected: format)
            preparedRender = RecitalAudioRender(url: url, format: format, input: input)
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
        observeMediaServices()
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
        // A product can round onto an integer even when the decoded sample
        // lies outside the authored range. Round inward in the player's clock.
        let rate = format.sampleRate
        let first = Int64((range.lowerBound * rate).rounded())
        let last = Int64((range.upperBound * rate).rounded())
        let start = Double(first) / rate < range.lowerBound ? first + 1 : first
        let end = Double(last) / rate > range.upperBound ? last - 1 : last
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
        if isFinished || pausedPresentationSeconds >= Double(playbackFrames.upperBound) / format.sampleRate {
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
                ownsAudioSession = true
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
        guard isPlaying else { return }
        updatePlaybackPosition()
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

    func setPlaybackRate(_ rate: RecitalPlaybackRate) throws {
        guard rate != playbackRate else { return }
        let wasPlaying = isPlaying
        // The downstream buffer was rendered at the old speed. Re-anchor to
        // its audible source position before building the new-rate graph.
        if wasPlaying { pause() }
        playbackRate = rate
        if wasPlaying { try play() }
    }

    func setVolume(_ value: Float) {
        guard value.isFinite else { return }
        volume = min(1, max(0, value))
        engine?.mainMixerNode.outputVolume = volume
    }

    func snapshot() -> RecitalAudioSnapshot {
        if isPlaying { updatePlaybackPosition() }
        let sampleRate = format?.sampleRate ?? 1
        return RecitalAudioSnapshot(seconds: pausedPresentationSeconds,
                                    renderedSeconds: Double(pausedFrame) / sampleRate,
                                    playing: isPlaying, finished: isFinished, issue: issue)
    }

    func close() {
        #if os(visionOS)
        mediaResetTask?.cancel()
        mediaResetTask = nil
        #endif
        issue = nil
        releaseOutputGraph()
        file = nil
        fileURL = nil
        preparedRender = nil
        format = nil
        playbackFrames = 0...0
        segmentStart = 0
        pausedFrame = 0
        pausedPresentationSeconds = 0
        isPlaying = false
        isFinished = false
    }

    private func releaseOutputGraph() {
        generation &+= 1
        graphObservers.forEach { NotificationCenter.default.removeObserver($0) }
        graphObservers.removeAll()
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        isPlaying = false
        #if os(visionOS)
        if ownsAudioSession {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                ownsAudioSession = false
            } catch {
                issue = "声音已停止，但声音会话未能停用：\(error.localizedDescription)"
            }
        }
        #endif
    }

    private func makeGraph() throws {
        guard let file else { throw RecitalAudioError.notLoaded }
        let engine = makeEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        // The player stays on source samples. At normal speed the graph remains direct.
        if playbackRate == .normal {
            engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
        } else {
            let timePitch = AVAudioUnitTimePitch()
            timePitch.rate = Float(playbackRate.multiplier)
            engine.attach(timePitch)
            engine.connect(player, to: timePitch, format: file.processingFormat)
            engine.connect(timePitch, to: engine.mainMixerNode, format: file.processingFormat)
        }
        engine.mainMixerNode.outputVolume = volume
        self.engine = engine
        self.player = player
        observeOutputGraph(engine)
        engine.prepare()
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
        let sourceLatency = outputLatency * playbackRate.multiplier
        return max(Double(segmentStart), Double(renderedFrame) - sourceLatency * format.sampleRate)
            / format.sampleRate
    }

    private func updatePlaybackPosition() {
        guard let engine, let player, let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.isSampleTimeValid, format != nil else { return }
        let latency = max(0, player.outputPresentationLatency)
        guard engine.isRunning, player.isPlaying else { return }
        // Hardware can stop before its notification arrives. Keep the last valid
        // render/presentation pair; invalid time must not subtract latency again.
        pausedFrame = min(playbackFrames.upperBound, max(segmentStart, segmentStart + playerTime.sampleTime))
        pausedPresentationSeconds = presentationSeconds(for: pausedFrame, outputLatency: latency)
    }

    private func didFinish(generation: Int) {
        guard generation == self.generation, let format, let engine, let player else { return }
        guard engine.isRunning, player.isPlaying else {
            suspendForAudioChange(message: "声音输出已停止，请继续播放。", from: engine)
            return
        }
        pausedFrame = playbackFrames.upperBound
        pausedPresentationSeconds = Double(playbackFrames.upperBound) / format.sampleRate
        releaseOutputGraph()
        isFinished = true
    }

    private func suspendForAudioChange(message: String, from expectedEngine: AVAudioEngine? = nil,
                                       audioSessionInactive: Bool = false) {
        guard !Task.isCancelled, fileURL != nil else { return }
        if let expectedEngine, engine !== expectedEngine { return }
        #if os(visionOS)
        if audioSessionInactive { ownsAudioSession = false }
        #endif
        issue = message
        pause()
    }

    private func observeOutputGraph(_ engine: AVAudioEngine) {
        let center = NotificationCenter.default
        graphObservers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) {
                [weak self, weak engine] _ in
                guard let engine else { return }
                // This callback runs on an internal engine queue. Teardown belongs
                // to the player's executor and must still own this exact graph.
                Task { await self?.suspendForAudioChange(message: "声音输出设备已改变，请继续播放。", from: engine) }
            },
        ]
        #if os(visionOS)
        graphObservers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                object: nil, queue: nil) { [weak self, weak engine] notification in
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard let engine, let rawReason, let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
                  reason == .oldDeviceUnavailable || reason == .newDeviceAvailable
                    || reason == .noSuitableRouteForCategory || reason == .routeConfigurationChange else { return }
            Task { await self?.suspendForAudioChange(message: "声音输出设备已改变，请继续播放。", from: engine) }
        })
        if #available(visionOS 27.0, *) {
            graphObservers.append(center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification,
                                                    object: nil, queue: nil) { [weak self, weak engine] notification in
                guard let engine,
                      let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
                        as? AVAudioSession.DeactivationContext,
                      context.source == .system else { return }
                // App-requested deactivation is our own release, not an interruption.
                Task { await self?.suspendForAudioChange(message: "声音已中断，请在准备好后继续播放。",
                                                       from: engine, audioSessionInactive: true) }
            })
        }
        #endif
    }

    private func observeMediaServices() {
        #if os(visionOS)
        // Subscribe before load returns; the task only consumes the notifications.
        let resets = NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification)
        mediaResetTask = Task { [weak self] in
            for await _ in resets {
                guard !Task.isCancelled else { return }
                // The owner rechecks this same task's cancellation after the hop.
                await self?.suspendForAudioChange(message: "声音服务已重新启动，请继续播放。", audioSessionInactive: true)
            }
        }
        #endif
    }
}
