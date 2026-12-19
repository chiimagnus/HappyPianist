import Foundation
import RealityKit
import RecitalAssets
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerHostTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_EXTERNAL_PERFORMER_USDZ"] != nil))
    func importsAnAuthorizedExternalModelWithoutAssumingItsPosture() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_EXTERNAL_PERFORMER_USDZ"])
        let modelURL = URL(fileURLWithPath: path)
        let model = try await Entity(contentsOf: modelURL)
        let contents = RecitalStaticStage.inspectPerformer(model)
        #expect(contents.modelCount > 0)
        let bounds = model.visualBounds(relativeTo: nil)
        print("External model: \(modelURL.lastPathComponent), \(contents.modelCount) meshes, \(contents.jointCount) joints, bounds \(bounds)")

        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let library = RecitalPerformerLibrary(directory: directory.appending(path: "Library"))
        let selection = RecitalPerformerSelection(library: library, defaults: defaults)
        await selection.restore()
        let previous = selection.presentation
        let bundled = try await previous.loader.loadStage()
        let previousRuntime = try await previous.session.acquireStage(owner: previous.id)
        let importing = try #require(selection.importRole(from: modelURL))
        await importing.value
        #expect(selection.errorMessage == nil)
        #expect(selection.poseWarning == RecitalSeatFit.Failure.unprepared.localizedDescription)
        let role = try #require(selection.roles.first)
        #expect(role.jointCount == contents.jointCount)
        let raw = selection.presentation
        #expect(raw.id != previous.id)
        #expect(raw.roleID == role.id)
        #expect(previousRuntime.root.children.isEmpty)
        #expect(role.digest == (try RecitalStageResources.fileDigest(modelURL, limit: 256 << 20)))
        let rawRuntime = try await raw.session.acquireStage(owner: raw.id)
        let rawStage = try await raw.loader.loadStage()
        let rawPerformer = try #require(rawRuntime.performer)
        #expect(rawRuntime.seatWarning == .unprepared)
        #expect(rawStage.configuration.piano == bundled.configuration.piano)
        #expect(rawStage.configuration.performer.seating == nil)
        #expect(rawPerformer.parent?.name == "RecitalStageContent")
        #expect(RecitalStaticStage.inspectPerformer(rawPerformer) == contents)

        guard let prepared = ProcessInfo.processInfo.environment["HAPPYPIANIST_SEATED_PERFORMER_DIRECTORY"] else {
            await raw.session.retire()
            return
        }
        let activate = try #require(selection.importRole(from: URL(fileURLWithPath: prepared)))
        await activate.value
        #expect(selection.errorMessage == nil)
        #expect(selection.poseWarning == nil)
        let selected = selection.presentation
        #expect(selected.id != raw.id)
        #expect(rawRuntime.root.children.isEmpty)
        let stage = try await selected.loader.loadStage()
        let runtime = try await selected.session.acquireStage(owner: selected.id)
        let performer = try #require(runtime.performer)
        #expect(runtime.seatWarning == nil)
        #expect(performer.parent?.name == "RecitalStageContent")
        #expect(stage.seatFit != nil)
        let preparedRole = try #require(selection.roles.first(where: { $0.id == selected.roleID }))
        let preparedContents = RecitalStaticStage.inspectPerformer(performer)
        #expect(preparedContents.modelCount > 0)
        #expect(preparedContents.jointCount == preparedRole.jointCount)
        #expect(preparedContents.jointCount == (preparedRole.profile.jointCount ?? preparedRole.jointCount))
        if preparedContents.jointCount > 0 {
            func hasNativeSkin(_ entity: Entity) -> Bool {
                if let mesh = entity.components[ModelComponent.self]?.mesh {
                    let contents = mesh.contents
                    if !contents.skeletons.isEmpty,
                       contents.models.contains(where: { model in
                           model.parts.contains(where: { $0.jointInfluences != nil })
                       }) {
                        return true
                    }
                }
                return entity.children.contains(where: { hasNativeSkin($0) })
            }
            #expect(hasNativeSkin(performer))
        }
        #expect(stage.configuration.piano == bundled.configuration.piano)
        #expect(stage.configuration.performer.seating != nil)
        #expect(stage.configuration.researchMotions == nil)
        let restored = try #require(selection.select(nil))
        await restored.value
        #expect(selection.presentation.roleID == nil)
        #expect(selection.poseWarning == nil)
        #expect(runtime.root.children.isEmpty)
        await selection.presentation.session.retire()
    }

    @Test(arguments: ["usd", "usda"])
    func directlyImportsTextUSDWithoutARigOrConfig(extension fileExtension: String) async throws {
        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let source = directory.appending(path: "Static Preview.\(fileExtension)")
        try Data("""
        #usda 1.0
        (
            defaultPrim = "Fixture"
            metersPerUnit = 1
            upAxis = "Y"
        )
        def Xform "Fixture" {
            def Mesh "Platform" {
                int[] faceVertexCounts = [3]
                int[] faceVertexIndices = [0, 1, 2]
                point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]
                uniform token subdivisionScheme = "none"
            }
        }
        """.utf8).write(to: source)
        let library = RecitalPerformerLibrary(directory: directory.appending(path: "Library"))
        let selection = RecitalPerformerSelection(library: library, defaults: defaults)
        await selection.restore()
        let previous = selection.presentation
        let operation = try #require(selection.importRole(from: source))
        #expect(selection.importRole(from: source) == nil)
        await operation.value
        #expect(selection.errorMessage == nil)
        #expect(selection.poseWarning == RecitalSeatFit.Failure.unprepared.localizedDescription)
        let role = try #require(selection.roles.first)
        #expect(selection.roles.count == 1)
        let selected = selection.presentation
        #expect(selected.id != previous.id)
        #expect(selected.roleID == role.id)
        #expect(role.modelName == "performer." + fileExtension)
        #expect(role.jointCount == 0)
        let runtime = try await selected.session.acquireStage(owner: selected.id)
        #expect(runtime.seatWarning == .unprepared)
        await selected.session.retire()

        let reopened = RecitalPerformerSelection(library: library, defaults: defaults)
        await reopened.restore()
        #expect(reopened.errorMessage == nil)
        #expect(reopened.presentation.roleID == role.id)
        #expect(reopened.poseWarning == RecitalSeatFit.Failure.unprepared.localizedDescription)
        await reopened.presentation.session.retire()
    }

    @Test func importsRestoresAndSwitchesARealStageWithoutChangingThePiano() async throws {
        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let libraryRoot = directory.appending(path: "Library")
        let library = RecitalPerformerLibrary(directory: libraryRoot)
        let selection = RecitalPerformerSelection(library: library, defaults: defaults)
        await selection.restore()
        let previous = selection.presentation
        let bundled = try await previous.loader.loadStage()
        let oldRuntime = try await previous.session.acquireStage(owner: previous.id)
        let oldKeys = try keyPositions(in: oldRuntime.root, geometry: bundled.geometry)
        let source = try makeSeatedFixture(in: directory, stage: bundled)
        let entry = try #require(await previous.loader.catalog().first)
        let clock = ContinuousClock()
        let coldStart = clock.now
        let coldLoad = try #require(previous.session.select(entry))
        await coldLoad.value
        let coldDuration = coldStart.duration(to: clock.now)
        let oldMusic = try #require(previous.session.program)

        let importing = try #require(selection.importRole(from: source, activateOnSuccess: false))
        await importing.value
        #expect(selection.errorMessage == nil)
        #expect(selection.presentation.id == previous.id)
        #expect(selection.presentation.session.program?.entry == entry)
        #expect(!oldRuntime.root.children.isEmpty)
        let imported = try #require(selection.roles.first)
        await selection.select(imported)?.value
        #expect(selection.poseWarning == nil)
        #expect(selection.presentation.roleID == imported.id)
        #expect(oldRuntime.root.children.isEmpty)

        let current = selection.presentation
        let staged = try await current.loader.loadStage()
        let runtime = try await current.session.acquireStage(owner: current.id)
        #expect(runtime.seatWarning == nil)
        #expect(runtime.performerTitle == "Seat fixture")
        #expect(staged.configuration.piano == bundled.configuration.piano)
        #expect(staged.configuration.performer.binding == .staticPreview)
        #expect(staged.configuration.researchMotions == nil)
        #expect(staged.assets == nil)
        #expect(try keyPositions(in: runtime.root, geometry: staged.geometry) == oldKeys)
        let bench = try #require(runtime.root.findEntity(named: "bench"))
        let benchBounds = bench.visualBounds(relativeTo: runtime.root)
        #expect(abs(benchBounds.max.y - 0.44) < 0.001)
        #expect(current.initialArchive == entry)
        #expect(current.session.reusablePreparation?.prepared.performancePlan == oldMusic.prepared.performancePlan)
        let warmStart = clock.now
        let warmLoad = try #require(current.session.select(entry))
        await warmLoad.value
        let warmDuration = warmStart.duration(to: clock.now)
        let recital = try #require(current.session.program)
        print("Same score, cold prepare: \(coldDuration); role switch reuse: \(warmDuration)")
        try runtime.bind(recital, id: UUID(), at: 0)
        #expect(recital.stage?.configurationSHA256 == staged.configurationSHA256)
        #expect(recital.spatial == nil)
        #expect(!recital.audioSequence.events.isEmpty)
        #expect(recital.audioSequence.midiData == oldMusic.audioSequence.midiData)

        await current.session.retire()
        try FileManager.default.removeItem(at: source)
        let reopened = RecitalPerformerSelection(library: library, defaults: defaults)
        await reopened.restore()
        #expect(reopened.presentation.roleID == imported.id)
        #expect(reopened.poseWarning == nil)
        let restored = reopened.presentation
        let restoredStage = try await restored.loader.loadStage()
        #expect(restoredStage.configurationSHA256 == staged.configurationSHA256)
        let switched = try #require(reopened.select(nil))
        await switched.value
        #expect(reopened.presentation.roleID == nil)
        #expect(reopened.poseWarning == nil)
        #expect(try await reopened.presentation.loader.loadStage().configuration == bundled.configuration)
        await reopened.presentation.session.retire()
    }

    @Test func rejectedProfileAndNativeModelLeaveTheExistingStageAndLibraryIntact() async throws {
        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let libraryRoot = directory.appending(path: "Library")
        let library = RecitalPerformerLibrary(directory: libraryRoot)
        let selection = RecitalPerformerSelection(library: library, defaults: defaults)
        await selection.restore()
        let previous = selection.presentation
        let bundled = try await previous.loader.loadStage()
        let runtime = try await previous.session.acquireStage(owner: previous.id)
        let badSeat = try makeSource(in: directory, stage: bundled, title: "Bad seat",
            jointCount: bundled.configuration.performer.jointCount, height: 601)
        let wrongSkeleton = try makeSource(in: directory, stage: bundled, title: "Wrong joints",
            jointCount: bundled.configuration.performer.jointCount + 1)
        let symlink = try makeSource(in: directory, stage: bundled, title: "Outside model",
            jointCount: bundled.configuration.performer.jointCount)
        let link = symlink.appending(path: "performer.usdz")
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bundled.performerURL)
        let invalidModel = directory.appending(path: "Broken.usda")
        try Data("not a USD scene".utf8).write(to: invalidModel)
        for source in [badSeat, wrongSkeleton, symlink, invalidModel] {
            let rejected = try #require(selection.importRole(from: source))
            await rejected.value
            #expect(selection.errorMessage != nil)
            #expect(selection.poseWarning == nil)
            #expect(selection.presentation.id == previous.id)
            #expect(!runtime.root.children.isEmpty)
            #expect(selection.roles.isEmpty)
            #expect(try await library.load().roles.isEmpty)
            #expect(try FileManager.default.contentsOfDirectory(atPath: libraryRoot.path).isEmpty)
            selection.errorMessage = nil
        }
        let source = try makeSource(in: directory, stage: bundled, title: "Cancelled",
            jointCount: bundled.configuration.performer.jointCount)
        let cancelled = try #require(selection.importRole(from: source))
        selection.cancelChange()
        await cancelled.value
        #expect(selection.errorMessage == nil)
        #expect(selection.poseWarning == nil)
        #expect(selection.presentation.id == previous.id)
        #expect(selection.roles.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: libraryRoot.path).isEmpty)
        await previous.session.retire()
    }

    @Test func invalidSeatEvidenceWarnsButKeepsTheNewModelOnStage() async throws {
        let directory = try scratch()
        let suite = directory.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let library = RecitalPerformerLibrary(directory: directory.appending(path: "Library"))
        let selection = RecitalPerformerSelection(library: library, defaults: defaults)
        await selection.restore()
        let bundled = try await selection.presentation.loader.loadStage()
        let invalidContact = try makeSeatedFixture(in: directory, stage: bundled, title: "Invalid contact",
                                                   contactHeight: 0.449)
        let invalidDepth = try makeSeatedFixture(in: directory, stage: bundled, title: "Invalid depth",
                                                 contactDepth: 0.69)
        let staleModel = try makeSeatedFixture(in: directory, stage: bundled, title: "Stale model",
                                               modelHash: String(repeating: "1", count: 64))
        let stalePiano = try makeSeatedFixture(in: directory, stage: bundled, title: "Stale piano",
                                               pianoHash: String(repeating: "2", count: 64))
        let malformed = try makeSeatedFixture(in: directory, stage: bundled, title: "Unreadable seat proof")
        let malformedProfile = malformed.appending(path: "performer.json")
        var profile = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: malformedProfile)) as? [String: Any])
        profile["seatFit"] = ["leftSupport": "invalid"]
        try JSONSerialization.data(withJSONObject: profile).write(to: malformedProfile)
        let cases: [(URL, RecitalSeatFit.Failure)] = [
            (invalidContact, .surfaceMismatch), (invalidDepth, .outsideCushion),
            (staleModel, .surfaceMismatch), (stalePiano, .pianoChanged), (malformed, .unprepared)
        ]
        for (source, warning) in cases {
            let previous = selection.presentation
            let previousRuntime = try await previous.session.acquireStage(owner: previous.id)
            let importing = try #require(selection.importRole(from: source))
            await importing.value
            #expect(selection.errorMessage == nil)
            #expect(selection.poseWarning == warning.localizedDescription)
            let selected = selection.presentation
            #expect(selected.roleID != nil)
            #expect(selected.id != previous.id)
            #expect(previousRuntime.root.children.isEmpty)
            let runtime = try await selected.session.acquireStage(owner: selected.id)
            #expect(runtime.performerTitle == source.lastPathComponent)
            #expect(runtime.seatWarning == warning)
            #expect(try await selected.loader.loadStage().configuration.researchMotions == nil)
        }
        #expect(selection.roles.count == cases.count)
        await selection.presentation.session.retire()
    }

    private func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PerformerHost-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func makeSeatedFixture(in directory: URL, stage: LoadedRecitalStage, title: String = "Seat fixture",
                                   contactHeight: Double = 0.442, contactDepth: Double = 0.52,
                                   modelHash: String? = nil, pianoHash: String? = nil) throws -> URL {
        let source = directory.appending(path: title)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        let modelURL = source.appending(path: "performer.usda")
        try Data("""
        #usda 1.0
        (
            defaultPrim = "Fixture"
            metersPerUnit = 1
            upAxis = "Y"
        )
        def Xform "Fixture" {
            def Mesh "Contacts" {
                int[] faceVertexCounts = [3]
                int[] faceVertexIndices = [0, 1, 2]
                point3f[] points = [(-0.1, 0.442, 0.52), (0.1, 0.442, 0.52), (0, 0.6, 0.58)]
                uniform token subdivisionScheme = "none"
            }
        }
        """.utf8).write(to: modelURL)
        let modelDigest = try modelHash ?? RecitalStageResources.fileDigest(modelURL, limit: 256 << 20)
        try JSONSerialization.data(withJSONObject: [
            "version": 1, "title": title, "jointCount": 0, "license": "Synthetic test fixture",
            "seating": ["depthOffsetMM": -170, "seatHeightMM": 440],
            "seatFit": [
                "performerSHA256": modelDigest,
                "pianoModelSHA256": pianoHash ?? stage.configuration.piano.model.sha256,
                "pianoGeometrySHA256": stage.configuration.piano.geometry.sha256,
                "leftSupport": [-0.1, contactHeight, contactDepth],
                "rightSupport": [0.1, contactHeight, contactDepth]
            ]
        ]).write(to: source.appending(path: "performer.json"))
        return source
    }

    private func makeSource(in directory: URL, stage: LoadedRecitalStage, title: String,
                            jointCount: Int, height: Int = 440) throws -> URL {
        try makeSource(in: directory, modelURL: stage.performerURL, license: stage.configuration.performer.license,
                       title: title, jointCount: jointCount, height: height)
    }

    private func makeSource(in directory: URL, modelURL: URL, license: String, title: String,
                            jointCount: Int, height: Int = 440) throws -> URL {
        let source = directory.appending(path: title)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        try FileManager.default.copyItem(at: modelURL, to: source.appending(path: "performer.usdz"))
        try JSONSerialization.data(withJSONObject: [
            "version": 1, "title": title, "jointCount": jointCount,
            "license": license,
            "seating": ["depthOffsetMM": -170, "seatHeightMM": height]
        ]).write(to: source.appending(path: "performer.json"))
        return source
    }

    private func keyPositions(in root: Entity, geometry: PianoGeometry) throws -> [SIMD3<Float>] {
        try geometry.keys.map { key in
            let entity = try #require(root.findEntity(named: key.node))
            return entity.position(relativeTo: root)
        }
    }
}
