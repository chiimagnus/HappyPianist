import Testing
import simd
@testable import PianoPerformance

// Frozen independent SOC interaction controls. Numerical/physical gates remain unchanged.
// The fixed-auxiliary case deliberately checks nonlinear rejection after a valid QP,
// not QP infeasibility. The original mistaken expectation remains in the audit evidence.
private enum SOCGuardFixture {
    typealias K = PianoHandKinematics
    typealias S = PianoHandContactSolver
    typealias G = PianoContactGeometry
    struct Fixture:Sendable {
        let k:K;let initial:[Double];let geometry:S.ClearanceGeometry
        let targets:[S.PointTarget];let allMaterials:[K.MaterialPoint];let surface:G.ClosedSurface
    }
    static func fixture(canary:Double=0,cmcSign:Double=0,fixedAuxiliary:Bool=false,tight:Bool=true,
                        angularSign:Double=0) throws -> Fixture {
        let angular=angularSign != 0
        let radius=angular ? 0.001 : 0.02
        let mainInitial=angular ? angularSign*0.1 : 0
        let auxRotation=cmcSign == 0 ? 0 : cmcSign*(0.8.nextDown.nextDown)
        let restAux=simd_quatd(angle:auxRotation,axis:[0,0,1])
        let identity=simd_quatd(angle:0,axis:[0,0,1])
        let k=try K(joints:[
            .init(parent:nil,translation:.zero,rotation:identity,scale:SIMD3(repeating:1)),
            .init(parent:0,translation:.zero,rotation:simd_quatd(angle:-mainInitial,axis:[0,0,1]),scale:SIMD3(repeating:1)),
            .init(parent:0,translation:.zero,rotation:restAux,scale:SIMD3(repeating:1)),
            .init(parent:0,translation:[0,0,0.2],rotation:identity,scale:SIMD3(repeating:1))],
          rotations:[
            .init(joint:1,axis:[0,0,1],range:-0.9...0.9),
            .init(joint:2,axis:[0,0,1],range:fixedAuxiliary ? 0...0 : -0.5...0.5),
            .init(joint:3,axis:[0,0,1],range:-0.5...0.5)],
          cmcDrivers:cmcSign == 0 ? [] : [.init(joint:2,restLocalRotation:identity,side:.right)])
        let target=K.MaterialPoint(influences:[.init(joint:1,localPosition:[0,radius,0,1],weight:1)])
        let auxWorld=SIMD3<Double>((cmcSign<0 ? -1:1)*2*radius,0,0)
        let aux=restAux.inverse.act(auxWorld)
        let clearance=K.MaterialPoint(influences:[
            .init(joint:1,localPosition:[0,2*radius,0,1],weight:0.5),
            .init(joint:2,localPosition:SIMD4(aux,1),weight:0.5)])
        let independent=K.MaterialPoint(influences:[.init(joint:3,localPosition:[0,0.02,0,1],weight:1)])
        var points=[clearance,target,independent]
        if canary>0 {points.append(.init(influences:[.init(joint:2,localPosition:[canary,0,0,1],weight:1)]))}
        if cmcSign != 0 {
            let offsets=(0..<3).flatMap{x in (0..<3).flatMap{y in (0..<3).map{z in SIMD4<Double>(0.001*Double(z-1)*0.8,0,0,0)}}}
            points.append(.init(influences:[.init(joint:0,localPosition:[0.05,0,0,1],weight:1)],
                cmcCorrection:.init(driver:0,influenceOffsets:[offsets])))
        }
        let top=tight ? (radius-S.minimumSearchClearanceMeters).nextDown : radius-S.minimumSearchClearanceMeters-1e-9
        let p:[SIMD3<Double>]=[[-0.1,-0.1,-0.1],[0.1,-0.1,-0.1],[0.1,-0.1,0.1],[-0.1,-0.1,0.1],
            [-0.1,top,-0.1],[0.1,top,-0.1],[0.1,top,0.1],[-0.1,top,0.1]]
        let ids=[[0,1,2],[0,2,3],[4,7,6],[4,6,5],[0,4,5],[0,5,1],[3,2,6],[3,6,7],[0,3,7],[0,7,4],[1,5,6],[1,6,2]]
        let surface=try G.ClosedSurface(triangles:ids.map{.init(p[$0[0]],p[$0[1]],p[$0[2]])})
        let sign=angular ? angularSign : 1
        let goal=SIMD3<Double>(-sign*0.001,angular ? radius : 0.019975,0)
        return Fixture(k:k,initial:[mainInitial,0,0],
            geometry:.init(points:points,groups:[.init(pointIndices:[0],surfaceIndex:0)],surfaces:[surface]),
            targets:[.init(point:target,target:goal),.init(point:independent,target:[-0.001,0.019975,0.2])],
            allMaterials:points,surface:surface)
    }
}

private enum SOCGuardMode: CaseIterable, Sendable {
    case curvature, materialRejection, positiveCMC, negativeCMC
    case nonlinearRejection, positiveAngularBoundary, negativeAngularBoundary
}

@Test(arguments: SOCGuardMode.allCases)
private func contactSOCUsesOriginalGatesAndPreservesIndependentBlocks(_ mode: SOCGuardMode) throws {
    typealias S = PianoHandContactSolver
    let angular: Double = mode == .positiveAngularBoundary ? 1 : mode == .negativeAngularBoundary ? -1 : 0
    let cmc: Double = mode == .positiveCMC ? 1 : mode == .negativeCMC ? -1 : 0
    let f = try SOCGuardFixture.fixture(canary: mode == .materialRejection ? 10 : 0,
        cmcSign: cmc, fixedAuxiliary: mode == .nonlinearRejection,
        tight: mode != .curvature && angular == 0, angularSign: angular)
    let before = try f.k.positions(values: f.initial, points: f.allMaterials)
    #expect(try f.surface.signedDistance(to: before[0]).signedDistanceMeters >= S.minimumSearchClearanceMeters)
    let result = try S.solve(kinematics: f.k, initial: f.initial, contacts: [], clearanceGeometry: f.geometry,
        pointTargets: f.targets, maximumIterations: 1)
    let step = try #require(result.steps.first)
    #expect(result.steps.count == 1)
    #expect(step.sharedBacktrackingTrials <= 16)
    #expect(result.constraintTrials.count == step.sharedBacktrackingTrials)
    let after = try f.k.positions(values: result.values, points: f.allMaterials)
    #expect(zip(before, after).allSatisfy { simd_distance($0, $1) <= S.maximumMaterialStepMeters })
    #expect(result.values.indices.allSatisfy {
        f.k.rotations[$0].range.contains(result.values[$0]) &&
            abs(result.values[$0] - f.initial[$0]) <= S.maximumAngularStepRadians
    })
    #expect(try f.surface.signedDistance(to: after[0]).signedDistanceMeters >= S.minimumSearchClearanceMeters)
    if mode == .curvature || angular != 0 {
        #expect(!step.constraintCorrections.isEmpty)
        return
    }
    let isolated = try S.solve(kinematics: f.k, initial: f.initial, contacts: [], clearanceGeometry: f.geometry,
        pointTargets: [f.targets[1]], maximumIterations: 1)
    #expect(result.values[2] == isolated.values[2])
    #expect(result.values[2] != f.initial[2])
    if mode != .materialRejection {
        #expect(step.sharedBacktrackingTrials == 16)
        #expect(result.values[0] == f.initial[0] && result.values[1] == f.initial[1])
    }
    if mode == .materialRejection {
        // A rejected material step can have a safe smaller corrected total direction.
        #expect(step.sharedBacktrackingTrials < 16)
        #expect(result.values[0] != f.initial[0] && result.values[1] != f.initial[1])
        #expect(!step.constraintCorrections.isEmpty)
        #expect(result.constraintTrials.contains { !$0.corrections.isEmpty && !$0.rejectedMaterialIndices.isEmpty })
    } else if cmc != 0 {
        #expect(result.constraintTrials.contains { !$0.corrections.isEmpty && $0.rejectedCMCDrivers == [0] })
    } else {
        let corrected = try #require(result.constraintTrials.first { !$0.corrections.isEmpty })
        let values = try #require(corrected.evaluatedValues)
        let points = try f.k.positions(values: values, points: f.allMaterials)
        #expect(!corrected.accepted)
        #expect(corrected.correctionFailures.allSatisfy { $0 == nil })
        #expect(corrected.rejectedMaterialIndices.isEmpty && corrected.rejectedCMCDrivers.isEmpty)
        #expect(values[1] == 0)
        let goal = SIMD3<Double>(-0.001, 0.019975, 0)
        #expect(simd_distance(points[1], goal) > simd_distance(before[1], goal))
        #expect(try f.surface.signedDistance(to: points[0]).signedDistanceMeters < S.minimumSearchClearanceMeters)
        let comparison = try #require(corrected.blockAcceptance.first { $0.parameterIndices.contains(0) })
        #expect(comparison.createsSafetyViolation && !comparison.retained)
        #expect(comparison.newSafetyViolations.count == 1)
        let witness = try #require(comparison.newSafetyViolations.first)
        #expect(witness.id == .clearance(assembledPointIndex: f.targets.count,
            materialPointIndex: 0, surfaceIndex: 0))
        let beforeResidual = S.minimumSearchClearanceMeters
            - (try f.surface.signedDistance(to: before[0]).signedDistanceMeters)
        let trialResidual = S.minimumSearchClearanceMeters
            - (try f.surface.signedDistance(to: points[0]).signedDistanceMeters)
        #expect(witness.previousNormalizedResidual == beforeResidual / S.clearanceDeficitScaleMeters)
        #expect(witness.comparisonPreviousNormalizedResidual == witness.previousNormalizedResidual)
        #expect(witness.trialNormalizedResidual == trialResidual / S.clearanceDeficitScaleMeters)
        let previousMeters = try #require(witness.previousResidualMeters)
        #expect(abs(previousMeters - beforeResidual) <= max(2 * beforeResidual.ulp, Double.leastNonzeroMagnitude))
        #expect(abs(witness.trialResidualMeters - trialResidual) <= max(2 * trialResidual.ulp, Double.leastNonzeroMagnitude))
    }
}

@Test
private func contactSafetyTraceDistinguishesMissingOriginalRowFromMeasuredZero() {
    typealias S = PianoHandContactSolver
    let id = S.SafetyRowID.clearance(assembledPointIndex: 3, materialPointIndex: 0, surfaceIndex: 1)
    let absent = S.SafetyViolationTrace(id: id, previousNormalizedResidual: nil, trialNormalizedResidual: 0.5)
    let zero = S.SafetyViolationTrace(id: id, previousNormalizedResidual: 0, trialNormalizedResidual: 0.5)
    #expect(absent.previousNormalizedResidual == nil && absent.previousResidualMeters == nil)
    #expect(zero.previousNormalizedResidual == 0 && zero.previousResidualMeters == 0)
    #expect(absent.comparisonPreviousNormalizedResidual == 0 && zero.comparisonPreviousNormalizedResidual == 0)
    #expect(absent.trialNormalizedResidual == 0.5 && absent.trialResidualMeters == 0.000025)
}

@Test
private func contactSOCCancelledCallNeverReturnsACandidate() async throws {
    let f = try SOCGuardFixture.fixture()
    let ready = AsyncStream<Void>.makeStream()
    let gate = AsyncStream<Void>.makeStream()
    let task = Task {
        ready.continuation.yield()
        ready.continuation.finish()
        for await _ in gate.stream { break }
        return try PianoHandContactSolver.solve(kinematics: f.k, initial: f.initial, contacts: [],
            clearanceGeometry: f.geometry, pointTargets: f.targets, maximumIterations: 1)
    }
    for await _ in ready.stream { break }
    task.cancel()
    gate.continuation.yield()
    gate.continuation.finish()
    do {
        _ = try await task.value
        Issue.record("Pre-cancelled SOC-capable invocation returned a candidate")
    } catch is CancellationError {
        // This covers pre-cancellation, not forced interruption inside a synchronous C call.
    }
}
