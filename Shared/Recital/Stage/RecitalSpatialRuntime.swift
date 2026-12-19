import Foundation
import MusicCore
import RecitalAssets
import RealityKit
import simd

struct RecitalPianoMotion: Sendable {
    struct Stroke: Sendable {
        let midi: Int
        let start: Double
        let strike: Double
        let leftHand: Bool
        let release: Double
        let end: Double
    }
    let strokes: [Stroke]
    let pedals: [RecitalPerformance.Pedal]

    init(performance: RecitalPerformance) throws {
        strokes = try performance.notes.map { note in
            let start = note.attackStart, end = note.releaseEnd, release = note.release
            let validStroke = note.finger == nil
                ? (start == note.time && end == release && release > note.time)
                : (start < note.time && release >= note.time && end > release)
            guard (21...108).contains(note.midi), [start, note.time, release, end].allSatisfy(\.isFinite),
                  start >= 0, validStroke else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            return Stroke(midi: note.midi, start: start, strike: note.time,
                          leftHand: note.hand == .left, release: release, end: end)
        }
        for perKey in Dictionary(grouping: strokes.filter { $0.start < $0.strike }, by: \.midi).values {
            let ordered = perKey.sorted { $0.strike < $1.strike }
            for pair in zip(ordered, ordered.dropFirst()) where pair.0.end > pair.1.start + 0.0000001 {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
        pedals = performance.pedals
    }

    #if os(macOS)
    init(referenceStrokes: [Stroke]) {
        strokes = referenceStrokes
        pedals = []
    }
    #endif

    func keyDepths(at seconds: Double, pressedKey: (Stroke) -> Void = { _ in }) -> [Float] {
        var depths = [Float](repeating: 0, count: 88)
        guard seconds.isFinite else { return depths }
        for stroke in strokes where stroke.start <= seconds && seconds <= stroke.end {
            let depth: Double
            if seconds < stroke.strike {
                depth = Self.smooth((seconds - stroke.start) / (stroke.strike - stroke.start))
            } else if seconds < stroke.release {
                depth = 1
                pressedKey(stroke)
            } else if stroke.release == stroke.end {
                depth = 0
            } else {
                depth = 1 - Self.smooth((seconds - stroke.release) / (stroke.end - stroke.release))
            }
            depths[stroke.midi - 21] = max(depths[stroke.midi - 21], Float(depth))
        }
        return depths
    }

    func pedalDepth(at seconds: Double) -> Float {
        guard seconds.isFinite else { return 0 }
        var before = 0.0
        for (index, event) in pedals.enumerated() {
            let start = max(event.time - 0.04, index > 0 ? (pedals[index - 1].time + event.time) / 2 : -.infinity)
            let end = min(event.time + 0.03, index + 1 < pedals.count ? (event.time + pedals[index + 1].time) / 2 : .infinity)
            if seconds < start { return Float(before) }
            if seconds < end {
                let t = min(1, max(0, (seconds - start) / (end - start)))
                return Float(before + (event.value - before) * t * t * (3 - 2 * t))
            }
            before = event.value
        }
        return Float(before)
    }

    private static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * t * (t * (t * 6 - 15) + 10)
    }
}

@MainActor
final class RecitalSpatialRuntime {
    struct Metrics: Sendable {
        var frames = 0
        var lastMusicSeconds = 0.0
        var loadSeconds = 0.0
    }

    let root = Entity()
    private(set) var models: [ModelEntity] = []
    private(set) var metrics = Metrics()
    private let stage: LoadedRecitalStage
    private var program: LoadedRecital?
    #if os(macOS)
    private var referenceReplay: MacUnravelReplay?
    #endif
    private var programID: UUID?
    private weak var session: RecitalSession?
    private var motion: RecitalPianoMotion?
    private var piano: GrandPiano?
    private var noteBeams: RecitalNoteBeams?
    private var touchMarkers: RecitalTouchMarkers?
    private(set) var performer: Entity?
    private var imported: RecitalNativeImportContract.Prepared?
    private var restTransforms: [[Transform]] = []
    private var performerPose: RecitalPerformerPose?
    private var appliedClipPose = false
    private var request: Task<Void, Never>?
    private var generation = 0
    private var stopped = false

    var presentationScale: Float { stage.configuration.presentation.scale }
    var performerTitle: String? { stage.configuration.performer.title }
    var performerLicense: String? { stage.configuration.performer.license }
    private(set) var keyHighlights: RecitalKeyHighlights?

    init(stage: LoadedRecitalStage, session: RecitalSession) {
        self.stage = stage
        self.session = session
        root.name = "R1Recital"
    }

    convenience init(program: LoadedRecital, session: RecitalSession) throws {
        guard let stage = program.stage else { throw RecitalArchiveError.inconsistentSpatialAssets }
        self.init(stage: stage, session: session)
        self.program = program
        programID = session.spatialProgramID
    }

    /// Imports and validates the actual piano, performer and lighting once.
    /// The entities are not owned by a particular song or animation version.
    func load() async throws {
        let currentGeneration = generation
        let clock = ContinuousClock(), started = clock.now
        let initialProgram = program
        let initialID = programID
        var complete = false
        defer { if !complete { stop() } }
        func current() throws {
            try Task.checkCancellation()
            guard !stopped, generation == currentGeneration,
                  initialID == nil || session?.spatialProgramID == initialID else { throw CancellationError() }
        }
        try current()
        let piano = try await Entity(contentsOf: stage.pianoURL)
        try current()
        let performer = try await Entity(contentsOf: stage.performerURL)
        try current()
        do {
            self.piano = try GrandPiano(entity: piano, geometry: stage.geometry)
        } catch GrandPiano.Failure.binding {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        if let contract = stage.nativeImportContract,
           let assets = stage.assets {
            let prepared = try contract.prepare(performer, assets: assets)
            imported = prepared
            models = prepared.models.map(\.entity)
            restTransforms = models.map(\.jointTransforms)
        } else {
            try RecitalStaticStage.validatePerformer(performer, stage: stage)
        }
        performer.stopAllAnimations(recursive: true)
        self.performer = performer
        try await RecitalStaticStage.install(piano: piano, performer: performer, stage: stage, on: root)
        try current()
        keyHighlights = try RecitalKeyHighlights(root: root)
        if let initialProgram, let initialID {
            try bind(initialProgram, id: initialID, at: session?.positionSeconds ?? 0)
        }
        metrics.loadSeconds = Self.seconds(started.duration(to: clock.now))
        complete = true
    }

    /// Bind a new program to the already imported entities. The old frame request
    /// cannot publish after the binding changes, including a switch to static preview.
    func bind(_ next: LoadedRecital?, id: UUID, at seconds: Double) throws {
        guard !stopped, performer != nil else { throw RecitalArchiveError.inconsistentSpatialAssets }
        if programID == id, motion != nil, next != nil { return }
        if let next {
            guard next.stage?.configurationSHA256 == stage.configurationSHA256 else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
        clearProgram()
        guard let next else { return }
        let nextMotion = try RecitalPianoMotion(performance: next.performance)
        let nextPose: RecitalPerformerPose?
        if let track = next.spatial?.motion.track {
            guard let imported, let assets = stage.assets else { throw RecitalCompleteMotionError.binding }
            nextPose = try RecitalPerformerPose(imported: imported, assets: assets, track: track)
        } else {
            if let clip = next.researchMotion {
                guard let imported, let assets = stage.assets else { throw RecitalCompleteMotionError.binding }
                nextPose = try RecitalPerformerPose(imported: imported, assets: assets, binding: clip.binding)
            } else {
                nextPose = nil
            }
        }
        program = next
        programID = id
        motion = nextMotion
        performerPose = nextPose
        do {
            try apply(at: seconds)
            root.components.set(RecitalFrameComponent(runtime: self))
        } catch {
            clearProgram()
            throw error
        }
    }

    #if os(macOS)
    func bind(_ replay: MacUnravelReplay, id: UUID, at seconds: Double) throws {
        guard !stopped, let imported, let assets = stage.assets,
              replay.stageSHA256 == stage.configurationSHA256 else { throw RecitalCompleteMotionError.binding }
        let pose = try RecitalPerformerPose(imported: imported, assets: assets, binding: replay.rotations.binding)
        clearProgram()
        referenceReplay = replay
        performerPose = pose
        motion = replay.keys
        programID = id
        do {
            try apply(at: seconds)
            root.components.set(RecitalFrameComponent(runtime: self))
        } catch {
            clearProgram()
            throw error
        }
    }
    #endif

    /// Release only music-specific state. Preserve model identity and GPU resources
    /// while the same stage is handed between the library and the recital volume.
    func clearProgram() {
        generation &+= 1
        request?.cancel()
        request = nil
        root.components.remove(RecitalFrameComponent.self)
        if performerPose != nil { restoreRestPose() }
        appliedClipPose = false
        program = nil
        #if os(macOS)
        referenceReplay = nil
        #endif
        programID = nil
        performerPose = nil
        motion = nil
        noteBeams?.root.removeFromParent()
        noteBeams = nil
        touchMarkers?.root.removeFromParent()
        touchMarkers = nil
        piano?.applyMechanics(depths: [Float](repeating: 0, count: 88), sustain: 0)
        keyHighlights?.apply(activeKeys: [])
    }

    func detachPresentation() {
        clearProgram()
        root.findEntity(named: RecitalScorePaper.entityName)?.removeFromParent()
        root.removeFromParent()
    }

    func requestFrame() {
        guard !stopped, let programID else { return }
        guard request == nil else { return }
        let currentGeneration = generation
        request = Task { [weak self] in
            guard let self else { return }
            defer { if generation == currentGeneration { request = nil } }
            guard let snapshot = await session?.spatialSnapshot(programID: programID),
                  !Task.isCancelled, !stopped, generation == currentGeneration else { return }
            do {
                try apply(at: snapshot.seconds)
            } catch {
                session?.spatialState = .closed
                session?.spatialError = error.localizedDescription
                session?.suspend()
                clearProgram()
                return
            }
            metrics.frames += 1
            metrics.lastMusicSeconds = snapshot.seconds
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        clearProgram()
        performer?.stopAllAnimations(recursive: true)
        root.children.removeAll()
        root.removeFromParent()
        piano = nil
        models.removeAll()
        imported = nil
        restTransforms.removeAll()
        keyHighlights = nil
        performer = nil
    }

    private func restoreRestPose() {
        guard let imported else { return }
        for (index, model) in imported.models.enumerated() {
            model.entity.jointTransforms = restTransforms[index]
            model.entity.components.set(model.component)
        }
    }

    private func apply(at seconds: Double) throws {
        guard seconds.isFinite, let motion else { return }
        #if os(macOS)
        if let replay = referenceReplay, let performerPose {
            try performerPose.apply(replay.pose(at: seconds))
            applyMechanics(motion, at: seconds)
            return
        }
        #endif
        guard let program else { return }
        if let track = program.spatial?.motion.track, let pose = try track.pose(at: seconds) {
            guard let performerPose else { throw RecitalCompleteMotionError.binding }
            try performerPose.apply(pose)
        }
        if let clip = program.researchMotion {
            if let pose = try clip.pose(at: seconds) {
                guard let performerPose else { throw RecitalCompleteMotionError.binding }
                try performerPose.apply(pose)
                appliedClipPose = true
            } else if appliedClipPose {
                restoreRestPose()
                appliedClipPose = false
            }
        }
        applyMechanics(motion, at: seconds)
        updateNoteBeams(at: seconds)
        updateTouches(at: seconds)
    }

    private func applyMechanics(_ motion: RecitalPianoMotion, at seconds: Double) {
        guard let piano else { return }
        #if os(macOS)
        var pressed: [Int: RecitalKeyCue] = [:]
        let depths = motion.keyDepths(at: seconds) { stroke in
            pressed[stroke.midi] = RecitalKeyCue(leftHand: stroke.leftHand)
        }
        #else
        let depths = motion.keyDepths(at: seconds)
        #endif
        piano.applyMechanics(depths: depths, sustain: motion.pedalDepth(at: seconds))
        #if os(macOS)
        keyHighlights?.apply(cues: pressed)
        #endif
    }

    func updateTouches(at seconds: Double) {
        guard session?.touchesEnabled == true, let program,
              let clip = program.researchMotion, clip.window.contains(seconds),
              let track = clip.touches, let piano else {
            touchMarkers?.root.removeFromParent()
            touchMarkers = nil
            return
        }
        if touchMarkers == nil {
            let markers = RecitalTouchMarkers()
            piano.entity.addChild(markers.root)
            touchMarkers = markers
        }
        touchMarkers?.apply(track.frame(at: seconds), program: program, keys: piano.keys)
    }

    func updateNoteBeams(at seconds: Double) {
        guard session?.noteBeamsEnabled == true, let motion, let program, let piano else {
            noteBeams?.root.removeFromParent()
            noteBeams = nil
            return
        }
        if noteBeams == nil {
            let beams = RecitalNoteBeams(keys: piano.keys)
            piano.entity.addChild(beams.root)
            noteBeams = beams
        }
        noteBeams?.apply(motion.strokes, at: seconds, until: program.duration)
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

struct RecitalFrameComponent: Component {
    let runtime: RecitalSpatialRuntime
}

@MainActor
struct RecitalFrameSystem: System {
    private static let query = EntityQuery(where: .has(RecitalFrameComponent.self))
    init(scene: Scene) {}
    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            entity.components[RecitalFrameComponent.self]?.runtime.requestFrame()
        }
    }
}
