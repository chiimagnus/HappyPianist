import CryptoKit
import Foundation
import RecitalAssets
import RealityKit
import Testing
import simd
@testable import HappyPianistAVP

struct RecitalNativeImportContractTests {
    private typealias Contract = RecitalNativeImportContract

    // Independent packed little-endian fixtures: three Float32 xyz values (36 bytes),
    // not three padded SIMD3 values. The first POSITION includes negative zero.
    private let positionSHA = "70340bcaddefe6782419ce4f960096ec9992dfd088d3303ace88f50e3ce5e2d3"
    private let normalSHA = "4e9f1cf63b19853749924b2a375e24a50a592abda0f4737bbc04ff0ae2cba3f7"
    private let triangleSHA = "ad5dc1478de06a4c2728ea528bd9361a4b945e92a414bf4d180cedaaeaa5f4cc"
    private let curlSHA = "ad7284d938ef234458fae8f5d395ac93c51ba2636a96aeea2bbd8bde50ee3a42"
    private let spreadSHA = "2041cc448a7b6ef1948de3b161ee4727881784572da914f222cd77fa25f7a645"

    private let hashFields = [
        "positionBufferSHA256", "normalBufferSHA256",
        "triangleIndexBufferSHA256", "blendShapePositionBufferSHA256"
    ]

    private func partObject(_ id: String = "mesh", evidenceMask: Int = 15) -> [String: Any] {
        var object: [String: Any] = [
            "modelID": id, "partID": "part", "vertices": 3, "triangles": 1,
            "materialIndex": 0, "skeletonID": "skeleton",
            "blendShapeNames": ["curl", "spread"], "blendShapeOffsetCounts": ["curl": 3, "spread": 3]
        ]
        let values: [Any] = [positionSHA, normalSHA, triangleSHA, ["curl": curlSHA, "spread": spreadSHA]]
        for (index, field) in hashFields.enumerated() where evidenceMask & (1 << index) != 0 {
            object[field] = values[index]
        }
        return object
    }

    private func decodePart(_ object: [String: Any]) throws -> Contract.Part {
        try JSONDecoder().decode(Contract.Part.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func model(_ parts: [Contract.Part], name: String = "performer") -> Contract.Model {
        .init(entityName: name, materialCount: 1, expectedMaterialCount: 1,
              parts: parts, groups: [], jointPaths: [])
    }

    /// Evidence-only fixture; empty source bindings intentionally do not describe a usable asset.
    private func contract(_ models: [Contract.Model]) -> Contract {
        let digest = String(repeating: "0", count: 64)
        return .init(version: 3, performerSHA256: digest, performerSourceSha256: digest,
            rigSourceSha256: digest, pianoSHA256: digest, pianoSourceSha256: digest,
            geometrySHA256: digest, units: "meters", upAxis: "Y", pianistDirection: "-Z",
            sourceMeshes: [], sourceJoints: [], models: models)
    }

    private func verifyEncodedEvidence(_ value: Contract) throws -> Contract {
        let data = try JSONEncoder().encode(value)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return try Contract.verified(data: data, expectedSHA256: digest)
    }

    private func geometry(_ id: String = "mesh", change: String = "") -> Contract.PartGeometry {
        var modelID = id, partID = "part", materialIndex = 0
        var skeletonID: String? = "skeleton"
        var positions: [SIMD3<Float>] = [[1, -0.0, -2.5], [0, 1, 0], [0, 0, 1]]
        var normals = Array(repeating: SIMD3<Float>(0, 1, 0), count: 3)
        var indices: [UInt32] = [0, 1, 2]
        var morphs = [
            "curl": Array(repeating: SIMD3<Float>(0, 0.125, 0), count: 3),
            "spread": Array(repeating: SIMD3<Float>(0.25, 0, 0), count: 3)
        ]
        switch change {
        case "position": positions[0].x = 1.0001
        case "positionOrder": positions.swapAt(0, 1)
        case "signedZero": positions[0].y = 0
        case "normal": normals[0].y = -1
        case "indices": indices.swapAt(1, 2)
        case "morph": morphs["curl"]?[1].z = 0.03125
        case "morphNames":
            let curl = morphs["curl"]
            morphs["curl"] = morphs["spread"]
            morphs["spread"] = curl
        case "positionCount": positions.removeLast()
        case "normalCount": normals.removeLast()
        case "indexCount": indices.append(0)
        case "missingMorph": morphs.removeValue(forKey: "spread")
        case "extraMorph": morphs["unknown"] = morphs["spread"]
        case "morphCount": morphs["curl"]?.removeLast()
        case "modelID": modelID = "unknown"
        case "partID": partID = "unknown"
        case "material": materialIndex = 1
        case "skeleton": skeletonID = "otherSkeleton"
        case "missingSkeleton": skeletonID = nil
        default: break
        }
        return .init(modelID: modelID, partID: partID, materialIndex: materialIndex,
            skeletonID: skeletonID, positions: positions, normals: normals,
            triangleIndices: indices, morphs: morphs)
    }

    @Test func bundledRainUsesVerifiedDynamicBindingWithoutActions() throws {
        let url = try #require(RecitalStageResources.bundledConfigurationURL)
        let stage = try RecitalStageResources.resolve(configurationURL: url, allowResearchMotions: true)
        #expect(stage.configuration.performer.binding == .verifiedNativeBinding)
        #expect(stage.nativeImportContract != nil)
        #expect(stage.assets != nil)
        #expect(stage.configuration.researchMotions == nil)
    }

    // Generated by the actual macOS capture plus independent OpenUSD comparison.
    // This exact artifact pins the source rig, every native part/weight slot and
    // inverse bind; it does not authorize an unreviewed musical performance.
    @MainActor @Test func rainMaterialPartsAndSourceRestBindThroughActualNativePublisher() async throws {
        let stage = try await RecitalStageResources.bundled()
        let url = try #require(Bundle(for: RainBindingFixtureAnchor.self)
            .url(forResource: "native-import-contract", withExtension: "json"))
        let expected = try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
        #expect(expected.performerSHA256 == stage.configuration.performer.model.sha256)
        #expect(expected.pianoSHA256 == stage.configuration.piano.model.sha256)
        #expect(expected.rigSourceSha256 == stage.configuration.performer.rig?.sha256)
        let assets = RecitalSpatialAssets(version: 3, units: expected.units, upAxis: expected.upAxis,
            pianistDirection: expected.pianistDirection,
            performer: .init(file: stage.configuration.performer.model.file, sha256: expected.performerSHA256),
            piano: .init(file: stage.configuration.piano.model.file, sha256: expected.pianoSHA256),
            geometry: .init(file: stage.configuration.piano.geometry.file, sha256: expected.geometrySHA256),
            performerSourceSha256: expected.performerSourceSha256, rigSourceSha256: expected.rigSourceSha256,
            meshes: expected.sourceMeshes, pianoSourceSha256: expected.pianoSourceSha256, joints: expected.sourceJoints)
        let performer = try await Entity(contentsOf: stage.performerURL)
        let imported = try expected.prepare(performer, assets: assets)
        #expect(imported.partCount == 21)
        #expect(Set(expected.sourceMeshes.map { $0.native.modelID }).count == 16)
        #expect(expected.sourceJoints.count == 393)
        #expect(expected.sourceJoints.filter { $0.anatomicalParent != nil }.count == 178)
        let parents = Dictionary(uniqueKeysWithValues: expected.sourceJoints.compactMap { joint in
            joint.anatomicalParent.map { (joint.name, $0) }
        })
        #expect(parents["DEF_Clavicle_R"] == "DEF_Spine3")
        #expect(parents["DEF_Upperarm1_R"] == "DEF_Clavicle_R")
        #expect(parents["DEF_Head"] == "DEF_Neck")
        #expect(parents["DEF_Shin1_R"] == "DEF_Thigh1_R")
        #expect(parents["DEF_Foot_R"] == "DEF_Shin1_R")
        #expect(parents["DEF_Toe_R"] == "DEF_Foot_R")
        let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
        let publisher = try RecitalPerformerPose(imported: imported, assets: assets, binding: binding)
        let rest = binding.joints.map(\.rest)
        try publisher.apply(.init(time: 0, joints: rest, morphs: []))
        for model in imported.models {
            #expect(model.entity.jointTransforms.count == 393)
        }
    }


    #if DEBUG
    @Test func completeAndCompactResearchTracksUseTheSameAnatomicalSampling() async throws {
        let bundled = try await RecitalStageResources.bundled()
        let url = try #require(Bundle(for: RainBindingFixtureAnchor.self)
            .url(forResource: "native-import-contract", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let contract = try JSONDecoder().decode(Contract.self, from: data)
        let configData = try JSONEncoder().encode(bundled.configuration)
        var values = try #require(JSONSerialization.jsonObject(with: configData) as? [String: Any])
        var performer = try #require(values["performer"] as? [String: Any])
        performer["nativeImportContract"] = ["file": "NativeImportContract.json", "sha256": RecitalStageResources.digest(data)]
        performer["binding"] = "verifiedNativeBinding"
        values["performer"] = performer
        values["scope"] = "localResearch"
        let configuration = try JSONDecoder().decode(type(of: bundled.configuration),
            from: JSONSerialization.data(withJSONObject: values))
        try configuration.validate(allowResearchMotions: true)
        let assets = RecitalSpatialAssets(version: 3, units: contract.units, upAxis: contract.upAxis,
            pianistDirection: contract.pianistDirection,
            performer: .init(file: configuration.performer.model.file, sha256: contract.performerSHA256),
            piano: .init(file: configuration.piano.model.file, sha256: contract.pianoSHA256),
            geometry: .init(file: configuration.piano.geometry.file, sha256: contract.geometrySHA256),
            performerSourceSha256: contract.performerSourceSha256,
            rigSourceSha256: contract.rigSourceSha256, meshes: contract.sourceMeshes,
            pianoSourceSha256: contract.pianoSourceSha256, joints: contract.sourceJoints)
        try contract.validate(assets: assets)
        let stage = LoadedRecitalStage(configuration: configuration, configurationSHA256: bundled.configurationSHA256,
            performerURL: bundled.performerURL, pianoURL: bundled.pianoURL, geometryURL: bundled.geometryURL,
            geometryBytes: bundled.geometryBytes,
            geometry: bundled.geometry, assets: assets, nativeImportContract: contract)
        let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
        let validation = try binding.poseValidation()
        typealias Doc = RecitalResearchMotion.Document
        let names = ["DEF_Spine2", "DEF_Upperarm1_R"]
        let indices = try names.map { name in
            try #require(binding.joints.firstIndex { $0.name == name })
        }
        let rest = binding.joints.map(\.rest.rotation)
        func rotations(_ u: Double) -> [[Double]] {
            var result = rest
            for (index, axis) in zip(indices, [SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0)]) {
                let q = (simd_quatd(vector: SIMD4(rest[index])) * simd_quatd(angle: 0.40 * u, axis: axis)).vector
                result[index] = [q.x, q.y, q.z, q.w]
            }
            return result
        }
        let a = rotations(-0.25), b = rotations(1)
        let frames: [RecitalCompleteMotionDocument.Pose] = [
            .init(time: 0, joints: try validation.jointTransforms(rotations: a), morphs: []),
            .init(time: 1, joints: try validation.jointTransforms(rotations: b), morphs: []),
        ]
        func track(_ compact: Bool) throws -> RecitalResearchMotion {
            let digest = String(repeating: "0", count: 64)
            let document = Doc(version: 1, kind: "research-local-trs/v1", interpolation: RecitalPoseSampling.interpolation,
                title: "Same two poses", identities: .init(score: digest, plan: digest, performance: digest,
                    physicalConfiguration: stage.configuration.physicalIdentity),
                provenance: .init(sourceMotionSHA256: digest, method: "Synthetic", morphs: "None",
                    limitations: ["No contact claim"]), maximumFrameInterval: 1, binding: binding,
                frames: compact ? nil : frames, animatedJoints: compact ? names : nil,
                rotationFrames: compact ? [.init(time: 0, rotations: indices.map { a[$0] }),
                                           .init(time: 1, rotations: indices.map { b[$0] })] : nil)
            return try RecitalResearchMotion(document: document, stage: stage)
        }
        let full = try track(false), compact = try track(true)
        for time in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let x = try #require(try full.pose(at: time))
            let y = try #require(try compact.pose(at: time))
            #expect(x.joints.map(\.matrix) == y.joints.map(\.matrix))
        }
        for time in [-0.0001, 1.0001] {
            #expect(try full.pose(at: time) == nil)
            #expect(try compact.pose(at: time) == nil)
        }
    }
    #endif

    private func skin(_ change: String = "") -> Contract.Skin {
        // Independent Python struct.pack("<qf", joint, weight) digest. Zero padding
        // keeps its unused index and sign bit rather than being normalized away.
        var slots: [RecitalSkinSurface.Influence] = [
            .init(joint: 0, weight: 0.75), .init(joint: 1, weight: 0.25),
            .init(joint: 1, weight: 1), .init(joint: 17, weight: 0),
            .init(joint: 0, weight: 0), .init(joint: 1, weight: 1)
        ]
        var width = 2
        switch change {
        case "slotOrder": slots.swapAt(0, 1)
        case "weight":
            slots[0] = .init(joint: 0, weight: 0.5)
            slots[1] = .init(joint: 1, weight: 0.5)
        case "zeroIndex": slots[3] = .init(joint: 18, weight: 0)
        case "signedZero": slots[4] = .init(joint: 0, weight: -0.0)
        case "activeIndex": slots[0] = .init(joint: 2, weight: 0.75)
        case "negative": slots[0] = .init(joint: 0, weight: -0.75)
        case "nonfinite": slots[0] = .init(joint: 0, weight: .nan)
        case "sum": slots[0] = .init(joint: 0, weight: 0.74)
        case "truncated": slots.removeLast()
        case "width": width = 3
        default: break
        }
        return .init(influencesPerVertex: width, influences: slots)
    }

    private func skeleton(_ change: String = "") -> [RecitalSkinSurface.Joint] {
        var inverse = matrix_identity_float4x4
        inverse.columns.3.x = -0.1
        var name = "root/child", parent: Int? = 0
        switch change {
        case "name": name = "root/other"
        case "parent": parent = nil
        case "futureParent": parent = 1
        case "inverseBind": inverse.columns.3.x = -0.10001
        case "signedZero": inverse.columns.0.y = -0.0
        case "nonAffine": inverse.columns.0.w = 0.1
        case "nonfinite": inverse.columns.3.x = .infinity
        default: break
        }
        return [.init(name: "root", parent: nil, inverseBind: matrix_identity_float4x4),
                .init(name: name, parent: parent, inverseBind: inverse)]
    }

    private func skinModel() throws -> Contract.Model {
        var object = partObject()
        object["skinInfluencesPerVertex"] = 2
        object["skinInfluenceBufferSHA256"] = "20d95fc76064c179ff9c06cbd7ba5d9df093512c263793eeb0c24e1a83428011"
        var expected = model([try decodePart(object)])
        expected.skeletonBufferSHA256 = "db47d2e2f62b751a667432e504ef676f036b138b7d4c6856262d16c901f8d889"
        return expected
    }

    @Test func exactNativeSkinSlotsAndInverseBindsMatchIndependentDigests() throws {
        var actual = geometry()
        actual.skin = skin()
        try skinModel().validateSkin(joints: skeleton(), geometry: [actual])
    }

    @Test(arguments: [
        "slotOrder", "weight", "zeroIndex", "signedZero", "activeIndex",
        "negative", "nonfinite", "sum", "truncated", "width", "missing"
    ])
    func allNativeSkinSlotsArePinnedAndInvalidWeightsCannotBind(change: String) throws {
        var actual = geometry()
        actual.skin = change == "missing" ? nil : skin(change)
        let expected = try skinModel()
        #expect(throws: Contract.GeometryFailure.self) {
            try expected.validateSkin(joints: skeleton(), geometry: [actual])
        }
    }

    @Test(arguments: ["name", "parent", "futureParent", "inverseBind", "signedZero", "nonAffine", "nonfinite"])
    func namedNativeSkeletonAndEveryInverseBindCoefficientArePinned(change: String) throws {
        var actual = geometry()
        actual.skin = skin()
        let expected = try skinModel()
        #expect(throws: Contract.GeometryFailure.self) {
            try expected.validateSkin(joints: skeleton(change), geometry: [actual])
        }
    }

    @Test func missingSkinEvidenceAndIncompletePartCoverageCannotAuthorizePublication() throws {
        var actual = geometry()
        actual.skin = skin()
        let expected = try skinModel()
        for parts in [[], [actual, actual]] {
            #expect(throws: Contract.GeometryFailure.self) {
                try expected.validateSkin(joints: skeleton(), geometry: parts)
            }
        }
        var absentSkeleton = expected
        absentSkeleton.skeletonBufferSHA256 = nil
        #expect(throws: Contract.GeometryFailure.self) {
            try absentSkeleton.validateSkin(joints: skeleton(), geometry: [actual])
        }
        var absentSkin = model([try decodePart(partObject())])
        absentSkin.skeletonBufferSHA256 = expected.skeletonBufferSHA256
        #expect(throws: Contract.GeometryFailure.self) {
            try absentSkin.validateSkin(joints: skeleton(), geometry: [actual])
        }
    }

    @Test func packedNativeBuffersMatchIndependentKnownDigests() throws {
        let expected = model([try decodePart(partObject())])
        try expected.validateGeometry([geometry()])
        _ = try verifyEncodedEvidence(contract([expected]))
    }

    @Test func streamingHashesPreserveBytesAcrossChunkBoundaries() throws {
        let count = 1_025
        var object = partObject()
        object["vertices"] = count
        object["triangles"] = count
        object["blendShapeOffsetCounts"] = ["curl": count, "spread": count]
        // Independent contiguous-byte digests include a final partial vector chunk and
        // a final partial index chunk, so dropped, repeated or padded boundary bytes cannot pass.
        object["positionBufferSHA256"] = "ab23160c9e1985d0e048c657cfa02a4fa7531836ee8a3cb002c0299b29fde07f"
        object["normalBufferSHA256"] = "787d2853ea648296e890abd501ddcdaf35fbf31647d1f53b599b0892b63f2ebf"
        object["triangleIndexBufferSHA256"] = "0f54b235859c7d18b6250c48d339374688c44db7f49b354f971f7cccfb5bfa0b"
        object["blendShapePositionBufferSHA256"] = [
            "curl": "a07e07ee2bd2736ee80c7ba30d2b8ac895dbe53e0b0b5e028af7dfea9064aafb",
            "spread": "390340135ea0ab91eaa0cff0ddf937140570b946f0ffcc3d7baba4ec6f4573ae"
        ]
        let positions = (0..<count).map { index -> SIMD3<Float> in
            let x = Float(index % 17) / 8
            let y: Float = index % 3 == 0 ? -0.0 : -Float(index % 19) / 16
            let z = Float((index * 7) % 23) / 32
            return [x, y, z]
        }
        let actual = Contract.PartGeometry(modelID: "mesh", partID: "part", materialIndex: 0,
            skeletonID: "skeleton", positions: positions,
            normals: Array(repeating: SIMD3<Float>(0, 1, 0), count: count),
            triangleIndices: (0..<(3 * count)).map { UInt32($0 % count) },
            morphs: ["curl": Array(repeating: SIMD3<Float>(0, 0.125, 0), count: count),
                     "spread": Array(repeating: SIMD3<Float>(0.25, 0, 0), count: count)])
        try model([decodePart(object)]).validateGeometry([actual])
    }

    @Test(arguments: [
        "position", "positionOrder", "signedZero", "normal", "indices", "morph", "morphNames"
    ])
    func sameCountsCannotHideChangedGeometry(change: String) throws {
        let expected = model([try decodePart(partObject())])
        let actual = geometry(change: change)
        #expect(actual.positions.count == 3)
        #expect(actual.normals.count == 3)
        #expect(actual.triangleIndices.count == 3)
        #expect(actual.morphs.count == 2)
        #expect(actual.morphs.values.allSatisfy { $0.count == 3 })
        #expect(throws: Contract.GeometryFailure.self) { try expected.validateGeometry([actual]) }
    }

    @Test(arguments: [
        "positionCount", "normalCount", "indexCount", "missingMorph", "extraMorph", "morphCount",
        "modelID", "partID", "material", "skeleton", "missingSkeleton"
    ])
    func changedNativeStructureCannotBind(change: String) throws {
        let expected = model([try decodePart(partObject())])
        #expect(throws: Contract.GeometryFailure.self) {
            try expected.validateGeometry([geometry(change: change)])
        }
    }

    @Test func absentEvidenceRemainsMetadataOnlyAndCannotBind() throws {
        let expected = model([try decodePart(partObject(evidenceMask: 0))])
        let metadata = try verifyEncodedEvidence(contract([expected]))
        try metadata.validateGeometryEvidence()
        #expect(throws: Contract.GeometryFailure.missingEvidence("mesh/part")) {
            try expected.requireGeometryIdentity()
        }
        #expect(throws: Contract.GeometryFailure.missingEvidence("mesh/part")) {
            try expected.validateGeometry([geometry()])
        }
    }

    @Test(arguments: Array(1..<15))
    func everyPartialHashDeclarationIsRejected(mask: Int) throws {
        let expected = model([try decodePart(partObject(evidenceMask: mask))])
        #expect(throws: Contract.GeometryFailure.invalidEvidence("mesh/part")) {
            _ = try verifyEncodedEvidence(contract([expected]))
        }
    }

    @Test func aMissingPartOrModelCannotHideBehindCompleteNeighborEvidence() throws {
        let complete = try decodePart(partObject())
        let absent = try decodePart(partObject("unverified", evidenceMask: 0))
        for models in [[model([complete, absent])],
                       [model([complete]), model([absent], name: "other")]] {
            #expect(throws: Contract.GeometryFailure.missingEvidence("unverified/part")) {
                _ = try verifyEncodedEvidence(contract(models))
            }
        }
    }

    @Test(arguments: ["positionBufferSHA256", "normalBufferSHA256", "triangleIndexBufferSHA256"],
          ["", "bad", String(repeating: "a", count: 63), String(repeating: "a", count: 65),
           String(repeating: "A", count: 64)])
    func malformedBufferDigestsAreRejected(field: String, invalid: String) throws {
        var object = partObject()
        object[field] = invalid
        let expected = model([try decodePart(object)])
        #expect(throws: Contract.GeometryFailure.invalidEvidence("mesh/part")) {
            _ = try verifyEncodedEvidence(contract([expected]))
        }
    }

    @Test(arguments: ["missing", "extra", "renamed", "malformed", "duplicateName"])
    func morphEvidenceMustCoverUniqueNativeNames(change: String) throws {
        var object = partObject()
        var hashes = ["curl": curlSHA, "spread": spreadSHA]
        switch change {
        case "missing": hashes.removeValue(forKey: "curl")
        case "extra": hashes["unknown"] = curlSHA
        case "renamed":
            hashes["unknown"] = hashes.removeValue(forKey: "curl")
        case "malformed": hashes["curl"] = "invalid"
        case "duplicateName": object["blendShapeNames"] = ["curl", "curl"]
        default: break
        }
        object["blendShapePositionBufferSHA256"] = hashes
        let expected = model([try decodePart(object)])
        #expect(throws: Contract.GeometryFailure.invalidEvidence("mesh/part")) {
            _ = try verifyEncodedEvidence(contract([expected]))
        }
    }

    @Test func namedMorphsAndNativePartsMayArriveInDifferentOrders() throws {
        var object = partObject()
        object["blendShapeNames"] = ["spread", "curl"]
        let expected = model([try decodePart(object), try decodePart(partObject("second"))])
        try expected.validateGeometry([geometry("second"), geometry()])
    }

    @Test func aPartWithoutMorphsStillRequiresExplicitEmptyMorphEvidence() throws {
        var object = partObject()
        object["blendShapeNames"] = [String]()
        object["blendShapeOffsetCounts"] = [String: Int]()
        object["blendShapePositionBufferSHA256"] = [String: String]()
        let source = geometry()
        let actual = Contract.PartGeometry(modelID: source.modelID, partID: source.partID,
            materialIndex: source.materialIndex, skeletonID: source.skeletonID,
            positions: source.positions, normals: source.normals,
            triangleIndices: source.triangleIndices, morphs: [:])
        let expected = model([try decodePart(object)])
        try expected.validateGeometry([actual])
        object.removeValue(forKey: "blendShapePositionBufferSHA256")
        #expect(throws: Contract.GeometryFailure.invalidEvidence("mesh/part")) {
            _ = try verifyEncodedEvidence(contract([model([try decodePart(object)])]))
        }
    }

    @Test func materialPartsWithinTheSameNativeModelHaveIndependentIdentity() throws {
        var second = partObject()
        second["partID"] = "other-material"
        let expected = model([try decodePart(partObject()), try decodePart(second)])
        let first = geometry()
        let other = Contract.PartGeometry(modelID: first.modelID, partID: "other-material",
            materialIndex: first.materialIndex, skeletonID: first.skeletonID,
            positions: first.positions, normals: first.normals,
            triangleIndices: first.triangleIndices, morphs: first.morphs)
        _ = try verifyEncodedEvidence(contract([expected]))
        try expected.validateGeometry([other, first])
        #expect(throws: Contract.GeometryFailure.mismatch("performer")) {
            try expected.validateGeometry([first, first])
        }
        #expect(throws: Contract.GeometryFailure.mismatch("performer")) {
            try expected.validateGeometry([first])
        }
    }

    @Test func actualPartCoverageIsExactAndCannotCollapseDuplicates() throws {
        let expected = model([try decodePart(partObject()), try decodePart(partObject("second"))])
        for actual in [[geometry()], [geometry(), geometry()],
                       [geometry(), geometry("second"), geometry("extra")]] {
            #expect(throws: Contract.GeometryFailure.mismatch("performer")) {
                try expected.validateGeometry(actual)
            }
        }
        let duplicate = model([try decodePart(partObject()), try decodePart(partObject())])
        #expect(throws: Contract.GeometryFailure.invalidEvidence("performer")) {
            try duplicate.requireGeometryIdentity()
        }
    }

    @Test @MainActor
    func cancelledVerificationCannotReturnAValidatedResult() async throws {
        let expected = model([try decodePart(partObject())])
        let actual = geometry()
        // Inherits this actor: cancellation is set before the task can start its synchronous check.
        let verification = Task { try expected.validateGeometry([actual]) }
        verification.cancel()
        await #expect(throws: CancellationError.self) { try await verification.value }
    }
}

private final class RainBindingFixtureAnchor: NSObject {}
