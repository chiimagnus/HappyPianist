import Foundation
import simd
import Testing
@testable import PianoPerformance

private func fsJSON(_ name: String) throws -> [String: Any] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "PianoFullSurface"))
    return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}
private func fsV3(_ a: [Double]) -> SIMD3<Double> { .init(a) }
private func fsV4(_ a: [Double]) -> SIMD4<Double> { .init(a) }
private func fsMatrix(_ a: [Double]) -> simd_double4x4 { .init(SIMD4(a[0...3]), SIMD4(a[4...7]), SIMD4(a[8...11]), SIMD4(a[12...15])) }
private struct FSFixture: Sendable {
    let kin: PianoHandKinematics
    let materials: [PianoHandKinematics.MaterialPoint]
    let matrix: simd_double4x4
    let triangles: [SIMD3<Int>]
    let ids: [Int]
    let originalTriangles: [Int]
    let q0: [Double]
    let q1: [Double]
    let p0: [SIMD3<Float>]
    let p1: [SIMD3<Float>]
    init(_ name: String) throws {
        let f = try fsJSON(name)
        let names = f["jointNames"] as! [String], pars = f["parameters"] as! [[String: Any]]
        let joints = (f["baseJoints"] as! [[String: Any]]).map { x in
            PianoHandKinematics.Joint(parent: x["parent"] as? Int, translation: fsV3(x["translation"] as! [Double]),
                rotation: simd_quatd(vector: fsV4(x["rotation"] as! [Double])), scale: fsV3(x["scale"] as! [Double]))
        }
        let drivers = (f["cmcDrivers"] as! [[String: Any]]).map { x in
            PianoCMCCorrectiveField.Driver(joint: x["joint"] as! Int, restLocalRotation: simd_quatd(vector: fsV4(x["restLocalRotation"] as! [Double])),
                side: (x["side"] as! String) == "left" ? .left : .right)
        }
        kin = try .init(joints: joints, rotations: pars.map { x in
            .init(joint: names.firstIndex(of: x["joint"] as! String)!, axis: fsV3(x["axis"] as! [Double]),
                range: (x["range"] as! [Double])[0]...(x["range"] as! [Double])[1])
        }, cmcDrivers: drivers)
        materials = ((f["materials"] ?? f["vertices"]) as! [[String: Any]]).map { x in
            let raw = (x["cmcCorrection"] ?? x["coreCorrection"]) as? [String: Any]
            let correction = raw.map { r in PianoHandKinematics.CMCCorrection(driver: r["driver"] as! Int,
                influenceOffsets: (r["influenceOffsets"] as! [[[Double]]]).map { $0.map(fsV4) }) }
            return .init(influences: ((x["influences"] ?? x["coreMaterial"]) as! [[String: Any]]).map {
                .init(joint: $0["joint"] as! Int, localPosition: fsV4($0["localPosition"] as! [Double]), weight: $0["weight"] as! Double)
            }, cmcCorrection: correction)
        }
        matrix = fsMatrix(f["modelToContact"] as! [Double])
        triangles = (f["triangles"] as! [[Int]]).map { .init($0) }
        ids = f["materialVertexIDs"] as! [Int]
        originalTriangles = f["originalTriangleIndices"] as! [Int]
        let snapshots = f["snapshots"] as! [[String: Any]], a = snapshots[0], b = snapshots[1]
        q0 = a["values"] as! [Double]; q1 = b["values"] as! [Double]
        p0 = ((a["points"] ?? a["nativeFloatPoints"]) as! [[Double]]).map { SIMD3<Float>(fsV3($0)) }
        p1 = ((b["points"] ?? b["nativeFloatPoints"]) as! [[Double]]).map { SIMD3<Float>(fsV3($0)) }
    }
    func model() throws -> PianoHandSurfaceConstraints {
        try .init(pointIndices: Array(materials.indices), triangles: triangles, materialVertexIDs: ids,
            parts: [.init(id: "frozen-original-patch", triangles: triangles.indices)], keys: []) { values in
                // The two frozen original Native Float endpoints only; this fixture never invents intermediate deformation.
                if values == q0 { return p0 }
                if values == q1 { return p1 }
                throw PianoHandSurfaceConstraints.Failure.invalidMaterialMapping
            }
    }
    private func mapped(_ x: SIMD3<Double>, _ w: Double) -> SIMD3<Double> {
        let y = matrix * SIMD4(x, w)
        return [y.x, y.y, y.z]
    }
    func positions(_ q: [Double]) throws -> [SIMD3<Double>] {
        try kin.positions(values: q, points: materials).map { mapped($0, 1) }
    }
    func evaluated(_ q: [Double]) throws -> (positions: [SIMD3<Double>], jacobians: [Int: [SIMD3<Double>]]) {
        let e = try kin.evaluate(values: q, points: materials)
        return (e.pointPositions.map { mapped($0, 1) }, Dictionary(uniqueKeysWithValues:
            e.pointJacobians.enumerated().map { ($0.offset, $0.element.map { mapped($0, 0) }) }))
    }
}
private func fsPoint(_ p: SIMD3<Double>, joint: Int = 0, correction: PianoHandKinematics.CMCCorrection? = nil) -> PianoHandKinematics.MaterialPoint {
    .init(influences: [.init(joint: joint, localPosition: SIMD4(p, 1), weight: 1)], cmcCorrection: correction)
}
private func fsIdentityRoot() -> PianoHandKinematics.Joint {
    .init(parent: nil, translation: .zero, rotation: simd_quatd(angle: 0, axis: [0, 0, 1]), scale: .one)
}
private func fsIdentityChild() -> PianoHandKinematics.Joint {
    .init(parent: 0, translation: .zero, rotation: simd_quatd(angle: 0, axis: [0,0,1]), scale: .one)
}
private func fsPairModel(_ k: PianoHandKinematics, _ points: [PianoHandKinematics.MaterialPoint],
                         learned: PianoHandSurfaceConstraints.Learned = .init()) throws -> PianoHandSurfaceConstraints {
    try .init(pointIndices: Array(points.indices), triangles: [[0,1,2],[3,4,5]], materialVertexIDs: Array(points.indices),
        parts: [.init(id: "two-complete-original-facets", triangles: 0..<2)], keys: [], learned: learned) { q in
            try k.positions(values: q, points: points).map { SIMD3<Float>($0) }
        }
}

@Suite(.serialized)
struct PianoHandSurfaceConstraintsTests {
    @Test func realSixtyOneCrossingsDoNotTakeThresholdFastPathAndProduceDualRows() throws {
        let f = try FSFixture("first-crossing.json")
        let model = try f.model()
        let start = try model.review(values: f.q0), end = try model.review(values: f.q1)
        #expect(start.trace.clear)
        #expect(end.trace.pairs.filter { $0.kind == "crossing" }.count == 61)
        #expect(end.trace.issues.isEmpty)
        let e0 = try f.evaluated(f.q0), e1 = try f.evaluated(f.q1)
        let answer = try PianoHandContactSolver.solve(kinematics: f.kin, initial: f.q1, contacts: [],
            clearanceGeometry: .init(points: f.materials, groups: [], surfaces: []),
            modelToContact: f.matrix, pointTargets: zip(f.materials, e1.positions).map { .init(point: $0, target: $1) },
            maximumIterations: 0, surfaceConstraints: model)
        #expect(answer.termination == .initialSurfaceNotClear)
        #expect(answer.steps.isEmpty)
        #expect(answer.surfaceReview == end.trace)
        var runtime = PianoHandSurfaceConstraints.Runtime(model)
        let changed = runtime.learn(end.trace)
        #expect(!changed.isEmpty)
        try runtime.refresh(reference: start, corePositions: e0.positions, offset: 0)
        #expect(runtime.learned.pairs.count == 61)
        let values = try runtime.definitions.map {
            try runtime.evaluate($0, positions: e1.positions, jacobians: e1.jacobians, offset: 0, surfaces: [], parameterCount: f.q0.count).value
        }
        #expect(values.contains { $0 > 0 })
        let pair = PianoHandSurfaceConstraints.Pair(first: f.originalTriangles.firstIndex(of: 21949)!,
            second: f.originalTriangles.firstIndex(of: 40020)!)
        let selected = runtime.definitions.filter { if case .pair(let p, _) = $0.id { return p == pair }; return false }
        #expect(selected.count == 1)
        var maximumFD = 0.0, maximumSecondOnly = 0.0, rows: [[String: Any]] = []
        for row in selected {
            let reference = try runtime.evaluate(row, positions: e0.positions, jacobians: e0.jacobians, offset: 0, surfaces: [], parameterCount: f.q0.count)
            guard case .relative(let a, let b, _) = row.kind else { Issue.record("Expected dual finite primitive"); continue }
            let da = try Set(a.vertices.flatMap { try f.kin.parameterDependencies(of: f.materials[$0]) })
            let db = try Set(b.vertices.flatMap { try f.kin.parameterDependencies(of: f.materials[$0]) })
            // Numerical samples evaluate the same row, with zero differentiation columns.
            let valueOnlyRows: [Int: [SIMD3<Double>]] = Dictionary(uniqueKeysWithValues:
                Set((a.vertices + b.vertices).map { model.pointIndices[$0] }).map { ($0, []) })
            func rowValue(_ q: [Double]) throws -> Double {
                try runtime.evaluate(row, positions: f.positions(q), jacobians: valueOnlyRows,
                    offset: 0, surfaces: [], parameterCount: 0).value
            }
            #expect(try rowValue(f.q0) == reference.value)
            for i in db.subtracting(da) { maximumSecondOnly = max(maximumSecondOnly, abs(reference.gradient[i]) * 0.00005) }
            var error = 0.0
            for i in da.union(db) {
                let range = f.kin.rotations[i].range
                var l = f.q0, r = f.q0
                if f.q0[i] > range.lowerBound && f.q0[i] < range.upperBound {
                    let h = min(1e-6, min(f.q0[i]-range.lowerBound, range.upperBound-f.q0[i])/2); l[i] -= h; r[i] += h
                } else if f.q0[i] < range.upperBound { r[i] += min(1e-6, (range.upperBound-f.q0[i])/2) }
                else { l[i] -= min(1e-6, (f.q0[i]-range.lowerBound)/2) }
                let vl = try rowValue(l), vr = try rowValue(r)
                error = max(error, abs((vr-vl)/(r[i]-l[i])-reference.gradient[i]) * 0.00005)
            }
            maximumFD = max(maximumFD, error)
            rows.append(["id": String(describing: row.id), "referenceValue": reference.value, "derivativeErrorMetersPerRadian": error,
                         "firstVertices": a.vertices, "secondVertices": b.vertices, "secondOnlyDependencies": db.subtracting(da).sorted()])
        }
        #expect(maximumFD < 1e-6)
        #expect(maximumSecondOnly > 0.01)
    }

    @Test func fourOriginalFaceInteriorViolationsUseActualKeyLocalReview() throws {
        let k = try PianoHandKinematics(joints: [fsIdentityRoot()], rotations: [])
        var rows: [[String: Any]] = []
        let fixture = try fsJSON("key-interiors.json")
        let keys = fixture["keys"] as! [String: [String: Any]]
        for original in fixture["cases"] as! [[String: Any]] {
            var x = original
            for (name, value) in keys[original["key"] as! String]! { x[name] = value }
            let p = (x["skinTriangle"] as! [[Double]]).map(fsV3), materials = p.map { fsPoint($0) }
            func triangles(_ key: String) -> [PianoContactGeometry.Triangle] {
                (x[key] as! [[[Double]]]).map { .init(fsV3($0[0]), fsV3($0[1]), fsV3($0[2])) }
            }
            let body = try PianoContactGeometry.ClosedSurface(triangles: triangles("keyTriangles"))
            var transform = fsMatrix(x["keyLocalToContact"] as! [Double]); transform[3].w = 1
            let key = try PianoHandSurfaceConstraints.Key(surfaceIndex: 0, contactToKey: simd_inverse(transform), originalLocalTriangles: triangles("originalLocalKeyTriangles"))
            let native = p.map { SIMD3<Float>($0) }
            let model = try PianoHandSurfaceConstraints(pointIndices: [0,1,2], triangles: [[0,1,2]], materialVertexIDs: [0,1,2],
                parts: [.init(id: x["partID"] as! String, triangles: 0..<1)], keys: [key]) { _ in native }
            let snapshot = try model.review(values: [])
            let minimum = try p.map { try body.signedDistance(to: $0).signedDistanceMeters }.min()!
            #expect(minimum > PianoHandContactSolver.minimumSearchClearanceMeters)
            #expect(snapshot.trace.keyWitnesses.count == 1)
            #expect(snapshot.trace.issues.isEmpty)
            let answer = try PianoHandContactSolver.solve(kinematics: k, initial: [], contacts: [],
                clearanceGeometry: .init(points: materials, groups: [.init(pointIndices: [0,1,2], surfaceIndex: 0)], surfaces: [body]),
                maximumIterations: 0, surfaceConstraints: model)
            #expect(answer.termination == .initialSurfaceNotClear)
            var runtime = PianoHandSurfaceConstraints.Runtime(model)
            #expect(!runtime.learn(snapshot.trace).isEmpty)
            #expect(runtime.learned.keys.count == 1)
            #expect(runtime.learned.keys[0].support.vertices.count >= 2)
            var repeated = runtime.learned
            repeated.keys.append(repeated.keys[0])
            #expect(throws: PianoHandSurfaceConstraints.Failure.invalidTopology) { _ = try model.retaining(repeated) }
            let witness = snapshot.trace.keyWitnesses[0]
            rows.append(["part": x["part"]!, "triangle": x["triangle"]!, "midi": x["midi"]!,
                "minimumOriginalVertexDistance": minimum, "keyLocalUpwardLower": witness.depthLowerBoundMeters,
                "keyLocalUpwardUpper": witness.depthUpperBoundMeters, "support": witness.support.vertices, "weights": witness.support.weights])
        }
    }

    @Test func oldSharedPointFoldAndSharedEdgeCoplanarityAreNotPairExemptions() throws {
        let f = try FSFixture("shared-point.json")
        let model = try f.model(), start = try model.review(values: f.q0), end = try model.review(values: f.q1)
        #expect(start.trace.clear)
        #expect(end.trace.pairs.contains { $0.kind == "crossing" })
        var runtime = PianoHandSurfaceConstraints.Runtime(model)
        _ = runtime.learn(end.trace); try runtime.refresh(reference: start, corePositions: f.evaluated(f.q0).positions, offset: 0)
        let pair = PianoHandSurfaceConstraints.Pair(first: f.originalTriangles.firstIndex(of: 46779)!,
            second: f.originalTriangles.firstIndex(of: 52036)!)
        #expect(runtime.learned.pairs.contains(pair))
        let a = f.triangles[pair.first], b = f.triangles[pair.second]
        #expect(Set([f.ids[a.x],f.ids[a.y],f.ids[a.z]]).intersection([f.ids[b.x],f.ids[b.y],f.ids[b.z]]) == [13597])
        let ts: [SIMD3<Int>] = [[0,1,2],[1,0,3]]
        let p: [SIMD3<Float>] = [[0,0,0],[1,0,0],[0,1,0],[0,-1,0]]
        var folded = p; folded[3] = [0.25,0.5,0]
        let fixedFolded = folded
        let simple = try PianoHandSurfaceConstraints(pointIndices: [0,1,2,3], triangles: ts, materialVertexIDs: [0,1,2,3],
            parts: [.init(id: "authored-shared-edge", triangles: 0..<2)], keys: []) { $0[0] == 0 ? p : fixedFolded }
        let clear = try simple.review(values: [0]), bad = try simple.review(values: [1])
        #expect(clear.trace.clear)
        #expect(bad.trace.pairs.filter { $0.kind == "coplanarOverlap" }.count == 1)
        var learned = PianoHandSurfaceConstraints.Runtime(simple)
        #expect(learned.learn(clear.trace).isEmpty)
        #expect(learned.definitions.isEmpty)
        _ = learned.learn(bad.trace);try learned.refresh(reference: clear, corePositions: p.map { SIMD3<Double>($0) }, offset: 0)
        #expect(learned.definitions.isEmpty)
        #expect(learned.learned.pairs.count == 1)
    }

    @Test func liveTrialLearnsFiniteSupportsAndAllAcceptedEndpointsStayClear() throws {
        let k = try PianoHandKinematics(joints: [fsIdentityRoot(),fsIdentityChild(),fsIdentityChild()], rotations: [.init(joint: 1, axis: [0,0,1], range: 0...0.02)])
        let points = [fsPoint([0.05,-0.0005,0],joint:1),fsPoint([0.049,-0.0015,-0.001],joint:1),fsPoint([0.051,-0.0015,0.001],joint:1),
                      fsPoint([0.04,0,-0.01],joint:2),fsPoint([0.06,0,-0.01],joint:2),fsPoint([0.05,0,0.01],joint:2)]
        let model = try fsPairModel(k,points), target = try k.positions(values: [0.02],points: points)
        #expect(try model.review(values:[0]).trace.clear)
        #expect(try !model.review(values:[0.02]).trace.clear)
        let answer = try PianoHandContactSolver.solve(kinematics:k,initial:[0],contacts:[],
            clearanceGeometry:.init(points:points,groups:[],surfaces:[]),
            pointTargets:zip(points,target).map{.init(point:$0,target:$1)},maximumIterations:3,surfaceConstraints:model)
        let failed = answer.constraintTrials.filter { $0.surfaceReview?.clear == false }
        #expect(!failed.isEmpty)
        #expect(failed.contains { !$0.surfaceAddedRows.isEmpty })
        #expect(answer.surfaceFeatures?.pairs.count == 1)
        #expect(!answer.steps.isEmpty)
        #expect(answer.steps.allSatisfy { $0.surfaceReview?.clear == true && $0.sharedBacktrackingTrials <= 16 })
        #expect(answer.constraintTrials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
        #expect(answer.steps.allSatisfy { ($0.surfaceReview?.maximumMaterialStep?.distanceMeters ?? 0) <= 0.002 })
        #expect(answer.iterations <= 3)
        let retained = try model.retaining(answer.surfaceFeatures!)
        var runtime = PianoHandSurfaceConstraints.Runtime(retained)
        try runtime.refresh(reference: retained.review(values: answer.values),
            corePositions: k.positions(values: answer.values, points: points), offset: 0)
        #expect(!runtime.definitions.isEmpty)
    }

    @Test func bothMovingSidesAndZeroCMCFieldKeepStructuralCoupling() throws {
        let k = try PianoHandKinematics(joints: [fsIdentityRoot(),fsIdentityChild(),fsIdentityChild(),fsIdentityChild()],
            rotations: [.init(joint:1,axis:[1,0,0],range:-0.18...0.18),.init(joint:2,axis:[0,0,1],range:-0.18...0.18),.init(joint:3,axis:[0,0,1],range:-0.18...0.18)],
            cmcDrivers:[.init(joint:1,restLocalRotation:simd_quatd(angle:0,axis:[1,0,0]),side:.left)])
        let zero = PianoHandKinematics.CMCCorrection(driver:0,influenceOffsets:[Array(repeating:.zero,count:27)])
        let points = [fsPoint([0.05,0,0],joint:2,correction:zero),fsPoint([0.049,0,-0.001],joint:2),fsPoint([0.051,0,-0.001],joint:2),
                      fsPoint([0.05,0.004,0],joint:3),fsPoint([0.049,0.004,-0.001],joint:3),fsPoint([0.051,0.004,-0.001],joint:3)]
        #expect(try k.parameterDependencies(of:points[0]) == [0,1])
        var learned = PianoHandSurfaceConstraints.Learned();learned.pairs=[.init(first:0,second:1)]
        let model = try fsPairModel(k,points,learned:learned),target=try k.positions(values:[0,0.02,-0.02],points:points)
        let answer = try PianoHandContactSolver.solve(kinematics:k,initial:[0,0,0],contacts:[],
            clearanceGeometry:.init(points:points,groups:[],surfaces:[]),
            pointTargets:zip(points,target).map{.init(point:$0,target:$1)},maximumIterations:1,surfaceConstraints:model)
        #expect(!answer.steps.isEmpty)
        #expect(answer.steps.allSatisfy { $0.blocks.count == 1 && $0.blocks[0].parameterIndices == [0,1,2] })
        #expect(answer.steps.allSatisfy { $0.surfaceReview?.clear == true })
    }

    @Test func newlyDiscoveredCrossBlockPairRebuildsCouplingAndKeepsTheIndependentBlock() throws {
        let k=try PianoHandKinematics(joints:[fsIdentityRoot(),fsIdentityChild(),fsIdentityChild(),fsIdentityChild()],
            rotations:[.init(joint:1,axis:[0,0,1],range:0...0.02),.init(joint:2,axis:[0,0,1],range:-0.02...0),.init(joint:3,axis:[0,0,1],range:0...0.02)])
        let points=[fsPoint([0.05,-0.0005,0],joint:1),fsPoint([0.049,-0.003,-0.001],joint:1),fsPoint([0.051,-0.003,0.001],joint:1),
                    fsPoint([0.04,0,-0.01],joint:2),fsPoint([0.06,0,-0.01],joint:2),fsPoint([0.05,0,0.01],joint:2),
                    fsPoint([-0.05,0,0.05],joint:3),fsPoint([-0.049,0,0.049],joint:3),fsPoint([-0.051,0,0.049],joint:3)]
        let model=try PianoHandSurfaceConstraints(pointIndices:Array(points.indices),triangles:[[0,1,2],[3,4,5],[6,7,8]],materialVertexIDs:Array(points.indices),
            parts:[.init(id:"left",triangles:0..<1),.init(id:"right",triangles:1..<2),.init(id:"independent",triangles:2..<3)],keys:[]){q in
                try k.positions(values:q,points:points).map{SIMD3<Float>($0)}
            }
        let target=try k.positions(values:[0.02,-0.02,0.02],points:points)
        #expect(try model.review(values:[0,0,0]).trace.clear)
        #expect(try !model.review(values:[0.02,-0.02,0.02]).trace.clear)
        let answer=try PianoHandContactSolver.solve(kinematics:k,initial:[0,0,0],contacts:[],
            clearanceGeometry:.init(points:points,groups:[],surfaces:[]),pointTargets:zip(points,target).map{.init(point:$0,target:$1)},
            maximumIterations:2,surfaceConstraints:model)
        let learned=try #require(answer.constraintTrials.first{!$0.surfaceAddedRows.isEmpty})
        #expect(learned.surfaceBlocksBefore == [[0],[1],[2]])
        #expect(learned.surfaceBlocksAfter == [[0,1],[2]])
        #expect(learned.surfaceDirections.allSatisfy{$0.parameterIndices == [0,1]})
        #expect(answer.values[2] > 0)
        #expect(answer.steps.allSatisfy{$0.surfaceReview?.clear == true && $0.sharedBacktrackingTrials<=16})
        #expect(answer.constraintTrials.allSatisfy{!$0.accepted || $0.surfaceReview?.clear == true})
    }

    @Test func degenerateNativeGeometryAndNonfiniteValuesCannotPassFastPath() throws {
        let k = try PianoHandKinematics(joints:[fsIdentityRoot()],rotations:[])
        for p: [SIMD3<Float>] in [[[0,0,0],[1,0,0],[2,0,0]], [[0,0,0],[1,0,0],[0,Float.nan,0]]] {
            let points = [fsPoint([0,0,0]),fsPoint([1,0,0]),fsPoint([0,1,0])]
            let model=try PianoHandSurfaceConstraints(pointIndices:[0,1,2],triangles:[[0,1,2]],materialVertexIDs:[0,1,2],
                parts:[.init(id:"unknown",triangles:0..<1)],keys:[]){_ in p}
            let answer=try PianoHandContactSolver.solve(kinematics:k,initial:[],contacts:[],
                clearanceGeometry:.init(points:points,groups:[],surfaces:[]),
                pointTargets:zip(points,[[0.0,0,0],[1,0,0],[0,1,0]].map(fsV3)).map{.init(point:$0,target:$1)},
                maximumIterations:0,surfaceConstraints:model)
            #expect(answer.termination == .initialSurfaceNotClear)
            #expect(answer.surfaceReview?.issues.isEmpty == false)
        }
    }

    @Test func duplicateLearnedRowsAndOmittedKeysAreInvalidInputs() throws {
        let k=try PianoHandKinematics(joints:[fsIdentityRoot()],rotations:[])
        let points=[fsPoint([0,0,0]),fsPoint([1,0,0]),fsPoint([0,0,1]),
                    fsPoint([0,1,0]),fsPoint([1,1,0]),fsPoint([0,1,1])]
        var repeated=PianoHandSurfaceConstraints.Learned()
        repeated.pairs=[.init(first:0,second:1),.init(first:0,second:1)]
        #expect(throws:PianoHandSurfaceConstraints.Failure.invalidTopology) {
            _ = try fsPairModel(k,points,learned:repeated)
        }
        let omitted=try fsPairModel(k,points)
        #expect(throws:PianoHandSurfaceConstraints.Failure.invalidMaterialMapping) {
            try omitted.validate(points:points,surfaceCount:1)
        }
    }

    @Test func knownIssueFacesUseGlobalIndicesWithoutMaskingOtherVetoes() throws {
        typealias Surface = PianoHandSurfaceConstraints
        let vertices: [SIMD3<Float>] = [[0,0,0], [1,0,0], [0,1,0],
                                       [3,0,0], [4,0,0], [3,1,0],
                                       [6,0,0], [7,0,0], [6,1,0]]
        let cube: [SIMD3<Double>] = [[10,10,10], [11,10,10], [11,10,11], [10,10,11],
                                    [10,11,10], [11,11,10], [11,11,11], [10,11,11]]
        let faces = [[0,1,2], [0,2,3], [4,7,6], [4,6,5], [0,4,5], [0,5,1],
                     [3,2,6], [3,6,7], [0,3,7], [0,7,4], [1,5,6], [1,6,2]]
        let key = try Surface.Key(surfaceIndex: 0, contactToKey: matrix_identity_double4x4,
            originalLocalTriangles: faces.map { .init(cube[$0[0]], cube[$0[1]], cube[$0[2]]) })
        let model = try Surface(pointIndices: Array(vertices.indices),
            triangles: [[0,1,2], [3,4,5], [6,7,8]], materialVertexIDs: Array(vertices.indices),
            parts: [.init(id: "first", triangles: 0..<1), .init(id: "second", triangles: 1..<3)],
            keys: [key]) { _ in vertices }
        let runtime = Surface.Runtime(model)
        func issue(surface: Int? = nil, part: Int? = nil, triangle: Int? = nil,
                   second: Int? = nil, vertex: Int? = nil, reason: String = "ambiguousBoundary") -> Surface.Issue {
            .init(surfaceIndex: surface, part: part, triangle: triangle,
                secondTriangle: second, vertex: vertex, reason: reason)
        }
        func trace(_ issues: [Surface.Issue], witnesses: [Surface.KeyWitness] = [],
                   steps: [Surface.MaterialStep] = []) -> Surface.Trace {
            .init(vertexCount: vertices.count, triangleCount: model.triangles.count, skinStatus: "clear",
                pairs: [], restOverlayPairs: [], keyWitnesses: witnesses, issues: issues, reviewedKeyFaceCount: 0,
                depthBoundFacetTests: 0, maximumMaterialStep: nil, materialStepViolations: steps)
        }
        // These are attribution-only records. A part-relative index would point to the
        // wrong face: review() has already translated it into this global index.
        let keyed = issue(surface: 0, part: 1, triangle: 2)
        #expect(runtime.affectedVertices(trace([keyed])) == [6,7,8])
        let skinFace = issue(triangle: 2, reason: "degenerateTriangle")
        #expect(runtime.affectedVertices(trace([skinFace])) == [6,7,8])
        let pair = issue(triangle: 0, second: 2, reason: "exactArithmeticCapacity")
        #expect(runtime.affectedVertices(trace([pair])) == [0,1,2,6,7,8])
        // Attribution-only: barycentric (1, 0, 0) identifies vertex 0 of face 0.
        // No key exit facet was measured by this synthetic trace.
        let witness = Surface.KeyWitness(surfaceIndex: 0, part: 0, triangle: 0,
            support: .init(vertices: [0], weights: [1]), barycentric: [1, 0, 0],
            pointInKey: .zero, exitTriangleIndex: nil,
            depthLowerBoundMeters: 0.001, depthUpperBoundMeters: 0.001)
        #expect(runtime.affectedVertices(trace([keyed], witnesses: [witness],
            steps: [.init(vertex: 3, distanceMeters: 0.0021)])) == [0,3,6,7,8])

        let unlocalized = [
            issue(reason: "vertexCountMismatch"),
            issue(vertex: 4, reason: "nonfiniteVertex"),
            issue(surface: 0, part: 1),
            issue(surface: 0, part: 2, triangle: 2),
            issue(surface: 0, part: 0, triangle: 2),
            issue(surface: 0, part: 1, triangle: 3),
            issue(surface: 0, part: 1, triangle: -1),
            issue(surface: 1, part: 1, triangle: 2),
            issue(surface: 0, triangle: 2),
            issue(triangle: 0, second: 3, reason: "exactArithmeticCapacity"),
            issue(triangle: 0, second: -1, reason: "exactArithmeticCapacity"),
            issue(triangle: 2, vertex: 4, reason: "inconsistentIssueIdentity")
        ]
        for unresolved in unlocalized {
            #expect(runtime.affectedVertices(trace([unresolved])) == Array(vertices.indices))
            #expect(runtime.affectedVertices(trace([keyed, unresolved])) == Array(vertices.indices))
        }
    }

    @Test func cancellationCannotPublishSurfaceAcceptance() async throws {
        let ready=AsyncStream<Void>.makeStream(),gate=AsyncStream<Void>.makeStream()
        let model=try PianoHandSurfaceConstraints(pointIndices:[0,1,2],triangles:[[0,1,2]],materialVertexIDs:[0,1,2],
            parts:[.init(id:"cancel",triangles:0..<1)],keys:[]){_ in [[0,0,0],[1,0,0],[0,1,0]]}
        let task=Task {
            ready.continuation.yield();ready.continuation.finish()
            for await _ in gate.stream { break }
            return try model.review(values:[])
        }
        for await _ in ready.stream { break }
        task.cancel();gate.continuation.yield();gate.continuation.finish()
        do {_ = try await task.value;Issue.record("Cancelled original-surface review returned acceptance")}
        catch is CancellationError {}
    }

    @Test func actualFloatMaterialStepAndFiniteEdgeSecondFractionAreNotDropped() throws {
        let points:[SIMD3<Float>]=[[0,0,0],[0.001,0,0],[0,0.001,0]]
        let model=try PianoHandSurfaceConstraints(pointIndices:[0,1,2],triangles:[[0,1,2]],materialVertexIDs:[0,1,2],
            parts:[.init(id:"Float-step",triangles:0..<1)],keys:[]){q in points.map{$0+SIMD3(Float(q[0]),0,0)}}
        let a=try model.review(values:[0]),b=try model.review(values:[0.0021],previous:a)
        #expect(!b.trace.clear && b.trace.materialStepViolations.count == 3)
        let ta=PianoContactGeometry.Triangle([0,0,0],[1,0,0],[0,0,1]),tb=PianoContactGeometry.Triangle([0.3,0.2,-1],[0.3,0.2,1],[0.8,0.3,0.2])
        let features=try PianoContactGeometry.finiteFeatures(first:ta,second:tb,firstMaterialIDs:[0,1,2],secondMaterialIDs:[3,4,5])
        let aVertices=[ta.a,ta.b,ta.c],bVertices=[tb.a,tb.b,tb.c]
        for f in features {
            #expect(abs(f.firstBarycentric.sum()-1) < 1e-12)
            #expect(abs(f.secondBarycentric.sum()-1) < 1e-12)
            let x=(0..<3).reduce(SIMD3<Double>.zero){$0+f.firstBarycentric[$1]*aVertices[$1]}
            let y=(0..<3).reduce(SIMD3<Double>.zero){$0+f.secondBarycentric[$1]*bVertices[$1]}
            #expect(simd_distance(x,f.firstPoint)<1e-14)
            #expect(simd_distance(y,f.secondPoint)<1e-14)
        }
        #expect(features.filter{$0.ordinal>=6}.count == 9)
    }
}

@Test func authoredOverlayJoinDoesNotPermitAChangeOfSurfaceOrHand() throws {
    typealias Surface = PianoHandSurfaceConstraints
    let intersecting: [SIMD3<Float>] = [
        [0, 0, 0], [0.02, 0, 0], [0, 0.02, 0],
        [0.005, 0.006, -0.012], [0.006, 0.006, 0.014], [0.014, 0.006, 0.002],
    ]
    let separated = intersecting.enumerated().map { index, point in
        index < 3 ? point : point + [0.04, 0, 0]
    }
    let tris: [SIMD3<Int>] = [[0, 1, 2], [3, 4, 5]]
    let indices = Array(intersecting.indices)

    func review(reference: [SIMD3<Float>], hand: Surface.Part.Hand, overlay: Bool, keys: [Surface.Key] = []) throws -> Surface.Trace {
        let parts: [Surface.Part] = [
            .init(id: "skin", triangles: 0..<1, hand: .left),
            .init(id: "outer layer", triangles: 1..<2, hand: hand, isOverlay: overlay),
        ]
        let topology = try Surface.Topology(pointIndices: indices, triangles: tris, materialVertexIDs: indices,
                                            parts: parts, referenceVertices: reference)
        return try Surface(topology: topology, keys: keys, nativeVertices: { _ in intersecting }).review(values: []).trace
    }
    let layered = try review(reference: intersecting, hand: .left, overlay: true)
    #expect(layered.clear && layered.pairs.isEmpty && layered.restOverlayPairs.count == 1)
    let opposite = try review(reference: intersecting, hand: .right, overlay: true)
    #expect(!opposite.clear && opposite.pairs.count == 1 && opposite.restOverlayPairs.isEmpty)
    let bare = try review(reference: intersecting, hand: .left, overlay: false)
    #expect(!bare.clear && bare.pairs.count == 1 && bare.restOverlayPairs.isEmpty)
    let novel = try review(reference: separated, hand: .left, overlay: true)
    #expect(!novel.clear && novel.pairs.count == 1 && novel.restOverlayPairs.isEmpty)

    // The known visual junction still participates in external solid contact.
    let box: [SIMD3<Double>] = [
        [0.003, -0.009, -0.02], [0.016, -0.009, -0.02], [0.016, 0.016, -0.02], [0.003, 0.016, -0.02],
        [0.003, -0.009, 0.02], [0.016, -0.009, 0.02], [0.016, 0.016, 0.02], [0.003, 0.016, 0.02],
    ]
    let faces = [[0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 1, 5], [0, 5, 4],
                 [1, 2, 6], [1, 6, 5], [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7]]
    let solid = try Surface.Key(surfaceIndex: 0, contactToKey: matrix_identity_double4x4,
        originalLocalTriangles: faces.map { .init(box[$0[0]], box[$0[1]], box[$0[2]]) })
    let contacted = try review(reference: intersecting, hand: .left, overlay: true, keys: [solid])
    #expect(!contacted.clear && contacted.keyWitnesses.contains { $0.part == 1 })
}
