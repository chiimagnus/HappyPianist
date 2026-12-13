import Foundation
import simd
import Testing
@testable import PianoPerformance

private typealias C=PianoHandSurfaceConstraints
private typealias K=PianoHandKinematics
private typealias S=PianoHandContactSolver
private typealias T=PianoContactGeometry.Triangle
private let size=1.0/512
private let base:[SIMD3<Float>]=[[0,0,0],[Float(size),0,0],[0,Float(size),0]]
private func model(_ points:[SIMD3<Float>],_ triangles:[SIMD3<Int>]=[[0,1,2],[3,4,5]],_ saved:C.Learned?=nil)throws->C {
    var learned=saved ?? C.Learned()
    if saved==nil {learned.pairs=[.init(first:0,second:1)]}
    return try C(pointIndices:Array(points.indices),triangles:triangles,materialVertexIDs:Array(points.indices),
        parts:[.init(id:"fixed-control-facets",triangles:triangles.indices)],keys:[],learned:learned){_ in points}
}


private struct PairMotionFixture: Sendable {
    let kin: K
    let points: [K.MaterialPoint]
    let world = simd_double4x4(simd_quatd(angle: 0.5, axis: [1,0,0]))
    init(commonRigid: Bool = false) throws {
        let identity = simd_quatd(angle: 0, axis: [0,0,1])
        let rotations: [K.Rotation] = commonRigid
            ? [.init(joint: 0, axis: [0,1,0], range: -0.125...0.125)]
            : [.init(joint: 1, axis: [1,0,0], range: -0.015625...0.015625),
               .init(joint: 1, axis: [0,0,1], range: 0...0.125)]
        kin = try K(joints: [.init(parent: nil, translation: .zero, rotation: identity, scale: .one),
                             .init(parent: 0, translation: .zero, rotation: identity, scale: .one)], rotations: rotations)
        let h = 1.0/16384, d = 1.0/4096, l = 1.0/512, r = 1.0/64
        let source: [SIMD3<Double>] = [[0,r,0],[l,r,0],[0,r+l,0],[d,r,h],[l+d,r,h],[d,r+l,h]]
        points = source.enumerated().map { i,p in
            .init(influences: [.init(joint: commonRigid || i < 3 ? 0 : 1, localPosition: SIMD4(p,1), weight: 1)])
        }
    }
    func model(_ learned: C.Learned = .init()) throws -> C {
        try .init(pointIndices: Array(0..<6), triangles: [[0,1,2],[3,4,5]], materialVertexIDs: Array(0..<6),
            parts: [.init(id: "complete-original-pair", triangles: 0..<2)], keys: [], learned: learned) { q in
                try kin.positions(values: q, points: points).map { p in
                    let x = world * SIMD4(p,1); return SIMD3<Float>(SIMD3<Double>(x.x,x.y,x.z))
                }
            }
    }
    func evaluated(_ q: [Double]) throws -> (positions: [SIMD3<Double>], jacobians: [Int: [SIMD3<Double>]]) {
        let e = try kin.evaluate(values: q, points: points)
        func mapped(_ p: SIMD3<Double>, _ w: Double) -> SIMD3<Double> { let x = world * SIMD4(p,w); return [x.x,x.y,x.z] }
        return (e.pointPositions.map { mapped($0,1) }, Dictionary(uniqueKeysWithValues:
            e.pointJacobians.enumerated().map { ($0.offset, $0.element.map { mapped($0,0) }) }))
    }
}

@Suite(.serialized)
struct PianoHandSurfacePairSupportTests {

    @Test func realLearnedPairAllowsTheClearTangentialTargetWithinOneOriginalStep() throws {
        let f = try PairMotionFixture(), original = try f.model()
        let crossing = try original.review(values: [-1.0/272,0])
        #expect(!crossing.trace.clear && crossing.trace.pairs.contains { $0.kind == "crossing" })
        var learning = C.Runtime(original)
        #expect(learning.learn(crossing.trace) == Array(0..<6))
        let learned = learning.learned
        #expect(learned.pairs.count == 1)
        let surface = try original.retaining(learned)
        let start = try surface.review(values: [0,0]), end = try surface.review(values: [0,0.0625], previous: start)
        let before = try f.evaluated([0,0]), after = try f.evaluated([0,0.0625])
        #expect(start.trace.clear && end.trace.clear)
        #expect(try #require(end.trace.maximumMaterialStep).distanceMeters <= S.maximumMaterialStepMeters)
        var runtime = C.Runtime(surface)
        try runtime.refresh(reference: start, corePositions: before.positions, offset: 0)
        let row = try #require(runtime.definitions.first)
        #expect(runtime.definitions.count == 1)
        #expect(row.id == .pair(.init(first: 0, second: 1), feature: 11))
        #expect(try runtime.evaluate(row, positions: after.positions, jacobians: after.jacobians,
            offset: 0, surfaces: [], parameterCount: 2).value <= 0)
        for state in [C.Learned(), learned] {
            let result = try S.solve(kinematics: f.kin, initial: [0,0], contacts: [],
                clearanceGeometry: .init(points: f.points, groups: [], surfaces: []), modelToContact: f.world,
                pointTargets: (3..<6).map { .init(point: f.points[$0], target: after.positions[$0]) },
                maximumIterations: 1, surfaceConstraints: f.model(state))
            #expect(result.maximumPointTargetDistanceMeters <= 0.0004)
            #expect(result.steps.count == 1 && result.surfaceReview?.clear == true)
            #expect(result.steps.allSatisfy { $0.sharedBacktrackingTrials <= 16 && $0.surfaceReview?.clear == true })
            #expect(result.steps.allSatisfy { ($0.surfaceReview?.maximumMaterialStep?.distanceMeters ?? .infinity) <= S.maximumMaterialStepMeters })
        }
    }

    @Test func commonRigidRotationUsesOneLocalRowInsteadOfNineFrozenHalfspaces() throws {
        let f = try PairMotionFixture(commonRigid: true)
        var learned = C.Learned(); learned.pairs = [.init(first: 0, second: 1)]
        let surface = try f.model(learned), start = try surface.review(values: [0])
        let end = try surface.review(values: [0.0625], previous: start)
        let before = try f.evaluated([0]), after = try f.evaluated([0.0625])
        #expect(start.trace.clear && end.trace.clear)
        #expect(try #require(end.trace.maximumMaterialStep).distanceMeters <= S.maximumMaterialStepMeters)
        var runtime = C.Runtime(surface)
        try runtime.refresh(reference: start, corePositions: before.positions, offset: 0)
        let row = try #require(runtime.definitions.first)
        #expect(runtime.definitions.count == 1)
        guard case .relative(_,_,let normal) = row.kind else { Issue.record("Expected original pair identity"); return }
        func triangles(_ snapshot: C.Snapshot) -> (T,T) {
            let p = snapshot.vertices.map { SIMD3<Double>($0) }
            return (T(p[0],p[1],p[2]), T(p[3],p[4],p[5]))
        }
        let a = triangles(start), b = triangles(end)
        #expect(C.Runtime.certifiesStrictSeparation(first: a.0, second: a.1, normal: normal))
        #expect(!C.Runtime.certifiesStrictSeparation(first: b.0, second: b.1, normal: normal))
        #expect(try runtime.evaluate(row, positions: after.positions, jacobians: after.jacobians,
            offset: 0, surfaces: [], parameterCount: 1).value <= 0)
    }
    @Test func strictDualReferenceAndZeroGapDoNotInventProxy() async throws {
        // A strict Float reference and the actual Core reference must both support the same normal.
        let gap=Float(1e-8),upper=base.map{$0+SIMD3<Float>(0,0,gap)}
        let narrow=try model(base+upper),snapshot=try narrow.review(values:[])
        try #require(snapshot.trace.clear,"窄gap的原Float面clear")
        let same=snapshot.vertices.map{SIMD3<Double>($0)}
        var inverted=same
        for i in 3..<6 {inverted[i].z = -Double(gap)}
        var narrowRuntime=C.Runtime(narrow)
        try narrowRuntime.refresh(reference:snapshot,corePositions:same,offset:0)
        try #require(narrowRuntime.definitions.count==1,"正gap不设额外epsilon")
        let oldDefinition=narrowRuntime.definitions[0]
        let zeroJac=Dictionary(uniqueKeysWithValues:same.indices.map{($0,[SIMD3<Double>]())})
        let originalFlipped=try narrowRuntime.evaluate(oldDefinition,positions:inverted,jacobians:zeroJac,offset:0,surfaces:[],parameterCount:0).value
        try #require(originalFlipped>0,"同一旧支持行在反号Core会凭模型差成为正值")
        try narrowRuntime.refresh(reference:snapshot,corePositions:inverted,offset:0)
        try #require(narrowRuntime.definitions.isEmpty && narrowRuntime.learned.pairs.count==1,"双证失败不造新物理任务、保留身份")
        // The smallest positive Float gap is still eligible when the original exact face predicate is clear.
        let tiny=Float.leastNonzeroMagnitude
        let tinyModel=try model(base+base.map{$0+SIMD3<Float>(0,0,tiny)}),tinySnapshot=try tinyModel.review(values:[])
        try #require(tinySnapshot.trace.clear,"最小正Float gap依原判据分离")
        var tinyRuntime=C.Runtime(tinyModel)
        try tinyRuntime.refresh(reference:tinySnapshot,corePositions:tinySnapshot.vertices.map{SIMD3<Double>($0)},offset:0)
        try #require(tinyRuntime.definitions.count==1,"不能用正epsilon删除可证间隙")
        let boundary:[SIMD3<Float>]=base+[[0,0,0],[-Float(size),0,0],[0,-Float(size),0]]
        let boundaryModel=try model(boundary),boundarySnapshot=try boundaryModel.review(values:[])
        try #require(boundarySnapshot.trace.clear,"非邻接几何边界接触原完整面允许")
        var boundaryRuntime=C.Runtime(boundaryModel)
        try boundaryRuntime.refresh(reference:boundarySnapshot,corePositions:boundary.map{SIMD3<Double>($0)},offset:0)
        try #require(boundaryRuntime.definitions.isEmpty && boundaryRuntime.learned.pairs.count==1,"全局最短0距不回退远feature")
        let cancelled=Task {() throws -> Bool in
            withUnsafeCurrentTask{$0?.cancel()}
            var r=C.Runtime(narrow)
            do {try r.refresh(reference:snapshot,corePositions:same,offset:0);return false}
            catch is CancellationError {return true}
        }
        let cancelledInsideRuntime=try await cancelled.value
        try #require(cancelledInsideRuntime,"原pair循环取消保持")
    }

    @Test func outwardCertificateRejectsCancellationAndNonfiniteInputs() throws {
        // Exact-negative dot with a cancellation-sensitive expression: -(1+u)^2+(1+2u)+u^2/2=-u^2/2.
        let u=Double.ulpOfOne,n=SIMD3<Double>(-(1+u),1+2*u,u*u/2),a=SIMD3<Double>(1+u,1,1)
        let negative=T(a,a+SIMD3(0,0,1),a+SIMD3(0,1,0)),origin=T(.zero,[0.125,0,0],[0,0.125,0])
        try #require(!C.Runtime.certifiesStrictSeparation(first:negative,second:origin,normal:n),"逐运算外舍入拒绝精确负点积")
        let first=T([0,0,1],[1,0,1],[0,1,1]),second=T([0,0,0],[1,0,0],[0,1,0])
        try #require(C.Runtime.certifiesStrictSeparation(first:first,second:second,normal:[0,0,1]),"正支持")
        try #require(C.Runtime.certifiesStrictSeparation(first:second,second:first,normal:[0,0,-1]),"交换两侧与法向")
        try #require(!C.Runtime.certifiesStrictSeparation(first:first,second:second,normal:.zero),"零法向不认证")
        try #require(!C.Runtime.certifiesStrictSeparation(first:first,second:second,normal:[0,0,.nan]),"非有限法向不认证")
        try #require(!C.Runtime.certifiesStrictSeparation(first:T([0,0,.infinity],[1,0,1],[0,1,1]),second:second,normal:[0,0,1]),"非有限顶点不认证")
    }

    @Test func sharedEdgeWithoutProxyStillCouplesAndRejectsFolding() throws {
        // Shared-edge pairs produce no frozen plane, while their original six-index dependency still merges both moving joints.
        let identity=simd_quatd(angle:0,axis:[1,0,0])
        let kin=try K(joints:[.init(parent:nil,translation:.zero,rotation:identity,scale:.one),
            .init(parent:0,translation:.zero,rotation:identity,scale:.one),.init(parent:0,translation:.zero,rotation:identity,scale:.one)],
            rotations:[.init(joint:1,axis:[1,0,0],range:0...0.25),.init(joint:2,axis:[1,0,0],range:0...0.25)])
        let local:[SIMD3<Double>]=[[0,0,0],[size,0,0],[0,size,0],[0,-size,0]]
        let materials=local.enumerated().map {i,p in K.MaterialPoint(influences:[.init(joint:i<2 ? 0:i-1,localPosition:SIMD4(p,1),weight:1)])}
        var adjacentLearned=C.Learned();adjacentLearned.pairs=[.init(first:0,second:1)]
        let adjacent=try C(pointIndices:[0,1,2,3],triangles:[[0,1,2],[1,0,3]],materialVertexIDs:[0,1,2,3],
            parts:[.init(id:"shared-edge-original-faces",triangles:0..<2)],keys:[],learned:adjacentLearned){q in
                try kin.positions(values:q,points:materials).map{SIMD3<Float>($0)}
            }
        let adjacentStart=try adjacent.review(values:[0,0]);var adjacentRuntime=C.Runtime(adjacent)
        try adjacentRuntime.refresh(reference:adjacentStart,corePositions:local,offset:0)
        try #require(adjacentRuntime.definitions.isEmpty,"共享材料没有strict代理")
        let target=try kin.positions(values:[0.25,0],points:materials)[2]
        let answer=try S.solve(kinematics:kin,initial:[0,0],contacts:[],clearanceGeometry:.init(points:materials,groups:[],surfaces:[]),
            pointTargets:[.init(point:materials[2],target:target)],maximumIterations:1,surfaceConstraints:adjacent)
        try #require(answer.steps.count==1 && answer.steps[0].blocks.count==1 && answer.steps[0].blocks[0].parameterIndices==[0,1],"无代理仍用全部原顶点耦合两关节")
        try #require(answer.surfaceFeatures?.pairs==adjacentLearned.pairs && answer.surfaceReview?.clear==true,"学习身份和原完整Float门保留")
        let folded:[SIMD3<Float>]=[[0,0,0],[Float(size),0,0],[0,Float(size),0],[Float(size/4),Float(size/2),0]]
        let foldModel=try model(folded,[[0,1,2],[1,0,3]],C.Learned()),foldSnapshot=try foldModel.review(values:[])
        try #require(!foldSnapshot.trace.clear && foldSnapshot.trace.pairs.contains{$0.kind=="coplanarOverlap"},"无代理不能放过共享边折叠")
        var foldRuntime=C.Runtime(foldModel)
        try #require(foldRuntime.learn(foldSnapshot.trace)==[0,1,2,3] && foldRuntime.learned.pairs.count==1,"共享边失败继续真实学习all6原索引")
        do {try foldRuntime.refresh(reference:foldSnapshot,corePositions:folded.map{SIMD3<Double>($0)},offset:0);throw NSError(domain:"ExpectedInvalidTopology",code:1)}
        catch C.Failure.invalidTopology {}
    }

    @Test func keySupportValueDerivativeAndOriginalPrefixRemainExact() throws {
        // Key rows use exactly the original weighted material position and derivative, including a nonzero point prefix.
        let cube:[SIMD3<Double>]=[[-0.01,-0.01,-0.01],[0.01,-0.01,-0.01],[0.01,0,-0.01],[-0.01,0,-0.01],
            [-0.01,-0.01,0.01],[0.01,-0.01,0.01],[0.01,0,0.01],[-0.01,0,0.01]]
        let faces:[SIMD3<Int>]=[[0,2,1],[0,3,2],[4,5,6],[4,6,7],[0,1,5],[0,5,4],[3,7,6],[3,6,2],[0,4,7],[0,7,3],[1,2,6],[1,6,5]]
        let keyTriangles=faces.map{T(cube[$0.x],cube[$0.y],cube[$0.z])}
        let body=try PianoContactGeometry.ClosedSurface(triangles:keyTriangles)
        let above:[SIMD3<Float>]=[[0,0.02,0],[0.002,0.02,0],[0,0.022,0]]
        let support=C.Support(vertices:[0,1,2],weights:[0.25,0.5,0.25]);var keyLearned=C.Learned()
        keyLearned.keys=[.init(surfaceIndex:0,support:support,sourceTriangles:[0])]
        let key=try C.Key(surfaceIndex:0,contactToKey:matrix_identity_double4x4,originalLocalTriangles:keyTriangles)
        let keyed=try C(pointIndices:[0,1,2],triangles:[[0,1,2]],materialVertexIDs:[0,1,2],
            parts:[.init(id:"key-control-original-face",triangles:0..<1)],keys:[key],learned:keyLearned){_ in above}
        let keySnapshot=try keyed.review(values:[]);try #require(keySnapshot.trace.clear,"原键面控制起点")
        let core=above.map{SIMD3<Double>($0)},prefix=[SIMD3<Double>(repeating:.nan),SIMD3<Double>(repeating:.nan)]
        let positions=prefix+core
        let jac:[Int:[SIMD3<Double>]]=[2:[[1,2,3],[-2,-3,4]],3:[[2,3,4],[-1,-2,3]],4:[[3,4,5],[0,-1,2]]]
        var keyRuntime=C.Runtime(keyed);try keyRuntime.refresh(reference:keySnapshot,corePositions:positions,offset:2)
        try #require(keyRuntime.definitions.count==1,"原键见证仍一行")
        let row=try keyRuntime.evaluate(keyRuntime.definitions[0],positions:positions,jacobians:jac,offset:2,surfaces:[body],parameterCount:2)
        let weighted=zip(support.vertices,support.weights).reduce(SIMD3<Double>.zero){$0+$1.1*core[$1.0]}
        let expected=(S.minimumSearchClearanceMeters-weighted.y)/S.clearanceDeficitScaleMeters
        let gradient=(0..<2).map {parameter in -zip(support.vertices,support.weights).reduce(0.0){$0+$1.1*jac[$1.0+2]![parameter].y}/S.clearanceDeficitScaleMeters}
        try #require(abs(row.value-expected)<1e-10 && zip(row.gradient,gradient).allSatisfy{abs($0-$1)<1e-10},"原key值/导数与prefix保持")
    }

}
