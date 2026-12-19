import RecitalAssets
import Library
import Foundation
import Observation
import ScorePreparation

@MainActor
@Observable
final class RecitalSession {
    private static let noteBeamsKey = "recital.noteBeamsEnabled"
    @ObservationIgnored private let defaults: UserDefaults
    private(set) var noteBeamsEnabled: Bool
    private static let touchesKey = "recital.touchesEnabled"
    private(set) var touchesEnabled: Bool

    func setTouchesEnabled(_ enabled: Bool) {
        touchesEnabled = enabled
        defaults.set(enabled, forKey: Self.touchesKey)
        sharedStage?.updateTouches(at: positionSeconds)
    }
    private(set) var requestedArchive: RecitalCatalog.Entry?
    private(set) var program: LoadedRecital?
    #if os(macOS)
    private(set) var referenceReplay: MacUnravelReplay?
    #endif
    private(set) var isLoading = false
    private(set) var isPlaying = false
    private(set) var isBusy = false
    private(set) var positionSeconds = 0.0
    private(set) var durationSeconds = 0.0
    private(set) var playbackStartSeconds = 0.0
    private(set) var errorMessage: String?
    private(set) var isPreparingMotion = false
    var motionMessage: String?
    private(set) var motionLibraryRevision: UInt = 0
    private(set) var spatialProgramID = UUID()
    private(set) var presentationID: UUID?
    var spatialState = SpatialState.closed
    var spatialError: String?

    enum SpatialState { case closed, opening, open }

    @ObservationIgnored let loader: RecitalArchiveLoader
    @ObservationIgnored private let initiallyMuted: Bool
    @ObservationIgnored private var audio: RecitalAudioPlayer?
    @ObservationIgnored private var operationTask: Task<Void, Never>?
    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var stageLoad: Task<RecitalSpatialRuntime, Error>?
    @ObservationIgnored private var sharedStage: RecitalSpatialRuntime?
    @ObservationIgnored private var stageOwner: UUID?
    @ObservationIgnored private let motionLibrary: RecitalMotionLibrary
    @ObservationIgnored private var motionTask: Task<Void, Never>?

    /// Both apps use only the stage installed by the selected build configuration.
    convenience init(defaults: UserDefaults = .standard) {
        self.init(loader: RecitalArchiveLoader(
            rootURL: Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"),
            preparation: ScorePreparationService(), stageConfigurationURL: RecitalStageResources.bundledConfigurationURL,
            localRootURL: try? SongLibraryPaths().rootDirectoryURL()), defaults: defaults)
    }

    init(loader: RecitalArchiveLoader, initiallyMuted: Bool = false,
         defaults: UserDefaults = .standard, motionLibrary: RecitalMotionLibrary = .init()) {
        self.defaults = defaults
        noteBeamsEnabled = defaults.bool(forKey: Self.noteBeamsKey)
        touchesEnabled = defaults.bool(forKey: Self.touchesKey)
        self.loader = loader
        self.initiallyMuted = initiallyMuted
        self.motionLibrary = motionLibrary
    }

    func setNoteBeamsEnabled(_ enabled: Bool) {
        noteBeamsEnabled = enabled
        defaults.set(enabled, forKey: Self.noteBeamsKey)
        sharedStage?.updateNoteBeams(at: positionSeconds)
    }

    var hasSelection: Bool {
        #if os(macOS)
        return program != nil || referenceReplay != nil
        #else
        return program != nil
        #endif
    }

    var canPlay: Bool { hasSelection && !isBusy }
    var canPrepareMotion: Bool { program?.stage?.nativeImportContract != nil && !isPreparingMotion }

    // A stopped output graph can resume the prepared performance. Only errors
    // that invalidate the prepared program or its presentation require reloading.
    var requiresReloadAfterError: Bool {
        spatialError != nil || (errorMessage != nil && !hasSelection)
    }

    /// Presentations share one stage whose loading task belongs to the session.
    func acquireStage(owner: UUID) async throws -> RecitalSpatialRuntime {
        if stageOwner != owner {
            stageOwner = owner
            sharedStage?.detachPresentation()
        }
        if let sharedStage { return sharedStage }
        let task: Task<RecitalSpatialRuntime, Error>
        if let stageLoad {
            task = stageLoad
        } else {
            task = Task { [weak self] in
                guard let self else { throw CancellationError() }
                let stage = try await loader.loadStage()
                try Task.checkCancellation()
                let runtime = RecitalSpatialRuntime(stage: stage, session: self)
                try await runtime.load()
                return runtime
            }
            stageLoad = task
        }
        do {
            let runtime = try await task.value
            try Task.checkCancellation()
            guard stageOwner == owner else { throw CancellationError() }
            sharedStage = runtime
            stageLoad = nil
            return runtime
        } catch {
            if stageOwner == owner, !Task.isCancelled { stageLoad = nil }
            throw error
        }
    }

    func ownsStage(_ owner: UUID) -> Bool { stageOwner == owner }

    func releaseStage(owner: UUID, transferring: Bool) {
        guard stageOwner == owner else { return }
        stageOwner = nil
        sharedStage?.detachPresentation()
        // A presentation transfer retains the same stage.
        if !transferring {
            stageLoad?.cancel()
            stageLoad = nil
            sharedStage?.stop()
            sharedStage = nil
        }
    }

    func present(_ identity: UUID) {
        guard presentationID != identity else { return }
        presentationID = identity
        spatialProgramID = UUID()
        spatialState = .closed
        spatialError = nil
        suspend()
    }

    func suspend(presentation identity: UUID) {
        guard presentationID == identity else { return }
        suspend()
    }

    @discardableResult
    func close(presentation identity: UUID) async -> Bool {
        guard endPresentation(identity) else { return false }
        await operationTask?.value
        return true
    }

    func prepareSelection(presentation identity: UUID) {
        present(identity)
        resetPlayback()
        isLoading = true
    }

    func loadSource(presentation identity: UUID, songID: UUID? = nil, archiveID: String? = nil, resolveSource: () async throws -> URL) async {
        guard !Task.isCancelled, presentationID == identity else { return }
        resetPlayback()
        let loadGeneration = generation
        isLoading = true

        // A retry claims its attempt before the first suspension.
        func ownsLoad() -> Bool {
            generation == loadGeneration && presentationID == identity
        }

        defer {
            if ownsLoad() { isLoading = false }
        }
        await operationTask?.value
        guard !Task.isCancelled, ownsLoad() else { return }

        do {
            let scoreURL = try await resolveSource()
            guard !Task.isCancelled, ownsLoad() else { return }
            let entries = try await loader.catalog(matching: scoreURL, songID: songID)
            guard !Task.isCancelled, ownsLoad() else { return }
            if let archiveID {
                guard let exact = entries.first(where: { $0.id == archiveID }) else {
                    throw RecitalArchiveError.inconsistentPerformance
                }
                select(exact)
            } else if let first = entries.first {
                select(first)
            }
        } catch {
            guard !Task.isCancelled, ownsLoad() else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Claim the end before the host dispatches a presentation command.
    @discardableResult
    func endPresentation(_ identity: UUID) -> Bool {
        guard presentationID == identity else { return false }
        presentationID = nil
        spatialState = .closed
        resetPlayback()
        return true
    }

    /// Archive IDs are local to a work. The manifest path is part of the
    /// selected archive identity, including while loading.
    func requests(_ entry: RecitalCatalog.Entry) -> Bool {
        requestedArchive == entry
    }

    @discardableResult
    func select(_ entry: RecitalCatalog.Entry) -> Task<Void, Never>? {
        let previousPreparation = program.map { (prepared: $0.prepared, options: $0.preparationOptions) }
        let oldAudio = beginSelection(entry)
        enqueue(cleanup: { await oldAudio?.close() }) { [weak self] in
            guard let self else { return }
            var loaded = try await loader.load(entry, reusing: previousPreparation)
            do {
                if let motion = try await motionLibrary.load(for: loaded) {
                    loaded.researchMotion = motion
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                motionMessage = "本机动作无法读取，仍可播放音乐。\n\(error.localizedDescription)"
            }
            try Task.checkCancellation()
            let nextAudio = RecitalAudioPlayer()
            let format: PianoAudioFormat
            let playbackRange: ClosedRange<Double>
            do {
                format = try await nextAudio.prepare(midiData: loaded.audioSequence.midiData,
                                                         minimumDuration: loaded.duration)
                try Task.checkCancellation()
                if let window = loaded.researchPlaybackRange {
                    playbackRange = try await nextAudio.setPlaybackRange(window)
                } else {
                    playbackRange = 0...format.duration
                }
                try Task.checkCancellation()
                if initiallyMuted {
                    await nextAudio.setVolume(0)
                    try Task.checkCancellation()
                }
            } catch {
                await nextAudio.close()
                throw error
            }
            audio = nextAudio
            if presentationID != nil { spatialState = .opening }
            program = loaded
            playbackStartSeconds = playbackRange.lowerBound
            durationSeconds = playbackRange.upperBound
            positionSeconds = playbackRange.lowerBound
            isLoading = false
            try await refresh(nextAudio)
        }
        return operationTask
    }

    private func beginSelection(_ entry: RecitalCatalog.Entry?) -> RecitalAudioPlayer? {
        cancelMotion()
        motionMessage = nil
        spatialProgramID = UUID()
        sharedStage?.clearProgram()
        spatialError = nil
        requestedArchive = entry
        isLoading = true
        program = nil
        #if os(macOS)
        referenceReplay = nil
        #endif
        positionSeconds = 0
        durationSeconds = 0
        playbackStartSeconds = 0
        isPlaying = false
        observationTask?.cancel()
        observationTask = nil
        let oldAudio = audio
        audio = nil
        return oldAudio
    }

    #if os(macOS)
    func selectReference(_ url: URL) {
        let oldAudio = beginSelection(nil)
        enqueue(cleanup: { await oldAudio?.close() }) { [weak self] in
            guard let self else { return }
            let stage = try await loader.loadStage()
            let loaded = try await MacUnravelReplay.load(index: url, stage: stage)
            try Task.checkCancellation()
            let nextAudio = RecitalAudioPlayer()
            let range: ClosedRange<Double>
            do {
                _ = try await nextAudio.prepare(midiData: loaded.midiData, minimumDuration: MacUnravelReplay.duration,
                                                independentTracks: loaded.audioTracks)
                try Task.checkCancellation()
                range = try await nextAudio.setPlaybackRange(0...MacUnravelReplay.duration)
                if initiallyMuted { await nextAudio.setVolume(0) }
                try Task.checkCancellation()
            } catch {
                await nextAudio.close()
                throw error
            }
            audio = nextAudio
            referenceReplay = loaded
            if presentationID != nil { spatialState = .opening }
            playbackStartSeconds = range.lowerBound
            durationSeconds = range.upperBound
            positionSeconds = range.lowerBound
            isLoading = false
            try await refresh(nextAudio)
        }
    }
    #endif

    @discardableResult
    func playWithoutMotion() -> Task<Void, Never>? {
        guard canPlay, var current = program, current.researchMotion != nil else { return nil }
        current.researchMotion = nil
        enqueue { [weak self] in try await self?.activateMotion(in: current) }
        return operationTask
    }

    @discardableResult
    func prepareMotion() -> Task<Void, Never>? {
        guard let current = program, let stage = current.stage else { return nil }
        return runMotionOperation { [motionLibrary] in
            let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
            let request = try RecitalNativeMotionGeneration.Request(program: current)
            let worker = Task.detached(priority: .utility) {
                let report = try await engine.generate(request: request, stage: stage,
                    budget: .init(maximumSeconds: 60))
                let outcome = try engine.publication(report: report, stage: stage, title: stage.configuration.performer.title)
                guard let clip = outcome.clips.first(where: {
                    $0.frames.first?.time == request.window.lowerBound && $0.frames.last?.time == request.window.upperBound
                }) else { throw RecitalMotionPreparationFailure.incomplete(outcome.rejectedFrames.first) }
                return try clip.playbackData()
            }
            let bytes = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            return try await motionLibrary.save(bytes, for: current)
        }
    }

    @discardableResult
    func importMotion(from url: URL) -> Task<Void, Never>? {
        guard let current = program else { return nil }
        return runMotionOperation { [motionLibrary] in try await motionLibrary.importMotion(from: url, for: current) }
    }

    @discardableResult
    func useSavedMotion() -> Task<Void, Never>? {
        guard let current = program else { return nil }
        return runMotionOperation { [motionLibrary] in
            guard let result = try await motionLibrary.load(for: current) else {
                throw RecitalMotionPreparationFailure.noSavedMotion
            }
            return result
        }
    }

    func cancelMotion() {
        motionTask?.cancel()
        motionTask = nil
        isPreparingMotion = false
    }

    private func runMotionOperation(_ operation: @escaping @MainActor () async throws -> RecitalResearchMotion) -> Task<Void, Never>? {
        guard canPrepareMotion else { return nil }
        isPreparingMotion = true
        motionMessage = nil
        let task = Task { [weak self] in
            do {
                let motion = try await operation()
                try Task.checkCancellation()
                guard let self, var loaded = program else { return }
                motionLibraryRevision &+= 1
                loaded.researchMotion = motion
                enqueue { [weak self] in try await self?.activateMotion(in: loaded) }
                await operationTask?.value
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self?.motionMessage = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            self?.motionTask = nil
            self?.isPreparingMotion = false
        }
        motionTask = task
        return task
    }

    private func activateMotion(in loaded: LoadedRecital) async throws {
        guard let audio else { return }
        await audio.pause()
        try Task.checkCancellation()
        let previousPosition = (await audio.snapshot()).seconds
        let range = try await audio.setPlaybackRange(loaded.researchPlaybackRange)
        if range.contains(previousPosition), previousPosition < range.upperBound {
            try await audio.seek(to: previousPosition)
        }
        let snapshot = await audio.snapshot()
        try Task.checkCancellation()
        playbackStartSeconds = range.lowerBound
        durationSeconds = range.upperBound
        apply(snapshot)
        program = loaded
        spatialProgramID = UUID()
        if presentationID != nil { spatialState = .opening }
        spatialError = nil
    }

    func togglePlayback() {
        guard let audio, hasSelection else { return }
        let pause = isPlaying
        enqueue { [weak self] in
            guard let self else { return }
            if pause { await audio.pause() }
            else {
                try await audio.play()
            }
            try Task.checkCancellation()
            try await refresh(audio)
        }
    }

    func seek(to seconds: Double) {
        guard let audio, seconds.isFinite, seconds >= 0, hasSelection else { return }
        enqueue { [weak self] in
            guard let self else { return }
            try await audio.seek(to: max(playbackStartSeconds, min(seconds, durationSeconds)))
            try Task.checkCancellation()
            try await refresh(audio)
        }
    }

    func replay() {
        guard let audio else { return }
        enqueue { [weak self] in
            guard let self else { return }
            try await audio.seek(to: playbackStartSeconds)
            try Task.checkCancellation()
            try await audio.play()
            try Task.checkCancellation()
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

    func retire() async {
        if let stageOwner { releaseStage(owner: stageOwner, transferring: false) }
        if let presentationID {
            await close(presentation: presentationID)
        } else {
            await close()
        }
    }

    private func resetPlayback() {
        cancelMotion()
        motionMessage = nil
        spatialProgramID = UUID()
        sharedStage?.clearProgram()
        observationTask?.cancel()
        observationTask = nil
        let oldAudio = audio
        audio = nil
        program = nil
        #if os(macOS)
        referenceReplay = nil
        #endif
        requestedArchive = nil
        isPlaying = false
        isLoading = false
        positionSeconds = 0
        durationSeconds = 0
        playbackStartSeconds = 0
        enqueue(cleanup: { await oldAudio?.close() }) {}
    }

    func spatialSnapshot(programID: UUID) async -> RecitalAudioSnapshot? {
        guard spatialState == .open, !isBusy, spatialProgramID == programID, hasSelection,
              let audio else { return nil }
        let currentGeneration = generation
        let snapshot = await audio.snapshot()
        guard !Task.isCancelled, currentGeneration == generation, self.audio === audio,
              spatialState == .open, spatialProgramID == programID, hasSelection else { return nil }
        return snapshot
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
            }
            guard currentGeneration == generation else { return }
            isBusy = false
        }
    }

    private func refresh(_ audio: RecitalAudioPlayer) async throws {
        try Task.checkCancellation()
        guard self.audio === audio else { throw CancellationError() }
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
        if let issue = snapshot.issue { errorMessage = issue }
    }

}

private enum RecitalMotionPreparationFailure: LocalizedError {
    case incomplete(RecitalNativeMotionGeneration.FailedSample?)
    case noSavedMotion

    var errorDescription: String? {
        switch self {
        case .noSavedMotion: return "当前人物与曲目没有已保存的动作。"
        case let .incomplete(sample):
            if let sample, let time = sample.time {
                return "动作未通过完整演奏验证，首个拒绝位置：\(time.formatted(.number.precision(.fractionLength(2)))) 秒（\(sample.reason)）。原有播放未替换。"
            }
            return "未得到覆盖整曲的可验证动作。原有播放未替换。"
        }
    }
}
