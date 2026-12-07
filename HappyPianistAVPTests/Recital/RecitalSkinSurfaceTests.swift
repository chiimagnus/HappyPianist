import Foundation
import Practice
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalSkinSurfaceTests {
    private typealias Skin = RecitalSkinSurface
    private let identity = matrix_identity_float4x4

    private func translation(_ value: SIMD3<Float>) -> simd_float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(value, 1)
        return matrix
    }

    private func part(_ id: String, _ hand: Skin.Hand, joint: Int = 0,
                      positions: [SIMD3<Float>]? = nil, triangles: [UInt32] = [0, 1, 2],
                      influences: [Skin.Influence]? = nil, width: Int = 1,
                      morphGroup: String? = nil, morphs: [Skin.Morph] = []) -> Skin.Part {
        let points = positions ?? (hand == .left
            ? [SIMD3(-2, 0, 0), SIMD3(-1, 0, 0), SIMD3(-2, 1, 0)]
            : [SIMD3(2, 0, 0), SIMD3(1, 0, 0), SIMD3(2, 1, 0)])
        return .init(id: id, hand: hand, positions: points, triangles: triangles,
                     influences: influences ?? Array(repeating: .init(joint: joint, weight: 1), count: points.count),
                     influencesPerVertex: width, morphGroupID: morphGroup, morphs: morphs)
    }

    private func pose(_ transforms: [simd_float4x4] = [matrix_identity_float4x4],
                      names: [String] = ["root"], morphs: [String: [String: Float]] = [:],
                      output: simd_float4x4 = matrix_identity_float4x4) -> Skin.Pose {
        .init(jointNames: names, jointTransforms: transforms, morphWeights: morphs, modelToOutput: output)
    }

    private func expectClose(_ actual: SIMD3<Float>, _ expected: SIMD3<Float>,
                             tolerance: Float = 1e-6, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(simd_distance(actual, expected) <= tolerance, sourceLocation: sourceLocation)
    }

    @Test func cancelledBindingCannotReturnMaterialIdentity() async throws {
        let joints = [Skin.Joint(name: "root", parent: nil, inverseBind: identity)]
        let parts = [part("left", .left), part("right", .right)]
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try Skin(joints: joints, parts: parts)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        let fresh = try Skin(joints: joints, parts: parts)
        #expect(fresh.materialVertexIDs.flatMap { $0 }.count == 6)
    }

    @Test func restPreservesBothHandsAndAllMaterialPrimitives() throws {
        let parts = [part("left/skin", .left), part("left/nails", .left),
                     part("right/skin", .right), part("right/nails", .right)]
        let surface = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: parts)
        let result = try surface.deform(pose())
        #expect(result.map(\.id) == parts.map(\.id))
        #expect(result.map(\.hand) == [.left, .left, .right, .right])
        for (actual, original) in zip(result, parts) {
            #expect(actual.positions == original.positions)
            #expect(actual.triangles == original.triangles)
        }
    }

    @Test func inverseBindHierarchyAndReorderedPoseGiveKnownSingleBoneMotion() throws {
        let binding = try Skin(joints: [
            .init(name: "root", parent: nil, inverseBind: translation([-1, 0, 0])),
            .init(name: "finger", parent: 0, inverseBind: translation([-1, -2, 0]))
        ], parts: [part("left", .left, joint: 1), part("right", .right)])
        let rest = try binding.deform(pose([translation([1, 0, 0]), translation([0, 2, 0])], names: ["root", "finger"]))
        #expect(rest[0].positions == binding.parts[0].positions)
        #expect(rest[1].positions == binding.parts[1].positions)
        // Rotate the child 90 degrees about the known bind pivot (1, 2, 0).
        var rotated = simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 0, 1]))
        rotated.columns.3 = [0, 2, 0, 1]
        let result = try binding.deform(pose([rotated, translation([1, 0, 0])], names: ["finger", "root"]))
        for (original, actual) in zip(binding.parts[0].positions, result[0].positions) {
            expectClose(actual, [3 - original.y, original.x + 1, original.z])
        }
        #expect(result[1].positions == binding.parts[1].positions)
    }

    @Test func mixedSkinWeightsRemainAuthoredAndZeroPaddingNeedsNoJoint() throws {
        let influences = Array(repeating: [
            Skin.Influence(joint: 0, weight: 0.25), Skin.Influence(joint: 1, weight: 0.75),
            Skin.Influence(joint: 99, weight: 0)
        ], count: 3).flatMap { $0 }
        let binding = try Skin(joints: [
            .init(name: "root", parent: nil, inverseBind: identity),
            .init(name: "finger", parent: 0, inverseBind: identity)
        ], parts: [part("left", .left, influences: influences, width: 3), part("right", .right)])
        let result = try binding.deform(pose([identity, translation([0, 4, 0])], names: ["root", "finger"]))
        for (original, actual) in zip(binding.parts[0].positions, result[0].positions) {
            expectClose(actual, original + [0, 3, 0])
        }
        #expect(binding.parts[0].influences[0].weight == 0.25)
        let material = try binding.materialPoints(morphWeights: [:])
        #expect(material.map(\.count) == binding.parts.map { $0.positions.count })
        for point in material[0] {
            #expect(point.influences.map(\.joint) == [0, 1])
            #expect(point.influences.map(\.weight) == [0.25, 0.75])
        }
    }

    @Test func morphsArePerPrimitiveAndAppliedBeforeSkinning() throws {
        let offsets = Array(repeating: SIMD3<Float>(1, 0, 0), count: 3)
        let morph = Skin.Morph(name: "compression", offsets: offsets)
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: [
            part("left/skin", .left, morphGroup: "left/skin", morphs: [morph]),
            part("left/nails", .left, morphGroup: "left/nails", morphs: [morph]),
            part("right/skin", .right, morphGroup: "right/skin", morphs: [morph])
        ])
        let rotation = simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 0, 1]))
        let weights: [String: [String: Float]] = [
            "left/skin": ["compression": 1], "left/nails": ["compression": 0.5],
            "right/skin": ["compression": 0]
        ]
        let result = try binding.deform(pose([rotation], morphs: weights))
        for (index, amount) in [Float(1), 0.5, 0].enumerated() {
            for (original, actual) in zip(binding.parts[index].positions, result[index].positions) {
                expectClose(actual, [-original.y, original.x + amount, original.z])
            }
        }
    }

    @Test func commonMeasurementSpaceIsAppliedAfterSkinningAndKeepsMirrors() throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left), part("right", .right)])
        let mirrored = try binding.deform(pose([translation([0, 0, 2])]))
        for (left, right) in zip(mirrored[0].positions, mirrored[1].positions) {
            expectClose(left, [-right.x, right.y, right.z])
        }
        let outer = translation([5, 0, 0]) * simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0]))
        let transformed = try binding.deform(pose([translation([0, 0, 2])], output: outer))
        for (source, result) in zip(binding.parts, transformed) {
            for (original, actual) in zip(source.positions, result.positions) {
                expectClose(actual, [7 + original.z, original.y, -original.x])
            }
        }
    }

    @MainActor @Test func sharedNativeParentTransformKeepsTheMeasurementSpaceValid() throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left), part("right", .right)])
        let stage = Entity()
        let model = ModelEntity()
        let reference = Entity()
        stage.addChild(model)
        stage.addChild(reference)
        stage.scale = SIMD3(repeating: 0.28)
        stage.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        stage.position = [0, -0.19, 0.12]
        // The imported scene uses this same shared parent. RealityKit's relative-space inverse
        // returns m33 = 1 + Float.ulpOfOne on the observed SDK, despite cancelling that parent.
        let output = model.transformMatrix(relativeTo: reference)
        let actual = try binding.deform(pose(output: output))
        for (source, result) in zip(binding.parts, actual) {
            for (expected, position) in zip(source.positions, result.positions) {
                expectClose(position, expected)
            }
        }
    }

    @Test(arguments: ["projectiveX", "projectiveY", "projectiveZ", "nonunitHomogeneous", "nonfinite"])
    func invalidMeasurementTransformsRemainRejected(_ invalid: String) throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left), part("right", .right)])
        var output = identity
        switch invalid {
        case "projectiveX": output[0].w = Float.ulpOfOne
        case "projectiveY": output[1].w = Float.ulpOfOne
        case "projectiveZ": output[2].w = Float.ulpOfOne
        case "nonunitHomogeneous": output[3].w = 1.001
        default: output[3].w = .infinity
        }
        #expect(throws: Skin.Failure.self) { try binding.deform(pose(output: output)) }
    }

    @Test func materialBindingMatchesFloatDeformWithMorphsMultipleInfluencesAndScaledParents() throws {
        let left: [SIMD3<Float>] = [[-0.02, 0.03, 0.01], [-0.01, 0.03, 0.01], [-0.02, 0.04, 0.01]]
        let right = left.map { SIMD3(-$0.x, $0.y, $0.z) }
        let morphs: [Skin.Morph] = [
            .init(name: "compression", offsets: [[0.0012, -0.0003, 0.0008], [0.001, 0.0002, 0], [0, -0.0007, 0.0004]]),
            .init(name: "spread", offsets: [[-0.0004, 0.0006, 0.0001], [0.0008, 0, -0.0002], [0.0002, 0.0005, 0]])
        ]
        let mixed = Array(repeating: [Skin.Influence(joint: 0, weight: 0.25),
            Skin.Influence(joint: 1, weight: 0.749999), Skin.Influence(joint: 99, weight: 0)], count: 3).flatMap { $0 }
        let binding = try Skin(joints: [
            .init(name: "root", parent: nil, inverseBind: translation([-0.2, 0.1, 0.04])
                * simd_float4x4(simd_quatf(angle: 0.13, axis: [0, 1, 0]))),
            .init(name: "root/finger", parent: 0, inverseBind: translation([-0.25, -0.05, 0.01])
                * simd_float4x4(diagonal: [1.1, 0.9, 1.2, 1]))
        ], parts: [
            part("left/skin", .left, positions: left, influences: mixed, width: 3, morphGroup: "left/skin", morphs: morphs),
            part("left/nails", .left, joint: 1, positions: left.map { $0 + [0, 0, 0.003] },
                 morphGroup: "left/nails", morphs: morphs),
            part("right/skin", .right, positions: right, influences: mixed, width: 3, morphGroup: "right/skin", morphs: morphs)
        ])
        let weights: [String: [String: Float]] = [
            "left/skin": ["compression": 0.4, "spread": -0.3],
            "left/nails": ["compression": 0.2, "spread": 0.1],
            "right/skin": ["compression": 0, "spread": 0.6]
        ]
        let material = try binding.materialPoints(morphWeights: weights)
        #expect(material.map(\.count) == binding.parts.map { $0.positions.count })
        for (partIndex, source) in binding.parts.enumerated() {
            for vertex in source.positions.indices {
                var morphed = source.positions[vertex]
                for morph in source.morphs {
                    let weight = weights[source.morphGroupID!]![morph.name]!
                    if weight != 0 { morphed += weight * morph.offsets[vertex] }
                }
                let start = vertex * source.influencesPerVertex
                let nonzero = source.influences[start..<(start + source.influencesPerVertex)].filter { $0.weight != 0 }
                let actual = material[partIndex][vertex].influences
                #expect(actual.count == nonzero.count)
                for (exported, original) in zip(actual, nonzero) {
                    #expect(exported.joint == original.joint && exported.weight == Double(original.weight))
                    #expect(exported.localPosition == SIMD4<Double>(binding.joints[original.joint].inverseBind * SIMD4(morphed, 1)))
                }
            }
        }
        let root = Transform(scale: [1.2, 0.8, 1.1],
            rotation: simd_quatf(angle: 0.23, axis: simd_normalize(SIMD3<Float>(1, 2, -1))), translation: [0.25, 0.5, -0.15])
        let finger = Transform(scale: [0.7, 1.4, 0.9], rotation: simd_quatf(angle: -0.31, axis: [0, 0, 1]),
                               translation: [0.02, 0.11, -0.03])
        let kinematics = try PianoHandKinematics(joints: [
            .init(parent: nil, translation: SIMD3<Double>(root.translation),
                  rotation: simd_quatd(vector: SIMD4<Double>(root.rotation.vector)), scale: SIMD3<Double>(root.scale)),
            .init(parent: 0, translation: SIMD3<Double>(finger.translation),
                  rotation: simd_quatd(vector: SIMD4<Double>(finger.rotation.vector)), scale: SIMD3<Double>(finger.scale))
        ], rotations: [
            .init(joint: 1, axis: [0, 0, 1], range: -1...1),
            .init(joint: 0, axis: [1, 0, 0], range: -1...1),
            .init(joint: 1, axis: [0, 1, 0], range: -1...1)
        ])
        let values = [0.17, -0.12, 0.07]
        let evaluated = try kinematics.evaluate(values: values, points: material.flatMap { $0 })
        var posedRoot = root, posedFinger = finger
        posedRoot.rotation = root.rotation * simd_quatf(angle: Float(values[1]), axis: [1, 0, 0])
        posedFinger.rotation = finger.rotation * simd_quatf(angle: Float(values[0]), axis: [0, 0, 1])
            * simd_quatf(angle: Float(values[2]), axis: [0, 1, 0])
        let deformed = try binding.deform(pose([posedFinger.matrix, posedRoot.matrix],
            names: ["root/finger", "root"], morphs: weights)).flatMap(\.positions)
        let maximumError = zip(evaluated.pointPositions, deformed).map { pair in
            simd_distance(pair.0, SIMD3<Double>(pair.1))
        }.max() ?? 0
        // Meter-scale fixture: Float deformation and Double kinematics use different multiplication grouping.
        let tolerance = 2e-6
        print("R1_MATERIAL_BINDING_FLOAT_COMPARISON maxDifferenceMeters=\(maximumError) toleranceMeters=\(tolerance)")
        #expect(maximumError <= tolerance)
    }

    @Test func materialBindingPreservesNonunitWeightSumAndInverseBindHomogeneousW() throws {
        var inverseBind = identity
        inverseBind[3].w = 1 + 2 * Float.ulpOfOne
        let weight: Float = 1 - 4e-6
        let influences = Array(repeating: Skin.Influence(joint: 0, weight: weight), count: 3)
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: inverseBind)], parts: [
            part("left", .left, influences: influences), part("right", .right, influences: influences)
        ])
        let material = try binding.materialPoints(morphWeights: [:])
        let influence = try #require(material.first?.first?.influences.first)
        #expect(influence.weight == Double(weight))
        #expect(influence.localPosition.w == Double(inverseBind[3].w))
        let rootPosition = SIMD3<Double>(4, -3, 2)
        let kinematics = try PianoHandKinematics(joints: [
            .init(parent: nil, translation: rootPosition, rotation: simd_quatd(real: 1, imag: .zero), scale: SIMD3(repeating: 1))
        ], rotations: [])
        let evaluated = try kinematics.evaluate(values: [], points: material.flatMap { $0 })
        let p = influence.localPosition
        let source = SIMD3(p.x, p.y, p.z)
        let expected = (source + rootPosition * p.w) * influence.weight
        #expect(simd_distance(evaluated.pointPositions[0], expected) < 1e-12)
        #expect(simd_distance(evaluated.pointPositions[0], expected / influence.weight) > 1e-6)
        #expect(simd_distance(evaluated.pointPositions[0], (source + rootPosition) * influence.weight) > 1e-8)
        let deformed = try binding.deform(pose([translation(SIMD3<Float>(rootPosition))])).flatMap(\.positions)
        for (actual, reference) in zip(evaluated.pointPositions, deformed) {
            #expect(simd_distance(actual, SIMD3<Double>(reference)) <= 2e-6)
        }
    }

    @Test func materialBindingAndDeformRejectNonfiniteMorphOrBindProducts() throws {
        let morph = Skin.Morph(name: "overflow", offsets: Array(repeating: [.greatestFiniteMagnitude, 0, 0], count: 3))
        let morphed = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: [
            part("left", .left, morphGroup: "left", morphs: [morph]), part("right", .right)
        ])
        let weights: [String: [String: Float]] = ["left": ["overflow": 2]]
        #expect(throws: Skin.Failure.self) { try morphed.materialPoints(morphWeights: weights) }
        #expect(throws: Skin.Failure.self) { try morphed.deform(pose(morphs: weights)) }
        let bound = try Skin(joints: [.init(name: "root", parent: nil,
            inverseBind: simd_float4x4(diagonal: [.greatestFiniteMagnitude, 1, 1, 1]))],
            parts: [part("left", .left), part("right", .right)])
        #expect(throws: Skin.Failure.self) { try bound.materialPoints(morphWeights: [:]) }
        #expect(throws: Skin.Failure.self) { try bound.deform(pose()) }
    }

    @Test func contactsUsePosedTriangleAndRejectInvalidWitnesses() throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left), part("right", .right)])
        let surfaces = try binding.deform(pose([translation([0, 0, 2])]))
        let contact = try surfaces[0].contact(triangle: 0, barycentric: [0.25, 0.25, 0.5])
        expectClose(contact.position, [-1.75, 0.5, 2])
        expectClose(contact.geometricNormal, [0, 0, 1])
        for barycentric: SIMD3<Float> in [[1, 1, 1], [-0.1, 0.1, 1], [.nan, 0, 1]] {
            #expect(throws: Skin.Failure.self) { try surfaces[0].contact(triangle: 0, barycentric: barycentric) }
        }
        #expect(throws: Skin.Failure.self) { try surfaces[0].contact(triangle: -1, barycentric: [1, 0, 0]) }
        #expect(throws: Skin.Failure.self) { try surfaces[0].contact(triangle: 1, barycentric: [1, 0, 0]) }
        let degenerate = Skin.Surface(id: "collapsed", hand: .left,
                                     positions: [.zero, .zero, .zero], triangles: [0, 1, 2])
        #expect(throws: Skin.Failure.self) { try degenerate.contact(triangle: 0, barycentric: [1, 0, 0]) }
    }

    @Test(arguments: ["missing", "duplicate", "wrongName", "extra", "transformCount", "nonfinite", "perspective"])
    func incompleteOrInvalidPosesAreRejected(_ invalid: String) throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left), part("right", .right)])
        var names = ["root"]
        var transforms = [identity]
        switch invalid {
        case "missing": names = []; transforms = []
        case "duplicate": names = ["root", "root"]; transforms = [identity, identity]
        case "wrongName": names = ["unknown"]
        case "extra": names = ["root", "unknown"]; transforms = [identity, identity]
        case "transformCount": transforms = []
        case "nonfinite": transforms[0][3].x = .infinity
        default: transforms[0][0].w = 0.1
        }
        #expect(throws: Skin.Failure.self) { try binding.deform(pose(transforms, names: names)) }
        #expect(try binding.deform(pose())[0].positions == binding.parts[0].positions)
    }

    @Test(arguments: ["missingGroup", "missingName", "wrongName", "extraName", "nonfinite"])
    func ambiguousOrPartialMorphWeightsAreRejected(_ invalid: String) throws {
        let morph = Skin.Morph(name: "compression", offsets: Array(repeating: .zero, count: 3))
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left, morphGroup: "left", morphs: [morph]), part("right", .right)])
        var weights: [String: [String: Float]] = ["left": ["compression": 0]]
        switch invalid {
        case "missingGroup": weights = [:]
        case "missingName": weights["left"] = [:]
        case "wrongName": weights["left"] = ["unknown": 0]
        case "extraName": weights["left"]?["extra"] = 0
        default: weights["left"]?["compression"] = .nan
        }
        #expect(throws: Skin.Failure.self) { try binding.deform(pose(morphs: weights)) }
        #expect(throws: Skin.Failure.self) { try binding.materialPoints(morphWeights: weights) }
    }

    @Test(arguments: ["empty", "nonfinite", "indices", "indexShape", "weightShape", "weightSum", "negativeWeight",
                      "invalidJoint", "morphShape", "morphGroup", "duplicateMorph", "missingHand", "duplicatePart"])
    func invalidSurfaceBindingsAreRejected(_ invalid: String) throws {
        var left = part("left", .left)
        var right = part("right", .right)
        switch invalid {
        case "empty": left = part("left", .left, positions: [])
        case "nonfinite": left = part("left", .left, positions: [[.nan, 0, 0], .zero, .zero])
        case "indices": left = part("left", .left, triangles: [0, 1, 3])
        case "indexShape": left = part("left", .left, triangles: [0, 1])
        case "weightShape": left = part("left", .left, width: 2)
        case "weightSum": left = part("left", .left, influences: Array(repeating: .init(joint: 0, weight: 0.9), count: 3))
        case "negativeWeight": left = part("left", .left, influences: Array(repeating: .init(joint: 0, weight: -1), count: 3))
        case "invalidJoint": left = part("left", .left, joint: 1)
        case "morphShape": left = part("left", .left, morphGroup: "left", morphs: [.init(name: "m", offsets: [])])
        case "morphGroup": left = part("left", .left, morphGroup: "left")
        case "duplicateMorph":
            let morph = Skin.Morph(name: "m", offsets: Array(repeating: .zero, count: 3))
            left = part("left", .left, morphGroup: "left", morphs: [morph, morph])
        case "missingHand": right = part("other", .left)
        default: right = part("left", .right)
        }
        #expect(throws: Skin.Failure.self) {
            try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: [left, right])
        }
    }

    @Test(arguments: ["empty", "duplicateName", "unknownParent", "cycle", "invalidBind"])
    func invalidSkeletonsAreRejected(_ invalid: String) {
        var joints: [Skin.Joint] = [.init(name: "root", parent: nil, inverseBind: identity)]
        switch invalid {
        case "empty": joints = []
        case "duplicateName": joints.append(.init(name: "root", parent: 0, inverseBind: identity))
        case "unknownParent": joints.append(.init(name: "finger", parent: 2, inverseBind: identity))
        case "cycle": joints[0] = .init(name: "root", parent: 0, inverseBind: identity)
        default:
            var invalidMatrix = identity
            invalidMatrix[3].y = .nan
            joints[0] = .init(name: "root", parent: nil, inverseBind: invalidMatrix)
        }
        #expect(throws: Skin.Failure.self) { try Skin(joints: joints, parts: [part("left", .left), part("right", .right)]) }
    }

    @Test(arguments: ["equivalent", "weight", "offset", "name", "hand", "position"])
    func staticMaterialIdentityUsesTheCompleteBinding(_ change: String) throws {
        let points: [SIMD3<Float>] = [[0, 0, 0], [1, 0, 0], [0, 1, 0]]
        let offsets = Array(repeating: SIMD3<Float>(0, 0, 0.125), count: 3)
        let morphs: [Skin.Morph] = [.init(name: "a", offsets: offsets), .init(name: "b", offsets: offsets)]
        let weights = Array(repeating: [Skin.Influence(joint: 0, weight: 0.25),
            .init(joint: 1, weight: 0.75), .init(joint: 99, weight: 0)], count: 3).flatMap { $0 }
        var changedPoints = points, changedMorphs = Array(morphs.reversed())
        let firstWeight: Float = change == "weight" ? 0.5 : 0.25
        let changedWeights = Array(repeating: [Skin.Influence(joint: -9, weight: 0),
            .init(joint: 1, weight: 1 - firstWeight), .init(joint: 0, weight: firstWeight)], count: 3).flatMap { $0 }
        if change == "position" { changedPoints[0].x = 0.125 }
        if change == "offset" {
            var values = offsets
            values[0].y = 0.125
            changedMorphs[0] = .init(name: "b", offsets: values)
        }
        if change == "name" { changedMorphs[0] = .init(name: "different", offsets: offsets) }
        let binding = try Skin(joints: [
            .init(name: "root", parent: nil, inverseBind: identity),
            .init(name: "finger", parent: 0, inverseBind: identity)
        ], parts: [
            part("source", .left, positions: points, influences: weights, width: 3, morphGroup: "source", morphs: morphs),
            part("seam", change == "hand" ? .right : .left, positions: changedPoints,
                 influences: changedWeights, width: 3, morphGroup: "seam", morphs: changedMorphs),
            part("right", .right)
        ])
        #expect((binding.materialVertexIDs[0][0] == binding.materialVertexIDs[1][0]) == (change == "equivalent"))
        #expect(binding.parts[1].influences[0].joint == -9)
        #expect(binding.parts[1].morphs.map(\.name) == changedMorphs.map(\.name))
    }

    @Test func posedSeamDisagreementRemainsUnresolved() throws {
        let offsets = Array(repeating: SIMD3<Float>(0, 0, 1), count: 3)
        let morph = Skin.Morph(name: "m", offsets: offsets)
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: [
            part("a", .left, positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0]], morphGroup: "a", morphs: [morph]),
            part("b", .left, positions: [[1, 0, 0], [1, 1, 0], [0, 1, 0]], morphGroup: "b", morphs: [morph]),
            part("right", .right, positions: [[5, 0, 0], [6, 0, 0], [5, 1, 0]])
        ])
        #expect(binding.materialVertexIDs[0][1] == binding.materialVertexIDs[1][0])
        #expect(binding.materialVertexIDs[0][2] == binding.materialVertexIDs[1][2])
        #expect(Set(binding.materialVertexIDs.flatMap { $0 }).count == 7)
        let reviewer = try binding.makeSurfaceReviewer()
        let joined = try binding.deform(pose(morphs: ["a": ["m": 1], "b": ["m": 1]]))
        let clear = reviewer.review(vertices: joined.flatMap(\.positions))
        #expect(clear.status == .clear && clear.metrics.sharedEdgePairs == 1)
        let separated = try binding.deform(pose(morphs: ["a": ["m": 0], "b": ["m": 1]]))
        let rejected = reviewer.review(vertices: separated.flatMap(\.positions))
        #expect(rejected.status == .unresolved)
        #expect(rejected.issues.first?.reason == .materialPositionMismatch)
    }

    @Test(arguments: [false, true])
    func reviewIncludesBothHandsAfterActualSkinMotion(_ crossing: Bool) throws {
        let right: [SIMD3<Float>] = crossing
            ? [[0.5, 0.5, 3], [1.5, 0.5, 1], [0.5, 1.5, 1]]
            : [[0.5, 0.5, 2], [1.5, 0.5, 2], [0.5, 1.5, 2]]
        let binding = try Skin(joints: [
            .init(name: "root", parent: nil, inverseBind: identity),
            .init(name: "right", parent: 0, inverseBind: identity)
        ], parts: [part("left", .left, positions: [[0, 0, 0], [2, 0, 0], [0, 2, 0]]),
                   part("right", .right, joint: 1, positions: right)])
        let reviewer = try binding.makeSurfaceReviewer()
        let initial = try binding.deform(pose([identity, identity], names: ["root", "right"]))
        #expect(reviewer.review(vertices: initial.flatMap(\.positions)).status == .clear)
        let final = try binding.deform(pose([identity, translation([0, 0, -2])], names: ["root", "right"]))
        let result = reviewer.review(vertices: final.flatMap(\.positions))
        #expect(result.status == .violation)
        #expect(result.metrics.originalVertices == 6 && result.metrics.originalTriangles == 2)
        let pair = try #require(result.intersections.first)
        #expect(pair.firstTriangleIndex == 0 && pair.secondTriangleIndex == 1)
        #expect(pair.kind == (crossing ? .crossing : .coplanarOverlap))
    }

    @Test func reviewRejectsDuplicateAuthoredFacesWithoutDiscardingRenderParts() throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
            parts: [part("a", .left), part("b", .left), part("right", .right)])
        #expect(try binding.deform(pose()).count == 3)
        #expect(throws: PianoSkinSurfaceReview.InputError.duplicateMaterialTriangle) { try binding.makeSurfaceReviewer() }
    }

    @Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]])
    func namedMorphAccumulationIsIndependentOfNativeEnumeration(_ order: [Int]) throws {
        let offsets: [Float] = [1, Float.ulpOfOne, -1]
        let names = ["a", "b", "c"]
        let morphs = zip(names, offsets).map { Skin.Morph(name: $0.0,
            offsets: Array(repeating: SIMD3<Float>(0, 0, $0.1), count: 3)) }
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: [
            part("a", .left, positions: [[0, 0, 1], [1, 0, 1], [0, 1, 1]],
                 morphGroup: "a", morphs: morphs),
            part("b", .left, positions: [[1, 0, 1], [1, 1, 1], [0, 1, 1]],
                 morphGroup: "b", morphs: order.map { morphs[$0] }),
            part("right", .right, positions: [[5, 0, 0], [6, 0, 0], [5, 1, 0]])
        ])
        let weights = Dictionary(uniqueKeysWithValues: names.map { ($0, Float(1)) })
        let posed = try binding.deform(pose(morphs: ["a": weights, "b": weights]))
        #expect(posed[0].positions[1] == posed[1].positions[0])
        #expect(posed[0].positions[2] == posed[1].positions[2])
        #expect(binding.parts[1].morphs.map(\.name) == order.map { names[$0] })
        if order == [1, 2, 0] {
            let unprescribed = order.reduce(Float(1)) { $0 + offsets[$1] }
            #expect(unprescribed == 1 + Float.ulpOfOne)
            #expect(posed[1].positions[0].z == 1)
        }
        let review = try binding.makeSurfaceReviewer().review(vertices: posed.flatMap(\.positions))
        #expect(review.status == .clear && review.metrics.sharedEdgePairs == 1)
        var changed = weights
        changed["c"] = 0
        let separated = try binding.deform(pose(morphs: ["a": weights, "b": changed]))
        #expect(try binding.makeSurfaceReviewer().review(vertices: separated.flatMap(\.positions)).status == .unresolved)
    }

    @Test func dynamicCMCMaterialsKeepEveryInfluenceAndDoNotBakeCurrentWeightsTwice() throws {
        let names = (0..<27).map { "native_\($0)" }
        let morphs = names.enumerated().map { channel, name in
            Skin.Morph(name: name, offsets: [
                SIMD3<Float>(Float(channel - 13) * 0.0001, Float(channel % 3) * 0.0002, -0.0003),
                .zero, SIMD3<Float>(0.0001, -Float(channel) * 0.00002, 0.0003)])
        }
        let mixed = Array(repeating: [Skin.Influence(joint: 0, weight: 0.3),
            .init(joint: 1, weight: 0.699999), .init(joint: 99, weight: 0)], count: 3).flatMap { $0 }
        let binding = try Skin(joints: [
            .init(name: "root", parent: nil, inverseBind: translation([0.1, -0.2, 0.03])),
            .init(name: "root/skin", parent: 0, inverseBind: simd_float4x4(diagonal: [1.1, 0.9, 1.2, 1])),
            .init(name: "root/cmc", parent: 0, inverseBind: identity)
        ], parts: [
            part("left", .left, positions: [[-0.02, 0.01, 0], [-0.01, 0.01, 0], [-0.02, 0.02, 0]],
                 influences: mixed, width: 3, morphGroup: "left", morphs: Array(morphs.reversed())),
            part("right", .right)
        ])
        let driver = PianoCMCCorrectiveField.Driver(joint: 2, restLocalRotation: simd_quatd(real: 1, imag: .zero), side: .left)
        let kinematics = try PianoHandKinematics(joints: [
            .init(parent: nil, translation: .zero, rotation: simd_quatd(real: 1, imag: .zero), scale: [1, 1, 1]),
            .init(parent: 0, translation: [0.01, 0, 0], rotation: simd_quatd(real: 1, imag: .zero), scale: [1, 1, 1]),
            .init(parent: 0, translation: .zero, rotation: simd_quatd(real: 1, imag: .zero), scale: [1, 1, 1])
        ], rotations: [.init(joint: 2, axis: [0, 0, 1], range: -0.4...0.4)], cmcDrivers: [driver])
        let weights = try kinematics.cmcWeights(values: [0.21])[0]
        let current = ["left": Dictionary(uniqueKeysWithValues: zip(names, weights.map(Float.init)))]
        let zero = ["left": Dictionary(uniqueKeysWithValues: names.map { ($0, Float(0)) })]
        let mapping = ["left": Skin.CMCCorrection(driver: 0, morphNames: names)]
        let material = try binding.materialPoints(morphWeights: current, cmcCorrections: mapping)
        let neutralMaterial = try binding.materialPoints(morphWeights: zero, cmcCorrections: mapping)
        #expect(material[0][1].cmcCorrection == nil)
        #expect(material[1].allSatisfy { $0.cmcCorrection == nil })
        for vertex in [0, 2] {
            let point = material[0][vertex]
            #expect(point.influences.map(\.joint) == [0, 1])
            #expect(point.influences.map(\.weight) == [Double(Float(0.3)), Double(Float(0.699999))])
            #expect(point.influences.map(\.localPosition) == neutralMaterial[0][vertex].influences.map(\.localPosition))
            let correction = try #require(point.cmcCorrection)
            for (index, influence) in point.influences.enumerated() {
                for channel in 0..<27 {
                    #expect(correction.influenceOffsets[index][channel]
                        == SIMD4<Double>(binding.joints[influence.joint].inverseBind * SIMD4(morphs[channel].offsets[vertex], 0)))
                }
            }
            #expect(try kinematics.parameterDependencies(of: point) == [0])
        }
        let calculated = try kinematics.evaluate(values: [0.21], points: material.flatMap { $0 })
        let actual = try binding.deform(pose([identity, translation([0.01, 0, 0]),
            simd_float4x4(simd_quatf(angle: 0.21, axis: [0, 0, 1]))],
            names: ["root", "root/skin", "root/cmc"], morphs: current)).flatMap(\.positions)
        for (expected, observed) in zip(calculated.pointPositions, actual) {
            #expect(simd_distance(expected, SIMD3<Double>(observed)) < 0.0000003)
        }
        #expect(simd_length(calculated.pointJacobians[0][0]) > 0)
    }

    @Test(arguments: ["unknownPart", "negativeDriver", "short", "duplicate", "missing", "nanWeight"])
    func dynamicCMCMaterialMappingRejectsIncompleteFields(_ invalid: String) throws {
        let names = (0..<27).map { "m\($0)" }
        let morphs = names.map { Skin.Morph(name: $0, offsets: Array(repeating: SIMD3<Float>.zero, count: 3)) }
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)], parts: [
            part("left", .left, morphGroup: "left", morphs: morphs), part("right", .right)
        ])
        var mappedNames = names
        if invalid == "short" { mappedNames.removeLast() }
        if invalid == "duplicate" { mappedNames[26] = names[0] }
        if invalid == "missing" { mappedNames[26] = "absent" }
        var weights = ["left": Dictionary(uniqueKeysWithValues: names.map { ($0, Float(0)) })]
        if invalid == "nanWeight" { weights["left"]?[names[0]] = .nan }
        let map = [invalid == "unknownPart" ? "absent" : "left":
            Skin.CMCCorrection(driver: invalid == "negativeDriver" ? -1 : 0, morphNames: mappedNames)]
        #expect(throws: Skin.Failure.self) { try binding.materialPoints(morphWeights: weights, cmcCorrections: map) }
    }

    private func cmcFixture(sourceChannelChange: Bool = false, missingDriver: Bool = false) throws
        -> (RecitalPerformerSkinBinding, RecitalCompleteMotionDocument.Pose) {
        let sourceNames = RecitalPerformerSkinBinding.CMCCorrectives.sourceNames
        let identityQ = simd_quatd(real: 1, imag: .zero)
        func transform(_ rotation: simd_quatd) -> RecitalCompleteMotionDocument.JointTransform {
            let q = rotation.vector
            return .init(position: [0, 0, 0], rotation: [q.x, q.y, q.z, q.w], scale: [1, 1, 1])
        }
        let leftRest = simd_quatd(angle: 0.13, axis: [0, 1, 0])
        let rightRest = simd_quatd(angle: -0.17, axis: [1, 0, 0])
        let joints: [RecitalCompleteMotionDocument.Binding.Joint] = [
            .init(name: "root", parent: nil, rest: transform(identityQ)),
            .init(name: missingDriver ? "other" : "thumb_1_l", parent: "root", rest: transform(leftRest)),
            .init(name: "thumb_1_r", parent: "root", rest: transform(rightRest))
        ]
        let nativeJoints: [Skin.Joint] = [
            .init(name: "root", parent: nil, inverseBind: identity),
            .init(name: "root/thumb_1_r", parent: 0, inverseBind: identity),
            .init(name: missingDriver ? "root/other" : "root/thumb_1_l", parent: 0, inverseBind: identity)
        ]
        var rows: [RecitalCompleteMotionDocument.Binding.Morph] = [
            .init(mesh: "face", source: .init(nodeIndex: 0, meshIndex: 0, primitiveIndex: 0), names: ["expression"])
        ]
        var mappings: [RecitalPerformerSkinBinding.Morph] = [
            .init(row: 0, groupID: "face", names: ["nativeExpression"], channels: [0])
        ]
        var parts: [Skin.Part] = []
        for index in 0..<4 {
            let sourceOrder = index.isMultiple(of: 2) ? Array((0..<27).reversed()) : Array(1..<27) + [0]
            let nativeOrder = Array(3..<27) + [0, 1, 2]
            let nativeNames = (0..<27).map { "native_\($0)" }
            var names = sourceOrder.map { sourceNames[$0] }
            if sourceChannelChange && index == 0 { names[0] = "differentSource" }
            rows.append(.init(mesh: "hand\(index)",
                source: .init(nodeIndex: index + 1, meshIndex: index + 1, primitiveIndex: 0), names: names))
            mappings.append(.init(row: index + 1, groupID: "hand\(index)",
                names: nativeOrder.map { nativeNames[$0] }, channels: nativeOrder.map { sourceOrder.firstIndex(of: $0)! }))
            let hand: Skin.Hand = index < 2 ? .left : .right
            let morphs = nativeOrder.reversed().map { channel in
                Skin.Morph(name: nativeNames[channel], offsets: Array(repeating: SIMD3<Float>(0, 0, Float(channel) * 0.00001), count: 3))
            }
            parts.append(part("hand\(index)", hand, joint: hand == .left ? 2 : 1,
                morphGroup: "hand\(index)", morphs: morphs))
        }
        let binding = RecitalCompleteMotionDocument.Binding(joints: joints, morphs: rows)
        let performer = try RecitalPerformerSkinBinding(skin: Skin(joints: nativeJoints, parts: parts),
            binding: binding, morphs: mappings)
        var posed = joints.map(\.rest)
        posed[0] = transform(simd_quatd(angle: 0.32, axis: [0, 0, 1]))
        posed[1] = transform(leftRest * simd_quatd(angle: 0.21, axis: [0, 0, 1]))
        posed[2] = transform(rightRest * simd_quatd(angle: -0.19, axis: [0, 1, 0]))
        return (performer, .init(time: 1, joints: posed,
            morphs: [[0.37]] + Array(repeating: Array(repeating: 0, count: 27), count: 4)))
    }

    @Test func sourceCMCMappingUsesAuthorRestAndPerPrimitiveChannelPermutations() throws {
        let (performer, seed) = try cmcFixture()
        let cmc = try RecitalPerformerSkinBinding.CMCCorrectives(performer: performer)
        #expect(cmc.drivers.map(\.joint) == [2, 1])
        let result = try cmc.applying(to: seed)
        try cmc.validate(result)
        #expect(result.morphs[0] == [0.37])
        #expect(result.joints.map(\.rotation) == seed.joints.map(\.rotation))
        let weights = try performer.morphWeights(for: result)
        for part in performer.skin.parts {
            let map = try #require(cmc.materialCorrections[part.id])
            let sourceJoint = part.hand == .left ? 1 : 2
            let driver = cmc.drivers[map.driver]
            #expect(driver.restLocalRotation.vector == SIMD4(performer.binding.joints[sourceJoint].rest.rotation))
            let expected = try PianoCMCCorrectiveField.evaluate(driver: driver,
                currentLocalRotation: simd_quatd(vector: SIMD4(seed.joints[sourceJoint].rotation))).weights
            let group = try #require(weights[part.morphGroupID!])
            #expect(map.morphNames == (0..<27).map { "native_\($0)" })
            #expect(map.morphNames.map { group[$0]! } == expected.map(Float.init))
        }
        let neutral = try cmc.applying(to: .init(time: 0, joints: performer.binding.joints.map(\.rest), morphs: seed.morphs))
        #expect(neutral.morphs.dropFirst().allSatisfy { $0.allSatisfy { $0 == 0 } })
        #expect(throws: RecitalCompleteMotionError.binding) { try cmc.validate(seed) }
        let outOfDomain = simd_quatd(vector: SIMD4(performer.binding.joints[1].rest.rotation))
            * simd_quatd(angle: 0.9, axis: [1, 0, 0])
        var joints = seed.joints
        let q = outOfDomain.vector, old = joints[1]
        joints[1] = .init(position: old.position, rotation: [q.x, q.y, q.z, q.w], scale: old.scale)
        #expect(throws: PianoCMCCorrectiveField.Failure.self) {
            try cmc.applying(to: .init(time: seed.time, joints: joints, morphs: seed.morphs))
        }
    }

    @Test(arguments: [false, true])
    func sourceCMCCannotGuessMissingDriverOrChannelIdentity(_ missingDriver: Bool) throws {
        let (performer, _) = try cmcFixture(sourceChannelChange: !missingDriver, missingDriver: missingDriver)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try RecitalPerformerSkinBinding.CMCCorrectives(performer: performer)
        }
    }

    @Test func materialWitnessPreservesDynamicFieldsAndTheirBarycentricDerivative() throws {
        let identityQ = simd_quatd(real: 1, imag: .zero)
        let channels = (0..<27).map { SIMD4<Double>(Double($0 - 13) * 0.001, Double($0 % 3) * 0.002, 0, 0) }
        let dynamic = PianoHandKinematics.MaterialPoint(influences: [
            .init(joint: 0, localPosition: [0.1, 0.02, 0, 1], weight: 0.4),
            .init(joint: 0, localPosition: [0.2, 0.03, 0, 1.0000001], weight: 0.6)
        ], cmcCorrection: .init(driver: 0, influenceOffsets: [channels, channels]))
        let fixed = PianoHandKinematics.MaterialPoint(influences: [
            .init(joint: 0, localPosition: [-0.03, 0.01, 0, 1], weight: 1)
        ])
        let witness = try RecitalContactPlanner.materialWitness([dynamic, fixed], weights: [0.25, 0.75])
        #expect(witness.influences.map(\.weight) == [0.1, 0.15, 0.75])
        #expect(witness.cmcCorrection?.influenceOffsets[2] == Array(repeating: .zero, count: 27))
        let kinematics = try PianoHandKinematics(joints: [
            .init(parent: nil, translation: .zero, rotation: identityQ, scale: [1, 1, 1]),
            .init(parent: 0, translation: .zero, rotation: identityQ, scale: [1, 1, 1])
        ], rotations: [.init(joint: 1, axis: [1, 0, 0], range: -0.4...0.4)],
            cmcDrivers: [.init(joint: 1, restLocalRotation: identityQ, side: .right)])
        for value in [-0.3, 0, 0.25] {
            let result = try kinematics.evaluate(values: [value], points: [dynamic, fixed, witness])
            #expect(simd_distance(result.pointPositions[2],
                0.25 * result.pointPositions[0] + 0.75 * result.pointPositions[1]) < 1e-15)
            #expect(simd_distance(result.pointJacobians[2][0],
                0.25 * result.pointJacobians[0][0] + 0.75 * result.pointJacobians[1][0]) < 1e-15)
        }
        let other = PianoHandKinematics.MaterialPoint(influences: fixed.influences,
            cmcCorrection: .init(driver: 1, influenceOffsets: [channels]))
        #expect(throws: RecitalContactPlanner.Failure.self) {
            try RecitalContactPlanner.materialWitness([dynamic, other], weights: [0.5, 0.5])
        }
        #expect(try RecitalContactPlanner.materialWitness([dynamic, other], weights: [1, 0]).cmcCorrection?.driver == 0)
        for weights in [[Double.nan, 1], [-0.1, 1.1], [0, 0], [1]] {
            #expect(throws: RecitalContactPlanner.Failure.self) {
                try RecitalContactPlanner.materialWitness([dynamic, fixed], weights: weights)
            }
        }
    }

    @Test func computationCrossesAnActorBoundaryWithoutHoldingRealityKitObjects() async throws {
        let binding = try Skin(joints: [.init(name: "root", parent: nil, inverseBind: identity)],
                               parts: [part("left", .left), part("right", .right)])
        let input = pose()
        let result = try await Task.detached { try binding.deform(input) }.value
        #expect(result[0].positions == binding.parts[0].positions)
    }
}
