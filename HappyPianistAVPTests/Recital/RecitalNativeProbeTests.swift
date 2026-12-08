import Combine
import Darwin
import Diagnostics
import ImageIO
import Foundation
import Practice
import RealityKit
import SwiftUI
import Testing
import UIKit
@testable import HappyPianistAVP

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["R1_NATIVE_ASSET_PROBE"] == "1"))
struct RecitalNativeProbeTests {

    @MainActor @Test(arguments: ["warm", "night"])
    func actualRoomLightingAndPianoFollowTheClockAndRelease(_ atmosphere: String) async throws {
        let fixture = try await roomFixture(atmosphere)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader, diagnostics: InMemoryDiagnosticsReporter())
        session.setMuted(true)
        var samples: [[String: Any]] = []
        for cycle in 0..<3 {
            let before = try physicalFootprint()
            var sample = try await roomLifecycleCycle(fixture, session: session, atmosphere: atmosphere, cycle: cycle)
            // The helper has returned: its program, decoded image and UI host no longer affect this sample.
            sample["beforeBytes"] = before
            sample["releasedBytes"] = try physicalFootprint()
            samples.append(sample)
        }
        print("R1_ROOM_LIFECYCLE " + String(decoding: try JSONSerialization.data(
            withJSONObject: ["atmosphere": atmosphere, "samples": samples,
                "scope": "Actual resources and rendered two-note clock/lifecycle fixture; no accepted body motion, musical quality or device budget."],
            options: [.sortedKeys]), as: UTF8.self))
    }

    @MainActor
    private func roomLifecycleCycle(_ fixture: RecitalArchiveFixture, session: RecitalSession,
                                    atmosphere: String, cycle: Int) async throws -> [String: Any] {
        session.select(fixture.entry)
        try await waitForRecitalState({ session.canPlay }, timeout: .seconds(20))
        session.spatialState = .open
        let program = try #require(session.program)
        let spatial = try #require(program.spatial)
        #expect(spatial.motion == nil)
        let environment = try #require(spatial.environment)
        #expect(environment.radiance.width == 1_024 && environment.radiance.height == 512)
        #expect(environment.radiance.bitmapInfo.contains(.floatComponents))
        var runtime: RecitalSpatialRuntime? = try RecitalSpatialRuntime(program: program, session: session)
        try await runtime!.load()
        #expect(runtime!.metrics.modelCount == 22)
        #expect(runtime!.metrics.roomMeshCount == 79)
        #expect(runtime!.metrics.roomTriangleCount == 21_624)
        weak var room = runtime!.root.findEntity(named: "RecitalEnvironment")
        weak var lighting = runtime!.root.findEntity(named: "RecitalEnvironmentLighting")
        weak var radiance: EnvironmentResource?
        do {
            let node = try #require(lighting)
            let ibl = try #require(node.components[ImageBasedLightComponent.self])
            #expect(ibl.inheritsRotation && ibl.intensityExponent == 0)
            if case let .single(resource) = ibl.source { radiance = resource }
            #expect(radiance != nil)
            for model in models(in: runtime!.root) {
                #expect(model.components[ImageBasedLightReceiverComponent.self]?.imageBasedLight === node)
            }
        }
        let loaded = try physicalFootprint()
        runtime!.root.transform = Transform(scale: .init(repeating: 0.1), translation: [0, -0.12, 0])
        var window: UIWindow? = try host(runtime!.root, title: "Room \(atmosphere) / static J8 / two-note lifecycle fixture")
        weak var weakWindow = window
        weak var weakController = window?.rootViewController
        weak var weakRuntime = runtime
        weak var weakRoot = runtime?.root
        try await waitForRecitalState { (runtime?.metrics.frames ?? 0) > 5 }
        session.togglePlayback()
        try await waitForRecitalState { !session.isBusy && (runtime?.metrics.lastMusicSeconds ?? 0) > 0.1 }
        session.seek(to: 1.2)
        try await waitForRecitalState { !session.isBusy && (runtime?.metrics.lastMusicSeconds ?? 0) >= 1.2 }
        session.togglePlayback()
        try await waitForRecitalState { !session.isBusy && !session.isPlaying }
        session.seek(to: 2)
        try await waitForRecitalState { !session.isBusy && abs((runtime?.metrics.lastMusicSeconds ?? 0) - 2) < 0.001 }
        session.setRate(1.25)
        try await waitForRecitalState { !session.isBusy }
        session.togglePlayback()
        try await waitForRecitalState { !session.isBusy && (runtime?.metrics.lastMusicSeconds ?? 0) > 2.1 }
        let snapshot = try #require(await session.spatialSnapshot(programID: session.spatialProgramID))
        #expect(abs(runtime!.metrics.lastMusicSeconds - snapshot.seconds) < 0.1)
        let frameCount = runtime!.metrics.frames
        session.select(fixture.entry)
        try await waitForRecitalState { session.canPlay }
        runtime!.requestFrame(deltaTime: 1 / 60)
        await Task.yield()
        #expect(runtime!.metrics.frames == frameCount)
        runtime!.stop()
        runtime!.stop()
        #expect(runtime!.root.children.isEmpty && runtime!.models.isEmpty)
        #expect(runtime!.root.components[RecitalFrameComponent.self] == nil)
        let metrics = runtime!.metrics
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        runtime = nil
        await session.close()
        try await waitForRecitalState {
            weakRuntime == nil && weakRoot == nil && room == nil && lighting == nil && radiance == nil
                && weakWindow == nil && weakController == nil
        }
        return ["cycle": cycle, "loadedBytes": loaded, "frames": metrics.frames,
            "loadSeconds": metrics.loadSeconds, "snapshotMax": metrics.maximumSnapshotSeconds,
            "applyMax": metrics.maximumApplySeconds,
            "applyMean": metrics.totalApplySeconds / Double(max(1, metrics.frames)),
            "frameGapMax": metrics.maximumFrameGap, "skipped": metrics.skippedInFlight,
            "logicalOwnersReleased": true]
    }

    @MainActor @Test(arguments: ["task", "stop", "switch", "close"])
    func cancelledRoomLoadsNeverAttachOrRetainTheirOwners(_ trigger: String) async throws {
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader, diagnostics: InMemoryDiagnosticsReporter())
        session.setMuted(true)
        session.select(fixture.entry)
        try await waitForRecitalState({ session.canPlay }, timeout: .seconds(20))
        session.spatialState = .open
        var runtime: RecitalSpatialRuntime? = try RecitalSpatialRuntime(program: #require(session.program), session: session)
        weak var weakRuntime = runtime
        weak var weakRoot = runtime?.root
        var loading: Task<Void, Error>? = Task { try await runtime!.load() }
        await Task.yield()
        switch trigger {
        case "task": loading!.cancel()
        case "stop": runtime!.stop()
        case "switch": session.select(fixture.entry)
        default: await session.close()
        }
        do {
            try await loading!.value
            Issue.record("Cancelled or replaced runtime completed its load: \(trigger)")
        } catch is CancellationError {
        }
        #expect(runtime!.root.children.isEmpty && runtime!.models.isEmpty)
        #expect(runtime!.root.components[RecitalFrameComponent.self] == nil)
        loading = nil
        runtime = nil
        await session.close()
        try await waitForRecitalState { weakRuntime == nil && weakRoot == nil }
    }

    @MainActor @Test(arguments: ["missingRoom", "roomHash", "probeHash", "wrongDimensions", "fakeEXR", "missingProbe"])
    func roomArchiveRejectsBrokenResourcesBeforeRendering(_ mutation: String) async throws {
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let directory = fixture.directory.appendingPathComponent("spatial")
        let descriptor = directory.appendingPathComponent("spatial-assets.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: descriptor)) as? [String: Any])
        var environment = try #require(json["environment"] as? [String: Any])
        switch mutation {
        case "missingRoom": try FileManager.default.removeItem(at: directory.appendingPathComponent("room.usdz"))
        case "missingProbe": try FileManager.default.removeItem(at: directory.appendingPathComponent("room.exr"))
        case "roomHash":
            try Data("altered room".utf8).write(to: directory.appendingPathComponent("room.usdz"))
        case "probeHash":
            try Data("altered probe".utf8).write(to: directory.appendingPathComponent("room.exr"))
        case "wrongDimensions":
            environment["radianceWidth"] = 512
            environment["radianceHeight"] = 256
        default:
            let data = Data([0x76, 0x2f, 0x31, 0x01] + Array(repeating: UInt8(0), count: 40))
            try data.write(to: directory.appendingPathComponent("room.exr"))
            environment["radiance"] = ["file": "room.exr", "sha256": recitalTestHash(data)]
        }
        json["environment"] = environment
        let bytes = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        try bytes.write(to: descriptor)
        try setSpatialManifest(fixture.directory, data: bytes)
        await #expect(throws: (any Error).self) { _ = try await fixture.loader.load(fixture.entry) }
    }

    private let nativeImportContractDigest = "a9d38cc9abc25ddb774f2a9232d92ec918fa2a3dd9e5dcb817ba5221b3d5cb72"

    private func nativeImportContractData() throws -> Data {
        let root = try #require(Bundle.main.resourceURL).appendingPathComponent("R1NativeImportContracts.bundle")
        return try Data(contentsOf: root.appendingPathComponent("J8-warm-native-import-contract.json"))
    }

    @MainActor @Test func publicNativeBindingChecksReleaseEightFreshImports() async throws {
        let data = try nativeImportContractData()
        let contract = try RecitalNativeImportContract.verified(data: data, expectedSHA256: nativeImportContractDigest)
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spatial = try #require((try await fixture.loader.load(fixture.entry)).spatial)
        let references = ReadbackWeakReferences()
        let before = try physicalFootprint()
        var samples: [[String: Any]] = []
        for cycle in 0..<8 {
            var value = try await publicNativeBindingCycle(spatial, contract: contract, references: references)
            // The entity, prepared mapping and mesh wrapper are out of scope before the memory sample.
            try await waitForRecitalState { references.entity == nil && references.mesh == nil }
            try await Task.sleep(for: .milliseconds(50))
            value["cycle"] = cycle
            value["releasedBytes"] = try physicalFootprint()
            value["entityReleased"] = references.entity == nil
            value["meshWrapperReleased"] = references.mesh == nil
            samples.append(value)
        }
        print("R1_PUBLIC_NATIVE_BINDING_LIFECYCLE " + String(decoding: try JSONSerialization.data(
            withJSONObject: ["beforeBytes": before, "releasedBytes": try physicalFootprint(),
                "samples": samples, "contractSHA256": nativeImportContractDigest,
                "scope": "Eight fresh original J8 imports; actual public part, joint, rest and morph mapping checks; no contents getter, scene, audio, complete motion or device budget claim."],
            options: [.sortedKeys]), as: UTF8.self))
    }

    @MainActor
    private func publicNativeBindingCycle(_ spatial: LoadedRecitalSpatial, contract: RecitalNativeImportContract,
                                          references: ReadbackWeakReferences) async throws -> [String: Any] {
        let entity = try await Entity(contentsOf: spatial.performerURL)
        references.entity = entity
        let prepared = try contract.prepare(entity, assets: spatial.assets)
        #expect(prepared.models.count == 1 && prepared.partCount == 22 && prepared.morphGroupCount == 8)
        let model = try #require(prepared.models.first)
        references.mesh = model.entity.model?.mesh
        let jointCount = model.entity.jointNames.count
        let channelCount = prepared.models.reduce(0) { count, model in
            count + model.component.weightSet.reduce(0) { $0 + $1.weightNames.count }
        }
        #expect(jointCount == 61 && channelCount == 118)
        #expect(prepared.maximumRestWorldCoefficientError <= 0.0001)
        return ["modelEntities": prepared.models.count, "parts": prepared.partCount,
                "bones": jointCount, "morphGroups": prepared.morphGroupCount, "physicalChannels": channelCount,
                "maximumRestWorldCoefficientError": prepared.maximumRestWorldCoefficientError]
    }

    @Test func nativeImportContractRejectsUntrustedContractData() throws {
        let data = try nativeImportContractData()
        #expect(throws: (any Error).self) {
            _ = try RecitalNativeImportContract.verified(data: data, expectedSHA256: String(repeating: "0", count: 64))
        }
        #expect(throws: (any Error).self) {
            _ = try RecitalNativeImportContract.verified(data: Data(data.dropLast()), expectedSHA256: nativeImportContractDigest)
        }
        let accepted = try RecitalNativeImportContract.verified(data: data, expectedSHA256: nativeImportContractDigest)
        #expect(accepted.models.count == 1 && accepted.sourceMeshes.count == 22 && accepted.sourceJoints.count == 61)
    }

    @MainActor @Test func nativeImportContractRejectsSelfConsistentWrongArchiveAndRecovers() async throws {
        let contract = try RecitalNativeImportContract.verified(
            data: nativeImportContractData(), expectedSHA256: nativeImportContractDigest)
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let resource = try #require(Bundle.main.resourceURL).appendingPathComponent("R1RoomAssets.bundle/warm")
        let directory = fixture.directory.appendingPathComponent("spatial")
        let descriptorURL = directory.appendingPathComponent("spatial-assets.json")
        let originalDescriptor = try Data(contentsOf: descriptorURL)
        let wrongAsset = try Data(contentsOf: directory.appendingPathComponent("piano.usdz"))
        try wrongAsset.write(to: directory.appendingPathComponent("performer.usdz"))
        var descriptor = try #require(JSONSerialization.jsonObject(with: originalDescriptor) as? [String: Any])
        descriptor["performer"] = ["file": "performer.usdz", "sha256": recitalTestHash(wrongAsset)]
        let changed = try JSONSerialization.data(withJSONObject: descriptor, options: [.sortedKeys])
        try changed.write(to: descriptorURL)
        try setSpatialManifest(fixture.directory, data: changed)
        // Even matching archive-local hashes cannot authorize a different package.
        await #expect(throws: (any Error).self) { _ = try await fixture.loader.load(fixture.entry) }
        // Restore the original bytes and loader descriptor; the next actual import must remain usable.
        try FileManager.default.removeItem(at: directory.appendingPathComponent("performer.usdz"))
        try FileManager.default.copyItem(at: resource.appendingPathComponent("performer.usdz"),
                                        to: directory.appendingPathComponent("performer.usdz"))
        try originalDescriptor.write(to: descriptorURL)
        try setSpatialManifest(fixture.directory, data: originalDescriptor)
        let valid = try #require((try await fixture.loader.load(fixture.entry)).spatial)
        let references = ReadbackWeakReferences()
        _ = try await publicNativeBindingCycle(valid, contract: contract, references: references)
        try await waitForRecitalState { references.entity == nil && references.mesh == nil }
    }

    @MainActor @Test(arguments: ["entityName", "missingModel", "localRest", "materialCount", "partIdentity", "morphIdentity"])
    func nativeImportContractRejectsChangedBindingsAndRecovers(_ change: String) async throws {
        let contractData = try nativeImportContractData()
        let contract = try RecitalNativeImportContract.verified(
            data: contractData, expectedSHA256: nativeImportContractDigest)
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let spatial = try #require((try await fixture.loader.load(fixture.entry)).spatial)
        let references = ReadbackWeakReferences()
        try await rejectedPublicBindingCycle(spatial, contract: contract, contractData: contractData,
                                             change: change, references: references)
        try await waitForRecitalState { references.entity == nil && references.mesh == nil }
        _ = try await publicNativeBindingCycle(spatial, contract: contract, references: references)
        try await waitForRecitalState { references.entity == nil && references.mesh == nil }
        print("R1_NATIVE_CONTRACT_RECOVERY " + change)
    }

    @MainActor
    private func rejectedPublicBindingCycle(_ spatial: LoadedRecitalSpatial, contract: RecitalNativeImportContract,
                                            contractData: Data, change: String,
                                            references: ReadbackWeakReferences) async throws {
        let entity = try await Entity(contentsOf: spatial.performerURL)
        references.entity = entity
        let model = try #require(models(in: entity).first)
        references.mesh = model.model?.mesh
        var candidate = contract
        switch change {
        case "entityName": model.name = "UnreviewedModel"
        case "missingModel": model.model = nil
        case "localRest":
            var transforms = model.jointTransforms
            transforms[0].translation.x += 0.01
            model.jointTransforms = transforms
        case "materialCount":
            var component = try #require(model.model)
            component.materials = Array(component.materials.dropLast())
            model.model = component
        default:
            // Deliberately bypass the digest only inside this negative test to reach the actual SDK lookup/mapping gate.
            var document = try #require(JSONSerialization.jsonObject(with: contractData) as? [String: Any])
            var modelSpecs = try #require(document["models"] as? [[String: Any]])
            if change == "partIdentity" {
                var parts = try #require(modelSpecs[0]["parts"] as? [[String: Any]])
                parts[0]["partID"] = "UnreviewedPart"
                modelSpecs[0]["parts"] = parts
            } else {
                var groups = try #require(modelSpecs[0]["groups"] as? [[String: Any]])
                groups[0]["id"] = (try #require(groups[0]["id"] as? String)) + "-UnreviewedGroup"
                modelSpecs[0]["groups"] = groups
            }
            document["models"] = modelSpecs
            candidate = try JSONDecoder().decode(RecitalNativeImportContract.self,
                from: JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]))
            try candidate.validate(assets: spatial.assets)
        }
        #expect(throws: (any Error).self) { _ = try candidate.prepare(entity, assets: spatial.assets) }
        #expect(entity.scene == nil)
    }


    @MainActor @Test(arguments: ["missing", "wrongPin", "corrupt", "duplicate"])
    func nativeImportContractRejectsUnavailableIndependentResourcesAndRecovers(_ mutation: String) async throws {
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let contractData = try nativeImportContractData()
        let source = try #require(RecitalNativeImportContract.bundledSources().first)
        let temporary = fixture.directory.appendingPathComponent("independent-contract-test.json")
        if mutation != "missing" {
            try (mutation == "corrupt" ? Data(contractData.dropLast()) : contractData).write(to: temporary)
        }
        let candidate = RecitalNativeImportContract.Source(
            performerSHA256: source.performerSHA256, url: temporary,
            sha256: mutation == "wrongPin" ? String(repeating: "0", count: 64) : source.sha256)
        let loader = RecitalArchiveLoader(rootURL: fixture.directory,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()),
            nativeImportContractSources: mutation == "duplicate" ? [candidate, candidate] : [candidate])
        await #expect(throws: (any Error).self) { _ = try await loader.load(fixture.entry) }
        let spatial = try #require((try await fixture.loader.load(fixture.entry)).spatial)
        let contract = try #require(spatial.nativeImportContract)
        let references = ReadbackWeakReferences()
        _ = try await publicNativeBindingCycle(spatial, contract: contract, references: references)
        try await waitForRecitalState { references.entity == nil && references.mesh == nil }
    }

    @Test(arguments: ["piano", "pianoSource", "geometry", "duplicateMesh", "duplicateJoint", "missingMorph", "wrongParent"])
    func nativeImportContractRejectsChangedBoundMetadata(_ mutation: String) throws {
        let contract = try RecitalNativeImportContract.verified(
            data: nativeImportContractData(), expectedSHA256: nativeImportContractDigest)
        let url = try #require(Bundle.main.resourceURL)
            .appendingPathComponent("R1RoomAssets.bundle/warm/spatial-assets.json")
        let data = try Data(contentsOf: url)
        let original = try JSONDecoder().decode(RecitalSpatialAssets.self, from: data)
        try contract.validate(assets: original)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        switch mutation {
        case "piano", "geometry":
            var value = try #require(json[mutation] as? [String: Any])
            value["sha256"] = String(repeating: "0", count: 64)
            json[mutation] = value
        case "pianoSource": json["pianoSourceSha256"] = String(repeating: "0", count: 64)
        case "duplicateMesh", "missingMorph":
            var meshes = try #require(json["meshes"] as? [[String: Any]])
            if mutation == "duplicateMesh" { meshes[1] = meshes[0] }
            else {
                let index = try #require(meshes.firstIndex { (($0["morphChannels"] as? [Any])?.count ?? 0) > 0 })
                meshes[index]["morphChannels"] = []
            }
            json["meshes"] = meshes
        default:
            var joints = try #require(json["joints"] as? [[String: Any]])
            if mutation == "duplicateJoint" { joints[1] = joints[0] }
            else { joints[1]["parent"] = "UnknownParent" }
            json["joints"] = joints
        }
        let changed = try JSONDecoder().decode(RecitalSpatialAssets.self,
            from: JSONSerialization.data(withJSONObject: json))
        #expect(throws: (any Error).self) { try contract.validate(assets: changed) }
        try contract.validate(assets: original)
    }

    @MainActor @Test func nativeImportContractRejectsSelfConsistentWrongPianoAndRecovers() async throws {
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let directory = fixture.directory.appendingPathComponent("spatial")
        let descriptorURL = directory.appendingPathComponent("spatial-assets.json")
        let originalDescriptor = try Data(contentsOf: descriptorURL)
        let wrongAsset = try Data(contentsOf: directory.appendingPathComponent("performer.usdz"))
        try wrongAsset.write(to: directory.appendingPathComponent("piano.usdz"))
        var json = try #require(JSONSerialization.jsonObject(with: originalDescriptor) as? [String: Any])
        json["piano"] = ["file": "piano.usdz", "sha256": recitalTestHash(wrongAsset)]
        let changed = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        try changed.write(to: descriptorURL)
        try setSpatialManifest(fixture.directory, data: changed)
        await #expect(throws: (any Error).self) { _ = try await fixture.loader.load(fixture.entry) }
        let resource = try #require(Bundle.main.resourceURL).appendingPathComponent("R1RoomAssets.bundle/warm/piano.usdz")
        try FileManager.default.removeItem(at: directory.appendingPathComponent("piano.usdz"))
        try FileManager.default.copyItem(at: resource, to: directory.appendingPathComponent("piano.usdz"))
        try originalDescriptor.write(to: descriptorURL)
        try setSpatialManifest(fixture.directory, data: originalDescriptor)
        let spatial = try #require((try await fixture.loader.load(fixture.entry)).spatial)
        let references = ReadbackWeakReferences()
        _ = try await publicNativeBindingCycle(spatial, contract: #require(spatial.nativeImportContract), references: references)
        try await waitForRecitalState { references.entity == nil && references.mesh == nil }
    }

    @MainActor @Test(arguments: ["loadedOnly", "staticRuntime", "frameRuntime"])
    func runtimeStagesReportFootprintAfterTheirOwnersReturn(_ stage: String) async throws {
        let fixture = try await roomFixture("warm")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = RecitalSession(loader: fixture.loader, diagnostics: InMemoryDiagnosticsReporter())
        session.setMuted(true)
        var samples: [[String: Any]] = []
        for cycle in 0..<4 {
            let before = try physicalFootprint()
            var sample = try await runtimeStageCycle(stage, fixture: fixture, session: session)
            sample["cycle"] = cycle
            sample["beforeBytes"] = before
            sample["releasedBytes"] = try physicalFootprint()
            samples.append(sample)
        }
        print("R1_ROOM_RUNTIME_CONTROL " + String(decoding: try JSONSerialization.data(
            withJSONObject: ["stage": stage, "samples": samples,
                "scope": "Actual runtime load, lighting and paused frame controls; no accepted visual rendering, body motion or full performance."],
            options: [.sortedKeys]), as: UTF8.self))
    }

    @MainActor
    private func runtimeStageCycle(_ stage: String, fixture: RecitalArchiveFixture,
                                   session: RecitalSession) async throws -> [String: Any] {
        session.select(fixture.entry)
        try await waitForRecitalState({ session.canPlay }, timeout: .seconds(20))
        session.spatialState = .open
        var runtime: RecitalSpatialRuntime? = try RecitalSpatialRuntime(program: #require(session.program), session: session)
        try await runtime!.load()
        weak var weakRuntime = runtime
        weak var weakRoot = runtime?.root
        let loaded = try physicalFootprint()
        var updates = 0
        var window: UIWindow?
        weak var weakWindow: UIWindow?
        weak var weakController: UIViewController?
        if stage != "loadedOnly" {
            if stage == "staticRuntime" { runtime!.root.components.remove(RecitalFrameComponent.self) }
            runtime!.root.transform = Transform(scale: .init(repeating: 0.1), translation: [0, -0.12, 0])
            window = try host(runtime!.root, title: "Runtime stage control: " + stage)
            weakWindow = window
            weakController = window?.rootViewController
            try await waitForRecitalState { runtime?.root.scene != nil }
            let scene = try #require(runtime?.root.scene)
            let subscription = scene.subscribe(to: SceneEvents.Update.self) { _ in updates += 1 }
            try await waitForRecitalState({ updates >= 60 }, timeout: .seconds(20))
            subscription.cancel()
            if stage == "staticRuntime" { #expect(runtime!.metrics.frames == 0) }
            else { #expect(runtime!.metrics.frames > 0) }
        }
        let active = try physicalFootprint()
        let metrics = runtime!.metrics
        runtime!.stop()
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        runtime = nil
        await session.close()
        try await waitForRecitalState {
            weakRuntime == nil && weakRoot == nil && weakWindow == nil && weakController == nil
        }
        return ["loadedBytes": loaded, "activeBytes": active, "sceneUpdates": updates,
                "runtimeFrames": metrics.frames, "logicalOwnersReleased": true]
    }

    private func roomFixture(_ atmosphere: String) async throws -> RecitalArchiveFixture {
        let fixture = try await makeRecitalArchiveFixture()
        do {
            let resources = try #require(Bundle.main.resourceURL).appendingPathComponent("R1RoomAssets.bundle")
            let assets = resources.appendingPathComponent(atmosphere)
            let destination = fixture.directory.appendingPathComponent("spatial")
            try FileManager.default.copyItem(at: assets, to: destination)
            let geometry = try Data(contentsOf: destination.appendingPathComponent("piano-geometry.json"))
            let source = try Data(contentsOf: fixture.directory.appendingPathComponent("piano-geometry.json"))
            #expect(recitalTestHash(geometry) == recitalTestHash(source))
            let data = try Data(contentsOf: destination.appendingPathComponent("spatial-assets.json"))
            try setSpatialManifest(fixture.directory, data: data)
            return fixture
        } catch {
            try? FileManager.default.removeItem(at: fixture.directory)
            throw error
        }
    }

    private func setSpatialManifest(_ directory: URL, data: Data) throws {
        let file = directory.appendingPathComponent("manifest.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        manifest["spatial"] = ["file": "spatial/spatial-assets.json", "sha256": recitalTestHash(data)]
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: file)
    }

    private func physicalFootprint() throws -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        try #require(result == KERN_SUCCESS)
        return info.phys_footprint
    }


    @MainActor @Test func frozenRoomLoadsEveryMeshAndReleasesItsEntity() async throws {
        let url = try #require(Bundle.main.url(forResource: "room-probe", withExtension: "usdz"))
        struct Expected: Decodable {
            struct Mesh: Decodable { let triangles: Int; let positionsSHA256: String; let matrix: [Float] }
            let meshes: [String: Mesh]
        }
        let expectedURL = try #require(Bundle.main.url(forResource: "room-probe-expected", withExtension: "json"))
        let expected = try JSONDecoder().decode(Expected.self, from: Data(contentsOf: expectedURL))
        var checked = Set<String>()
        let clock = ContinuousClock(), started = clock.now
        var source: Entity? = try await Entity(contentsOf: url)
        let elapsed = started.duration(to: clock.now).components
        let loadedSeconds = Double(elapsed.attoseconds) / 1e18 + Double(elapsed.seconds)
        var rows: [[String: Any]] = []
        var meshCount = 0, triangles = 0, vertices = 0
        for entity in models(in: try #require(source)) {
            let component = try #require(entity.model)
            var path = entity.name
            var parent = entity.parent
            while let node = parent { path = node.name + "/" + path; parent = node.parent }
            let matrix = entity.transformMatrix(relativeTo: source)
            let name = try #require(entity.parent?.name)
            let specification = try #require(expected.meshes[name])
            #expect(checked.insert(name).inserted)
            let flatMatrix = (0..<4).flatMap { column in (0..<4).map { matrix[column][$0] } }
            #expect(zip(flatMatrix, specification.matrix).allSatisfy { abs($0 - $1) < 0.000001 })
            for mesh in component.mesh.contents.models {
                meshCount += 1
                let count = mesh.parts.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0) / 3 }
                let points = mesh.parts.reduce(0) { $0 + $1.positions.count }
                triangles += count
                vertices += points
                var corners: [Float] = []
                for part in mesh.parts {
                    let indices = try #require(part.triangleIndices)
                    let positions = part.positions.elements
                    for index in indices {
                        let point = positions[Int(index)]
                        corners.append(contentsOf: [point.x, point.y, point.z])
                    }
                }
                let cornerHash = corners.withUnsafeBytes { recitalTestHash(Data($0)) }
                #expect(count == specification.triangles)
                #expect(cornerHash == specification.positionsSHA256)
                rows.append(["path": path, "id": mesh.id, "triangles": count, "vertices": points,
                             "materials": component.materials.count, "parts": mesh.parts.count,
                             "jointCount": entity.jointNames.count, "trianglePositionsSHA256": cornerHash,
                             "matrix": (0..<4).flatMap { column in (0..<4).map { matrix[column][$0] } }])
            }
        }
        let report: [String: Any] = ["loadSeconds": loadedSeconds, "meshes": meshCount,
                                    "triangles": triangles, "vertices": vertices, "models": rows]
        print("R1_ROOM_IMPORT " + String(decoding: try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]), as: UTF8.self))
        #expect(meshCount == 79)
        #expect(triangles == 21_624)
        #expect(checked == Set(expected.meshes.keys))
        weak var released = source
        source = nil
        try await waitForRecitalState { released == nil }
    }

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
        let expectedMeshCount = try #require(program.spatial?.assets.meshes.count)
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
        #expect(runtime!.metrics.modelCount == expectedMeshCount)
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
        #expect(session.lastSpatialMetrics?.modelCount == expectedMeshCount)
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

@MainActor
private final class ReadbackWeakReferences {
    weak var entity: Entity?
    weak var mesh: MeshResource?
}

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["R1_NATIVE_ASSET_PROBE"] == "1"))
struct RecitalNativePoseDiagnosticTests {
    private final class NativePoseFixtureBundle: NSObject {}

    @MainActor @Test(arguments: ["window", "dynamic"])
    func samePreparedMappingAppliesEveryActualDiagnosticPose(_ variant: String) async throws {
        // The original diagnostic consumes only this frozen performer, its source metadata
        // and the independent import contract. It does not consume room, piano or audio objects.
        let directory = try #require(Bundle.main.resourceURL).appendingPathComponent("R1CompletePoseDiagnostic.bundle")
        let source = try #require(RecitalNativeImportContract.bundledSources().first {
            $0.performerSHA256 == "4b9a6ada82165c6db6ba7554d20f4b221ffd0ba409b0cd690485e0c3bfcb60cb"
        })
        let loading = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let data = try Data(contentsOf: directory.appendingPathComponent("spatial-assets.json"))
            guard recitalTestHash(data) == "3701fa061f37360e0967425201ec1d9aa5ea038cf2c6e6ff3cb785a200012e33" else {
                throw RecitalArchiveError.hashMismatch("diagnostic spatial-assets.json")
            }
            let assets = try JSONDecoder().decode(RecitalSpatialAssets.self, from: data)
            let performerURL = directory.appendingPathComponent("performer.usdz")
            guard recitalTestHash(try Data(contentsOf: performerURL)) == source.performerSHA256,
                  assets.performer.sha256 == source.performerSHA256 else {
                throw RecitalArchiveError.hashMismatch("diagnostic performer.usdz")
            }
            try Task.checkCancellation()
            let contract = try RecitalNativeImportContract.verified(
                data: Data(contentsOf: source.url), expectedSHA256: source.sha256)
            try contract.validate(assets: assets)
            return (assets, performerURL, contract)
        }
        let (assets, performerURL, contract) = try await withTaskCancellationHandler {
            try await loading.value
        } onCancel: { loading.cancel() }
        let references = ReadbackWeakReferences()
        let measured = try await actualDiagnosticPoseCycle(assets: assets, performerURL: performerURL,
            contract: contract, variant: variant, references: references)
        try await waitForRecitalState { references.entity == nil && references.mesh == nil }
        print("R1_PREPARED_ACTUAL_POSES " + String(decoding: try JSONSerialization.data(
            withJSONObject: measured, options: [.sortedKeys]), as: UTF8.self))
    }

    @MainActor
    private func actualDiagnosticPoseCycle(assets: RecitalSpatialAssets, performerURL: URL,
                                           contract: RecitalNativeImportContract, variant: String,
                                           references: ReadbackWeakReferences) async throws -> [String: Any] {
        let root = try #require(Bundle(for: NativePoseFixtureBundle.self)
            .url(forResource: "RecitalCompleteMotion", withExtension: "bundle"))
        let dynamic = variant == "dynamic"
        let motionData = try Data(contentsOf: root.appendingPathComponent("complete-\(variant)-motion.json"))
        let expectedData = try Data(contentsOf: root.appendingPathComponent("complete-\(variant)-expected.json"))
        #expect(recitalTestHash(motionData) == (dynamic
            ? "da9b52b014bef009aa236e42e3e0bec69fef6cadce7e17a6088aef6c86e6354d"
            : "d065d9d270c40d238e3f035dbdcef566d675251f21ae1d9429f643b449c84c67"))
        #expect(recitalTestHash(expectedData) == (dynamic
            ? "545e7c98893b0030b3e6c88440a3dd4464eb51796dc3369049919bedec4decd3"
            : "a1b24b56f30f92ddf8ab61b6828741519a3a8ba3b2bcdbc7b560f1935400bb91"))
        let document = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: motionData)
        // Frozen v4 poses remain direct native binding diagnostics, never a v5 motion track.
        let binding = document.binding
        let jointPaths = try binding.jointPaths()
        try document.validateBinding(assets)
        let expected = try JSONDecoder().decode([RecitalCompleteMotionDocument.Pose].self, from: expectedData)
        #expect(expected.count == (dynamic ? 19 : 13))
        #expect(throws: RecitalCompleteMotionError.unreviewed) { try document.validateQuality() }
        let entity = try await Entity(contentsOf: performerURL)
        references.entity = entity
        let prepared = try contract.prepare(entity, assets: assets)
        references.mesh = prepared.models.first?.entity.model?.mesh
        let consumer = try RecitalPerformerPose(imported: prepared, assets: assets, binding: binding)
        #expect(consumer.morphGroupCount == 8)
        let joints = Dictionary(uniqueKeysWithValues: jointPaths.enumerated().map { ($0.element, $0.offset) })
        let rows = Dictionary(uniqueKeysWithValues: binding.morphs.enumerated().map { ($0.element.source, $0.offset) })
        let specs = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.nativeID, $0) })
        var maximumMatrixError = 0.0
        var checkedWeights = 0
        for pose in expected {
            try consumer.apply(pose)
            for native in prepared.models {
                let actual = native.entity
                for (name, transform) in zip(actual.jointNames, actual.jointTransforms) {
                    let index = try #require(joints[name])
                    let expectedMatrix = pose.joints[index].matrix
                    for column in 0..<4 { for row in 0..<4 {
                        maximumMatrixError = max(maximumMatrixError,
                            abs(Double(transform.matrix[column][row]) - expectedMatrix[column][row]))
                    }}
                }
                let component = try #require(actual.components[BlendShapeWeightsComponent.self])
                for part in native.contract.parts {
                    let spec = try #require(specs[part.modelID])
                    guard !spec.morphChannels.isEmpty else { continue }
                    let row = try #require(rows[spec.source])
                    let group = try #require(component.weightSet.first { $0.id.hasPrefix(part.modelID + "/") })
                    let indexes = Dictionary(uniqueKeysWithValues: spec.morphChannels.enumerated().map { ($0.element.nativeName, $0.offset) })
                    for (name, weight) in zip(group.weightNames, group.weights) {
                        let channel = try #require(indexes[name])
                        #expect(weight.bitPattern == Float(pose.morphs[row][channel]).bitPattern)
                        checkedWeights += 1
                    }
                }
            }
        }
        #expect(maximumMatrixError <= 0.00001 && checkedWeights == expected.count * 118)
        let last = try #require(expected.last)
        let before = nativePoseSnapshot(prepared.models.map(\.entity))
        var brokenMorphs = last.morphs
        brokenMorphs[0][0] = .infinity
        #expect(throws: RecitalCompleteMotionError.shape) {
            try consumer.apply(.init(time: last.time, joints: last.joints, morphs: brokenMorphs))
        }
        #expect(nativePoseSnapshot(prepared.models.map(\.entity)) == before)
        return ["variant": variant, "poses": expected.count, "bones": 61, "morphGroups": 8,
                "checkedPhysicalWeights": checkedWeights, "maximumMatrixError": maximumMatrixError,
                "maximumRestWorldCoefficientError": consumer.maximumRestWorldCoefficientError,
                "scope": "Existing quality-blocked actual pose fixtures; complete native binding/application diagnostics only. Not a production recital, continuous performance or accepted rendering."]
    }

    @MainActor
    private func nativePoseSnapshot(_ models: [ModelEntity]) -> [[UInt32]] {
        models.map { model in
            var values = model.jointTransforms.flatMap { transform in
                (0..<4).flatMap { column in (0..<4).map { row in transform.matrix[column][row].bitPattern } }
            }
            if let component = model.components[BlendShapeWeightsComponent.self] {
                for group in component.weightSet { values.append(contentsOf: group.weights.map(\.bitPattern)) }
            }
            return values
        }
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
