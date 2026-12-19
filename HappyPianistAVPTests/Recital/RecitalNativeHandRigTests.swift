import Foundation
import PianoPerformance
import RecitalAssets
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

private final class NativeCaptureFixtureAnchor: NSObject {}

struct RecitalNativeHandRigTests {
    @Test func sharedPartKeepsOriginalTrianglesAndBoundaryWeightsForBothHands() throws {
        let points: [SIMD3<Float>] = [[-2,0,0],[-1,0,0],[-1,1,0],[0,0,0],[1,0,0],[1,1,0],[2,0,0]]
        let triangles: [UInt32] = [0,1,2,1,3,2,3,4,5,4,6,5]
        let joints = [1,1,1,0,2,2,2].map { RecitalSkinSurface.Influence(joint: $0, weight: 1) }
        let left = try #require(try RecitalSkinSurface.extractHand(nativePart: .init(modelID: "body", partID: "skin"), hand: .left, region: [1],
            positions: points, triangles: triangles, influences: joints, width: 1, morphGroupID: nil, morphs: []))
        let right = try #require(try RecitalSkinSurface.extractHand(nativePart: .init(modelID: "body", partID: "skin"), hand: .right, region: [2],
            positions: points, triangles: triangles, influences: joints, width: 1, morphGroupID: nil, morphs: []))
        #expect(left.source?.part == .init(modelID: "body", partID: "skin"))
        #expect(right.source?.part == left.source?.part)
        #expect(left.source?.vertexCount == 7 && left.source?.triangleCount == 4)
        #expect(left.source?.triangleIndices == [0,1])
        #expect(right.source?.triangleIndices == [2,3])
        #expect(left.source?.vertexIndices == [0,1,2,3])
        #expect(left.influences.map(\.joint) == [1,1,1,0])
        #expect(right.source?.vertexIndices == [3,4,5,6])
    }

    @MainActor @Test func solverCaptureValidatesTheActualNativeModelBuffers() async throws {
        let stage = try await RecitalStageResources.bundled()
        let rigURL = try #require(stage.rigURL)
        let semantics = try JSONDecoder().decode(RecitalNativeHandRig.Semantics.self, from: Data(contentsOf: rigURL))
        let fixtureURL = try #require(Bundle(for: NativeCaptureFixtureAnchor.self)
            .url(forResource: "native-import-contract", withExtension: "json"))
        let fixtureData = try Data(contentsOf: fixtureURL)
        let contract = try JSONDecoder().decode(RecitalNativeImportContract.self, from: fixtureData)
        let performer = try await Entity(contentsOf: stage.performerURL)
        var queue = [performer]
        var models: [ModelEntity] = []
        while let entity = queue.popLast() {
            if let model = entity as? ModelEntity,
               model.jointNames.count == stage.configuration.performer.jointCount { models.append(model) }
            queue += entity.children
        }
        let model = try #require(models.count == 1 ? models.first : nil)
        let matches = contract.models.filter { $0.entityName == model.name }
        let expected = try #require(matches.count == 1 ? matches.first : nil)
        let binding = sourceBinding(contract)
        let rig = try RecitalNativeHandRig.capture(model: model, relativeTo: performer,
            semantics: semantics, modelSHA256: stage.configuration.performer.model.sha256,
            expectedNativeModel: expected, expectedBinding: binding)
        try assertCanonicalOutput(rig: rig, model: model, reference: performer, binding: binding)
        #expect(rig.skin.joints.count == expected.jointPaths.count)
        #expect(Set(rig.skin.parts.map(\.hand)) == Set(RecitalSkinSurface.Hand.allCases))

        let object = try #require(JSONSerialization.jsonObject(with: fixtureData) as? [String: Any])
        let objects = try #require(object["models"] as? [[String: Any]])
        let original = try #require(objects.first { $0["entityName"] as? String == model.name })
        for mismatch in ["entityName", "geometry", "skeleton", "skin"] {
            var changed = original
            if mismatch == "entityName" { changed["entityName"] = model.name + "-other" }
            if mismatch == "skeleton" { changed["skeletonBufferSHA256"] = String(repeating: "0", count: 64) }
            if mismatch == "geometry" || mismatch == "skin" {
                var parts = try #require(changed["parts"] as? [[String: Any]])
                let index = mismatch == "skin"
                    ? try #require(parts.firstIndex { $0["skinInfluenceBufferSHA256"] is String }) : 0
                parts[index][mismatch == "skin" ? "skinInfluenceBufferSHA256" : "positionBufferSHA256"] = String(repeating: "0", count: 64)
                changed["parts"] = parts
            }
            let altered = try JSONDecoder().decode(RecitalNativeImportContract.Model.self,
                from: JSONSerialization.data(withJSONObject: changed))
            #expect(throws: RecitalNativeImportContract.GeometryFailure.self) {
                try RecitalNativeHandRig.capture(model: model, relativeTo: performer,
                    semantics: semantics, modelSHA256: stage.configuration.performer.model.sha256,
                    expectedNativeModel: altered)
            }
        }
        print("RAIN_NATIVE_SOLVER_CAPTURE_CONTRACT", "parts", expected.parts.count, "joints", rig.skin.joints.count)
    }

    @MainActor @Test func actualNativeRainAnatomicalChainPreservesRestAndMovesHand() async throws {
        let stage = try await RecitalStageResources.bundled()
        let url = try #require(stage.rigURL)
        let semantics = try JSONDecoder().decode(RecitalNativeHandRig.Semantics.self, from: Data(contentsOf: url))
        let performer = try await Entity(contentsOf: stage.performerURL)
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let root = Entity()
        root.addChild(performer); root.addChild(piano)
        var queue = [performer]
        var models: [ModelEntity] = []
        while let entity = queue.popLast() {
            if let model = entity as? ModelEntity, model.jointNames.count == stage.configuration.performer.jointCount { models.append(model) }
            queue += entity.children
        }
        #expect(models.count == 1)
        let model = try #require(models.first)
        let fixtureURL = try #require(Bundle(for: NativeCaptureFixtureAnchor.self)
            .url(forResource: "native-import-contract", withExtension: "json"))
        let contract = try JSONDecoder().decode(RecitalNativeImportContract.self, from: Data(contentsOf: fixtureURL))
        let expected = try #require(contract.models.first { $0.entityName == model.name })
        let binding = sourceBinding(contract)
        let rig = try RecitalNativeHandRig.capture(model: model, relativeTo: piano,
            semantics: semantics, modelSHA256: stage.configuration.performer.model.sha256,
            expectedNativeModel: expected, expectedBinding: binding)
        let pads = try rig.fingerPads()
        #expect(pads.count == 10)
        #expect(Set(pads.flatMap(\.sourceFaces)).count == pads.flatMap(\.sourceFaces).count)
        #expect(pads.map { $0.sourceFaces.count } == [91,72,67,70,77,91,72,67,70,77])
        #expect(try rig.fingerPads().map(\.sourceFaces) == pads.map(\.sourceFaces))
        try assertNativeMaterialIdentity(rig: rig, model: model, pads: pads)
        let keyboard = try await RecitalPianoContactSurface(piano: piano, geometry: stage.geometry)
        for side in RecitalSkinSurface.Hand.allCases {
            let parameters = try rig.researchParameters(for: side)
            #expect(parameters.count == 27)
            let kinematics = try rig.kinematics(parameters: parameters)
            let zero = Array(repeating: 0.0, count: parameters.count)
            for pad in pads where pad.hand == side {
                let key = try keyboard.posedKey(midi: side == .left ? 43 : 60, depth: 0)
                let contact = pad.contact(cap: key.cap)
                #expect(contact.triangles == pad.triangles)
                let predicted = try kinematics.positions(values: zero, points: contact.vertices)
                let observed = try rig.skin.deform(rig.rest)
                let actual = pad.vertices.map { SIMD3<Double>(observed[$0.part].positions[$0.index]) }
                let transformed = predicted.map { point -> SIMD3<Double> in
                    let p = rig.modelToContact * SIMD4(point, 1)
                    return [p.x, p.y, p.z]
                }
                #expect(zip(transformed, actual).map { simd_distance($0.0, $0.1) }.max()! < 0.00002)
                let sample = try pad.measure(surfaces: observed, cap: key.cap)
                #expect(pad.triangles.indices.contains(sample.triangleIndex))
            }
        }
        print("RAIN_NATIVE_PADS", pads.map { ($0.hand.rawValue, $0.finger, $0.sourceFaces.count) })
        let rest = try rig.skin.deform(rig.rest)
        let firstPad = try #require(pads.first)
        let firstVertex = try #require(firstPad.vertices.first)
        let cap = try keyboard.posedKey(midi: 60, depth: 0).cap
        for mismatch in ["hand", "part", "vertex", "missingSource"] {
            var surfaces = rest
            let surface = surfaces[firstVertex.part]
            let source = try #require(surface.source)
            var indices = source.vertexIndices
            if mismatch == "vertex" { indices[firstVertex.index] = (firstVertex.sourceIndex + 1) % source.vertexCount }
            let changed = RecitalSkinSurface.Part.Source(
                part: mismatch == "part" ? .init(modelID: source.part.modelID, partID: source.part.partID + "-other") : source.part,
                vertexCount: source.vertexCount, triangleCount: source.triangleCount,
                vertexIndices: indices, triangleIndices: source.triangleIndices)
            surfaces[firstVertex.part] = .init(id: surface.id, hand: mismatch == "hand" ? .right : surface.hand,
                positions: surface.positions, triangles: surface.triangles,
                source: mismatch == "missingSource" ? nil : changed)
            #expect(throws: RecitalNativeHandRig.Failure.invalidFingerPad(firstPad.hand, firstPad.finger)) {
                try firstPad.measure(surfaces: surfaces, cap: cap)
            }
        }
        var uncalibrated = rig.skin.parts
        uncalibrated[firstVertex.part].source = nil
        let uncalibratedRig = try RecitalNativeHandRig(semantics: semantics,
            skin: RecitalSkinSurface(joints: rig.skin.joints, parts: uncalibrated), rest: rig.rest)
        #expect(throws: RecitalNativeHandRig.Failure.invalidFingerPad(.left, 1)) { try uncalibratedRig.fingerPads() }
        try assertIndividualNativeFingers(rig: rig, model: model, piano: piano, pads: pads, rest: rest)
        try exportNativePadGeometry(rig: rig, pads: pads, surfaces: rest)
        #expect(Set(rest.map(\.hand)) == Set(RecitalSkinSurface.Hand.allCases))
        let material = try rig.materialPoints()
        let flat = material.flatMap { $0 }
        let chain = semantics.left
        let shoulder = chain.arm[0], elbow = chain.arm[1], wrist = chain.arm[2]
        let upper = try rig.position(joint: shoulder), fore = try rig.position(joint: elbow), hand = try rig.position(joint: wrist)
        let axis = simd_normalize(simd_cross(fore - upper, hand - fore))
        let parameters: [RecitalNativeHandRig.Parameter] = [
            .init(joint: shoulder, axis: try rig.localAxis(joint: shoulder, modelAxis: [0,0,1]), range: -0.6...0.6),
            .init(joint: elbow, axis: try rig.localAxis(joint: elbow, modelAxis: axis), range: -0.6...0.6)
        ]
        let k = try rig.kinematics(parameters: parameters)
        let zero = try k.evaluate(values: [0,0], points: flat)
        let replay = try rig.skin.deform(rig.nativePose(worlds: zero.worldMatrices))
        let original = rest.flatMap(\.positions)
        #expect(original.count > 1000)
        #expect(zip(original, replay.flatMap(\.positions)).map { simd_distance($0.0, $0.1) }.max()! < 0.00001)
        let e = try k.evaluate(values: [0.12,0.08], points: flat)
        let output = try rig.nativeOutput(worlds: e.worldMatrices)
        model.jointTransforms = output.joints.map(\.nativeTransform)
        let actual = try rig.skin.deform(.init(model: model, relativeTo: piano))
        let predicted = e.pointPositions.map { p -> SIMD3<Float> in
            let q = rig.modelToContact * SIMD4(p,1)
            return SIMD3<Float>(Float(q.x),Float(q.y),Float(q.z))
        }
        let observed = actual.flatMap(\.positions)
        let error = zip(predicted, observed).map { simd_distance($0.0, $0.1) }.max()!
        #expect(error < 0.00002)
        let leftMovement = zip(rest, actual).filter { $0.0.hand == .left }
            .flatMap { zip($0.0.positions, $0.1.positions).map { simd_distance($0.0, $0.1) } }.max()!
        let rightMovement = zip(rest, actual).filter { $0.0.hand == .right }
            .flatMap { zip($0.0.positions, $0.1.positions).map { simd_distance($0.0, $0.1) } }.max()!
        #expect(leftMovement > 0.005)
        #expect(rightMovement < 0.00001)
        #if DEBUG
        try assertStrikeRateUsesAnatomicalParent(rig: rig, binding: binding)
        try await assertPlaybackGeometry(rig: rig, keyboard: keyboard, moved: output)
        #endif
        print("RAIN_NATIVE_SEMANTIC", rig.skin.parts.map { ($0.hand.rawValue, $0.positions.count, $0.triangles.count/3) },
              "errorM",error,"leftMovementM",leftMovement,"rightMovementM",rightMovement)
    }

    #if DEBUG
    private func assertStrikeRateUsesAnatomicalParent(
        rig: RecitalNativeHandRig, binding: RecitalCompleteMotionDocument.Binding
    ) throws {
        let validation = try binding.poseValidation()
        let paths = try binding.jointPaths()
        let distal = try #require(binding.joints.firstIndex { $0.name == "DEF_Ring4_L" })
        let proximal = try #require(binding.joints.firstIndex { $0.name == "DEF_Ring3_L" })
        try #require(validation.geometricParents[distal] == proximal)
        try #require(validation.parents[distal] == validation.parents[proximal])
        let order = try rig.rest.jointNames.map { name in try #require(paths.firstIndex(of: name)) }
        let rate = try RecitalStrikeRate(rig: rig, binding: binding)
        let elapsed = 0.00625 // 5 ms at the observation clock; 0.04 rad is within the limit.
        let morphs = binding.morphs.map { Array(repeating: 0.0, count: $0.names.count) }
        func pose(time: Double, proximalAngle: Double, distalAngle: Double) throws
            -> RecitalCompleteMotionDocument.Pose {
            var rotations = binding.joints.map(\.rest.rotation)
            for (index, angle) in [(proximal, proximalAngle), (distal, distalAngle)] {
                let turn = simd_quatd(angle: angle, axis: SIMD3(1, 0, 0))
                let q = (turn * simd_quatd(vector: SIMD4(rotations[index]))).vector
                rotations[index] = [q.x, q.y, q.z, q.w]
            }
            return .init(time: time, joints: try validation.jointTransforms(rotations: rotations), morphs: morphs)
        }
        func sample(_ pose: RecitalCompleteMotionDocument.Pose) throws -> RecitalStrikeRate.Sample {
            try validation.validate(pose)
            let native = order.map { pose.joints[$0].nativeTransform }
            return try rate.measure(.init(jointNames: rig.rest.jointNames, jointTransforms: native.map(\.matrix),
                morphWeights: rig.rest.morphWeights, modelToOutput: rig.rest.modelToOutput, nativeTransforms: native))
        }
        let a = try pose(time: 0, proximalAngle: 0, distalAngle: 0)
        // Imported distal local moves 0.08 rad; relative to Ring3 the increment is only 0.04 rad.
        let b = try pose(time: elapsed, proximalAngle: 0.04, distalAngle: 0.08)
        let mid = try RecitalPoseSampling.interpolate(a, b, at: elapsed / 2, using: validation)
        let start = try sample(a), end = try sample(b), middle = try sample(mid)
        #expect(rate.canConnect(start, end, elapsed: elapsed))
        #expect(rate.canConnect(start, middle, elapsed: elapsed / 2))
        #expect(rate.canConnect(middle, end, elapsed: elapsed / 2))

        let jump = try sample(pose(time: elapsed / 2, proximalAngle: 0.02, distalAngle: 0.24))
        #expect(!rate.canConnect(start, jump, elapsed: elapsed / 2))
        #expect(!rate.canConnect(jump, end, elapsed: elapsed / 2))
    }

    private func assertPlaybackGeometry(
        rig: RecitalNativeHandRig, keyboard: RecitalPianoContactSurface, moved: RecitalNativeHandRig.NativeOutput
    ) async throws {
        typealias G = RecitalNativeMotionGeneration
        let engine = try G.Engine(rig: rig, keyboard: keyboard)
        let names = moved.surface.jointNames
        let joints = moved.joints
        let a = try engine.playbackGeometry(joints: joints, names: names)
        let b = try engine.playbackGeometry(joints: Array(joints.reversed()), names: Array(names.reversed()))
        #expect(a.native.jointNames == names && b.native.jointNames == names)
        #expect(zip(a.native.jointTransforms, moved.surface.jointTransforms).allSatisfy(==))
        #expect(zip(b.native.jointTransforms, a.native.jointTransforms).allSatisfy(==))
        try #require(a.core.count == b.core.count)
        #expect(zip(a.core, b.core).allSatisfy { a, b in
            a.x.bitPattern == b.x.bitPattern && a.y.bitPattern == b.y.bitPattern && a.z.bitPattern == b.z.bitPattern
        })
        let observed = try rig.skin.deform(moved.surface).flatMap(\.positions)
        try #require(a.core.count == observed.count && !observed.isEmpty)
        let error = try #require(zip(a.core, observed).map { simd_distance($0, SIMD3<Double>($1)) }.max())
        try #require(error < 0.000002)

        var duplicate = names
        duplicate[0] = names[1]
        var foreign = names
        foreign[0] += "/nonexistent"
        for invalidNames in [duplicate, foreign] {
            #expect(throws: G.Failure.unsupportedPose) {
                try engine.playbackGeometry(joints: joints, names: invalidNames)
            }
        }
        var nonfinite = joints
        nonfinite[0] = .init(position: [.nan, 0, 0], rotation: joints[0].rotation, scale: joints[0].scale)
        #expect(throws: G.Failure.unsupportedPose) {
            try engine.playbackGeometry(joints: nonfinite, names: names)
        }
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try engine.playbackGeometry(joints: joints, names: names)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
    }

    #endif

    private func sourceBinding(_ contract: RecitalNativeImportContract) -> RecitalCompleteMotionDocument.Binding {
        .init(joints: contract.sourceJoints.map {
            .init(name: $0.name, parent: $0.parent,
                rest: .init(position: $0.translation.map(Double.init), rotation: $0.rotation.map(Double.init),
                            scale: $0.scale.map(Double.init)), anatomicalParent: $0.anatomicalParent)
        }, morphs: [])
    }

    @MainActor private func assertCanonicalOutput(rig: RecitalNativeHandRig, model: ModelEntity, reference: Entity,
                                                  binding: RecitalCompleteMotionDocument.Binding) throws {
        let paths = try binding.jointPaths()
        let validation = try binding.poseValidation()
        let indexes = Dictionary(uniqueKeysWithValues: rig.rest.jointNames.enumerated().map { ($0.element, $0.offset) })
        func bound(_ output: RecitalNativeHandRig.NativeOutput, time: Double) -> RecitalCompleteMotionDocument.Pose {
            .init(time: time, joints: paths.map { output.joints[indexes[$0]!] }, morphs: [])
        }
        let original = model.jointTransforms
        defer { model.jointTransforms = original }
        let rest = bound(rig.nativeRest, time: 0)
        try validation.validate(rest)
        for (actual, expected) in zip(rest.joints, binding.joints) {
            #expect(actual.position.map { Float($0).bitPattern } == expected.rest.position.map { Float($0).bitPattern })
            #expect(actual.scale.map { Float($0).bitPattern } == expected.rest.scale.map { Float($0).bitPattern })
        }
        let parameters = try rig.researchParameters(for: .left) + rig.researchParameters(for: .right)
        let kinematics = try rig.kinematics(parameters: parameters)
        let zero = Array(repeating: 0.0, count: parameters.count)
        var perturbation = zero
        perturbation[0] = 0.01
        let material = try rig.materialPoints().flatMap { $0 }
        var poses: [RecitalCompleteMotionDocument.Pose] = []
        var maximumError = 0.0
        for (time, values) in [zero, perturbation].enumerated() {
            let evaluation = try kinematics.evaluate(values: values, points: material)
            let output = try rig.nativeOutput(worlds: evaluation.worldMatrices)
            let pose = bound(output, time: Double(time))
            try validation.validate(pose)
            poses.append(pose)
            model.jointTransforms = output.joints.map(\.nativeTransform)
            let actual = try rig.skin.deform(.init(model: model, relativeTo: reference)).flatMap(\.positions)
            for (point, native) in zip(evaluation.pointPositions, actual) {
                let expected = rig.modelToContact * SIMD4(point, 1)
                maximumError = max(maximumError, simd_distance(SIMD3(expected.x, expected.y, expected.z), SIMD3<Double>(native)))
            }
        }
        let middle = try RecitalPoseSampling.interpolate(poses[0], poses[1], at: 0.5, using: validation)
        try validation.validate(middle)
        let sourceByPath = Dictionary(uniqueKeysWithValues: zip(paths, middle.joints))
        let middleTransforms = rig.rest.jointNames.map { sourceByPath[$0]!.nativeTransform }
        let expectedMatrices = middleTransforms.map(\.matrix)
        model.jointTransforms = middleTransforms
        let nativeMiddle = try RecitalSkinSurface.Pose(model: model, relativeTo: reference)
        let expectedMiddle = RecitalSkinSurface.Pose(jointNames: rig.rest.jointNames,
            jointTransforms: expectedMatrices, morphWeights: nativeMiddle.morphWeights,
            modelToOutput: nativeMiddle.modelToOutput)
        let a = try rig.skin.deform(nativeMiddle).flatMap(\.positions)
        let b = try rig.skin.deform(expectedMiddle).flatMap(\.positions)
        #expect(zip(a, b).allSatisfy { $0 == $1 })
        #expect(maximumError < 0.000002)
        let worlds = try kinematics.evaluate(values: zero, points: []).worldMatrices
        for change in ["shear", "scale", "translation"] {
            var invalid = worlds
            switch change {
            case "shear": invalid[0][1] += invalid[0][0] * 0.001
            case "scale": invalid[0][0] *= 1.001
            default: invalid[0][3].x += 0.001
            }
            #expect(throws: RecitalNativeHandRig.Failure.unsupportedTransform) {
                try rig.nativeOutput(worlds: invalid)
            }
        }
        let unbound = try RecitalNativeHandRig(semantics: rig.semantics, skin: rig.skin, rest: rig.rest)
        #expect(throws: RecitalNativeHandRig.Failure.missingBinding) { try unbound.nativeOutput(worlds: worlds) }
        var changedJoints = binding.joints
        let source = changedJoints[0]
        var changedScale = source.rest.scale
        changedScale[0] = Double(Float(changedScale[0]).nextUp)
        changedJoints[0] = .init(name: source.name, parent: source.parent,
            rest: .init(position: source.rest.position, rotation: source.rest.rotation, scale: changedScale),
            anatomicalParent: source.anatomicalParent)
        let changedBinding = RecitalCompleteMotionDocument.Binding(joints: changedJoints, morphs: binding.morphs)
        #expect(throws: RecitalNativeHandRig.Failure.invalidPose) {
            try RecitalNativeHandRig(semantics: rig.semantics, skin: rig.skin, rest: rig.rest, binding: changedBinding)
        }
        var detachedJoints = binding.joints
        let ankle = try #require(detachedJoints.firstIndex { $0.name == "DEF_Foot_R" })
        #expect(detachedJoints[ankle].anatomicalParent == "DEF_Shin1_R")
        detachedJoints[ankle].anatomicalParent = nil
        let detached = RecitalCompleteMotionDocument.Binding(joints: detachedJoints, morphs: binding.morphs)
        // Same native paths and valid rest channels. Reject the broken authored link at the generator, not at its digest.
        #expect(try detached.jointPaths() == paths)
        try detached.poseValidation().validate(rest)
        #expect(throws: RecitalNativeHandRig.Failure.invalidPose) {
            try RecitalNativeHandRig(semantics: rig.semantics, skin: rig.skin, rest: rig.rest, binding: detached)
        }
        print("RAIN_NATIVE_CANONICAL_OUTPUT", "sourceFixedBits", "exact", "maximumCoreNativeErrorM", maximumError)
    }

    @MainActor private func assertNativeMaterialIdentity(rig: RecitalNativeHandRig, model: ModelEntity,
                                                        pads: [RecitalNativeHandRig.FingerPad]) throws {
        let contents = try #require(model.model).mesh.contents
        let allParts = try RecitalSkinSurface.capture(model: model)
        #expect(allParts.parts.isEmpty)
        #expect(allParts.geometry.count == contents.models.reduce(0) { $0 + $1.parts.count })
        for geometry in allParts.geometry {
            let originalModel = try #require(contents.models.first { $0.id == geometry.modelID })
            let original = try #require(originalModel.parts.first { $0.id == geometry.partID })
            if let originalSkin = original.jointInfluences {
                let skin = try #require(geometry.skin)
                let native = originalSkin.influences.elements
                #expect(skin.influencesPerVertex * geometry.positions.count == native.count)
                #expect(skin.influences.count == native.count)
                #expect(zip(skin.influences, native).allSatisfy { $0.joint == $1.jointIndex && $0.weight == $1.weight })
            } else { #expect(geometry.skin == nil) }
        }
        for part in rig.skin.parts {
            let source = try #require(part.source)
            let originalModel = try #require(contents.models.first { $0.id == source.part.modelID })
            let original = try #require(originalModel.parts.first { $0.id == source.part.partID })
            let positions = original.positions.elements
            let triangles = try #require(original.triangleIndices).elements
            let influences = try #require(original.jointInfluences).influences.elements
            #expect(source.vertexCount == positions.count && source.triangleCount == triangles.count / 3)
            #expect(part.influencesPerVertex == influences.count / positions.count)
            for (compact, native) in source.vertexIndices.enumerated() {
                #expect(part.positions[compact] == positions[native])
                for slot in 0..<part.influencesPerVertex {
                    let copied = part.influences[compact * part.influencesPerVertex + slot]
                    let actual = influences[native * part.influencesPerVertex + slot]
                    #expect(copied.joint == actual.jointIndex && copied.weight == actual.weight)
                }
            }
            for (compact, native) in source.triangleIndices.enumerated() {
                let mapped = (0..<3).map { source.vertexIndices[Int(part.triangles[compact * 3 + $0])] }
                #expect(mapped == (0..<3).map { Int(triangles[native * 3 + $0]) })
            }
        }
        #expect(rig.skin.parts.filter { $0.hand == .left }.map { $0.source?.part }
                == rig.skin.parts.filter { $0.hand == .right }.map { $0.source?.part })
        for pad in pads {
            #expect((1...5).contains(pad.finger))
            #expect(pad.sourceFaces.count == pad.triangles.count)
            for (face, triangle) in zip(pad.sourceFaces, pad.triangles) {
                let originalModel = try #require(contents.models.first { $0.id == face.part.modelID })
                let original = try #require(originalModel.parts.first { $0.id == face.part.partID })
                let indices = try #require(original.triangleIndices).elements
                let corners = [triangle.x, triangle.y, triangle.z].map { pad.vertices[$0] }
                #expect(corners.allSatisfy { $0.sourcePart == face.part })
                #expect(corners.map(\.sourceIndex) == (0..<3).map { Int(indices[face.triangle * 3 + $0]) })
                for vertex in corners {
                    let part = rig.skin.parts[vertex.part]
                    #expect(part.hand == pad.hand && part.id == vertex.partID)
                    #expect(part.source?.vertexIndices[vertex.index] == vertex.sourceIndex)
                }
            }
        }
    }

    @MainActor private func assertIndividualNativeFingers(rig: RecitalNativeHandRig, model: ModelEntity, piano: Entity,
        pads: [RecitalNativeHandRig.FingerPad], rest: [RecitalSkinSurface.Surface]) throws {
        let nativeRest = model.jointTransforms
        defer { model.jointTransforms = nativeRest }
        var maximumError: Float = 0
        var minimumMovement: Float = .infinity
        for pad in pads {
            let parameters = try rig.researchParameters(for: pad.hand)
            let distal = try #require(rig.semantics.chain(pad.hand).digits[pad.finger - 1].last)
            let parameter = try #require(parameters.firstIndex { $0.joint == distal })
            var values = Array(repeating: 0.0, count: parameters.count)
            values[parameter] = 0.08
            let evaluated = try rig.kinematics(parameters: parameters).evaluate(values: values, points: pad.material)
            let output = try rig.nativeOutput(worlds: evaluated.worldMatrices)
            model.jointTransforms = output.joints.map(\.nativeTransform)
            let native = try rig.skin.deform(.init(model: model, relativeTo: piano))
            for (index, vertex) in pad.vertices.enumerated() {
                let transformed = rig.modelToContact * SIMD4(evaluated.pointPositions[index], 1)
                let expected = SIMD3<Float>(Float(transformed.x), Float(transformed.y), Float(transformed.z))
                maximumError = max(maximumError, simd_distance(expected, native[vertex.part].positions[vertex.index]))
            }
            let moved = pad.vertices.map { simd_distance(rest[$0.part].positions[$0.index], native[$0.part].positions[$0.index]) }.max()!
            minimumMovement = min(minimumMovement, moved)
            let other = zip(rest, native).filter { $0.0.hand != pad.hand }
                .flatMap { zip($0.0.positions, $0.1.positions).map { simd_distance($0.0, $0.1) } }.max()!
            #expect(other < 0.00002)
            #expect(try rig.fingerPads().map(\.sourceFaces) == pads.map(\.sourceFaces))
        }
        #expect(maximumError < 0.00002)
        #expect(minimumMovement > 0.0001)
        print("RAIN_NATIVE_TEN_DIGITS", "errorM", maximumError, "minimumMovementM", minimumMovement)
    }

    private func exportNativePadGeometry(rig: RecitalNativeHandRig, pads: [RecitalNativeHandRig.FingerPad],
                                         surfaces: [RecitalSkinSurface.Surface]) throws {
        guard let path = ProcessInfo.processInfo.environment["HAPPYPIANIST_NATIVE_PAD_OUTPUT"] else { return }
        let rows: [[String: Any]] = surfaces.map { surface in
            ["id": surface.id, "hand": surface.hand.rawValue,
             "positions": surface.positions.map { [Double($0.x), Double($0.y), Double($0.z)] },
             "triangles": surface.triangles.map(Int.init),
             "sourceModelID": surface.source!.part.modelID, "sourcePartID": surface.source!.part.partID,
             "sourceVertexIndices": surface.source!.vertexIndices, "sourceTriangleIndices": surface.source!.triangleIndices]
        }
        let regions: [[String: Any]] = pads.map { pad in
            ["hand": pad.hand.rawValue, "finger": pad.finger,
             "faces": pad.sourceFaces.map { ["modelID": $0.part.modelID, "partID": $0.part.partID, "triangle": $0.triangle] },
             "vertices": pad.vertices.map { ["part": $0.part, "index": $0.index, "sourceIndex": $0.sourceIndex] },
             "triangles": pad.triangles.map { [$0.x, $0.y, $0.z] }]
        }
        var joints: [[String: Any]] = []
        for hand in RecitalSkinSurface.Hand.allCases {
            let chain = rig.semantics.chain(hand)
            for (finger, names) in ([chain.arm] + chain.digits).enumerated() {
                for name in names {
                    let modelPoint = try rig.position(joint: name)
                    let p = rig.modelToContact * SIMD4(modelPoint, 1)
                    joints.append(["hand": hand.rawValue, "finger": finger, "name": name, "position": [p.x,p.y,p.z]])
                }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["surfaces":rows,"pads":regions,"joints":joints], options:[.sortedKeys])
        try data.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        print("RAIN_NATIVE_PAD_GEOMETRY", path, "bytes", data.count)
    }

    @Test func alteredSideDigitOrMissingCalibrationIsRejectedByTheStageHash() async throws {
        let stageURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let stage = try await RecitalStageResources.bundled()
        let root = FileManager.default.temporaryDirectory.appending(path: "native-rig-identity-" + UUID().uuidString)
        try FileManager.default.copyItem(at: stageURL.deletingLastPathComponent(), to: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = root.appending(path: stageURL.lastPathComponent)
        let rigReference = try #require(stage.configuration.performer.rig)
        let rigURL = try rigReference.resolvedURL(relativeTo: root)
        let original = try Data(contentsOf: rigURL)
        for mismatch in ["side", "digit"] {
            var json = try #require(try JSONSerialization.jsonObject(with: original) as? [String: Any])
            if mismatch == "side" {
                let left = json["left"]
                json["left"] = json["right"]
                json["right"] = left
            } else {
                var left = try #require(json["left"] as? [String: Any])
                var digits = try #require(left["digits"] as? [[String]])
                digits.swapAt(0, 1)
                left["digits"] = digits
                json["left"] = left
            }
            try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: rigURL)
            #expect(throws: RecitalArchiveError.hashMismatch(rigURL.lastPathComponent)) {
                try RecitalStageResources.resolve(configurationURL: configuration, allowResearchMotions: true)
            }
        }
        try original.write(to: rigURL)
        let calibration = try #require(stage.configuration.performer.calibration)
        try FileManager.default.removeItem(at: calibration.resolvedURL(relativeTo: root))
        #expect(throws: (any Error).self) {
            try RecitalStageResources.resolve(configurationURL: configuration, allowResearchMotions: true)
        }
    }
}
