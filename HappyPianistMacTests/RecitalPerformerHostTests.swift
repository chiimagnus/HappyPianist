import Foundation
import RealityKit
import RecitalAssets
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerHostTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_EXTERNAL_PERFORMER_USDZ"] != nil))
    func importsAnAuthorizedExternalModelInTheRealStage() async throws {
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
        let bundled = try await selection.presentation.loader.loadStage()
        let title = modelURL.deletingPathExtension().lastPathComponent
        let importing = try #require(selection.importRole(from: modelURL))
        await importing.value
        #expect(selection.errorMessage == nil)
        let role = try #require(selection.roles.first)
        #expect(selection.presentation.roleID == role.id)
        let selected = selection.presentation
        let stage = try await selected.loader.loadStage()
        let runtime = try await selected.session.acquireStage(owner: selected.id)
        let performer = try #require(runtime.performer)
        #expect(performer.parent?.name == "RecitalStageContent")
        #expect(runtime.performerTitle == title)
        #expect(RecitalStaticStage.inspectPerformer(performer) == contents)
        #expect(stage.configuration.piano == bundled.configuration.piano)
        #expect(stage.configuration.performer.seating == nil)
        #expect(stage.configuration.researchMotions == nil)
        #expect(stage.configuration.performer.model.sha256 == (try RecitalStageResources.fileDigest(modelURL, limit: 256 << 20)))
        let entry = try #require(await selected.loader.catalog().first)
        let recital = try await selected.loader.load(entry)
        try runtime.bind(recital, id: UUID(), at: 0)
        #expect(!recital.audioSequence.events.isEmpty)
        let restored = try #require(selection.select(nil))
        await restored.value
        #expect(selection.presentation.roleID == nil)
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
        let operation = try #require(selection.importRole(from: source))
        await operation.value
        #expect(selection.errorMessage == nil)
        let role = try #require(selection.roles.first)
        #expect(selection.presentation.roleID == role.id)
        #expect(role.modelName == "performer." + fileExtension)
        #expect(role.jointCount == 0)
        let stage = try await selection.presentation.loader.loadStage()
        #expect(stage.configuration.performer.model.file == role.modelName)
        #expect(stage.configuration.performer.seating == nil)
        await selection.presentation.session.retire()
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
        let source = try makeSource(in: directory, stage: bundled, title: "Custom Rain",
            jointCount: bundled.configuration.performer.jointCount)

        let importing = try #require(selection.importRole(from: source))
        await importing.value
        #expect(selection.errorMessage == nil)
        let imported = try #require(selection.roles.first)
        #expect(selection.presentation.roleID == imported.id)
        #expect(oldRuntime.root.children.isEmpty)

        let current = selection.presentation
        let staged = try await current.loader.loadStage()
        let runtime = try await current.session.acquireStage(owner: current.id)
        #expect(runtime.performerTitle == "Custom Rain")
        #expect(staged.configuration.piano == bundled.configuration.piano)
        #expect(staged.configuration.performer.binding == .staticPreview)
        #expect(staged.configuration.researchMotions == nil)
        #expect(staged.assets == nil)
        #expect(try keyPositions(in: runtime.root, geometry: staged.geometry) == oldKeys)
        let bench = try #require(runtime.root.findEntity(named: "bench"))
        let benchBounds = bench.visualBounds(relativeTo: runtime.root)
        #expect(abs(benchBounds.max.y - 0.44) < 0.001)
        let entry = try #require(await current.loader.catalog().first)
        let recital = try await current.loader.load(entry)
        try runtime.bind(recital, id: UUID(), at: 0)
        #expect(recital.spatial == nil)
        #expect(!recital.audioSequence.events.isEmpty)

        await current.session.retire()
        try FileManager.default.removeItem(at: source)
        let reopened = RecitalPerformerSelection(library: library, defaults: defaults)
        await reopened.restore()
        #expect(reopened.presentation.roleID == imported.id)
        let restored = reopened.presentation
        let restoredStage = try await restored.loader.loadStage()
        #expect(restoredStage.configurationSHA256 == staged.configurationSHA256)
        let switched = try #require(reopened.select(nil))
        await switched.value
        #expect(reopened.presentation.roleID == nil)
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
        for source in [badSeat, wrongSkeleton, symlink] {
            let rejected = try #require(selection.importRole(from: source))
            await rejected.value
            #expect(selection.errorMessage != nil)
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
        #expect(selection.presentation.id == previous.id)
        #expect(selection.roles.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: libraryRoot.path).isEmpty)
        await previous.session.retire()
    }

    private func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PerformerHost-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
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
