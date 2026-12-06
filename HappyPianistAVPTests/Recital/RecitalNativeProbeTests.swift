import Diagnostics
import Foundation
import Practice
import RealityKit
import SwiftUI
import Testing
import UIKit
@testable import HappyPianistAVP

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["R1_NATIVE_ASSET_PROBE"] == "1"))
struct RecitalNativeProbeTests {
    @MainActor @Test func signedUSDWeightsRenderAgainstSeparateStaticReferences() async throws {
        let url = try #require(Bundle.main.url(forResource: "signed-probe", withExtension: "usdc"))
        let source = try await Entity(contentsOf: url)
        let root = Entity()
        var probes: [(ModelEntity, Float)] = []
        let weights: [Float] = [-0.5, 0, 0.5, 1, 1.5]
        for (column, weight) in weights.enumerated() {
            let native = source.clone(recursive: true)
            native.stopAllAnimations(recursive: true)
            let model = try #require(models(in: native).first)
            let mesh = try #require(model.model?.mesh)
            var component = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            var data = try #require(component.weightSet.first)
            #expect(data.weightNames == ["TranslatePositiveX"])
            data.weights[0] = weight
            component.weightSet.set(data)
            model.components.set(component)
            model.model?.materials = [UnlitMaterial(color: .green)]
            native.position = [Float(column - 2) * 0.4, 0.1, 0]
            root.addChild(native)
            let expected = ModelEntity(mesh: .generateBox(size: 0.1), materials: [UnlitMaterial(color: .blue)])
            expected.position = [Float(column - 2) * 0.4 + weight * 0.1, -0.1, 0]
            root.addChild(expected)
            probes.append((model, weight))
        }
        root.scale = .init(repeating: 0.35)
        let window = try host(root, title: "Signed USD: green actual / blue expected")
        defer { window.isHidden = true; window.rootViewController = nil; root.children.removeAll() }
        print("R1_SIGNED_PROBE_READY weights=-0.5,0,0.5,1,1.5; green=actual USD; blue=static expected")
        try await Task.sleep(for: .seconds(35))
        for (model, weight) in probes {
            let component = try #require(model.components[BlendShapeWeightsComponent.self])
            #expect(component.weightSet.first?.weights.first == weight)
            let bounds = model.visualBounds(relativeTo: root)
            print("R1_SIGNED_PROBE_VALUE weight=\(weight) visualCenter=\(bounds.center)")
        }
        // ponytail: 属性读回不能证明 GPU 未裁剪；需同时保留 Roamer 实际图像中的绿色／蓝色位置对照。
    }

    @MainActor @Test func fullNativeAssetsUseSampleClockAndReleaseTheirOwners() async throws {
        let directory = try #require(Bundle.main.resourceURL?.appendingPathComponent("R1Recitals.bundle"))
        let loader = RecitalArchiveLoader(rootURL: directory,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()))
        let entry = try #require(try await loader.catalog().first)
        let session = RecitalSession(loader: loader, diagnostics: InMemoryDiagnosticsReporter())
        session.setMuted(true)
        session.select(entry)
        try await waitForRecitalState({ session.canPlay }, timeout: .seconds(20))
        let program = try #require(session.program)
        session.spatialState = .open
        var runtime: RecitalSpatialRuntime? = try RecitalSpatialRuntime(program: program, session: session)
        do { try await runtime!.load() } catch {
            let native = try await Entity(contentsOf: #require(program.spatial?.performerURL))
            for model in models(in: native) {
                var path = model.name
                var parent = model.parent
                while let node = parent { path = node.name + "/" + path; parent = node.parent }
                print("R1_NATIVE_MODEL path=\(path) joints=\(model.jointNames.count) materials=\(model.model?.materials.count ?? 0) meshIDs=\(model.model?.mesh.contents.models.map(\.id) ?? [])")
            }
            throw error
        }
        #expect(runtime!.metrics.modelCount == 15)
        #expect(runtime!.models.allSatisfy { $0.jointNames.count == 61 })
        runtime!.root.transform = Transform(scale: .init(repeating: 0.2), translation: [0, -0.2, 0])
        let window = try host(runtime!.root, title: "R1 native source / clock / lifecycle probe")
        weak var weakRuntime = runtime
        weak var weakRoot = runtime?.root
        try await waitForRecitalState { (runtime?.metrics.frames ?? 0) > 5 }
        session.togglePlayback()
        try await waitForRecitalState { !session.isBusy && (runtime?.metrics.lastMusicSeconds ?? 0) > 0.1 }
        session.seek(to: 50)
        try await waitForRecitalState { !session.isBusy && (runtime?.metrics.lastMusicSeconds ?? 0) >= 50 }
        session.togglePlayback()
        try await waitForRecitalState { !session.isBusy && !session.isPlaying }
        session.seek(to: 120)
        try await waitForRecitalState { !session.isBusy && abs((runtime?.metrics.lastMusicSeconds ?? 0) - 120) < 0.001 }
        session.setRate(1.25)
        try await waitForRecitalState { !session.isBusy }
        session.togglePlayback()
        try await waitForRecitalState { !session.isBusy && (runtime?.metrics.lastMusicSeconds ?? 0) > 120.1 }
        let current = try #require(await session.spatialSnapshot(programID: session.spatialProgramID))
        #expect(abs(runtime!.metrics.lastMusicSeconds - current.seconds) < 0.1)
        let count = runtime!.metrics.frames
        session.select(entry)
        try await waitForRecitalState { session.canPlay }
        try await Task.sleep(for: .milliseconds(100))
        #expect(runtime!.metrics.frames == count)
        runtime!.stop()
        let metrics = runtime!.metrics
        print("R1_NATIVE_METRICS frames=\(metrics.frames) models=\(metrics.modelCount) snapshotMax=\(metrics.maximumSnapshotSeconds) snapshotMean=\(metrics.totalSnapshotSeconds / Double(max(1, metrics.frames))) applyMax=\(metrics.maximumApplySeconds) applyMean=\(metrics.totalApplySeconds / Double(max(1, metrics.frames))) frameGapMax=\(metrics.maximumFrameGap) skipped=\(metrics.skippedInFlight)")
        window.isHidden = true
        window.rootViewController = nil
        runtime = nil
        await session.close()
        try await waitForRecitalState { weakRuntime == nil && weakRoot == nil }
        #expect(session.lastSpatialMetrics?.modelCount == 15)
    }

    @MainActor @Test(arguments: ["motion-probe", "motion-glb-probe"])
    func pausedUSDAnimationSeeksWithoutAnIndependentClock(_ name: String) async throws {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: "usdz"))
        let expectedURL = try #require(Bundle.main.url(forResource: "motion-probe-expected", withExtension: "json"))
        let peaks = try JSONDecoder().decode([String: Float].self, from: Data(contentsOf: expectedURL))
        let source = try await Entity(contentsOf: url)
        source.stopAllAnimations(recursive: true)
        let skinned = models(in: source).filter { !$0.jointNames.isEmpty }
        let model = try #require(skinned.first)
        print("R1_ANIMATION_PROBE asset=\(name) models=\(skinned.count) resources=\(source.availableAnimations.count)")
        for entry in source.availableAnimations { describeAnimation(entry.definition) }
        for entity in skinned {
            let mesh = try #require(entity.model?.mesh)
            entity.components.set(BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh)))
        }
        let resource = try #require(source.availableAnimations.first)
        #expect(!source.availableAnimations.isEmpty)
        let resources = source.availableAnimations.map { String(describing: $0.name) + ":" + String(describing: type(of: $0.definition)) }
        print("R1_ANIMATION_RESOURCES \(resources)")
        let controller = source.playAnimation(resource, startsPaused: true)
        controller.speed = 0
        controller.pause()
        defer { controller.stop() }
        #expect(abs(controller.duration - 4) < 0.001)
        let pelvis = try #require(model.jointNames.firstIndex { $0.split(separator: "/").last == "pelvis" })
        let restX = model.jointTransforms[pelvis].translation.x
        let stage = presentationStage(source)
        let window = try host(stage, title: "Native USD paused seek: synthetic SDK probe")
        defer { window.isHidden = true; window.rootViewController = nil; source.removeFromParent() }
        for (seconds, offset) in [(0.0, Float(0)), (1, 0.05), (2, 0.1), (1, 0.05), (3, 0.05), (4, 0), (0, 0)] {
            print("R1_ANIMATION_BEFORE paused=\(controller.isPaused) playing=\(controller.isPlaying) valid=\(controller.isValid) speed=\(controller.speed)")
            controller.time = seconds
            controller.pause()
            try await waitForRecitalState {
                abs(model.jointTransforms[pelvis].translation.x - restX - offset) < 0.00001
            }
            let shapes = shapeValues(in: source)
            print("R1_ANIMATION_PROBE time=\(seconds) pelvisX=\(model.jointTransforms[pelvis].translation.x) shapes=\(shapes)")
            #expect(Set(shapes.map(\.0)) == Set(peaks.keys))
            for (name, weight) in shapes {
                let peak = try #require(peaks[name])
                #expect(abs(weight - peak * offset * 10) < 0.00001)
            }
            try await Task.sleep(for: .seconds(2))
            #expect(abs(controller.time - seconds) < 0.00001)
            #expect(abs(model.jointTransforms[pelvis].translation.x - restX - offset) < 0.00001)
        }
    }

    @MainActor @Test(arguments: ["original-performer", "split-performer", "glb-performer"])
    func sourceMaterialPartitionRendersWithoutDroppingMeshes(_ name: String) async throws {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: "usdz"))
        print("R1_MATERIAL_LOAD_BEGIN \(name)")
        let source = try await Entity(contentsOf: url)
        source.stopAllAnimations(recursive: true)
        var meshes = 0, triangles = 0
        for entity in models(in: source) {
            guard let model = entity.model else { continue }
            print("R1_MATERIAL_ENTITY asset=\(name) entity=\(entity.name) joints=\(entity.jointNames.count) materials=\(model.materials.count)")
            for mesh in model.mesh.contents.models {
                meshes += 1
                let count = mesh.parts.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0) / 3 }
                triangles += count
                print("R1_MATERIAL_MESH id=\(mesh.id) parts=\(mesh.parts.count) triangles=\(count)")
                for part in mesh.parts {
                    print("R1_MATERIAL_PART id=\(part.id) material=\(part.materialIndex) positions=\(part.positions.count) buffers=\(part.buffers.count) morphs=\(part.blendShapeNames.count)")
                    print("R1_BUFFER_NAMES \(part.buffers.keys.map { String(describing: $0) }.sorted())")
                }
            }
            let weights = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: model.mesh))
            let bindings = weights.weightSet.map { String(describing: $0.id) + ":" + $0.weightNames.joined(separator: ",") }
            print("R1_SHAPE_BINDINGS \(bindings)")
        }
        #expect(meshes == (name == "glb-performer" ? 16 : 15))
        #expect(triangles == 283_436)
        let stage = presentationStage(source)
        let window = try host(stage, title: "Native original material: " + name)
        print("R1_MATERIAL_READY asset=\(name) meshes=\(meshes) triangles=\(triangles)")
        defer { window.isHidden = true; window.rootViewController = nil; stage.children.removeAll() }
        try await Task.sleep(for: .seconds(8))
    }

    @MainActor @Test func directJointTransformsRemainAtTheAddressedPose() async throws {
        let url = try #require(Bundle.main.url(forResource: "original-performer", withExtension: "usdz"))
        let source = try await Entity(contentsOf: url)
        source.stopAllAnimations(recursive: true)
        let skinned = models(in: source).filter { !$0.jointNames.isEmpty }
        let rests = skinned.map(\.jointTransforms)
        let stage = presentationStage(source)
        let window = try host(stage, title: "Native direct bone addressing: synthetic SDK probe")
        defer { window.isHidden = true; window.rootViewController = nil; stage.children.removeAll() }
        let offsets: [Float] = [0, 0.1, -0.1, 0.05, 0]
        for offset in offsets {
            for (model, rest) in zip(skinned, rests) {
                var pose = rest
                let pelvis = try #require(model.jointNames.firstIndex { $0.split(separator: "/").last == "pelvis" })
                pose[pelvis].translation.x += offset
                model.jointTransforms = pose
            }
            print("R1_DIRECT_POSE offset=\(offset) models=\(skinned.count)")
            try await Task.sleep(for: .seconds(2))
            for (model, rest) in zip(skinned, rests) {
                let pelvis = try #require(model.jointNames.firstIndex { $0.split(separator: "/").last == "pelvis" })
                #expect(abs(model.jointTransforms[pelvis].translation.x - rest[pelvis].translation.x - offset) < 0.00001)
            }
        }
    }

    @MainActor private func describeAnimation(_ definition: any AnimationDefinition, depth: Int = 0) {
        print("R1_ANIMATION_DEFINITION depth=\(depth) name=\(definition.name) type=\(type(of: definition)) target=\(definition.bindTarget) duration=\(definition.duration)")
        if let group = definition as? AnimationGroup {
            for child in group.group { describeAnimation(child, depth: depth + 1) }
        } else if let view = definition as? AnimationView, let source = view.source {
            describeAnimation(source, depth: depth + 1)
        }
    }

    @MainActor private func shapeValues(in entity: Entity) -> [(String, Float)] {
        let own = entity.components[BlendShapeWeightsComponent.self]?.weightSet.flatMap {
            Array(zip($0.weightNames, $0.weights))
        } ?? []
        if !own.isEmpty { print("R1_ENTITY_SHAPES name=\(entity.name) model=\(entity is ModelEntity) values=\(own)") }
        return own + entity.children.flatMap { shapeValues(in: $0) }
    }

    @MainActor private func presentationStage(_ source: Entity) -> Entity {
        let wrapper = Entity()
        wrapper.addChild(source)
        let bounds = source.visualBounds(relativeTo: wrapper)
        print("R1_PRESENTATION_BOUNDS center=\(bounds.center) extents=\(bounds.extents)")
        wrapper.scale = .init(repeating: 0.23)
        wrapper.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        wrapper.position = -wrapper.orientation.act(bounds.center * 0.23)
        let stage = Entity()
        stage.addChild(wrapper)
        let light = DirectionalLight()
        light.light.intensity = 1_500
        light.look(at: [0, 0, 0], from: [-2, 4, 3], relativeTo: nil)
        stage.addChild(light)
        return stage
    }

    @MainActor private func host(_ entity: Entity, title: String) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: NativeProbeView(root: entity, title: title))
        window.frame = CGRect(x: 0, y: 0, width: 900, height: 650)
        window.makeKeyAndVisible()
        return window
    }

    @MainActor private func models(in root: Entity) -> [ModelEntity] {
        ((root as? ModelEntity).map { [$0] } ?? []) + root.children.flatMap { models(in: $0) }
    }
}

private struct NativeProbeView: View {
    let root: Entity
    let title: String
    var body: some View {
        VStack {
            Text(title).accessibilityIdentifier("R1NativeProbe")
            RealityView { content in content.add(root) }
        }
        .frame(width: 900, height: 650)
        .background(.black)
    }
}
