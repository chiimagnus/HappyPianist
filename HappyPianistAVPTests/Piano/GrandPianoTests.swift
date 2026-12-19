import Foundation
import RecitalAssets
import RealityKit
import ScorePreparation
import simd
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
@MainActor
struct GrandPianoTests {
    private struct Contacts: Decodable {
        struct Key: Decodable {
            let midi: Int
            let pivot: [Double]
            let contactRest: [Double]
            let contactPressed: [Double]
        }
        let keys: [Key]
    }

    @Test func allEightyEightNativeKeysAreIndependentAndKeepTheirEntities() async throws {
        let stage = try await RecitalStageResources.bundled()
        let entity = try await Entity(contentsOf: stage.pianoURL)
        let piano = try GrandPiano(entity: entity, geometry: stage.geometry)
        let references = try JSONDecoder().decode(Contacts.self, from: Data(contentsOf: stage.geometryURL)).keys
        #expect(piano.keys.map { $0.1.midi } == Array(21...108))
        #expect(piano.keys.filter { $0.1.black }.count == 36)
        #expect(piano.keys.filter { !$0.1.black }.count == 52)
        let identities = piano.keys.map { ObjectIdentifier($0.0) }
        let locals = piano.keys.enumerated().map { index, key in
            simd_inverse(key.0.transformMatrix(relativeTo: entity))
                * SIMD4<Float>(SIMD3<Float>(references[index].contactRest.map(Float.init)), 1)
        }
        let dampers = try stage.geometry.dampers.action.map { spec in
            (try #require(entity.findEntity(named: spec.node)), spec)
        }

        func check(_ depths: [Float]) {
            piano.applyMechanics(depths: depths, sustain: 0)
            for (index, key) in piano.keys.enumerated() {
                let reference = references[index]
                let rest = SIMD3<Double>(reference.contactRest)
                let pressed = SIMD3<Double>(reference.contactPressed)
                let pivot = SIMD3<Double>(reference.pivot)
                let expected: SIMD3<Double>
                switch depths[index] {
                case 0: expected = rest
                case 1: expected = pressed
                default:
                    // The half-depth oracle is the authored endpoints' circular midpoint.
                    let radius = simd_length(SIMD2(rest.y - pivot.y, rest.z - pivot.z))
                    let chord = (rest + pressed) / 2 - pivot
                    let middle = simd_normalize(SIMD2(chord.y, chord.z)) * radius
                    expected = [rest.x, pivot.y + middle.x, pivot.z + middle.y]
                }
                let point = key.0.transformMatrix(relativeTo: entity) * locals[index]
                let actual = SIMD3<Double>(Double(point.x), Double(point.y), Double(point.z))
                #expect(simd_distance(actual, expected) < 0.000001,
                        "Authored contact for MIDI \(key.1.midi), depth \(depths[index])")
                #expect(entity.findEntity(named: key.1.node) === key.0)
            }
            for (damper, spec) in dampers {
                let depth = depths[spec.midi - 21]
                if depth == 0 || depth == 1 {
                    #expect(abs(damper.position.y - spec.restPosition[1] - stage.geometry.dampers.lift * depth) < 0.000001)
                } else {
                    #expect(damper.position.y >= spec.restPosition[1] - 0.000001)
                    #expect(damper.position.y <= spec.restPosition[1] + stage.geometry.dampers.lift + 0.000001)
                }
            }
        }

        for index in piano.keys.indices {
            for depth: Float in [0, 0.5, 1] {
                var depths = [Float](repeating: 0, count: 88)
                depths[index] = depth
                check(depths)
            }
        }
        for depths in [
            [Float](repeating: 0.5, count: 88),
            [Float](repeating: 1, count: 88),
            piano.keys.map { Float($0.1.black ? 1 : 0) },
            piano.keys.map { Float($0.1.black ? 0 : 1) },
            piano.keys.indices.map { Float($0 % 3) / 2 },
            [Float](repeating: 0, count: 88)
        ] {
            check(depths)
        }
        #expect(piano.entity === entity)
        #expect(piano.keys.map { ObjectIdentifier($0.0) } == identities)
    }

    @Test func allSixtyNineDampersShareKeyAndPedalLiftAndReset() async throws {
        let stage = try await RecitalStageResources.bundled()
        let entity = try await Entity(contentsOf: stage.pianoURL)
        let piano = try GrandPiano(entity: entity, geometry: stage.geometry)
        let mechanism = stage.geometry.dampers
        let dampers = try mechanism.action.map { spec in
            (try #require(entity.findEntity(named: spec.node)), spec)
        }
        let pedal = try #require(entity.findEntity(named: stage.geometry.sustain.node))
        let rest = dampers.map { $0.0.transform }
        #expect(dampers.map { $0.1.midi } == Array(21...89))

        func check(_ depths: [Float], sustain: Float, lifts: [Float]) {
            piano.applyMechanics(depths: depths, sustain: sustain)
            #expect(abs(pedal.orientation.angle - stage.geometry.sustain.maxAngle * sustain) < 0.00001)
            for (index, pair) in dampers.enumerated() {
                let (damper, spec) = pair
                #expect(abs(damper.position.y - spec.restPosition[1] - mechanism.lift * lifts[index]) < 0.000001)
                #expect(damper.position.x == rest[index].translation.x)
                #expect(damper.position.z == rest[index].translation.z)
                #expect(damper.scale == rest[index].scale)
                #expect(simd_distance(damper.orientation.vector, rest[index].rotation.vector) < 0.000001)
                #expect(entity.findEntity(named: spec.node) === damper)
            }
            #expect(entity.findEntity(named: stage.geometry.sustain.node) === pedal)
        }

        let zero = [Float](repeating: 0, count: 88)
        let middleKey = (mechanism.keyLiftStart + 1) / 2
        let middlePedal = (mechanism.pedalLiftStart + mechanism.pedalLiftEnd) / 2
        let keySamples: [(Float, Float)] = [(0, 0), (mechanism.keyLiftStart, 0), (middleKey, 0.5), (1, 1)]
        let pedalSamples: [(Float, Float)] = [
            (0, 0), (mechanism.pedalLiftStart, 0), (middlePedal, 0.5), (mechanism.pedalLiftEnd, 1), (1, 1)
        ]
        for (keyDepth, keyLift) in keySamples {
            for (pedalDepth, pedalLift) in pedalSamples {
                check([Float](repeating: keyDepth, count: 88), sustain: pedalDepth,
                      lifts: [Float](repeating: max(keyLift, pedalLift), count: 69))
            }
        }
        let halfPedalLift: Float
        if 0.5 <= mechanism.pedalLiftStart {
            halfPedalLift = 0
        } else if 0.5 >= mechanism.pedalLiftEnd {
            halfPedalLift = 1
        } else {
            halfPedalLift = (0.5 - mechanism.pedalLiftStart) / (mechanism.pedalLiftEnd - mechanism.pedalLiftStart)
        }
        check(zero, sustain: 0.5, lifts: [Float](repeating: halfPedalLift, count: 69))

        let mixed = (0..<88).map { index -> Float in
            switch index % 3 {
            case 0: return 0
            case 1: return middleKey
            default: return 1
            }
        }
        check(mixed, sustain: middlePedal, lifts: (0..<69).map { $0 % 3 == 2 ? 1 : 0.5 })
        check(mixed, sustain: 0, lifts: (0..<69).map { Float($0 % 3) / 2 })
        check(mixed, sustain: 1, lifts: [Float](repeating: 1, count: 69))
        check(zero, sustain: 0, lifts: [Float](repeating: 0, count: 69))
        #expect(piano.keys.allSatisfy { abs($0.0.orientation.angle) < 0.000001 })
        #expect(piano.entity === entity)
    }

    @Test func nativeBindingRejectsMissingAndMisplacedMechanisms() async throws {
        let stage = try await RecitalStageResources.bundled()
        let entity = try await Entity(contentsOf: stage.pianoURL)
        let names = [
            stage.geometry.keys[0].node, stage.geometry.keys[87].node,
            stage.geometry.sustain.node,
            stage.geometry.dampers.action[0].node, stage.geometry.dampers.action[68].node
        ]
        for name in names {
            let node = try #require(entity.findEntity(named: name))
            let parent = try #require(node.parent)
            node.removeFromParent()
            #expect(throws: GrandPiano.Failure.binding) {
                _ = try GrandPiano(entity: entity, geometry: stage.geometry)
            }
            parent.addChild(node)
            _ = try GrandPiano(entity: entity, geometry: stage.geometry)
        }
        for name in [names[0], names[2], names[3]] {
            let node = try #require(entity.findEntity(named: name))
            let original = node.transform
            node.position.x += 0.00005
            _ = try GrandPiano(entity: entity, geometry: stage.geometry)
            node.transform = original
            node.position.x += 0.0002
            #expect(throws: GrandPiano.Failure.binding) {
                _ = try GrandPiano(entity: entity, geometry: stage.geometry)
            }
            node.transform = original
            _ = try GrandPiano(entity: entity, geometry: stage.geometry)
        }
    }

    @Test func stageResolutionMapsInvalidPianoGeometryAfterHashValidation() async throws {
        let bundled = try #require(RecitalStageResources.bundledConfigurationURL)
        let directory = FileManager.default.temporaryDirectory.appending(path: "piano-geometry-\(UUID())")
        try FileManager.default.copyItem(at: bundled.deletingLastPathComponent(), to: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configurationURL = directory.appending(path: "configuration.json")
        let original = try RecitalStageResources.resolve(configurationURL: configurationURL, allowResearchMotions: true)
        let originalBytes = try Data(contentsOf: original.geometryURL)
        let configuration = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: configurationURL)) as? [String: Any])

        func writeGeometry(_ bytes: Data) throws {
            try bytes.write(to: original.geometryURL)
            var value = configuration
            // This private negative fixture tests the piano, without selecting an old motion identity.
            value.removeValue(forKey: "researchMotions")
            var piano = try #require(value["piano"] as? [String: Any])
            var reference = try #require(piano["geometry"] as? [String: Any])
            reference["sha256"] = RecitalStageResources.digest(bytes)
            piano["geometry"] = reference
            value["piano"] = piano
            try JSONSerialization.data(withJSONObject: value).write(to: configurationURL)
        }

        var invalid = try #require(JSONSerialization.jsonObject(with: originalBytes) as? [String: Any])
        invalid["version"] = 0
        let invalidBytes = try JSONSerialization.data(withJSONObject: invalid)
        let geometry = try JSONDecoder().decode(PianoGeometry.self, from: invalidBytes)
        #expect(throws: PianoGeometry.Failure.invalid) { try geometry.validate() }
        try writeGeometry(invalidBytes)
        #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            _ = try RecitalStageResources.resolve(configurationURL: configurationURL, allowResearchMotions: true)
        }

        try writeGeometry(Data("{".utf8))
        #expect(throws: DecodingError.self) {
            _ = try RecitalStageResources.resolve(configurationURL: configurationURL, allowResearchMotions: true)
        }
        try originalBytes.write(to: original.geometryURL)
        #expect(throws: RecitalArchiveError.hashMismatch(original.geometryURL.lastPathComponent)) {
            _ = try RecitalStageResources.resolve(configurationURL: configurationURL, allowResearchMotions: true)
        }
        try writeGeometry(originalBytes)
        let recovered = try RecitalStageResources.resolve(configurationURL: configurationURL, allowResearchMotions: true)
        #expect(recovered.configuration.physicalIdentity == original.configuration.physicalIdentity)
        #expect(recovered.geometry.keys.count == 88)
    }

    @Test func contactCaptureMapsOnlyPianoGeometryFailures() async throws {
        let stage = try await RecitalStageResources.bundled()
        let entity = try await Entity(contentsOf: stage.pianoURL)
        let invalid = try geometry(stage) { $0["version"] = 0 }
        await #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) {
            _ = try await RecitalPianoContactSurface(piano: entity, geometry: invalid)
        }
        try #require(entity.findEntity(named: stage.geometry.keys[0].node)).removeFromParent()
        await #expect(throws: RecitalPianoContactSurface.Failure.missingOrAmbiguousKey(21)) {
            _ = try await RecitalPianoContactSurface(piano: entity, geometry: stage.geometry)
        }
    }

    @Test func runtimeMapsPianoBindingFailureAndReleasesPartialStage() async throws {
        let stage = try await RecitalStageResources.bundled()
        let missing = try geometry(stage) { value in
            var keys = value["keys"] as! [[String: Any]]
            keys[0]["node"] = "missing_piano_key"
            value["keys"] = keys
        }
        try missing.validate()
        let session = RecitalSession(loader: RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService()),
                                     initiallyMuted: true)
        func runtime(geometry: PianoGeometry, pianoURL: URL) -> RecitalSpatialRuntime {
            let selected = LoadedRecitalStage(configuration: stage.configuration, configurationSHA256: stage.configurationSHA256,
                performerURL: stage.performerURL, pianoURL: pianoURL, geometryURL: stage.geometryURL,
                geometryBytes: stage.geometryBytes,
                geometry: geometry, assets: stage.assets, nativeImportContract: stage.nativeImportContract,
                rigURL: stage.rigURL)
            return RecitalSpatialRuntime(stage: selected, session: session)
        }
        let mismatch = runtime(geometry: missing, pianoURL: stage.pianoURL)
        await #expect(throws: RecitalArchiveError.inconsistentSpatialAssets) { try await mismatch.load() }
        #expect(mismatch.root.children.isEmpty)
        #expect(mismatch.models.isEmpty)
        #expect(mismatch.root.components[RecitalFrameComponent.self] == nil)

        let absent = runtime(geometry: stage.geometry,
                             pianoURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).usdz"))
        do {
            try await absent.load()
            Issue.record("Accepted a missing native piano asset")
        } catch {
            #expect(!(error is RecitalArchiveError))
        }
        #expect(absent.root.children.isEmpty)
        #expect(absent.models.isEmpty)
    }

    private func geometry(_ stage: LoadedRecitalStage, changing mutation: (inout [String: Any]) -> Void) throws -> PianoGeometry {
        var value = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: stage.geometryURL)) as? [String: Any])
        mutation(&value)
        return try JSONDecoder().decode(PianoGeometry.self, from: JSONSerialization.data(withJSONObject: value))
    }
}
