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
    private var programID: UUID?
    private weak var session: RecitalSession?
    private var motion: RecitalPianoMotion?
    private var piano: GrandPiano?
    private var noteBeams: RecitalNoteBeams?
    private(set) var performer: Entity?
    private var imported: RecitalNativeImportContract.Prepared?
    private var performerPose: RecitalPerformerPose?
    private var appliedClipPose = false
    private var appliedPedalDepth: Float?
    private var request: Task<Void, Never>?
    private var generation = 0
    private var stopped = false

    var presentationScale: Float { stage.configuration.presentation.scale }
    var performerTitle: String? { stage.configuration.performer.title }
    var performerLicense: String? { stage.configuration.performer.license }
    var handsFrontRotation: simd_quatf {
        // Put the far side (local −Z) toward the front of the volume after authored yaw.
        simd_quatf(angle: .pi - stage.configuration.presentation.yawRadians, axis: [0, 1, 0])
    }

    #if os(macOS)
    private(set) var performerDisplay: RecitalPerformerDisplay?

    func loadPerformerDisplay() async throws {
        guard performerDisplay == nil, stage.configuration.performer.id == "linqiu",
              let performer, let source = models.first else { return }
        performerDisplay = try await RecitalPerformerDisplay.load(performer: performer, source: source)
    }

    func selectPerformer(_ choice: RecitalPerformerDisplay.Choice) {
        performerDisplay?.select(choice)
    }

    var handsFraming: RecitalHandsFraming? {
        guard let piano, let low = piano.geometry.keys.first, let high = piano.geometry.keys.last,
              let white = piano.geometry.keys.first(where: { $0.midi == 60 }) else { return nil }
        let left = low.x - low.width / 2, right = high.x + high.width / 2
        let width = right - left
        let keyboard = SIMD3<Float>((left + right) / 2, white.top, (white.front + white.back) / 2)
        return RecitalHandsFraming(
            eye: piano.entity.convert(position: keyboard + [0, 0.83 * width, -1.56 * width], to: nil),
            target: piano.entity.convert(position: keyboard + [0, 0.09 * width, 0.09 * width], to: nil))
    }
    #endif

    private var savedPianoOpacity: [(entity: Entity, original: OpacityComponent?)] = []

    func setHandsFront(_ enabled: Bool) {
        if !enabled {
            for (entity, original) in savedPianoOpacity {
                if let original { entity.components.set(original) }
                else { entity.components.remove(OpacityComponent.self) }
            }
            savedPianoOpacity.removeAll()
            return
        }
        guard savedPianoOpacity.isEmpty, let piano else { return }
        // Fade only visual siblings of the keyboard; never fade piano's ancestor,
        // which also owns the keys and their overlays.
        let translucent = ["lid", "donor_Piano_Outer_Body", "donor_Piano_Base", "donor_Key_Slip",
                           "donor_Fall_Board", "donor_Inside_Rim_Case"]
        let clear = ["music_desk", "donor_Music_Shelf", "donor_Soundboard", "dampers",
                     "donor_Brass_Sound_Works_001", "donor_Brass_Sound_Works_002",
                     "stringwork_BassCopper", "stringwork_Brass", "stringwork_Steel",
                     "donor_Lid_Support_Prop", "donor_Lid_Prop_Hinge_Rod", "donor_Lid_Prop_Hinge_Bolt_Heads",
                     "donor_Lid_Prop_Hinge_Screws", "donor_Lip_Prop_Hinge"]
        for (names, opacity): ([String], Float) in [(translucent, 0.12), (clear, 0)] {
            for name in names {
                guard let entity = piano.entity.findEntity(named: name) else { continue }
                let original = entity.components[OpacityComponent.self]
                savedPianoOpacity.append((entity, original))
                entity.components.set(OpacityComponent(opacity: opacity * (original?.opacity ?? 1)))
            }
        }
    }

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
        } else {
            try RecitalStaticStage.validatePerformer(performer, stage: stage)
        }
        performer.stopAllAnimations(recursive: true)
        self.performer = performer
        if let sustainFoot = stage.sustainFoot, let imported, let assets = stage.assets {
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            try RecitalPerformerPose(imported: imported, assets: assets, binding: binding, sustainFoot: sustainFoot)
                .applyRest(sustain: 0)
        }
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
            nextPose = try RecitalPerformerPose(imported: imported, assets: assets, track: track, sustainFoot: stage.sustainFoot)
        } else if let clip = next.researchMotion {
            guard let imported, let assets = stage.assets else { throw RecitalCompleteMotionError.binding }
            nextPose = try RecitalPerformerPose(imported: imported, assets: assets, binding: clip.binding,
                                               sustainFoot: stage.sustainFoot)
        } else if let sustainFoot = stage.sustainFoot, let imported, let assets = stage.assets {
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            nextPose = try RecitalPerformerPose(imported: imported, assets: assets, binding: binding, sustainFoot: sustainFoot)
        } else {
            nextPose = nil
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

    /// Release only music-specific state. Preserve model identity and GPU resources
    /// while the same stage is handed between the library and the recital volume.
    func clearProgram() {
        generation &+= 1
        request?.cancel()
        request = nil
        root.components.remove(RecitalFrameComponent.self)
        if let performerPose {
            if stage.sustainFoot != nil { performerPose.applyRest(sustain: 0) }
            else { restoreRestPose() }
        }
        #if os(macOS)
        performerDisplay?.update()
        #endif
        appliedClipPose = false
        appliedPedalDepth = nil
        program = nil
        programID = nil
        performerPose = nil
        motion = nil
        noteBeams?.root.removeFromParent()
        noteBeams = nil
        piano?.applyMechanics(depths: [Float](repeating: 0, count: 88), sustain: 0)
        keyHighlights?.apply(activeKeys: [])
    }

    func detachPresentation() {
        setHandsFront(false)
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
        setHandsFront(false)
        clearProgram()
        performer?.stopAllAnimations(recursive: true)
        root.children.removeAll()
        root.removeFromParent()
        piano = nil
        models.removeAll()
        imported = nil
        keyHighlights = nil
        performer = nil
        #if os(macOS)
        performerDisplay = nil
        #endif
    }

    private func restoreRestPose() {
        guard let imported else { return }
        for model in imported.models {
            model.entity.jointTransforms = model.restTransforms
            model.entity.components.set(model.component)
        }
    }

    private func apply(at seconds: Double) throws {
        guard seconds.isFinite, let motion else { return }
        guard let program else { return }
        let sustain = motion.pedalDepth(at: seconds)
        let pose = try program.spatial?.motion.track.pose(at: seconds)
            ?? program.researchMotion?.pose(at: seconds)
        let restore = appliedClipPose || (stage.sustainFoot != nil && appliedPedalDepth != sustain)
        if let pose {
            guard let performerPose else { throw RecitalCompleteMotionError.binding }
            try performerPose.apply(pose, sustain: sustain)
        } else if restore {
            if let performerPose, stage.sustainFoot != nil {
                performerPose.applyRest(sustain: sustain)
            } else {
                restoreRestPose()
            }
        }
        appliedClipPose = pose != nil
        appliedPedalDepth = sustain
        #if os(macOS)
        if pose != nil || restore { performerDisplay?.update() }
        #endif
        applyMechanics(motion, at: seconds, sustain: sustain)
        updateNoteBeams(at: seconds)
    }

    private func applyMechanics(_ motion: RecitalPianoMotion, at seconds: Double, sustain: Float) {
        guard let piano else { return }
        #if os(macOS)
        var pressed: [Int: RecitalKeyCue] = [:]
        let depths = motion.keyDepths(at: seconds) { stroke in
            pressed[stroke.midi] = RecitalKeyCue(leftHand: stroke.leftHand)
        }
        #else
        let depths = motion.keyDepths(at: seconds)
        #endif
        piano.applyMechanics(depths: depths, sustain: sustain)
        #if os(macOS)
        keyHighlights?.apply(cues: pressed)
        #endif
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
