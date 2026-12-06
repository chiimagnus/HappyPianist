import Foundation
import RealityKit
import simd

struct RecitalPianoMotion: Sendable {
    struct Stroke: Sendable {
        let midi: Int
        let start: Double
        let strike: Double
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
            let release = note.releaseStart ?? note.release
            guard (21...108).contains(note.midi), [start, release, end].allSatisfy(\.isFinite),
                  note.time.isFinite, note.release.isFinite, start >= 0, start < note.time,
                  release == note.release, release >= note.time, end > release else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            return Stroke(midi: note.midi, start: start, strike: note.time, release: release, end: end)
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
                depth = Self.smooth((seconds - stroke.start) / max(0.0000001, stroke.strike - stroke.start))
            } else if seconds <= stroke.release {
                depth = 1
            } else {
                depth = 1 - Self.smooth((seconds - stroke.release) / max(0.0000001, stroke.end - stroke.release))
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
        var maximumFrameGap = 0.0
        var totalSnapshotSeconds = 0.0
        var totalApplySeconds = 0.0
    }

    let root = Entity()
    private(set) var models: [ModelEntity] = []
    private(set) var metrics = Metrics()
    private let program: LoadedRecital
    private let programID: UUID
    private weak var session: RecitalSession?
    private let motion: RecitalPianoMotion
    private var keys: [(Entity, RecitalPianoGeometry.Key)] = []
    private var dampers: [(Entity, RecitalPianoGeometry.Dampers.Action)] = []
    private var pedal: Entity?
    private var performer: Entity?
    private var animation: AnimationPlaybackController?
    private var request: Task<Void, Never>?
    private var generation = 0
    private var stopped = false

    init(program: LoadedRecital, session: RecitalSession) throws {
        self.program = program
        programID = session.spatialProgramID
        self.session = session
        motion = try RecitalPianoMotion(performance: program.performance)
        root.name = "R1Recital"
    }

    func load() async throws {
        guard let spatial = program.spatial else { throw RecitalArchiveError.inconsistentSpatialAssets }
        let currentGeneration = generation
        let piano = try await Entity(contentsOf: spatial.pianoURL)
        try Task.checkCancellation()
        let performer = try await Entity(contentsOf: spatial.performerURL)
        try Task.checkCancellation()
        guard !stopped, generation == currentGeneration,
              session?.spatialProgramID == programID else { throw CancellationError() }
        let geometry = spatial.geometry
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
        var loadedMeshes = Set<String>()
        let expected = Dictionary(uniqueKeysWithValues: spatial.assets.joints.map { ($0.name, $0) })
        let expectedMeshes = Dictionary(uniqueKeysWithValues: spatial.assets.meshes.map { ($0.nativeID, $0) })
        func inspect(_ entity: Entity) throws {
            if let model = entity as? ModelEntity, !model.jointNames.isEmpty {
                guard model.jointNames.count == model.jointTransforms.count else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                let names = model.jointNames.map { String($0.split(separator: "/").last ?? "") }
                guard Set(names) == Set(expected.keys) else { throw RecitalArchiveError.inconsistentSpatialAssets }
                for (name, actual) in zip(names, model.jointTransforms) {
                    guard let joint = expected[name] else { throw RecitalArchiveError.inconsistentSpatialAssets }
                    let target = Transform(scale: SIMD3(joint.scale), rotation: simd_quatf(vector: SIMD4(joint.rotation)),
                                           translation: SIMD3(joint.translation))
                    try Self.checkMatrix(actual.matrix, expected: target.matrix)
                }
                guard let component = model.model else { throw RecitalArchiveError.inconsistentSpatialAssets }
                // ponytail: USD 的单骨架会被 RealityKit 合并为一个实体；按原生网格及全部三角形核销，不数实体。
                for mesh in component.mesh.contents.models {
                    guard let spec = expectedMeshes[mesh.id], loadedMeshes.insert(mesh.id).inserted,
                          mesh.parts.reduce(0, { $0 + ($1.triangleIndices?.count ?? 0) / 3 }) == spec.triangles,
                          mesh.parts.allSatisfy({ part in
                              part.positions.count > 0 && part.skeletonID != nil
                                  && component.materials.indices.contains(part.materialIndex)
                          }) else { throw RecitalArchiveError.inconsistentSpatialAssets }
                }
                models.append(model)
            }
            for child in entity.children { try inspect(child) }
        }
        try inspect(performer)
        guard loadedMeshes == Set(expectedMeshes.keys) else { throw RecitalArchiveError.inconsistentSpatialAssets }
        metrics.modelCount = loadedMeshes.count
        performer.stopAllAnimations(recursive: true)
        if let clip = spatial.assets.motion {
            guard let resource = performer.availableAnimations.first else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            // ponytail: 导入的组件可能只保留首组形态；按实际网格重建全部权重映射后再绑定同一动画。
            for model in models {
                guard let mesh = model.model?.mesh else { throw RecitalArchiveError.inconsistentSpatialAssets }
                model.components.set(BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh)))
            }
            let controller = performer.playAnimation(resource, startsPaused: true)
            controller.speed = 0
            controller.pause()
            guard abs(controller.duration - clip.duration) < 0.001 else {
                controller.stop()
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            animation = controller
        }
        self.performer = performer
        root.addChild(piano)
        root.addChild(performer)
        let light = DirectionalLight()
        light.light.intensity = 1_200
        light.look(at: [0, 0.8, -0.5], from: [-2, 4, 3], relativeTo: nil)
        root.addChild(light)
        setViewpoint(session?.spatialViewpoint ?? .audience)
        root.components.set(RecitalFrameComponent(runtime: self))
        apply(at: session?.positionSeconds ?? 0)
    }

    func setViewpoint(_ viewpoint: RecitalSession.SpatialViewpoint) {
        let angle: Float
        switch viewpoint {
        case .audience: root.position = [2.2, 0, -4.8]; angle = 2.4
        case .keyboard: root.position = [1.6, 0, -3.6]; angle = 0.2
        case .side: root.position = [2.0, 0, -4.2]; angle = .pi / 2
        }
        root.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
    }

    func requestFrame(deltaTime: Double) {
        metrics.maximumFrameGap = max(metrics.maximumFrameGap, deltaTime)
        guard !stopped else { return }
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
            apply(at: snapshot.seconds)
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
        generation &+= 1
        request?.cancel()
        request = nil
        root.components.remove(RecitalFrameComponent.self)
        animation?.stop()
        animation = nil
        performer?.stopAllAnimations(recursive: true)
        root.children.removeAll()
        root.removeFromParent()
        keys.removeAll()
        dampers.removeAll()
        models.removeAll()
        pedal = nil
        performer = nil
    }

    private func apply(at seconds: Double) {
        guard let spatial = program.spatial else { return }
        let depths = motion.keyDepths(at: seconds)
        let sustain = motion.pedalDepth(at: seconds)
        for (entity, key) in keys {
            entity.orientation = simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0])
        }
        pedal?.orientation = simd_quatf(angle: spatial.geometry.sustain.maxAngle * sustain, axis: [1, 0, 0])
        let mechanism = spatial.geometry.dampers
        let pedalLift = min(1, max(0, (sustain - mechanism.pedalLiftStart) / (mechanism.pedalLiftEnd - mechanism.pedalLiftStart)))
        for (entity, damper) in dampers {
            let keyLift = min(1, max(0, (depths[damper.midi - 21] - mechanism.keyLiftStart) / (1 - mechanism.keyLiftStart)))
            entity.position.y = damper.restPosition[1] + mechanism.lift * max(keyLift, pedalLift)
        }
        // ponytail: 初次挂入 Scene 可能恢复 playing；速率固定为零，姿态仅由音频源样本位置寻址。
        animation?.time = min(max(0, seconds), program.performance.duration)
        animation?.pause()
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
