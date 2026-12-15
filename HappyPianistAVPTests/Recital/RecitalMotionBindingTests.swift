import Foundation
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalMotionBindingTests {
    private typealias Document = RecitalCompleteMotionDocument
    private let digest = String(repeating: "a", count: 64)
    private let rest = Document.JointTransform(position: [0, 0, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1])

    private func fixture(jointCount: Int = 393, withMorph: Bool = false) throws -> [String: Any] {
        let rest: [String: Any] = ["position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]]
        let joints: [[String: Any]] = (0..<jointCount).map { i in
            ["name": "joint-\(i)", "parent": i == 0 ? NSNull() : "joint-0", "rest": rest]
        }
        let source: (Int) -> [String: Int] = { ["nodeIndex": 0, "meshIndex": 0, "primitiveIndex": $0] }
        let hands: [[String: Any]] = ["left", "right"].enumerated().map { side, hand in
            ["side": hand, "digits": (1...5).map { finger in
                ["number": finger, "normalLocal": [0, 1, 0],
                 "surface": ["mesh": "part-\(side)", "source": source(side), "index": finger - 1]] as [String: Any]
            }]
        }
        let morphs: [[String: Any]] = withMorph ? [["mesh": "part-0", "source": source(0), "names": ["expression"]]] : []
        var moving = Array(repeating: rest, count: jointCount)
        moving[jointCount - 1]["rotation"] = [0, 0, sin(0.2), cos(0.2)]
        let frames: [[String: Any]] = [
            ["time": 0.0, "joints": Array(repeating: rest, count: jointCount),
             "morphs": withMorph ? [[0.0]] : [], "contacts": Array(repeating: Array(repeating: NSNull(), count: 5), count: 2)],
            ["time": 1.0, "joints": moving,
             "morphs": withMorph ? [[1.0]] : [], "contacts": Array(repeating: Array(repeating: NSNull(), count: 5), count: 2)]
        ]
        let hashes = Dictionary(uniqueKeysWithValues: ["performer", "rig", "piano", "performance", "geometry",
            "performanceDocument", "geometryDocument"].map { ($0, digest) })
        return ["version": 6, "motionContract": ["kind": "complete-local-trs/v1",
                "interpolation": RecitalPoseSampling.interpolation],
            "hashes": hashes, "sourceHashes": ["unit": digest], "binding": ["joints": joints, "morphs": morphs],
            "hands": hands, "frames": frames, "review": ["violations": ["synthetic; not an actual performance"],
                "remainingRequirements": ["real contact"], "checkedIntervals": 1, "actualFrameSamples": 2]]
    }

    private func document(_ value: [String: Any]) throws -> Document {
        try JSONDecoder().decode(Document.self, from: JSONSerialization.data(withJSONObject: value))
    }

    private func assets(_ doc: Document, swapped: Bool = false) throws -> RecitalSpatialAssets {
        let file: [String: Any] = ["file": "unit", "sha256": digest]
        let meshes: [[String: Any]] = (0..<2).map { side in
            ["name": "part-\(side)", "native": ["modelID": "body", "partID": "actual-\(side)"],
             "source": ["nodeIndex": 0, "meshIndex": 0, "primitiveIndex": side],
             "vertices": 5, "triangles": 1, "hand": (side == 0) != swapped ? "left" : "right",
             "morphChannels": doc.binding.morphs.first(where: { $0.source.primitiveIndex == side })?.names
                .map { ["name": $0, "nativeName": $0] } ?? []]
        }
        let joints: [[String: Any]] = doc.binding.joints.map {
            ["name": $0.name, "parent": $0.parent.map { $0 as Any } ?? NSNull(),
             "translation": $0.rest.position, "rotation": $0.rest.rotation, "scale": $0.rest.scale]
        }
        return try JSONDecoder().decode(RecitalSpatialAssets.self, from: JSONSerialization.data(withJSONObject: [
            "version": 3, "units": "metres", "upAxis": "Y", "pianistDirection": "+Z",
            "performer": file, "piano": file, "geometry": file, "performerSourceSha256": digest,
            "rigSourceSha256": digest, "pianoSourceSha256": digest, "meshes": meshes, "joints": joints
        ]))
    }

    @Test(arguments: [false, true])
    func fullSizeSkeletonWithoutRetiredChannelNamesSamplesAndChecksIdentity(_ withMorph: Bool) throws {
        let doc = try document(fixture(withMorph: withMorph))
        let track = try RecitalPerformerTrack(document: doc)
        #expect(track.jointPaths.count == 393)
        try doc.validateBinding(assets(doc))
        #expect(throws: RecitalCompleteMotionError.binding) { try doc.validateBinding(assets(doc, swapped: true)) }
        let mid = try #require(try track.pose(at: 0.5))
        #expect(mid.joints.count == 393)
        #expect(mid.joints[0].position == [0, 0, 0])
        #expect(abs(mid.joints[392].rotation[2] - sin(0.1)) < 1e-12)
        #expect(mid.morphs == (withMorph ? [[0.5]] : []))
        #expect(try track.pose(at: 0)?.joints[392].rotation == doc.frames[0].pose.joints[392].rotation)
        #expect(try track.pose(at: 1)?.joints[392].rotation == doc.frames[1].pose.joints[392].rotation)
        #expect(throws: RecitalCompleteMotionError.unreviewed) { try doc.validateQuality() }
    }

    @Test func legacyMotionAndUnapprovedLocalTranslationAreRejected() throws {
        var old = try fixture(jointCount: 3)
        old["version"] = 5
        #expect(throws: RecitalCompleteMotionError.shape) { try RecitalPerformerTrack(document: document(old)) }
        var legacyInterpolation = try fixture(jointCount: 3)
        for interpolation in ["linear-position-and-morph/slerp-local-rotation",
                              "anatomical-parent-offset/slerp-local-rotation/linear-morph"] {
            legacyInterpolation["motionContract"] = ["kind": "complete-local-trs/v1", "interpolation": interpolation]
            #expect(throws: RecitalCompleteMotionError.shape) {
                try RecitalPerformerTrack(document: document(legacyInterpolation))
            }
        }
        let joints: [Document.Binding.Joint] = [
            .init(name: "root", parent: nil, rest: rest),
            .init(name: "arbitrary-name", parent: "root", rest: rest),
            .init(name: "pelvis", parent: "root", rest: rest)
        ]
        let binding = Document.Binding(joints: joints, morphs: [])
        let displaced = Document.JointTransform(position: [0.01, 0, 0], rotation: rest.rotation, scale: rest.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [rest, displaced, rest], morphs: []))
        }
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [rest, rest, displaced], morphs: []))
        }
    }

    private func anatomicalBinding(parent: String = "upper") throws -> Document.Binding {
        let identity: [String: Any] = ["position": [0.0, 0, 0], "rotation": [0.0, 0, 0, 1], "scale": [1.0, 1, 1]]
        var upper = identity, lower = identity
        upper["position"] = [0.1, 0, 0]
        lower["position"] = [0.1, 0.3, 0]
        return try JSONDecoder().decode(Document.Binding.self, from: JSONSerialization.data(withJSONObject: [
            "joints": [
                ["name": "root", "rest": identity],
                ["name": "upper", "parent": "root", "rest": upper],
                ["name": "lower", "parent": "root", "anatomicalParent": parent, "rest": lower]
            ], "morphs": []
        ]))
    }

    @Test func anatomicalTranslationOnlyCompensatesForImportedParentage() throws {
        let binding = try anatomicalBinding()
        let angle = 0.5
        let rotation = [0.0, 0, sin(angle / 2), cos(angle / 2)]
        let upper = Document.JointTransform(position: [0.1, 0, 0], rotation: rotation, scale: rest.scale)
        let lower = Document.JointTransform(position: [0.1 - 0.3 * sin(angle), 0.3 * cos(angle), 0],
                                            rotation: rotation, scale: rest.scale)
        try binding.validate(.init(time: 0, joints: [rest, upper, lower], morphs: []))
        let stretched = Document.JointTransform(position: [lower.position[0], lower.position[1] + 0.001, 0],
                                                rotation: rotation, scale: rest.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [rest, upper, stretched], morphs: []))
        }
        let nonUnit = Document.JointTransform(position: lower.position,
            rotation: rotation.map { $0 * 1.0002 }, scale: rest.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [rest, upper, nonUnit], morphs: []))
        }
        let resized = Document.JointTransform(position: lower.position, rotation: rotation, scale: [1, 1.001, 1])
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [rest, upper, resized], morphs: []))
        }
    }

    @Test func interpolatedCompensationPreservesTheAnatomicalArc() throws {
        let binding = try anatomicalBinding()
        let a = Document.Pose(time: 0, joints: binding.joints.map(\.rest), morphs: [])
        let angle = 0.5
        let rotation = [0.0, 0, sin(angle / 2), cos(angle / 2)]
        let upper = Document.JointTransform(position: [0.1, 0, 0], rotation: rotation, scale: rest.scale)
        let lower = Document.JointTransform(position: [0.1 - 0.3 * sin(angle), 0.3 * cos(angle), 0],
                                            rotation: rotation, scale: rest.scale)
        let b = Document.Pose(time: 1, joints: [rest, upper, lower], morphs: [])
        try binding.validate(a)
        try binding.validate(b)
        for time in [0.000001, 0.25, 0.5, 0.75, 0.999999] {
            let sample = try RecitalPoseSampling.interpolate(a, b, at: time, using: binding.poseValidation())
            try binding.validate(sample)
            let expected = SIMD3(0.1 - 0.3 * sin(angle * time), 0.3 * cos(angle * time), 0.0)
            #expect(simd_distance(SIMD3(sample.joints[2].position), expected) < 0.0000001)
            #expect(sample.joints[0].position == a.joints[0].position)
            #expect(sample.joints[1].position == a.joints[1].position)
            #expect(sample.joints.map(\.scale) == a.joints.map(\.scale))
        }
        let invalid = Document.Pose(time: b.time, joints: [rest, upper,
            .init(position: [lower.position[0] + 0.001, lower.position[1], 0], rotation: rotation, scale: rest.scale)], morphs: [])
        #expect(throws: RecitalCompleteMotionError.binding) {
            try RecitalPoseSampling.interpolate(a, invalid, at: 0.5, using: binding.poseValidation())
        }
    }

    @Test func anatomicalInterpolationKeepsAnUnactuatedJointOrientedToItsParent() throws {
        let chain = try anatomicalBinding()
        let finger = Document.Binding.Joint(name: "tip", parent: "root",
            rest: .init(position: [0.26, 0.32, 0.04], rotation: rest.rotation, scale: rest.scale),
            anatomicalParent: "lower")
        let binding = Document.Binding(joints: chain.joints + [finger], morphs: [])
        let validation = try binding.poseValidation()
        func row(_ q: simd_quatd) -> [Double] { (0..<4).map { q.vector[$0] } }
        let identity = simd_quatd(angle: 0, axis: SIMD3(1, 0, 0))
        let upperA = simd_quatd(angle: 0.65, axis: SIMD3(1, 0, 0))
        let upperB = simd_quatd(angle: -0.80, axis: SIMD3(0, 1, 0))
        let distal = simd_quatd(angle: -0.21, axis: SIMD3(1, 0, 0))
        let held = simd_quatd(angle: 0.42, axis: SIMD3(0, 0, 1))
        // Also test an independently rotated child on the same anatomical segment.
        // In the imported hierarchy the child is a sibling, so endpoint native q = parent q × child q.
        let activeEnd = simd_quatd(angle: 0.37, axis: SIMD3(0, 1, 0)) * held
        func endpoint(time: Double, upper: simd_quatd, local: simd_quatd, negateChild: Bool = false) throws -> Document.Pose {
            let child = row(upper * local).map { negateChild ? -$0 : $0 }
            return .init(time: time, joints: try validation.jointTransforms(rotations: [
                row(identity), row(upper), child, row(upper * local * distal),
            ]), morphs: [])
        }
        for active in [false, true] {
            let a = try endpoint(time: 0, upper: upperA, local: held)
            let b = try endpoint(time: 1, upper: upperB, local: active ? activeEnd : held, negateChild: true)
            for (time, endpoint) in [(0.0, a), (1.0, b)] {
                let sample = try RecitalPoseSampling.interpolate(a, b, at: time, using: validation)
                #expect(sample.joints.map(\.rotation) == endpoint.joints.map(\.rotation))
            }
            for time in [0.05, 0.25, 0.5, 0.75, 0.95] {
                let sample = try RecitalPoseSampling.interpolate(a, b, at: time, using: validation)
                let parent = simd_quatd(vector: SIMD4(sample.joints[1].rotation))
                let child = simd_quatd(vector: SIMD4(sample.joints[2].rotation))
                let actual = parent.inverse * child
                let expected = simd_slerp(held, active ? activeEnd : held, time)
                #expect(simd_distance(actual.act(SIMD3(1, 0, 0)), expected.act(SIMD3(1, 0, 0))) < 0.00000001)
                let finger = simd_quatd(vector: SIMD4(sample.joints[3].rotation))
                let passive = child.inverse * finger
                #expect(simd_distance(passive.act(SIMD3(0, 1, 0)), distal.act(SIMD3(0, 1, 0))) < 0.00000001)
                #expect(sample.joints.map(\.scale) == binding.joints.map(\.rest.scale))
            }
        }
    }

    @Test func rootTranslationCannotInventUnmeasuredBodySupport() throws {
        let binding = try anatomicalBinding()
        let moved = Document.JointTransform(position: [0.001, 0, 0], rotation: rest.rotation, scale: rest.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [moved, binding.joints[1].rest, binding.joints[2].rest], morphs: []))
        }
    }

    @Test(arguments: ["missing", "lower", "root"])
    func anatomicalParentMustBeARealDifferentParent(_ parent: String) throws {
        let binding = try anatomicalBinding(parent: parent)
        #expect(throws: RecitalCompleteMotionError.binding) { try binding.jointPaths() }
    }


    @Test func fixedChannelsRejectEvenOneULPOfUnlicensedMotion() throws {
        let binding = try anatomicalBinding()
        var scale = binding.joints[2].rest.scale
        scale[0] = Double(Float(scale[0]).nextUp)
        let scaled = Document.JointTransform(position: binding.joints[2].rest.position,
            rotation: rest.rotation, scale: scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0,
                joints: [rest, binding.joints[1].rest, scaled], morphs: []))
        }
        var position = binding.joints[1].rest.position
        position[0] = position[0].nextUp
        let translated = Document.JointTransform(position: position, rotation: rest.rotation, scale: rest.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0,
                joints: [rest, translated, binding.joints[2].rest], morphs: []))
        }
    }

    @Test(arguments: ["otherParent", "restOffset", "restScale"])
    func compensationCannotRedefineTheTrustedAnatomy(change: String) throws {
        let declared = try anatomicalBinding().joints + [
            Document.Binding.Joint(name: "other", parent: "root", rest: rest)
        ]
        let file = RecitalManifest.File(file: "unit", sha256: digest)
        let source = RecitalSpatialAssets(version: 3, units: "metres", upAxis: "Y", pianistDirection: "+Z",
            performer: file, piano: file, geometry: file, performerSourceSha256: digest, rigSourceSha256: digest,
            meshes: [.init(name: "body", native: .init(modelID: "body", partID: "part"),
                source: .init(nodeIndex: 0, meshIndex: 0, primitiveIndex: 0),
                vertices: 3, triangles: 1, morphChannels: [])],
            pianoSourceSha256: digest,
            joints: declared.map { .init(name: $0.name, parent: $0.parent,
                translation: $0.rest.position.map(Float.init), rotation: $0.rest.rotation.map(Float.init),
                scale: $0.rest.scale.map(Float.init), anatomicalParent: $0.anatomicalParent) })
        let binding = try Document.Binding.make(assets: source)
        var joints = binding.joints
        let original = joints[2]
        var position = original.rest.position, scale = original.rest.scale
        var parent = original.anatomicalParent
        switch change {
        case "otherParent": parent = "other"
        case "restOffset": position[0] += 0.0000001
        case "restScale": scale[0] = scale[0].nextUp
        default: break
        }
        joints[2] = .init(name: original.name, parent: original.parent,
            rest: .init(position: position, rotation: original.rest.rotation, scale: scale), anatomicalParent: parent)
        let changed = Document.Binding(joints: joints, morphs: [])
        _ = try changed.jointPaths()
        #expect(throws: RecitalCompleteMotionError.binding) { try changed.validateAssets(source) }
    }

    @Test func unorderedHierarchyAndCyclesAreHandledWithoutRecursion() throws {
        let binding = Document.Binding(joints: [
            .init(name: "finger", parent: "wrist", rest: rest),
            .init(name: "root", parent: nil, rest: rest),
            .init(name: "wrist", parent: "root", rest: rest)
        ], morphs: [])
        #expect(try binding.jointPaths() == ["root/wrist/finger", "root", "root/wrist"])
        #expect(binding.worldMatrices(binding.joints.map(\.rest)).count == 3)
        let bad = Document.Binding(joints: [
            .init(name: "a", parent: "b", rest: rest),
            .init(name: "b", parent: "a", rest: rest),
            .init(name: "root", parent: nil, rest: rest)
        ], morphs: [])
        #expect(throws: RecitalCompleteMotionError.binding) { try bad.jointPaths() }
    }
}
