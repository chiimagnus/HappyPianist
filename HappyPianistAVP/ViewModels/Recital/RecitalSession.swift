import Diagnostics
import Foundation
import Library
import Observation
import Practice

@MainActor
@Observable
final class RecitalSession {
    private(set) var catalog: [RecitalCatalog.Entry] = []
    private(set) var selectedID: String?
    private(set) var program: LoadedRecital?
    private(set) var isLoading = false
    private(set) var isPlaying = false
    private(set) var isBusy = false
    private(set) var positionSeconds = 0.0
    private(set) var playbackRate = 1.0
    private(set) var isMuted = false
    private(set) var errorMessage: String?
    private(set) var measuredOutputLatency = 0.0
    private(set) var spatialProgramID = UUID()
    private(set) var windowPresentationID: UUID?
    struct LibraryRequest: Equatable, Sendable {
        let id = UUID()
        let songID: UUID
        let title: String
    }

    private(set) var libraryRequest: LibraryRequest?
    var spatialState = SpatialState.closed
    var spatialError: String?
    var spatialViewpoint = SpatialViewpoint.audience
    private(set) var lastSpatialMetrics: RecitalSpatialRuntime.Metrics?

    enum SpatialViewpoint: String, CaseIterable, Identifiable {
        case audience = "正面"
        case keyboard = "键盘"
        case side = "侧面"
        var id: String { rawValue }
    }

    enum SpatialState { case closed, opening, open, closing }

    @ObservationIgnored private let loader: RecitalArchiveLoader
    @ObservationIgnored private let diagnostics: any DiagnosticsReporting
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private var audio: RecitalAudioPlayer?
    @ObservationIgnored private var operationTask: Task<Void, Never>?
    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(loader: RecitalArchiveLoader, diagnostics: any DiagnosticsReporting, userDefaults: UserDefaults = .standard) {
        self.loader = loader
        self.diagnostics = diagnostics
        self.userDefaults = userDefaults
    }

    var durationSeconds: Double { program?.duration ?? 0 }
    var canPlay: Bool { program != nil && !isBusy }

    func presentWindow(_ identity: UUID) {
        guard windowPresentationID != identity else { return }
        windowPresentationID = identity
        spatialProgramID = UUID()
        spatialState = .closed
        spatialError = nil
        suspend()
    }

    func suspend(window identity: UUID) {
        guard windowPresentationID == identity else { return }
        suspend()
    }

    @discardableResult
    func close(window identity: UUID) async -> Bool {
        guard windowPresentationID == identity else { return false }
        await close()
        return windowPresentationID == identity
    }

    func requestLibrarySong(songID: UUID, title: String) {
        let request = LibraryRequest(songID: songID, title: title)
        libraryRequest = request
        presentWindow(request.id)
        resetPlayback()
        catalog = []
        isLoading = true
    }

    func loadLibrarySong(_ request: LibraryRequest, resolver: any SongLibraryEntryResolving) async {
        guard libraryRequest == request, windowPresentationID == request.id else { return }
        await close(window: request.id)
        guard !Task.isCancelled, libraryRequest == request, windowPresentationID == request.id else { return }
        isLoading = true
        defer {
            if libraryRequest == request, selectedID == nil { isLoading = false }
        }
        switch await resolver.resolve(songID: request.songID) {
        case .success(let resolved):
            guard !Task.isCancelled, libraryRequest == request else { return }
            await loadCatalog(matching: resolved.scoreURL)
        case .failure:
            guard !Task.isCancelled, libraryRequest == request else { return }
            errorMessage = "无法读取所选曲谱，请返回曲库重试。"
        }
    }

    /// Claim the return synchronously, before a window action can reenter the scene.
    /// The returned task owns the already-enqueued audio cleanup.
    @discardableResult
    func closeLibraryWindow(_ identity: UUID) -> Task<Void, Never>? {
        guard libraryRequest?.id == identity, windowPresentationID == identity else { return nil }
        libraryRequest = nil
        windowPresentationID = nil
        spatialState = .closed
        resetPlayback()
        return operationTask
    }

    func loadCatalog(matching scoreURL: URL? = nil) async {
        let requestGeneration = generation
        do {
            let entries: [RecitalCatalog.Entry]
            if let scoreURL {
                entries = try await loader.catalog(matching: scoreURL)
            } else {
                entries = try await loader.catalog()
            }
            guard !Task.isCancelled, requestGeneration == generation else { return }
            catalog = entries
            errorMessage = nil
            if selectedID == nil, let first = entries.first { select(first) }
        } catch {
            guard !Task.isCancelled, requestGeneration == generation else { return }
            errorMessage = error.localizedDescription
            record(error, stage: "recital.catalog")
        }
    }

    func select(_ entry: RecitalCatalog.Entry) {
        let previousPreparation = program.map { (prepared: $0.prepared, options: $0.preparationOptions) }
        spatialProgramID = UUID()
        spatialError = nil
        selectedID = entry.id
        isLoading = true
        program = nil
        positionSeconds = 0
        isPlaying = false
        observationTask?.cancel()
        observationTask = nil
        let oldAudio = audio
        audio = nil
        enqueue(cleanup: { await oldAudio?.close() }) { [weak self] in
            guard let self else { return }
            let loaded = try await loader.load(entry, reusing: previousPreparation)
            try Task.checkCancellation()
            let nextAudio = RecitalAudioPlayer()
            do {
                try await nextAudio.load(url: loaded.audioURL, expected: loaded.manifest.audio.format)
                try Task.checkCancellation()
                try await nextAudio.setRate(playbackRate)
                await nextAudio.setVolume(outputVolume)
                try Task.checkCancellation()
            } catch {
                await nextAudio.close()
                throw error
            }
            audio = nextAudio
            program = loaded
            isLoading = false
            try await refresh(nextAudio)
        }
    }

    func togglePlayback() {
        guard let audio, program != nil else { return }
        let pause = isPlaying
        enqueue { [weak self] in
            guard let self else { return }
            if pause { await audio.pause() }
            else {
                await audio.setVolume(outputVolume)
                try await audio.play()
            }
            try Task.checkCancellation()
            try await refresh(audio)
        }
    }

    func seek(to seconds: Double) {
        guard let audio, seconds.isFinite, seconds >= 0, program != nil else { return }
        enqueue { [weak self] in
            guard let self else { return }
            await audio.setVolume(outputVolume)
            try await audio.seek(to: min(seconds, durationSeconds))
            try Task.checkCancellation()
            try await refresh(audio)
        }
    }

    func replay() {
        guard let audio else { return }
        enqueue { [weak self] in
            guard let self else { return }
            await audio.setVolume(outputVolume)
            try await audio.seek(to: 0)
            try Task.checkCancellation()
            try await audio.play()
            try Task.checkCancellation()
            try await refresh(audio)
        }
    }

    func setRate(_ rate: Double) {
        guard let audio, rate.isFinite, (0.5...1.25).contains(rate) else { return }
        enqueue { [weak self] in
            guard let self else { return }
            try await audio.setRate(rate)
            try Task.checkCancellation()
            playbackRate = rate
            try await refresh(audio)
        }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        guard let audio else { return }
        enqueue { [weak self] in
            guard let self else { return }
            try await refresh(audio)
        }
    }

    func suspend() {
        guard let audio else { return }
        observationTask?.cancel()
        observationTask = nil
        enqueue { [weak self] in
            await audio.pause()
            guard let self else { return }
            try await refresh(audio)
        }
    }

    func close() async {
        resetPlayback()
        await operationTask?.value
    }

    private func resetPlayback() {
        spatialProgramID = UUID()
        observationTask?.cancel()
        observationTask = nil
        let oldAudio = audio
        audio = nil
        program = nil
        selectedID = nil
        isPlaying = false
        isLoading = false
        positionSeconds = 0
        enqueue(cleanup: { await oldAudio?.close() }) {}
    }

    func spatialSnapshot(programID: UUID) async -> RecitalAudioSnapshot? {
        guard spatialState == .open, !isBusy, spatialProgramID == programID, program != nil,
              let audio else { return nil }
        let currentGeneration = generation
        let snapshot = await audio.snapshot()
        guard !Task.isCancelled, currentGeneration == generation, self.audio === audio,
              spatialState == .open, spatialProgramID == programID, program != nil else { return nil }
        return snapshot
    }

    func recordSpatialMetrics(_ metrics: RecitalSpatialRuntime.Metrics) {
        lastSpatialMetrics = metrics
        diagnostics.recordSystem(severity: .info, category: .immersiveSpace, stage: "recital.spatial.stop",
            summary: "欣赏空间已释放",
            reason: "frames=\(metrics.frames), models=\(metrics.modelCount), snapshotMax=\(metrics.maximumSnapshotSeconds), applyMax=\(metrics.maximumApplySeconds), frameGapMax=\(metrics.maximumFrameGap)")
    }

    func retry() {
        if let selectedID, let entry = catalog.first(where: { $0.id == selectedID }) { select(entry) }
        else { Task { await loadCatalog() } }
    }

    private var outputVolume: Float {
        isMuted ? 0 : AudioOutputVolumeSettings.readAudioOutputVolume(from: userDefaults)
    }

    private func enqueue(cleanup: (@Sendable () async -> Void)? = nil,
                         _ action: @escaping @MainActor () async throws -> Void) {
        generation &+= 1
        let currentGeneration = generation
        let previous = operationTask
        previous?.cancel()
        observationTask?.cancel()
        observationTask = nil
        isBusy = true
        errorMessage = nil
        operationTask = Task { [weak self] in
            await previous?.value
            // Resource hand-off must finish even if a later command cancels this
            // action before it starts (including consecutive window closes).
            await cleanup?()
            guard let self, !Task.isCancelled else { return }
            do {
                try await action()
                try Task.checkCancellation()
            } catch is CancellationError {
                return
            } catch {
                guard currentGeneration == generation else { return }
                await audio?.pause()
                guard currentGeneration == generation, !Task.isCancelled else { return }
                isPlaying = false
                isLoading = false
                errorMessage = error.localizedDescription
                record(error, stage: "recital.playback")
            }
            guard currentGeneration == generation else { return }
            isBusy = false
        }
    }

    private func refresh(_ audio: RecitalAudioPlayer) async throws {
        try Task.checkCancellation()
        guard self.audio === audio else { throw CancellationError() }
        await audio.setVolume(outputVolume)
        let snapshot = await audio.snapshot()
        // Check after the final suspension, immediately before any UI write or
        // observation restart; a close/select can have replaced this owner.
        try Task.checkCancellation()
        guard self.audio === audio else { throw CancellationError() }
        apply(snapshot)
        if snapshot.playing { observe(audio) }
    }

    private func observe(_ audio: RecitalAudioPlayer) {
        observationTask?.cancel()
        let currentGeneration = generation
        observationTask = Task { [weak self] in
            while !Task.isCancelled {
                let snapshot = await audio.snapshot()
                guard let self, currentGeneration == generation, self.audio === audio, !Task.isCancelled else { return }
                apply(snapshot)
                if !snapshot.playing { return }
                do { try await Task.sleep(for: .milliseconds(33)) }
                catch { return }
            }
        }
    }

    private func apply(_ snapshot: RecitalAudioSnapshot) {
        positionSeconds = snapshot.seconds
        isPlaying = snapshot.playing
        playbackRate = snapshot.rate
        measuredOutputLatency = snapshot.outputLatency
        if let issue = snapshot.issue { errorMessage = issue }
    }

    private func record(_ error: Error, stage: String) {
        diagnostics.recordSystem(severity: .error, category: .audio, stage: stage,
                                 summary: "原生欣赏暂时无法播放", reason: String(reflecting: type(of: error)))
    }
}
