import Foundation
import MusicCore
import Practice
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
            guard let start = note.attackStart, let end = note.releaseEnd else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            let release = note.release
            guard (21...108).contains(note.midi), [start, release, end].allSatisfy(\.isFinite),
                  note.time.isFinite, note.release.isFinite, start >= 0, start < note.time,
                  release >= note.time, end > release else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            return Stroke(midi: note.midi, start: start, strike: note.time,
                          leftHand: note.performanceHandAssignment.hand == .left, release: release, end: end)
        }
        for midi in 21...108 {
            let ordered = strokes.filter { $0.midi == midi }.sorted { $0.strike < $1.strike }
            for pair in zip(ordered, ordered.dropFirst()) where pair.0.end > pair.1.start + 0.0000001 {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
        pedals = performance.pedals
    }

    func keyDepths(at seconds: Double) -> [Float] {
        var depths = [Float](repeating: 0, count: 88)
        guard seconds.isFinite else { return depths }
        for stroke in strokes where stroke.start <= seconds && seconds <= stroke.end {
            let depth: Double
            if seconds < stroke.strike {
                depth = Self.smooth((seconds - stroke.start) / (stroke.strike - stroke.start))
            } else if seconds <= stroke.release {
                depth = 1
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
        var skippedInFlight = 0
        var maximumSnapshotSeconds = 0.0
        var maximumApplySeconds = 0.0
        var lastMusicSeconds = 0.0
        var modelCount = 0
        var loadSeconds = 0.0
        var maximumFrameGap = 0.0
        var totalSnapshotSeconds = 0.0
        var totalApplySeconds = 0.0
    }

    let root = Entity()
    private(set) var models: [ModelEntity] = []
    private(set) var metrics = Metrics()
    private let stage: LoadedRecitalStage
    private var program: LoadedRecital?
    private var programID: UUID?
    private weak var session: RecitalSession?
    private var motion: RecitalPianoMotion?
    private weak var piano: Entity?
    private var noteBeams: RecitalNoteBeams?
    #if DEBUG
    private var touchMarkers: RecitalTouchMarkers?
    #endif
    private let geometry: RecitalPianoGeometry
    private var keys: [(Entity, RecitalPianoGeometry.Key)] = []
    private var dampers: [(Entity, RecitalPianoGeometry.Dampers.Action)] = []
    private var pedal: Entity?
    private var performer: Entity?
    private var imported: RecitalNativeImportContract.Prepared?
    private var restTransforms: [[Transform]] = []
    private var performerPose: RecitalPerformerPose?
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
        geometry = stage.geometry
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
        keys = try geometry.keys.map { spec in
            let entity = try Self.required(spec.node, in: piano)
            try Self.checkMatrix(entity.transformMatrix(relativeTo: piano),
                                 expected: Transform(translation: SIMD3(spec.pivot)).matrix)
            return (entity, spec)
        }
        pedal = try Self.required(geometry.sustain.node, in: piano)
        try Self.checkMatrix(pedal!.transformMatrix(relativeTo: piano),
                             expected: Transform(translation: SIMD3(geometry.sustain.pivot)).matrix)
        dampers = try geometry.dampers.action.map { spec in
            let entity = try Self.required(spec.node, in: piano)
            let expected = Transform(scale: .one, rotation: simd_quatf(angle: spec.rotationY, axis: [0, 1, 0]),
                                     translation: SIMD3(spec.restPosition))
            try Self.checkMatrix(entity.transformMatrix(relativeTo: piano), expected: expected.matrix)
            return (entity, spec)
        }
        if let contract = stage.nativeImportContract,
           let assets = stage.assets {
            let prepared = try contract.prepare(performer, assets: assets)
            imported = prepared
            models = prepared.models.map(\.entity)
            restTransforms = models.map(\.jointTransforms)
            metrics.modelCount = prepared.partCount
        } else {
            try RecitalStaticStage.validatePerformer(performer, stage: stage)
        }
        performer.stopAllAnimations(recursive: true)
        self.performer = performer
        self.piano = piano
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
            #if DEBUG
            if let clip = next.researchMotion {
                guard let imported, let assets = stage.assets else { throw RecitalCompleteMotionError.binding }
                nextPose = try RecitalPerformerPose(imported: imported, assets: assets, binding: clip.binding)
            } else {
                nextPose = nil
            }
            #else
            nextPose = nil
            #endif
        }
        program = next
        programID = id
        motion = nextMotion
        performerPose = nextPose
        do {
            try apply(at: max(next.researchPlaybackRange?.lowerBound ?? 0, seconds))
            root.components.set(RecitalFrameComponent(runtime: self))
        } catch {
            clearProgram()
            throw error
        }
    }

    /// Release only music-specific state. Preserve model identity and GPU resources
    /// while the same stage is handed between the library and the recital volume.
    func clearProgram() {
        generation &+= 1
        request?.cancel()
        request = nil
        root.components.remove(RecitalFrameComponent.self)
        if performerPose != nil, let imported {
            for (index, model) in imported.models.enumerated() {
                model.entity.jointTransforms = restTransforms[index]
                model.entity.components.set(model.component)
            }
        }
        program = nil
        programID = nil
        performerPose = nil
        motion = nil
        noteBeams?.root.removeFromParent()
        noteBeams = nil
        #if DEBUG
        touchMarkers?.root.removeFromParent()
        touchMarkers = nil
        #endif
        applyMechanics(depths: [Float](repeating: 0, count: 88), sustain: 0)
        keyHighlights?.apply(activeKeys: [])
    }

    func detachPresentation() {
        clearProgram()
        root.findEntity(named: RecitalScorePaper.entityName)?.removeFromParent()
        root.removeFromParent()
    }

    func requestFrame(deltaTime: Double) {
        metrics.maximumFrameGap = max(metrics.maximumFrameGap, deltaTime)
        guard !stopped, let programID else { return }
        guard request == nil else { metrics.skippedInFlight += 1; return }
        let currentGeneration = generation
        let clock = ContinuousClock()
        let start = clock.now
        request = Task { [weak self] in
            guard let self else { return }
            defer { if generation == currentGeneration { request = nil } }
            guard let snapshot = await session?.spatialSnapshot(programID: programID),
                  !Task.isCancelled, !stopped, generation == currentGeneration else { return }
            let snapshotSeconds = Self.seconds(start.duration(to: clock.now))
            metrics.maximumSnapshotSeconds = max(metrics.maximumSnapshotSeconds, snapshotSeconds)
            metrics.totalSnapshotSeconds += snapshotSeconds
            let applyStart = clock.now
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
            let applySeconds = Self.seconds(applyStart.duration(to: clock.now))
            metrics.maximumApplySeconds = max(metrics.maximumApplySeconds, applySeconds)
            metrics.totalApplySeconds += applySeconds
            metrics.lastMusicSeconds = snapshot.seconds
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        session?.recordSpatialMetrics(metrics)
        clearProgram()
        performer?.stopAllAnimations(recursive: true)
        root.children.removeAll()
        root.removeFromParent()
        keys.removeAll()
        dampers.removeAll()
        models.removeAll()
        imported = nil
        restTransforms.removeAll()
        keyHighlights = nil
        pedal = nil
        performer = nil
    }

    private func apply(at seconds: Double) throws {
        guard seconds.isFinite, let program, let motion else { return }
        if let track = program.spatial?.motion.track, let pose = try track.pose(at: seconds) {
            guard let performerPose else { throw RecitalCompleteMotionError.binding }
            try performerPose.apply(pose)
        }
        #if DEBUG
        if let clip = program.researchMotion {
            guard let performerPose, let pose = try clip.pose(at: seconds) else {
                throw RecitalCompleteMotionError.coverage
            }
            try performerPose.apply(pose)
        }
        #endif
        applyMechanics(depths: motion.keyDepths(at: seconds), sustain: motion.pedalDepth(at: seconds))
        updateNoteBeams(at: seconds)
        #if DEBUG
        updateTouches(at: seconds)
        #endif
    }

    #if DEBUG
    func updateTouches(at seconds: Double) {
        guard session?.touchesEnabled == true, let program,
              let track = program.researchMotion?.touches, let piano else {
            touchMarkers?.root.removeFromParent()
            touchMarkers = nil
            return
        }
        if touchMarkers == nil {
            let markers = RecitalTouchMarkers()
            piano.addChild(markers.root)
            touchMarkers = markers
        }
        touchMarkers?.apply(track.frame(at: seconds), program: program, keys: keys)
    }
    #endif

    func updateNoteBeams(at seconds: Double) {
        guard session?.noteBeamsEnabled == true, let motion, let program, let piano else {
            noteBeams?.root.removeFromParent()
            noteBeams = nil
            return
        }
        if noteBeams == nil {
            let beams = RecitalNoteBeams(keys: keys)
            piano.addChild(beams.root)
            noteBeams = beams
        }
        noteBeams?.apply(motion.strokes, at: seconds, until: program.researchPlaybackRange?.upperBound ?? program.duration)
    }

    private func applyMechanics(depths: [Float], sustain: Float) {
        for (entity, key) in keys {
            entity.orientation = simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0])
        }
        pedal?.orientation = simd_quatf(angle: geometry.sustain.maxAngle * sustain, axis: [1, 0, 0])
        let mechanism = geometry.dampers
        let pedalLift = min(1, max(0, (sustain - mechanism.pedalLiftStart) / (mechanism.pedalLiftEnd - mechanism.pedalLiftStart)))
        for (entity, damper) in dampers {
            let keyLift = min(1, max(0, (depths[damper.midi - 21] - mechanism.keyLiftStart) / (1 - mechanism.keyLiftStart)))
            entity.position.y = damper.restPosition[1] + mechanism.lift * max(keyLift, pedalLift)
        }
    }

    private static func required(_ name: String, in root: Entity) throws -> Entity {
        guard let entity = root.findEntity(named: name) else { throw RecitalArchiveError.inconsistentSpatialAssets }
        return entity
    }

    private static func checkMatrix(_ actual: simd_float4x4, expected: simd_float4x4) throws {
        for column in 0..<4 {
            guard simd_reduce_max(simd_abs(actual[column] - expected[column])) < 0.0001 else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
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
            entity.components[RecitalFrameComponent.self]?.runtime.requestFrame(deltaTime: context.deltaTime)
        }
    }
}
