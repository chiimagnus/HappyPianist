#if DEBUG && targetEnvironment(simulator)
import Foundation
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalResearchSkeletonTests {
    @MainActor
    @Test func displayedMarkersAndSegmentsFollowAuthoredFKWithoutRebuildingEntities() throws {
        typealias Motion = RecitalCompleteMotionDocument
        let rest: [Motion.JointTransform] = [
            .init(position: [0, 1, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1]),
            .init(position: [0.2, 0, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1]),
            .init(position: [0.03, 0, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1]),
            .init(position: [0.03, 0, 0], rotation: [0, 0, 0, 1], scale: [1, 1, 1])
        ]
        let binding = Motion.Binding(joints: [
            .init(name: "chest", parent: nil, rest: rest[0]),
            .init(name: "hand_l", parent: "chest", rest: rest[1]),
            .init(name: "index_1_l", parent: "hand_l", rest: rest[2]),
            .init(name: "index_tip_l", parent: "index_1_l", rest: rest[3])
        ], morphs: [])
        let skeleton = RecitalResearchSkeleton(binding: binding)
        let wrist = try #require(skeleton.entity.findEntity(named: "joint.hand_l"))
        let tip = try #require(skeleton.entity.findEntity(named: "joint.index_tip_l"))
        let link = try #require(skeleton.entity.findEntity(named: "bone.index_tip_l"))
        let count = skeleton.entity.children.count

        skeleton.apply(.init(time: 0, joints: rest, morphs: []))
        #expect(simd_distance(wrist.position, SIMD3(0.2, 1, 0)) < 0.00001)
        #expect(simd_distance(tip.position, SIMD3(0.26, 1, 0)) < 0.00001)
        #expect(simd_distance(link.position, SIMD3(0.245, 1, 0)) < 0.00001)
        #expect(abs(link.scale.y - 0.03) < 0.00001)

        let turn = simd_quatd(angle: .pi / 2, axis: [0, 0, 1]).vector
        var played = rest
        played[1] = .init(position: [0.2, 0, 0], rotation: [turn.x, turn.y, turn.z, turn.w], scale: [1, 1, 1])
        skeleton.apply(.init(time: 1, joints: played, morphs: []))
        #expect(simd_distance(wrist.position, SIMD3(0.2, 1, 0)) < 0.00001)
        #expect(simd_distance(tip.position, SIMD3(0.2, 1.06, 0)) < 0.00001)
        #expect(simd_distance(link.position, SIMD3(0.2, 1.045, 0)) < 0.00001)
        #expect(abs(link.scale.y - 0.03) < 0.00001)
        #expect(skeleton.entity.findEntity(named: "joint.index_tip_l") === tip)
        #expect(skeleton.entity.children.count == count)
    }

    @MainActor
    @Test func warmBindingDisplaysCompleteParentGraphAndBothFeetFollowThePelvis() throws {
        typealias Motion = RecitalCompleteMotionDocument
        let source = try #require(RecitalNativeImportContract.bundledSources().first)
        let contract = try RecitalNativeImportContract.verified(data: Data(contentsOf: source.url),
                                                                expectedSHA256: source.sha256)
        let binding = Motion.Binding(joints: contract.sourceJoints.map {
            .init(name: $0.name, parent: $0.parent,
                  rest: .init(position: $0.translation.map(Double.init), rotation: $0.rotation.map(Double.init),
                              scale: $0.scale.map(Double.init)))
        }, morphs: [])
        let skeleton = RecitalResearchSkeleton(binding: binding)
        let authored = Dictionary(uniqueKeysWithValues: binding.joints.map { ($0.name, $0) })
        #expect(authored.count == 61)
        for side in ["l", "r"] {
            #expect(authored["thigh_" + side]?.parent == "pelvis")
            #expect(authored["shin_" + side]?.parent == "thigh_" + side)
            #expect(authored["foot_" + side]?.parent == "shin_" + side)
        }
        #expect(authored["heel_r"]?.parent == "foot_r")
        #expect(authored["pedal_contact_r"]?.parent == "foot_r")

        let links = Set(skeleton.entity.children.map(\.name).filter { $0.hasPrefix("bone.") })
        #expect(links == Set(binding.joints.compactMap { $0.parent == nil ? nil : "bone." + $0.name }))
        let rest = binding.joints.map(\.rest)
        skeleton.apply(.init(time: 0, joints: rest, morphs: []))
        let root = try #require(binding.joints.firstIndex { $0.name == "pelvis" && $0.parent == nil })
        let pelvis = SIMD3<Float>(rest[root].position.map(Float.init))
        let names = ["bone.thigh_l", "bone.shin_l", "bone.foot_l", "joint.foot_l",
                     "bone.thigh_r", "bone.shin_r", "bone.foot_r", "joint.foot_r",
                     "bone.heel_r", "bone.pedal_contact_r"]
        let parts = try names.map { name in try #require(skeleton.entity.findEntity(named: name)) }
        let positions = parts.map(\.position)
        let axes = [parts[3], parts[7]]
        let forward = SIMD3<Float>(0, 1, 0)
        let footDirections = axes.map { $0.orientation.act(forward) }
        let worlds = binding.worldMatrices(rest)
        for (ordinal, side) in ["l", "r"].enumerated() {
            let index = try #require(binding.joints.firstIndex { $0.name == "foot_" + side })
            let y = worlds[index].columns.1
            let authoredDirection = simd_normalize(SIMD3(Float(y.x), Float(y.y), Float(y.z)))
            #expect(simd_distance(footDirections[ordinal], authoredDirection) < 0.00001)
            #expect(abs(axes[ordinal].scale.x - 0.012) < 0.000001)
        }

        let spin = simd_quatf(angle: .pi / 5, axis: [0, 1, 0])
        let move = SIMD3<Float>(0.06, 0.02, -0.04)
        var shifted = rest
        let oldRoot = simd_quatd(vector: SIMD4(rest[root].rotation))
        let newRoot = (simd_quatd(vector: SIMD4<Double>(spin.vector)) * oldRoot).vector
        shifted[root] = .init(position: [Double(pelvis.x + move.x), Double(pelvis.y + move.y), Double(pelvis.z + move.z)],
                              rotation: [newRoot.x, newRoot.y, newRoot.z, newRoot.w], scale: rest[root].scale)
        skeleton.apply(.init(time: 1, joints: shifted, morphs: []))
        for (index, part) in parts.enumerated() {
            #expect(simd_distance(part.position, pelvis + move + spin.act(positions[index] - pelvis)) < 0.00001)
        }
        for (index, axis) in axes.enumerated() {
            #expect(simd_distance(axis.orientation.act(forward), spin.act(footDirections[index])) < 0.00001)
        }
    }
}
#endif
