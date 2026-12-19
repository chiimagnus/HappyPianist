import RecitalAssets
import Library
import Foundation
import Observation
import ScorePreparation

@MainActor
@Observable
final class RecitalSession {
    private static let librarySelectionKey = "recital.lastLibrarySelection"

    struct LastLibrarySelection: Codable, Equatable {
        let songID: UUID
        let scoreHash: String
        let archiveID: String

        func matching(in choices: [RecitalCatalog.Entry]) -> RecitalCatalog.Entry? {
            choices.first {
                $0.id == archiveID && $0.source?.songID == songID && $0.source?.scoreHash == scoreHash
            }
        }
    }

    private(set) var lastLibrarySelection: LastLibrarySelection?
    @ObservationIgnored private let selectionDefaults: UserDefaults?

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
    private(set) var playbackRate = RecitalPlaybackRate.normal
    private(set) var isBusy = false
    private(set) var positionSeconds = 0.0
    private(set) var durationSeconds = 0.0
    private(set) var playbackStartSeconds = 0.0
    private(set) var errorMessage: String?
    private(set) var spatialProgramID = UUID()
    private(set) var presentationID: UUID?
    var spatialState = SpatialState.closed
    var spatialError: String?

    enum SpatialState { case closed, opening, open }

    @ObservationIgnored let loader: RecitalArchiveLoader
    @ObservationIgnored private let initiallyMuted: Bool
    @ObservationIgnored private var audio: RecitalAudioPlayer?
    @ObservationIgnored private var preparedAudio: RecitalAudioRender?
    @ObservationIgnored private var operationTask: Task<Void, Never>?
    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var stageLoad: Task<RecitalSpatialRuntime, Error>?
    @ObservationIgnored private var sharedStage: RecitalSpatialRuntime?
    @ObservationIgnored private var stageOwner: UUID?

    /// Both apps use only the stage installed by the selected build configuration.
    convenience init(defaults: UserDefaults = .standard) {
        self.init(loader: RecitalArchiveLoader(
            rootURL: nil,
            preparation: ScorePreparationService(), stageConfigurationURL: RecitalStageResources.bundledConfigurationURL,
            localRootURL: try? SongLibraryPaths().rootDirectoryURL()), defaults: defaults)
    }

    init(loader: RecitalArchiveLoader, initiallyMuted: Bool = false,
         defaults: UserDefaults? = nil) {
        selectionDefaults = defaults
        self.defaults = defaults ?? .standard
        lastLibrarySelection = defaults?.data(forKey: Self.librarySelectionKey).flatMap {
            try? PropertyListDecoder().decode(LastLibrarySelection.self, from: $0)
        }
        noteBeamsEnabled = self.defaults.bool(forKey: Self.noteBeamsKey)
        touchesEnabled = self.defaults.bool(forKey: Self.touchesKey)
        self.loader = loader
        self.initiallyMuted = initiallyMuted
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

    /// The restored selection follows the owner score, not a saved sandbox URL.
    func restoreLastLibrarySelection(resolve: (UUID) async throws -> ResolvedSongLibraryEntry) async {
        guard let previous = lastLibrarySelection, !hasSelection, !isLoading, requestedArchive == nil else { return }
        let restoreGeneration = generation
        do {
            let owner = try await resolve(previous.songID)
            guard owner.entry.id == previous.songID, !Task.isCancelled, generation == restoreGeneration else { return }
            let (base, preferred) = try await loader.preferredLibraryChoice(
                for: owner.scoreURL, songID: owner.entry.id, title: owner.entry.resourceTitle,
                previousScoreHash: previous.scoreHash, archiveID: previous.archiveID)
            guard !Task.isCancelled, generation == restoreGeneration else { return }
            let selected = preferred ?? base
            let load = select(selected)
            let selectionGeneration = generation
            await load?.value
            // A file can still appear in the listing when its full plan or hash
            // no longer validates. Don't leave a cold launch stuck on that version.
            if selected != base, !Task.isCancelled, generation == selectionGeneration,
               !hasSelection, errorMessage != nil, requests(selected) {
                await select(base)?.value
            }
        } catch {
            // The library still owns failure/recovery. Never pick a different
            // score or forget the selection just because storage is unavailable.
        }
    }

    private func rememberLibrarySelection(_ entry: RecitalCatalog.Entry) {
        guard let source = entry.source else { return }
        let selection = LastLibrarySelection(songID: source.songID, scoreHash: source.scoreHash, archiveID: entry.id)
        guard lastLibrarySelection != selection else { return }
        lastLibrarySelection = selection
        if let bytes = try? PropertyListEncoder().encode(selection) {
            selectionDefaults?.set(bytes, forKey: Self.librarySelectionKey)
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
            let loaded = try await loader.load(entry, reusing: previousPreparation)
            try Task.checkCancellation()
            let nextAudio = RecitalAudioPlayer(playbackRate: playbackRate)
            let playbackRange: ClosedRange<Double>
            let render: RecitalAudioRender?
            do {
                let format = try await nextAudio.prepare(midiData: loaded.audioSequence.midiData,
                    minimumDuration: loaded.duration, reusing: preparedAudio)
                try Task.checkCancellation()
                playbackRange = 0...format.duration
                if initiallyMuted { await nextAudio.setVolume(0) }
                render = await nextAudio.preparedRender
                try Task.checkCancellation()
            } catch {
                await nextAudio.close()
                throw error
            }
            preparedAudio = render
            audio = nextAudio
            if presentationID != nil { spatialState = .opening }
            program = loaded
            playbackStartSeconds = playbackRange.lowerBound
            durationSeconds = playbackRange.upperBound
            positionSeconds = playbackRange.lowerBound
            isLoading = false
            try await refresh(nextAudio)
            rememberLibrarySelection(loaded.entry)
        }
        return operationTask
    }

    private func beginSelection(_ entry: RecitalCatalog.Entry?) -> RecitalAudioPlayer? {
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
            let nextAudio = RecitalAudioPlayer(playbackRate: playbackRate)
            let range: ClosedRange<Double>
            let render: RecitalAudioRender?
            do {
                _ = try await nextAudio.prepare(midiData: loaded.midiData, minimumDuration: MacUnravelReplay.duration,
                    independentTracks: loaded.audioTracks, reusing: preparedAudio)
                try Task.checkCancellation()
                range = try await nextAudio.setPlaybackRange(0...MacUnravelReplay.duration)
                if initiallyMuted { await nextAudio.setVolume(0) }
                render = await nextAudio.preparedRender
                try Task.checkCancellation()
            } catch {
                await nextAudio.close()
                throw error
            }
            preparedAudio = render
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

    func setPlaybackRate(_ rate: RecitalPlaybackRate) {
        guard let audio, canPlay, rate != playbackRate else { return }
        enqueue { [weak self] in
            guard let self else { return }
            defer {
                if self.audio === audio { playbackRate = rate }
            }
            try await audio.setPlaybackRate(rate)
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
        spatialProgramID = UUID()
        sharedStage?.clearProgram()
        observationTask?.cancel()
        observationTask = nil
        let oldAudio = audio
        audio = nil
        preparedAudio = nil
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
