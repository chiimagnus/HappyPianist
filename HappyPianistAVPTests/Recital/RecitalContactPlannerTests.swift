import Combine
import Foundation
import Practice
import RealityKit
import SwiftUI
import Testing
import UIKit
import simd
@testable import HappyPianistAVP

/// The historical file is only a failed geometry seed. Current notes, gates, caps and
/// every acceptance measurement come from this native import and current performance.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["R1_NATIVE_CONTACT_PROBE"] == "1"))
struct RecitalContactPlannerTests {
    private struct Seed: Decodable, Sendable {
        struct Binding: Decodable, Sendable {
            struct Morph: Decodable, Sendable { let mesh: String; let names: [String] }
            let joints: [RecitalCompleteMotionDocument.Binding.Joint]
            let morphs: [Morph]
        }
        let binding: Binding
        let frames: [RecitalCompleteMotionDocument.Pose]
    }

    private struct Capture: Encodable, Sendable {
        struct Part: Encodable, Sendable {
            let id: String
            let hand: String
            let positions: [[Double]]
            let triangles: [UInt32]
        }
        struct Contact: Encodable, Sendable {
            let ids: [String]
            let midi: Int
            let hand: String
            let finger: Int
            let part: Int
            let triangle: Int
            let barycentric: [Double]
            let position: [Double]
            let normal: [Double]
            let distanceMeters: Double
            let signedNormalGapMeters: Double
            let projectionInside: Bool
            let normalDot: Double
        }
        struct Parameter: Encodable, Sendable {
            let joint: String
            let axis: [Double]
            let range: [Double]
            let initial: Double
            let final: Double
        }
        /// Numerical search steps only; these are not a continuous performance trajectory.
        struct Step: Encodable, Sendable {
            struct Block: Encodable, Sendable {
                let parameterIndices: [Int]
                let acceptedFraction: Double
                let backtrackingReductions: Int
                let materialStepRejections: Int
                let maximumRejectedMaterialPointIndex: Int?
                let maximumRejectedMaterialStepMeters: Double?

                init(_ value: PianoHandContactSolver.BlockStepTrace) {
                    parameterIndices = value.parameterIndices
                    acceptedFraction = value.acceptedFraction
                    backtrackingReductions = value.backtrackingReductions
                    materialStepRejections = value.materialStepRejections
                    maximumRejectedMaterialPointIndex = value.maximumRejectedMaterialPointIndex
                    maximumRejectedMaterialStepMeters = value.maximumRejectedMaterialStepMeters
                }
            }

            let iteration: Int
            let damping: Double
            let quadraticStep: [Double]
            let quadraticIterations: Int
            let maximumNormalizedKKTResidual: Double
            let values: [Double]
            let blocks: [Block]
            let sharedBacktrackingTrials: Int
            let materialStepRejections: Int
            let maximumRejectedMaterialPointIndex: Int?
            let maximumRejectedMaterialStepMeters: Double?
            let objectiveBefore: Double
            let objectiveAfter: Double

            init(_ value: PianoHandContactSolver.StepTrace) {
                iteration = value.iteration
                damping = value.damping
                quadraticStep = value.quadraticStep
                quadraticIterations = value.quadraticIterations
                maximumNormalizedKKTResidual = value.maximumNormalizedKKTResidual
                values = value.values
                blocks = value.blocks.map(Block.init)
                sharedBacktrackingTrials = value.sharedBacktrackingTrials
                materialStepRejections = value.materialStepRejections
                maximumRejectedMaterialPointIndex = value.maximumRejectedMaterialPointIndex
                maximumRejectedMaterialStepMeters = value.maximumRejectedMaterialStepMeters
                objectiveBefore = value.objectiveBefore
                objectiveAfter = value.objectiveAfter
            }
        }
        struct Progress: Encodable, Sendable {
            let pass: Int
            let clearanceGroupCount: Int
            let materialPointCount: Int
            let iterations: Int
            let termination: String
            let values: [Double]
            let objective: Double
            let maximumContactDistanceMeters: Double
            let maximumNormalViolation: Double
            let minimumSearchMarginLowerBoundMeters: Double?
            let maximumClearanceDeficitMeters: Double
            let maximumUpwardRecoveryMeters: Double
            let steps: [Step]
            let contactDistancesMeters: [Double]
            let contactProjectionsInside: [Bool]
            let violatingTriangles: Int
            let unresolvedTriangles: Int
        }
        struct Influence: Encodable, Sendable {
            let joint: Int
            let localPosition: [Double]
            let weight: Double

            init(_ value: PianoHandKinematics.Influence) {
                joint = value.joint
                localPosition = [value.localPosition.x, value.localPosition.y, value.localPosition.z, value.localPosition.w]
                weight = value.weight
            }
        }
        struct BaseJoint: Encodable, Sendable {
            let parent: Int?
            let translation: [Double]
            let rotation: [Double]
            let scale: [Double]
        }
        struct SearchGroup: Encodable, Sendable {
            let membershipIndex: Int
            let capIndex: Int
        }
        struct SearchCap: Encodable, Sendable {
            let midi: Int
            let triangles: [[[Double]]]
        }
        struct LastSearchInput: Encodable, Sendable {
            let scope: String
            let pass: Int
            /// Native skin joint order; base-joint rotations are xyzw.
            let jointNames: [String]
            let baseJoints: [BaseJoint]
            let initialValues: [Double]
            /// Actual solver input, 16 column-major Doubles with canonical affine bottom row.
            let modelToContact: [Double]
            /// Prefix is flattened in captured parts/vertex order; remaining points are actual appended witnesses.
            let originalMaterialPointCount: Int
            let materialPoints: [[Influence]]
            let memberships: [[Int]]
            let groups: [SearchGroup]
            /// Same source triangles and order used to construct the actual search caps.
            let caps: [SearchCap]
        }
        struct Pin: Encodable, Sendable {
            let joint: String
            let position: [Float]
            let expected: [Float]
            let errorMeters: Double
        }
        let scope: String
        let performerSHA256: String
        let pianoSHA256: String
        let performanceSHA256: String
        let seedSHA256: String
        let time: Double
        let keyDepths: [Float]
        let keyLocalToPianoMatrices: [[Double]]
        let jointNames: [String]
        let jointLocalMatrices: [[Float]]
        let modelToPiano: [Float]
        let morphWeights: [String: [String: Float]]
        let sourceJointNames: [String]
        let sourceJointTRS: [[[Double]]]
        let sourceMorphRows: [[Double]]
        let bindingRestTRS: [[[Double]]]
        let initialSourceJointTRS: [[[Double]]]
        let initialJointLocalMatrices: [[Float]]
        let initialParts: [Part]
        let parameters: [Parameter]
        let progress: [Progress]
        let lastSearchInput: LastSearchInput
        let parts: [Part]
        let contacts: [Contact]
        let pins: [Pin]
        let passes: Int
        let searchIterations: Int
        let searchTermination: String
        let searchObjective: Double
        let candidateKeyboardChecksPass: Bool
        let candidateViolatingTriangles: Int
        let candidateUnresolvedTriangles: Int
        let elapsedSeconds: Double
    }

    @MainActor private final class Frames { var count = 0 }

    private struct ProbeView: View {
        let root: Entity
        var body: some View {
            VStack {
                Text("原生双手触键 · 萨蒂首和弦 · 待验收候选")
                    .accessibilityIdentifier("R1NativeContactProbe")
                RealityView { content in content.add(root) }
            }
            .frame(width: 900, height: 650)
        }
    }

    @MainActor @Test func currentChordUsesRealSkinCapsAndNativePublisher() async throws {
        let resources = try #require(Bundle.main.resourceURL).appendingPathComponent("R1NativeIKAssets.bundle")
        let bytes = try await Task.detached(priority: .userInitiated) {
            try Dictionary(uniqueKeysWithValues: [
                "spatial-assets.json", "performance.json", "piano-geometry.json",
                "performer.usdz", "piano.usdz", "native-import-contract.json", "contact-seed.json"
            ].map { ($0, try Data(contentsOf: resources.appendingPathComponent($0))) })
        }.value
        func data(_ name: String) throws -> Data { try #require(bytes[name]) }
        let seedSHA = "844cd6ac4ed2759df76a950ccb31989957c796aa448cf203b6c8dca1c7959437"
        let performanceSHA = "e31bec9fc05075cf1ee6f169e750bd2d65512638b7ee777fda69931353659448"
        try #require(recitalTestHash(try data("contact-seed.json")) == seedSHA)
        try #require(recitalTestHash(try data("performance.json")) == performanceSHA)
        let decoded = try await Task.detached(priority: .userInitiated) {
            let decoder = JSONDecoder()
            return (
                try decoder.decode(RecitalSpatialAssets.self, from: bytes["spatial-assets.json"]!),
                try decoder.decode(RecitalPerformance.self, from: bytes["performance.json"]!),
                try decoder.decode(RecitalPianoGeometry.self, from: bytes["piano-geometry.json"]!),
                try decoder.decode(Seed.self, from: bytes["contact-seed.json"]!),
                try RecitalNativeImportContract.verified(data: bytes["native-import-contract.json"]!,
                    expectedSHA256: "491fde4ab4e4895398ea25c140a7b51ba6b93c41d35edef882b140b1c1d03458"))
        }.value
        let (assets, performance, geometry, seed, contract) = decoded
        try #require(recitalTestHash(try data("performer.usdz")) == assets.performer.sha256)
        try #require(recitalTestHash(try data("piano.usdz")) == assets.piano.sha256)
        try #require(assets.performerSourceSha256 == "b85f63094905821e378f10c4ea7f53b2c729832fccfd8ec2d5836bb05c6ccb9a")
        try #require(performance.source.sha256 == "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085")
        let performer = try await Entity(contentsOf: resources.appendingPathComponent("performer.usdz"))
        let piano = try await Entity(contentsOf: resources.appendingPathComponent("piano.usdz"))
        performer.stopAllAnimations(recursive: true)
        let prepared = try contract.prepare(performer, assets: assets)
        try #require(prepared.models.count == 1 && prepared.partCount == 22 && prepared.morphGroupCount == 8)
        let model = try #require(prepared.models.first?.entity)
        let nativeRest = Dictionary(uniqueKeysWithValues: zip(model.jointNames, model.jointTransforms))
        let sourceBinding = RecitalCompleteMotionDocument.Binding(joints: assets.joints.map {
            .init(name: $0.name, parent: $0.parent,
                rest: .init(position: $0.translation.map(Double.init),
                    rotation: $0.rotation.map(Double.init), scale: $0.scale.map(Double.init)))
        }, morphs: [])
        let sourcePaths = try sourceBinding.jointPaths()
        let binding = RecitalCompleteMotionDocument.Binding(joints: try sourceBinding.joints.enumerated().map { index, joint in
            let actual = try #require(nativeRest[sourcePaths[index]])
            let q = actual.rotation.vector
            return .init(name: joint.name, parent: joint.parent,
                rest: .init(position: [Double(actual.translation.x), Double(actual.translation.y), Double(actual.translation.z)],
                    rotation: [Double(q.x), Double(q.y), Double(q.z), Double(q.w)],
                    scale: [Double(actual.scale.x), Double(actual.scale.y), Double(actual.scale.z)]))
        }, morphs: assets.meshes.filter { !$0.morphChannels.isEmpty }.map {
            .init(mesh: $0.nativeID, source: $0.source, names: $0.morphChannels.map(\.name))
        })
        let publisher = try RecitalPerformerPose(imported: prepared, assets: assets, binding: binding)
        let seedFrame = try #require(seed.frames.last)
        let seedIndexes = Dictionary(uniqueKeysWithValues: seed.binding.joints.enumerated().map { ($0.element.name, $0.offset) })
        try #require(Set(seedIndexes.keys) == Set(binding.joints.map(\.name)))
        let aliases = [
            "Performer_Skin_P0": "GEO-body_male_realistic005",
            "Performer_Skin_P1": "GEO-body_male_realistic005_1",
            "Performer_Hand_l_P0": "Hand__-_Realistic",
            "Performer_Hand_l_P1": "Hand__-_Realistic_1",
            "Performer_Hand_r_P0": "Hand__-_Realistic001",
            "Performer_Hand_r_P1": "Hand__-_Realistic001_1",
            "Performer_Brow_l_P0": "Performer_Brow_l",
            "Performer_Brow_r_P0": "Performer_Brow_r"
        ]
        let morphs = try binding.morphs.map { row -> [Double] in
            let alias = try #require(aliases[row.mesh])
            let old = try #require(seed.binding.morphs.firstIndex { $0.mesh == alias })
            try #require(seed.binding.morphs[old].names == row.names)
            return seedFrame.morphs[old]
        }
        let time = 1.8333333333333335
        let currentNotes = performance.notes.filter { abs($0.time - time) < 1e-9 }
        try #require(currentNotes.count == 3 && Set(currentNotes.map(\.midi)) == Set([59, 62, 66]))
        var maximumSeedOffsetDifference = 0.0
        let initialJoints = try binding.joints.map { joint -> RecitalCompleteMotionDocument.JointTransform in
            let old = seedFrame.joints[try #require(seedIndexes[joint.name])]
            let offsetDifference = simd_distance(SIMD3(old.position), SIMD3(joint.rest.position))
            let scaleDifference = simd_reduce_max(simd_abs(SIMD3(old.scale) - SIMD3(joint.rest.scale)))
            if joint.parent != nil {
                maximumSeedOffsetDifference = max(maximumSeedOffsetDifference, offsetDifference)
                try #require(offsetDifference < 0.000002)
            }
            try #require(scaleDifference < 0.000002)
            return .init(position: joint.parent == nil ? old.position : joint.rest.position,
                rotation: old.rotation, scale: joint.rest.scale)
        }
        let initial = RecitalCompleteMotionDocument.Pose(time: time, joints: initialJoints, morphs: morphs)
        try binding.validate(initial)
        let performerBinding = try await publisher.skinBinding(for: model)
        let skin = performerBinding.skin
        await #expect(throws: RecitalCompleteMotionError.binding) {
            try await publisher.skinBinding(for: ModelEntity())
        }
        let keyboard = try await RecitalPianoContactSurface(piano: piano, geometry: geometry)
        let depths = try RecitalPianoMotion(performance: performance).keyDepths(at: time)
        for key in geometry.keys {
            let entity = try #require(piano.findEntity(named: key.node))
            entity.orientation = simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0])
        }
        let stage = Entity(), scene = Entity()
        scene.addChild(piano)
        scene.addChild(performer)
        scene.scale = .init(repeating: 0.6)
        scene.orientation = simd_quatf(angle: 4 * .pi / 9, axis: [1, 0, 0])
        scene.position = SIMD3<Float>(0, 0, 0.12) - scene.orientation.act(SIMD3<Float>(0, 0.76, 0.12) * 0.6)
        stage.addChild(scene)
        let light = DirectionalLight()
        light.light.intensity = 2_000
        light.look(at: [0, 0, 0], from: [-2, 4, 3], relativeTo: nil)
        stage.addChild(light)
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIHostingController(rootView: ProbeView(root: stage))
        window.frame = CGRect(x: 0, y: 0, width: 900, height: 650)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            stage.children.removeAll()
        }
        try await waitForRecitalState({ model.scene != nil }, timeout: .seconds(20))
        let frames = Frames()
        let actualScene = try #require(model.scene)
        let subscription = actualScene.subscribe(to: SceneEvents.Update.self) { _ in
            Task { @MainActor in frames.count += 1 }
        }
        defer { subscription.cancel() }
        let pins = Dictionary(uniqueKeysWithValues: zip(binding.joints.map(\.name), sourcePaths).map { name, path in
            (name, model.pins.set(named: "r1_contact_\(name)", skeletalJointName: path))
        })
        defer { for name in pins.keys { model.pins.remove(named: "r1_contact_\(name)") } }
        func expectMorphRows(_ rows: [[Double]]) throws {
            let groups = Array(try #require(model.components[BlendShapeWeightsComponent.self]).weightSet)
            #expect(groups.count == binding.morphs.count)
            for (rowIndex, row) in binding.morphs.enumerated() {
                let spec = try #require(assets.meshes.first { $0.source == row.source })
                let group = try #require(groups.first { $0.id.hasPrefix(spec.nativeID + "/") })
                let expected = Dictionary(uniqueKeysWithValues: zip(spec.morphChannels.map(\.nativeName), rows[rowIndex].map(Float.init)))
                #expect(Dictionary(uniqueKeysWithValues: zip(group.weightNames, group.weights)) == expected)
            }
        }
        let distinctMorphs = binding.morphs.enumerated().map { row, morph in
            morph.names.indices.map { Double((row + 1) * 100 + $0) / 100_000 }
        }
        let distinctPose = RecitalCompleteMotionDocument.Pose(time: time,
            joints: binding.joints.map(\.rest), morphs: distinctMorphs)
        try publisher.apply(distinctPose)
        try expectMorphRows(distinctMorphs)
        let mappedDistinct = try performerBinding.morphWeights(for: distinctPose)
        let observedDistinct = try RecitalSkinSurface.Pose(model: model).morphWeights
        #expect(mappedDistinct == observedDistinct)
        try publisher.apply(initial)
        try expectMorphRows(initial.morphs)

        func expectRejectedMorphs(_ rows: [[Double]]) throws {
            let beforeJoints = model.jointTransforms.map(\.matrix)
            let beforeMorphs = try RecitalSkinSurface.Pose(model: model).morphWeights
            let invalid = RecitalCompleteMotionDocument.Pose(time: time,
                joints: binding.joints.map(\.rest), morphs: rows)
            #expect(throws: RecitalCompleteMotionError.shape) { try publisher.apply(invalid) }
            #expect(throws: RecitalCompleteMotionError.shape) { try performerBinding.morphWeights(for: invalid) }
            #expect(model.jointTransforms.map(\.matrix) == beforeJoints)
            #expect(try RecitalSkinSurface.Pose(model: model).morphWeights == beforeMorphs)
        }
        let lastMorphRow = initial.morphs.count - 1
        try expectRejectedMorphs(Array(initial.morphs.dropLast()))
        try expectRejectedMorphs(initial.morphs + [[]])
        var shortRow = initial.morphs
        shortRow[lastMorphRow].removeLast()
        try expectRejectedMorphs(shortRow)
        var extraChannel = initial.morphs
        extraChannel[lastMorphRow].append(0)
        try expectRejectedMorphs(extraChannel)
        for value in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
            var invalid = initial.morphs
            invalid[lastMorphRow][invalid[lastMorphRow].count - 1] = value
            try expectRejectedMorphs(invalid)
        }
        let initialFrame = frames.count
        try await waitForRecitalState({ frames.count >= initialFrame + 3 }, timeout: .seconds(20))
        let initialNative = try RecitalSkinSurface.Pose(model: model, relativeTo: piano)
        let inputWeights = initialNative.morphWeights
        let modelToPiano = initialNative.modelToOutput
        let mappedInitial = try performerBinding.morphWeights(for: initial)
        try #require(mappedInitial == inputWeights)

        // All actual material vertices must agree with the independent Float skin path.
        let comparison = try await Task.detached(priority: .userInitiated) {
            let nativeIndexes = Dictionary(uniqueKeysWithValues: initialNative.jointNames.enumerated().map { ($0.element, $0.offset) })
            let sourceIndexes = Dictionary(uniqueKeysWithValues: sourcePaths.enumerated().map { ($0.element, $0.offset) })
            let actual = try skin.deform(initialNative)
            let materials = try skin.materialPoints(morphWeights: inputWeights)
            let joints = try skin.joints.map { joint -> PianoHandKinematics.Joint in
                let source = initial.joints[try #require(sourceIndexes[joint.name])]
                return .init(parent: joint.parent, translation: SIMD3(source.position),
                    rotation: simd_quatd(vector: SIMD4(source.rotation)), scale: SIMD3(source.scale))
            }
            try #require(nativeIndexes.count == joints.count)
            let kinematics = try PianoHandKinematics(joints: joints, rotations: [])
            let result = try kinematics.evaluate(values: [], points: materials.flatMap { $0 })
            var offset = 0, error = 0.0
            for surface in actual {
                for p in surface.positions {
                    let source = result.pointPositions[offset]
                    let output = modelToPiano * SIMD4<Float>(SIMD3<Float>(source), 1)
                    error = max(error, Double(simd_distance(p, SIMD3(output.x, output.y, output.z))))
                    offset += 1
                }
            }
            try #require(offset == 64_278)
            return (error: error, surfaces: actual, materials: materials)
        }.value
        let materialError = comparison.error
        #expect(materialError < 0.000002)
        print("R1_CONTACT_INPUT materialVertices=64278 maxMaterialDifferenceMeters=\(materialError) maxSeedOffsetDifferenceMeters=\(maximumSeedOffsetDifference) nativeParts=\(prepared.partCount) nativeMorphGroups=\(prepared.morphGroupCount)")

        let start = ContinuousClock.now
        let work = Task.detached(priority: .userInitiated) {
            let planner = try RecitalContactPlanner(performer: performerBinding, piano: keyboard)
            return try planner.solve(at: time, performance: performance, initial: initial,
                modelToPiano: modelToPiano)
        }
        let candidate = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
        let elapsed = start.duration(to: .now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        try publisher.apply(candidate.pose)
        let publishFrame = frames.count
        try await waitForRecitalState({ frames.count >= publishFrame + 3 }, timeout: .seconds(20))
        let observed = try RecitalSkinSurface.Pose(model: model, relativeTo: piano)
        let actualSkin = try await Task.detached(priority: .userInitiated) { try skin.deform(observed) }.value
        let observedIndexes = Dictionary(uniqueKeysWithValues: observed.jointNames.enumerated().map { ($0.element, $0.offset) })
        var worldMatrices: [simd_float4x4] = []
        for joint in skin.joints {
            let local = observed.jointTransforms[try #require(observedIndexes[joint.name])]
            worldMatrices.append(joint.parent.map { worldMatrices[$0] * local } ?? local)
        }
        let pinResults = try skin.joints.enumerated().map { index, joint -> Capture.Pin in
            let shortName = try #require(joint.name.split(separator: "/").last).description
            let p = try #require(pins[shortName]?.position(relativeTo: piano))
            let expected4 = observed.modelToOutput * worldMatrices[index][3]
            let expected = SIMD3(expected4.x, expected4.y, expected4.z)
            return .init(joint: shortName, position: [p.x, p.y, p.z],
                expected: [expected.x, expected.y, expected.z], errorMeters: Double(simd_distance(p, expected)))
        }
        #expect(pinResults.count == 61)
        #expect((pinResults.map(\.errorMeters).max() ?? .infinity) < 0.000004)
        var maximumPublishedMatrixDifference = 0.0
        for (index, name) in candidate.skinPose.jointNames.enumerated() {
            let actual = observed.jointTransforms[try #require(observedIndexes[name])]
            for column in 0..<4 {
                maximumPublishedMatrixDifference = max(maximumPublishedMatrixDifference,
                    Double(simd_reduce_max(simd_abs(actual[column] - candidate.skinPose.jointTransforms[index][column]))))
            }
        }
        #expect(maximumPublishedMatrixDifference == 0)
        #expect(observed.morphWeights == candidate.skinPose.morphWeights)
        #expect(observed.modelToOutput == candidate.skinPose.modelToOutput)
        let actualContacts = try candidate.contacts.map { item -> Capture.Contact in
            let contact = item.contact
            let sample = try actualSkin[contact.part].contact(triangle: contact.triangle,
                barycentric: SIMD3<Float>(contact.barycentric))
            let cap = try keyboard.posedKey(midi: contact.midi, depth: depths[contact.midi - 21]).cap
            let p = SIMD3<Double>(sample.position), n = SIMD3<Double>(sample.geometricNormal)
            let nearest = try cap.closestContact(to: p)
            let projection = try cap.projectedMargin(at: p)
            return .init(ids: contact.ids, midi: contact.midi, hand: contact.hand.rawValue, finger: contact.finger,
                part: contact.part, triangle: contact.triangle,
                barycentric: [contact.barycentric.x, contact.barycentric.y, contact.barycentric.z],
                position: [p.x, p.y, p.z], normal: [n.x, n.y, n.z],
                distanceMeters: nearest.distanceMeters, signedNormalGapMeters: nearest.signedNormalGapMeters,
                projectionInside: projection.projectionInside, normalDot: simd_dot(n, nearest.geometricNormal))
        }
        var maximumKeyMatrixDifference = 0.0
        let keyMatrices = try geometry.keys.map { key -> [Double] in
            let matrix = try #require(piano.findEntity(named: key.node)).transformMatrix(relativeTo: piano)
            let spec = keyboard.keys[key.midi - 21]
            let expected = spec.restTransform * simd_float4x4(simd_quatf(angle: spec.maxAngle * depths[key.midi - 21], axis: [1, 0, 0]))
            for column in 0..<4 {
                maximumKeyMatrixDifference = max(maximumKeyMatrixDifference,
                    Double(simd_reduce_max(simd_abs(matrix[column] - expected[column]))))
            }
            return (0..<4).flatMap { i in [Double(matrix[i].x), Double(matrix[i].y), Double(matrix[i].z), Double(matrix[i].w)] }
        }
        #expect(maximumKeyMatrixDifference < 0.000001)
        print("R1_CONTACT_KEY_READBACK maximumMatrixDifference=\(maximumKeyMatrixDifference)")
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("R1ContactCandidateSkin.json")
        let receipt = try await Task.detached(priority: .userInitiated) {
            let searchInput = candidate.lastSearchInput
            let clearance = searchInput.clearanceGeometry
            let lastProgress = try #require(candidate.progress.last)
            let jointNames = skin.joints.map(\.name)
            try #require(candidate.skinPose.jointNames == jointNames)
            try #require(candidate.kinematics.joints.count == jointNames.count)
            try #require(zip(candidate.kinematics.joints, skin.joints).allSatisfy { $0.parent == $1.parent })
            try #require(candidate.skinPose.morphWeights == inputWeights)
            try #require(lastProgress.pass == candidate.passes)
            try #require(lastProgress.materialPointCount == clearance.points.count)
            try #require(lastProgress.clearanceGroupCount == clearance.groups.count)
            let expectedInitial = candidate.progress.dropLast().last?.values ?? candidate.initialValues
            try #require(searchInput.initialValues.map(\.bitPattern) == expectedInitial.map(\.bitPattern))
            try #require(searchInput.initialValues.count == candidate.kinematics.rotations.count)
            try #require(keyboard.keys.map(\.midi) == Array(21...108))
            try #require(clearance.caps.count == keyboard.keys.count)
            try #require(searchInput.capTriangles.count == clearance.caps.count)
            try #require(searchInput.capTriangles.allSatisfy { !$0.isEmpty })
            try #require(comparison.materials.count == skin.parts.count)
            try #require(comparison.surfaces.count == skin.parts.count && actualSkin.count == skin.parts.count)
            let originalCount = comparison.materials.reduce(0) { $0 + $1.count }
            try #require(originalCount == 64_278 && clearance.points.count >= originalCount)
            var offset = 0
            for part in skin.parts.indices {
                let original = comparison.materials[part]
                let before = comparison.surfaces[part], after = actualSkin[part], source = skin.parts[part]
                try #require(before.id == source.id && after.id == source.id)
                try #require(before.hand == source.hand && after.hand == source.hand)
                try #require(before.triangles == source.triangles && after.triangles == source.triangles)
                try #require(original.count == source.positions.count)
                try #require(before.positions.count == original.count && after.positions.count == original.count)
                let prefix = clearance.points[offset..<(offset + original.count)]
                let identical = zip(original, prefix).allSatisfy { expected, supplied in
                    expected.influences.count == supplied.influences.count
                        && zip(expected.influences, supplied.influences).allSatisfy { lhs, rhs in
                            lhs.joint == rhs.joint && lhs.weight.bitPattern == rhs.weight.bitPattern
                                && (0..<4).allSatisfy {
                                    lhs.localPosition[$0].bitPattern == rhs.localPosition[$0].bitPattern
                                }
                        }
                }
                try #require(identical, "Last search must retain the exact native material prefix, including w and weight bits.")
                offset += original.count
            }
            try #require(clearance.points.allSatisfy { point in
                !point.influences.isEmpty && point.influences.allSatisfy { influence in
                    jointNames.indices.contains(influence.joint) && influence.weight.isFinite
                        && influence.weight >= 0 && (0..<4).allSatisfy { influence.localPosition[$0].isFinite }
                }
            })

            // ponytail: 同一组成员跨 88 键共享；只压缩完全相同的原序数组，含 witness 的组仍保留实际顺序。
            var memberships: [[Int]] = []
            var membershipIndexes: [[Int]: Int] = [:]
            let groups = try clearance.groups.map { group -> Capture.SearchGroup in
                try #require(clearance.caps.indices.contains(group.capIndex))
                try #require(!group.pointIndices.isEmpty && group.pointIndices.allSatisfy { clearance.points.indices.contains($0) })
                let index: Int
                if let existing = membershipIndexes[group.pointIndices] {
                    index = existing
                } else {
                    index = memberships.count
                    memberships.append(group.pointIndices)
                    membershipIndexes[group.pointIndices] = index
                }
                return .init(membershipIndex: index, capIndex: group.capIndex)
            }
            let searchCapture = Capture.LastSearchInput(
                scope: "last-pass-only/actual-native-search-input/no-acceptance", pass: candidate.passes,
                jointNames: jointNames,
                baseJoints: candidate.kinematics.joints.map { joint in
                    let q = joint.rotation.vector
                    return .init(parent: joint.parent,
                        translation: [joint.translation.x, joint.translation.y, joint.translation.z],
                        rotation: [q.x, q.y, q.z, q.w], scale: [joint.scale.x, joint.scale.y, joint.scale.z])
                },
                initialValues: searchInput.initialValues,
                modelToContact: (0..<4).flatMap { i in
                    let c = searchInput.modelToContact[i]
                    return [c.x, c.y, c.z, c.w]
                },
                originalMaterialPointCount: originalCount,
                materialPoints: clearance.points.map { $0.influences.map(Capture.Influence.init) },
                memberships: memberships, groups: groups,
                caps: searchInput.capTriangles.enumerated().map { index, triangles in
                    .init(midi: keyboard.keys[index].midi, triangles: triangles.map {
                        [[$0.a.x, $0.a.y, $0.a.z], [$0.b.x, $0.b.y, $0.b.z], [$0.c.x, $0.c.y, $0.c.z]]
                    })
                })
            let capture = Capture(scope: "current-score/native-published-single-frame/keyboard-only/no-performance-acceptance",
                performerSHA256: assets.performer.sha256, pianoSHA256: assets.piano.sha256,
                performanceSHA256: performanceSHA, seedSHA256: seedSHA, time: time,
                keyDepths: depths, keyLocalToPianoMatrices: keyMatrices, jointNames: observed.jointNames,
                jointLocalMatrices: observed.jointTransforms.map { m in (0..<4).flatMap { i in [m[i].x, m[i].y, m[i].z, m[i].w] } },
                modelToPiano: (0..<4).flatMap { i in [modelToPiano[i].x, modelToPiano[i].y, modelToPiano[i].z, modelToPiano[i].w] },
                morphWeights: observed.morphWeights, sourceJointNames: binding.joints.map(\.name),
                sourceJointTRS: candidate.pose.joints.map { [$0.position, $0.rotation, $0.scale] },
                sourceMorphRows: candidate.pose.morphs,
                bindingRestTRS: binding.joints.map { [$0.rest.position, $0.rest.rotation, $0.rest.scale] },
                initialSourceJointTRS: initial.joints.map { [$0.position, $0.rotation, $0.scale] },
                initialJointLocalMatrices: initialNative.jointTransforms.map { m in (0..<4).flatMap { i in [m[i].x, m[i].y, m[i].z, m[i].w] } },
                initialParts: comparison.surfaces.map { .init(id: $0.id, hand: $0.hand.rawValue,
                    positions: $0.positions.map { [Double($0.x), Double($0.y), Double($0.z)] }, triangles: $0.triangles) },
                parameters: candidate.kinematics.rotations.enumerated().map { index, parameter in
                    .init(joint: skin.joints[parameter.joint].name,
                        axis: [parameter.axis.x, parameter.axis.y, parameter.axis.z],
                        range: [parameter.range.lowerBound, parameter.range.upperBound],
                        initial: candidate.initialValues[index], final: candidate.search.values[index])
                },
                progress: candidate.progress.map { item in
                    .init(pass: item.pass, clearanceGroupCount: item.clearanceGroupCount,
                        materialPointCount: item.materialPointCount, iterations: item.iterations,
                        termination: String(describing: item.termination), values: item.values, objective: item.objective,
                        maximumContactDistanceMeters: item.maximumContactDistanceMeters,
                        maximumNormalViolation: item.maximumNormalViolation,
                        minimumSearchMarginLowerBoundMeters: item.minimumSearchMarginLowerBoundMeters,
                        maximumClearanceDeficitMeters: item.maximumClearanceDeficitMeters,
                        maximumUpwardRecoveryMeters: item.maximumUpwardRecoveryMeters,
                        steps: item.steps.map(Capture.Step.init),
                        contactDistancesMeters: item.contacts.map(\.distanceMeters),
                        contactProjectionsInside: item.contacts.map(\.projectionInside),
                        violatingTriangles: item.violatingTriangles, unresolvedTriangles: item.unresolvedTriangles)
                },
                lastSearchInput: searchCapture,
                parts: actualSkin.map { .init(id: $0.id, hand: $0.hand.rawValue,
                    positions: $0.positions.map { [Double($0.x), Double($0.y), Double($0.z)] }, triangles: $0.triangles) },
                contacts: actualContacts, pins: pinResults, passes: candidate.passes,
                searchIterations: candidate.search.iterations, searchTermination: String(describing: candidate.search.termination),
                searchObjective: candidate.search.objective, candidateKeyboardChecksPass: candidate.keyboardContactChecksPass,
                candidateViolatingTriangles: candidate.surfaces.reduce(0) { $0 + $1.report.metrics.violatingTriangles },
                candidateUnresolvedTriangles: candidate.surfaces.reduce(0) { $0 + $1.report.metrics.unresolvedTriangles },
                elapsedSeconds: seconds)
            let encoded = try JSONEncoder().encode(capture)
            try encoded.write(to: output, options: .atomic)
            return (bytes: encoded.count, sha256: recitalTestHash(encoded),
                violations: capture.candidateViolatingTriangles, unresolved: capture.candidateUnresolvedTriangles)
        }.value
        print("R1_CONTACT_CAPTURE path=\(output.path) bytes=\(receipt.bytes) sha256=\(receipt.sha256)")
        print("R1_CONTACT_RESULT passes=\(candidate.passes) termination=\(candidate.search.termination) seconds=\(seconds) violations=\(receipt.violations) unresolved=\(receipt.unresolved) publishedMatrixDifference=\(maximumPublishedMatrixDifference) contacts=\(actualContacts.map { [$0.distanceMeters, $0.normalDot, $0.projectionInside ? 1 : 0] })")

        // Malformed transactions must leave the complete last native pose untouched.
        let before = model.jointTransforms.map(\.matrix)
        var invalid = candidate.pose.joints
        let original = invalid[0]
        invalid[0] = .init(position: [.nan, 0, 0], rotation: original.rotation, scale: original.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try publisher.apply(.init(time: time, joints: invalid, morphs: candidate.pose.morphs))
        }
        #expect(model.jointTransforms.map(\.matrix) == before)
        #expect(try RecitalSkinSurface.Pose(model: model).morphWeights == observed.morphWeights)
        var invalidMorphs = candidate.pose.morphs
        let lastRow = invalidMorphs.count - 1
        invalidMorphs[lastRow][invalidMorphs[lastRow].count - 1] = .nan
        try expectRejectedMorphs(invalidMorphs)
        #expect(model.jointTransforms.map(\.matrix) == before)
        try expectMorphRows(candidate.pose.morphs)

        let keyboardChecksPass = candidate.keyboardContactChecksPass
        #expect(keyboardChecksPass, "Candidate remains failed until finite contact and every original hand/key face pass.")
        #expect(actualContacts.allSatisfy {
            $0.projectionInside && $0.distanceMeters < 0.0004 && $0.normalDot <= -0.2 + 1e-8 && $0.normal[1] <= -0.2
        })
        let visible = Double(ProcessInfo.processInfo.environment["R1_NATIVE_CONTACT_VISIBLE_SECONDS"] ?? "0") ?? 0
        if visible > 0 { try await Task.sleep(for: .seconds(min(visible, 60))) }
    }
}
