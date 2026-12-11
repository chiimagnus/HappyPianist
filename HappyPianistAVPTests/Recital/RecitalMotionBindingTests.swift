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
        moving[0]["position"] = [0.02, 0, 0]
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
                "interpolation": "linear-position-and-morph/slerp-local-rotation"],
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
        #expect(mid.joints[0].position == [0.01, 0, 0])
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
        let joints: [Document.Binding.Joint] = [
            .init(name: "root", parent: nil, rest: rest),
            .init(name: "arbitrary-name", parent: "root", rest: rest, allowsTranslation: true),
            .init(name: "pelvis", parent: "root", rest: rest)
        ]
        let binding = Document.Binding(joints: joints, morphs: [])
        let displaced = Document.JointTransform(position: [0.01, 0, 0], rotation: rest.rotation, scale: rest.scale)
        try binding.validate(.init(time: 0, joints: [rest, displaced, rest], morphs: []))
        #expect(throws: RecitalCompleteMotionError.binding) {
            try binding.validate(.init(time: 0, joints: [rest, rest, displaced], morphs: []))
        }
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
