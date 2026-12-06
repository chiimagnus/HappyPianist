import Foundation
import RealityKit
import UIKit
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
            let release = note.release
            guard (21...108).contains(note.midi), [start, release, end].allSatisfy(\.isFinite),
                  note.time.isFinite, note.release.isFinite, start >= 0, start < note.time,
                  release >= note.time, end > release else {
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
        var roomMeshCount = 0
        var roomTriangleCount = 0
        var loadSeconds = 0.0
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
    private var performerPose: RecitalPerformerPose?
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
        let clock = ContinuousClock(), started = clock.now
        var complete = false
        defer { if !complete { stop() } }
        func current() throws {
            try Task.checkCancellation()
            guard !stopped, generation == currentGeneration,
                  session?.spatialProgramID == programID else { throw CancellationError() }
        }
        try current()
        let piano = try await Entity(contentsOf: spatial.pianoURL)
        try current()
        let performer = try await Entity(contentsOf: spatial.performerURL)
        try current()

        var room: Entity?, radiance: EnvironmentResource?
        if let environment = spatial.environment {
            room = try await Entity(contentsOf: environment.roomURL)
            try current()
            // The options overload requires visionOS 27; this async initializer supports our 26 deployment target.
            radiance = try await EnvironmentResource(equirectangular: environment.radiance, withName: nil)
            try current()
        }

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
        if let clip = spatial.motion {
            performerPose = try RecitalPerformerPose(models: models, assets: spatial.assets, track: clip.track)
        }
        self.performer = performer
        root.addChild(piano)
        root.addChild(performer)

        if let room, let radiance, let spec = spatial.assets.environment {
            var meshCount = 0, triangleCount = 0
            func inspectRoom(_ entity: Entity) throws {
                if let component = entity.components[ModelComponent.self] {
                    for mesh in component.mesh.contents.models {
                        meshCount += 1
                        for part in mesh.parts {
                            guard part.skeletonID == nil, part.positions.count > 0,
                                  component.materials.indices.contains(part.materialIndex) else {
                                throw RecitalArchiveError.inconsistentSpatialAssets
                            }
                            triangleCount += (part.triangleIndices?.count ?? 0) / 3
                        }
                    }
                }
                for child in entity.children { try inspectRoom(child) }
            }
            try inspectRoom(room)
            guard meshCount == spec.meshCount, triangleCount == spec.triangleCount else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            metrics.roomMeshCount = meshCount
            metrics.roomTriangleCount = triangleCount
            room.name = "RecitalEnvironment"
            root.addChild(room)
            let lighting = Entity()
            lighting.name = "RecitalEnvironmentLighting"
            lighting.position = [0, 1.1, -0.65]
            var ibl = ImageBasedLightComponent(source: .single(radiance), intensityExponent: 0)
            ibl.inheritsRotation = true
            lighting.components.set(ibl)
            root.addChild(lighting)
            func bindLight(_ entity: Entity) {
                if entity.components[ModelComponent.self] != nil {
                    entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lighting))
                }
                for child in entity.children { bindLight(child) }
            }
            // Receivers refer to a sibling light, never their owning root, so stop can release the complete graph.
            for entity in [room, piano, performer] { bindLight(entity) }
            func color(_ value: [Float]) throws -> UIColor {
                guard let space = CGColorSpace(name: CGColorSpace.linearSRGB),
                      let color = CGColor(colorSpace: space, components: value.map(CGFloat.init) + [1]) else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                return UIColor(cgColor: color)
            }
            let sun = DirectionalLight()
            sun.name = "RecitalSun"
            sun.light.color = try color(spec.sun.color)
            sun.light.intensity = spec.sun.intensity
            sun.shadow = .init(maximumDistance: 18, depthBias: 1)
            sun.look(at: SIMD3(spec.sun.target), from: SIMD3(spec.sun.position), relativeTo: root)
            root.addChild(sun)
            let accent = SpotLight()
            accent.name = "RecitalAccent"
            accent.light.color = try color(spec.accent.light.color)
            accent.light.intensity = spec.accent.light.intensity
            accent.light.innerAngleInDegrees = spec.accent.innerAngleDegrees
            accent.light.outerAngleInDegrees = spec.accent.outerAngleDegrees
            accent.light.attenuationRadius = spec.accent.attenuationRadius
            accent.look(at: SIMD3(spec.accent.light.target), from: SIMD3(spec.accent.light.position), relativeTo: root)
            root.addChild(accent)
        } else {
            let light = DirectionalLight()
            light.light.intensity = 1_200
            light.look(at: [0, 0.8, -0.5], from: [-2, 4, 3], relativeTo: nil)
            root.addChild(light)
        }

        setViewpoint(session?.spatialViewpoint ?? .audience)
        root.components.set(RecitalFrameComponent(runtime: self))
        try apply(at: session?.positionSeconds ?? 0)
        metrics.loadSeconds = Self.seconds(started.duration(to: clock.now))
        complete = true
    }

    func setViewpoint(_ viewpoint: RecitalSession.SpatialViewpoint) {
        root.transform = Self.viewpointTransform(viewpoint)
    }

    static func viewpointTransform(_ viewpoint: RecitalSession.SpatialViewpoint) -> Transform {
        let eye: SIMD3<Float>, target: SIMD3<Float>
        switch viewpoint {
        case .audience: eye = [3.8, 0, 2.9]; target = [0, 0, -0.64]
        case .keyboard: eye = [2.4, 0, 1.8375]; target = [0, 0, 0.075]
        case .side: eye = [1.7, 0, -0.24]; target = [0, 0, 0.55]
        }
        // Use source room positions only in the floor plane. The system retains the user's actual height and head pose.
        let rotation = simd_quatf(angle: -atan2(eye.x - target.x, eye.z - target.z), axis: [0, 1, 0])
        return Transform(rotation: rotation, translation: -rotation.act(eye))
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
            do {
                try apply(at: snapshot.seconds)
            } catch {
                session?.spatialError = error.localizedDescription
                session?.suspend()
                stop()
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
        generation &+= 1
        request?.cancel()
        request = nil
        root.components.remove(RecitalFrameComponent.self)
        performerPose = nil
        performer?.stopAllAnimations(recursive: true)
        root.children.removeAll()
        root.removeFromParent()
        keys.removeAll()
        dampers.removeAll()
        models.removeAll()
        pedal = nil
        performer = nil
    }

    private func apply(at seconds: Double) throws {
        guard seconds.isFinite, let spatial = program.spatial else { return }
        if let track = spatial.motion?.track, let pose = track.pose(at: seconds) {
            guard let performerPose else { throw RecitalCompleteMotionError.binding }
            try performerPose.apply(pose)
        }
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
