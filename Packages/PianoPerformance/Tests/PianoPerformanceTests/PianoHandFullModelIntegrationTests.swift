import Foundation
import Testing
import simd
@testable import PianoPerformance

private enum FullModelInteractionMode: String, CaseIterable, Sendable {
    case merge, sameBlock, knownDegenerateFace, missingNativeVertices
}

@Suite(.serialized)
struct PianoHandFullModelIntegrationTests {
    private typealias K = PianoHandKinematics
    private typealias S = PianoHandContactSolver
    private typealias G = PianoContactGeometry

    private func point(_ p: SIMD3<Double>, _ joint: Int) -> K.MaterialPoint {
        .init(influences: [.init(joint: joint, localPosition: SIMD4(p, 1), weight: 1)])
    }

    private func make(_ mode: FullModelInteractionMode, wallX: Double = -0.00027) throws
        -> (K, S.ClearanceGeometry, [S.PointTarget], PianoHandSurfaceConstraints) {
        let identity = simd_quatd(angle: 0, axis: SIMD3<Double>(0, 0, 1))
        let k = try K(joints: (0...5).map {
            .init(parent: $0 == 0 ? nil : 0, translation: $0 >= 4 ? [0, 0, 0.4] : .zero,
                  rotation: identity, scale: .one)
        }, rotations: (1...5).map { .init(joint: $0, axis: [0, 0, 1], range: -0.5...0.5) })
        func clearance(_ a: Int, _ b: Int) -> K.MaterialPoint {
            .init(influences: [.init(joint: a, localPosition: [0, 0.04, 0, 1], weight: 0.5),
                               .init(joint: b, localPosition: [0.04, 0, 0, 1], weight: 0.5)])
        }
        let points = [
            clearance(1, 2), point([0, 0.02, 0], 1), point([10, 0, 0], 2),
            clearance(4, 5), point([0, 0.02, 0], 4), point([10, 0, 0], 5),
            point([0, 0.04, -0.001], 1), point([0, 0.05, 0], 1), point([0, 0.04, 0.001], 1),
            point([wallX, 0.035, -0.003], mode == .merge ? 3 : 0),
            point([wallX, 0.06, 0], mode == .merge ? 3 : 0),
            point([wallX, 0.035, 0.003], mode == .merge ? 3 : 0),
            point([0, 0.04, 0], 4), point([0.002, 0.04, 0], 4), point([0, 0.042, 0], 4)
        ]
        let top = (0.02 - S.minimumSearchClearanceMeters).nextDown
        let v: [SIMD3<Double>] = [[-0.1,-0.1,-0.1],[0.1,-0.1,-0.1],[0.1,-0.1,0.6],[-0.1,-0.1,0.6],
            [-0.1,top,-0.1],[0.1,top,-0.1],[0.1,top,0.6],[-0.1,top,0.6]]
        let f = [[0,1,2],[0,2,3],[4,7,6],[4,6,5],[0,4,5],[0,5,1],[3,2,6],[3,6,7],[0,3,7],[0,7,4],[1,5,6],[1,6,2]]
        let triangles = f.map { G.Triangle(v[$0[0]], v[$0[1]], v[$0[2]]) }
        let body = try G.ClosedSurface(triangles: triangles)
        let indices = Array(6..<points.count)
        let model = try PianoHandSurfaceConstraints(pointIndices: indices,
            triangles: [[0,1,2],[3,4,5],[6,7,8]], materialVertexIDs: Array(0..<9),
            parts: [.init(id: "curved-block", triangles: 0..<1), .init(id: "other-side", triangles: 1..<2),
                    .init(id: "independent-curved-block", triangles: 2..<3)],
            keys: [.init(surfaceIndex: 0, contactToKey: matrix_identity_double4x4, originalLocalTriangles: triangles)]) { q in
                var p = try k.positions(values: q, points: indices.map { points[$0] }).map { SIMD3<Float>($0) }
                if q[0] > 1e-8 {
                    switch mode {
                    case .knownDegenerateFace: p[1] = p[0]; p[2] = p[0]
                    case .missingNativeVertices: p.removeLast()
                    case .merge, .sameBlock: break
                    }
                }
                return p
            }
        return (k, .init(points: points,
            groups: [.init(pointIndices: [0, 3], surfaceIndex: 0)], surfaces: [body]),
            [.init(point: points[1], target: [-0.001, 0.019975, 0]),
             .init(point: points[4], target: [-0.001, 0.019975, 0.4])], model)
    }

    private func record(_ result: S.Result, mode: FullModelInteractionMode) throws {
        guard let folder = ProcessInfo.processInfo.environment["HAPPY_PIANIST_FULL_MODEL_TRACE_DIR"] else { return }
        func correction(_ x: S.ConstraintCorrectionTrace) -> [String: Any] {
            ["parameters": x.parameterIndices, "sourceTrial": x.sourceTrial, "correction": x.correction,
             "rows": x.physicalRowCount, "KKT": x.maximumNormalizedKKTResidual,
             "backwardError": x.maximumLinearPhysicalBackwardError]
        }
        func path(_ x: S.ConstraintCorrectionPathTrace) -> [String: Any] {
            ["parameters": x.parameterIndices, "sourceTrial": x.sourceTrial, "totalStep": x.totalStep, "fraction": x.fraction]
        }
        let rows: [[String: Any]] = result.constraintTrials.map { t in
            var d: [String: Any] = ["trial": t.trial, "iteration": t.iteration, "proposed": t.proposedValues,
                "evaluated": t.evaluatedValues as Any? ?? NSNull(), "fractions": t.fractions, "retained": t.retainedBlocks,
                "accepted": t.accepted, "rejection": t.rejection as Any? ?? NSNull(),
                "corrections": t.corrections.map(correction), "proposals": t.correctionProposals.map(correction),
                "paths": t.correctionPaths.map(path), "material": t.rejectedMaterialIndices,
                "materialDistances": t.rejectedMaterialDistances, "physicalMerits": t.physicalMerits as Any? ?? NSNull(),
                "blocksBefore": t.surfaceBlocksBefore, "blocksAfter": t.surfaceBlocksAfter,
                "newRows": t.surfaceAddedRows.map { String(describing: $0) },
                "relinearizedMerits": t.surfaceRelinearizedMerits,
                "replannedParameters": t.surfaceDirections.map(\.parameterIndices)]
            if let s = t.surfaceReview {
                d["surface"] = ["clear": s.clear, "pairs": s.pairs.map { ["first": $0.pair.first, "second": $0.pair.second, "kind": $0.kind] as [String: Any] },
                    "issues": s.issues.map(\.reason),
                    "issueIdentities": s.issues.map { issue in
                        ["triangle": issue.triangle as Any? ?? NSNull(),
                         "secondTriangle": issue.secondTriangle as Any? ?? NSNull(),
                         "vertex": issue.vertex as Any? ?? NSNull(),
                         "part": issue.part as Any? ?? NSNull(),
                         "surface": issue.surfaceIndex as Any? ?? NSNull()] as [String: Any]
                    }, "keyWitnesses": s.keyWitnesses.count,
                    "materialSteps": s.materialStepViolations.map { ["vertex": $0.vertex, "distance": $0.distanceMeters] as [String: Any] }]
            }
            return d
        }
        let data: [String: Any] = ["mode": mode.rawValue, "values": result.values,
            "termination": String(describing: result.termination), "steps": result.steps.count,
            "finalClear": result.surfaceReview?.clear as Any? ?? NSNull(), "trials": rows]
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(mode.rawValue + ".json"))
    }

    @Test
    private func clearEndpointsDoNotCertifyTheOriginalThinBarrierPath() throws {
        let (k, geometry, _, model) = try make(.sameBlock, wallX: -0.00017)
        // This is the actual material-scaled endpoint recorded against the original fixture.
        // It passes the endpoint gates after crossing the thin wall between those endpoints.
        let end = [0.006001449119954155, 0.00018000000607004568, 0,
                   0.006001449119954155, 0.00018000000607004568]
        let start = Array(repeating: 0.0, count: end.count)
        let reference = try model.review(values: start)
        #expect(reference.trace.clear)
        #expect(try model.review(values: end, previous: reference).trace.clear)
        let between = try model.review(values: end.map { $0 * 0.625 }, previous: reference)
        #expect(between.trace.materialStepViolations.isEmpty)
        #expect(between.trace.pairs == [.init(pair: .init(first: 0, second: 1), kind: "crossing")])
        let before = try k.positions(values: start, points: geometry.points)
        let after = try k.positions(values: end, points: geometry.points)
        #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= S.maximumMaterialStepMeters })
    }

    @Test(arguments: FullModelInteractionMode.allCases)
    private func storedCorrectedPathsRespectNewSurfaceDependencies(_ mode: FullModelInteractionMode) throws {
        // The wall intersects the actual material-scaled endpoint so learning is exercised.
        // The unchanged original wall and its crossing path remain covered above.
        let (k, geometry, targets, model) = try make(mode)
        let initial = [0.0, 0, 0, 0, 0]
        let reference = try model.review(values: initial)
        #expect(reference.trace.clear)
        let expectedIssue: PianoHandSurfaceConstraints.Issue? = switch mode {
        case .knownDegenerateFace:
            .init(surfaceIndex: nil, part: nil, triangle: 0, secondTriangle: nil,
                  vertex: nil, reason: "degenerateTriangle")
        case .missingNativeVertices:
            .init(surfaceIndex: nil, part: nil, triangle: nil, secondTriangle: nil,
                  vertex: nil, reason: "vertexCountMismatch")
        case .merge, .sameBlock: nil
        }
        if let expectedIssue {
            let invalid = try model.review(values: [0.01, 0, 0, 0, 0])
            #expect(!invalid.trace.clear && invalid.trace.skinStatus == "unresolved")
            #expect(invalid.trace.issues == [expectedIssue])
            #expect(invalid.trace.vertexCount == (mode == .knownDegenerateFace ? 9 : 8))
            #expect(invalid.trace.pairs.isEmpty && invalid.trace.keyWitnesses.isEmpty)
        }
        let result = try S.solve(kinematics: k, initial: initial, contacts: [],
            clearanceGeometry: geometry, pointTargets: targets, maximumIterations: 1, surfaceConstraints: model)
        try record(result, mode: mode)
        let trials = result.constraintTrials
        #expect(trials.count <= 16)
        #expect(trials.map(\.trial) == Array(1...trials.count))
        #expect(trials.allSatisfy { $0.iteration == 1 })
        #expect(trials.flatMap(\.correctionProposals).count == 2)
        #expect(trials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
        #expect(result.surfaceReview?.clear == true)
        #expect(result.iterations <= 1)
        #expect(result.steps.allSatisfy { $0.surfaceReview?.clear == true && $0.sharedBacktrackingTrials <= 16 })
        let before = try k.positions(values: initial, points: geometry.points)
        let after = try k.positions(values: result.values, points: geometry.points)
        #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= S.maximumMaterialStepMeters })
        #expect(result.values.indices.allSatisfy {
            k.rotations[$0].range.contains(result.values[$0]) && abs(result.values[$0]) <= S.maximumAngularStepRadians
        })
        #expect(try k.cmcDomainViolations(values: result.values).isEmpty)
        #expect(try model.review(values: result.values, previous: reference).trace.clear)

        let paths = try #require(trials.first { !$0.correctionPaths.isEmpty }).correctionPaths
        #expect(paths.count == 2)
        for path in paths {
            let source = try #require(trials.first { $0.trial == path.sourceTrial })
            let q = try #require(source.evaluatedValues)
            #expect(!source.rejectedMaterialIndices.isEmpty)
            #expect(path.totalStep == path.parameterIndices.map { q[$0] })
            let certificate = try #require(source.corrections.first { $0.parameterIndices == path.parameterIndices })
            #expect(certificate.sourceTrial < path.sourceTrial)
        }
        if let expectedIssue {
            let failures = trials.filter { $0.surfaceReview?.issues.isEmpty == false }
            let firstFailure = try #require(failures.first)
            #expect(failures.allSatisfy { !$0.accepted && $0.surfaceReview?.issues == [expectedIssue] })
            #expect(failures.contains { !$0.correctionPaths.isEmpty })
            #expect(trials.count == 16)
            if mode == .missingNativeVertices {
                // Missing source-face identity must reject every block, including the independent one.
                #expect(result.steps.isEmpty && result.values == initial)
                #expect(trials.allSatisfy { !$0.accepted })
                return
            }
            // The identified degenerate face freezes its block; only the independent path can survive.
            let kept = try #require(firstFailure.correctionPaths.first { $0.parameterIndices == [3, 4] })
            let rejectedValues = try #require(firstFailure.evaluatedValues)
            let accepted = try #require(trials.last)
            #expect(accepted.accepted && accepted.trial == 16)
            #expect(trials.dropLast().allSatisfy { !$0.accepted })
            #expect(accepted.evaluatedValues == result.values)
            #expect(Array(result.values.prefix(3)) == Array(initial.prefix(3)))
            #expect(result.values[3] != 0 && result.values[4] != 0)
            #expect(result.values[3] == rejectedValues[3] && result.values[4] == rejectedValues[4])
            #expect(accepted.fractions[0] == 0)
            #expect(accepted.correctionPaths == [kept])
            #expect(accepted.corrections.map(\.parameterIndices) == [[3, 4]])
            #expect(result.steps.count == 1)
            let step = try #require(result.steps.first)
            #expect(step.correctionPaths == [kept])
            #expect(step.constraintCorrections.map(\.parameterIndices) == [[3, 4]])
            return
        }

        let learned = try #require(trials.first { !$0.surfaceAddedRows.isEmpty })
        #expect(!learned.accepted)
        #expect(learned.surfaceReview?.pairs == [.init(pair: .init(first: 0, second: 1), kind: "crossing")])
        #expect(learned.surfaceAddedRows.allSatisfy {
            if case .pair(let pair, _) = $0 { return pair.first == 0 && pair.second == 1 }
            return false
        })
        let affected = mode == .merge ? [0, 1, 2] : [0, 1]
        #expect(learned.surfaceBlocksBefore == [[0, 1], [2], [3, 4]])
        #expect(learned.surfaceBlocksAfter == (mode == .merge ? [[0, 1, 2], [3, 4]] : [[0, 1], [2], [3, 4]]))
        #expect(learned.surfaceDirections.map(\.parameterIndices) == [affected])
        #expect(learned.surfaceRelinearizedMerits.count == learned.surfaceBlocksAfter.count)
        let kept = try #require(learned.correctionPaths.first { $0.parameterIndices == [3, 4] })
        let next = try #require(trials.first { $0.trial == learned.trial + 1 })
        #expect(next.correctionPaths.first { $0.parameterIndices == [3, 4] } == kept)
        for trial in trials where trial.trial > learned.trial {
            #expect(trial.correctionPaths.allSatisfy { Set($0.parameterIndices).isDisjoint(with: affected) })
            #expect(trial.corrections.allSatisfy { Set($0.parameterIndices).isDisjoint(with: affected) })
            #expect(trial.correctionProposals.allSatisfy { Set($0.parameterIndices).isDisjoint(with: affected) })
        }
        let learnedValues = try #require(learned.evaluatedValues)
        #expect(result.values[3] == learnedValues[3] && result.values[4] == learnedValues[4])
        #expect(result.steps.count == 1)
    }
}
