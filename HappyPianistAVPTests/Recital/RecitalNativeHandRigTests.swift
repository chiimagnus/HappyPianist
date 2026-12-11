import Foundation
import Practice
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalNativeHandRigTests {
    @Test func sharedPartKeepsOriginalTrianglesAndBoundaryWeightsForBothHands() throws {
        let points: [SIMD3<Float>] = [[-2,0,0],[-1,0,0],[-1,1,0],[0,0,0],[1,0,0],[1,1,0],[2,0,0]]
        let triangles: [UInt32] = [0,1,2,1,3,2,3,4,5,4,6,5]
        let joints = [1,1,1,0,2,2,2].map { RecitalSkinSurface.Influence(joint: $0, weight: 1) }
        let left = try #require(try RecitalSkinSurface.extractHand(id: "body/skin", hand: .left, region: [1],
            positions: points, triangles: triangles, influences: joints, width: 1, morphGroupID: nil, morphs: []))
        let right = try #require(try RecitalSkinSurface.extractHand(id: "body/skin", hand: .right, region: [2],
            positions: points, triangles: triangles, influences: joints, width: 1, morphGroupID: nil, morphs: []))
        #expect(left.sourceTriangleIndices == [0,1])
        #expect(right.sourceTriangleIndices == [2,3])
        #expect(left.sourceVertexIndices == [0,1,2,3])
        #expect(left.influences.map(\.joint) == [1,1,1,0])
        #expect(right.sourceVertexIndices == [3,4,5,6])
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
        let rig = try RecitalNativeHandRig.capture(model: model, relativeTo: piano,
            semantics: semantics, modelSHA256: stage.configuration.performer.model.sha256)
        let rest = try rig.skin.deform(rig.rest)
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
        let pose = try rig.nativePose(worlds: e.worldMatrices)
        model.jointTransforms = pose.jointTransforms.map { Transform(matrix: $0) }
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
        print("RAIN_NATIVE_SEMANTIC", rig.skin.parts.map { ($0.hand.rawValue, $0.positions.count, $0.triangles.count/3) },
              "errorM",error,"leftMovementM",leftMovement,"rightMovementM",rightMovement)
    }
}
