import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalArrivalTurnTests {
    private typealias A = RecitalEventMotion

    @Test func aComingAttackCanTurnAnAlreadyMovingNativeArmWithoutStoppingAtASeam() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hand = try #require(engine.eventHands().first)
        var start = A.State()
        start.limit(hand)
        let candidates = (0..<4).compactMap { axis -> (Int, A.State, Double)? in
            let room = hand.upper[axis] - start.x[axis]
            guard room > 0.24, start.x[axis] - hand.lower[axis] > 0.06 else { return nil }
            var arriving = start
            arriving.x[axis] += 0.22
            arriving.refreshArm(hand)
            let distance = simd_length(SIMD2(arriving.p.x - start.p.x, arriving.p.z - start.p.z))
            return (axis, arriving, distance)
        }
        let (axis, arriving, _) = try #require(candidates.max { $0.2 < $1.2 })
        var enteringRate = A.Vars.zero
        enteringRate[axis] = -0.38
        let window = [0.0, 0.017, 0.039, 0.039078125, 0.056, 0.08, 0.105, 0.135,
                      0.158, 0.178, 0.207, 0.24, 0.24375]
        let seam = 7, end = 11
        let width = stage.geometry.keys[39].width
        let request = try #require(A.turnTowardAttack(hand, from: start, incoming: enteringRate,
            ordinary: start, target: arriving, seconds: window[end], elapsed: window[seam],
            keyWidth: Double(width)))
        #expect(request.incoming == enteringRate)
        #expect(request.outgoing[axis] > 0.04)
        #expect(request.last[axis] > start.x[axis])
        let fitted = try #require(try A.fitPalmCurve(hand, request, start, clock: window, start: 0, end: seam,
            following: window[end] - window[seam], checkBudget: {}))
        #expect(fitted.outgoing == request.outgoing)
        #expect(fitted.poses.first?.x == start.x)
        #expect(fitted.poses.last?.x == request.last)
        let turn = try #require(fitted.poses.last)
        let follow = A.PalmSegment(first: turn.x, last: arriving.x, incoming: fitted.outgoing,
                                   outgoing: .zero, seconds: window[end] - window[seam])
        let continued = try #require(try A.fitPalmCurve(hand, follow, turn, clock: window, start: seam, end: end,
            following: window[end + 1] - window[end], checkBudget: {}))
        #expect(continued.poses.last?.x == arriving.x)
        let towardsTarget = simd_normalize(SIMD2(arriving.p.x - start.p.x, arriving.p.z - start.p.z))
        let actualProgress = SIMD2(turn.p.x - start.p.x, turn.p.z - start.p.z)
        #expect(simd_dot(actualProgress, towardsTarget) > 0.018)
        let stop = A.PalmSegment(first: start.x, last: start.x + enteringRate * (window[seam] / 2),
                                 incoming: enteringRate, outgoing: .zero, seconds: window[seam])
        let old = try #require(try A.fitPalmCurve(hand, stop, start, clock: window, start: 0, end: seam,
            following: window[end] - window[seam], checkBudget: {}))
        let stopped = try #require(old.poses.last)
        let stoppedProgress = SIMD2(stopped.p.x - start.p.x, stopped.p.z - start.p.z)
        #expect(simd_dot(stoppedProgress, towardsTarget) < 0)
        #expect(old.outgoing == .zero)
        for i in 1..<fitted.poses.count {
            #expect(A.canConnect(hand, fitted.poses[i-1], fitted.poses[i], window[i] - window[i-1]))
        }
    }

    @Test func theSameNativePalmDoesNotReplanANearKeyOrAlreadyCorrectTravel() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hand = try #require(engine.eventHands().last)
        var start = A.State()
        start.limit(hand)
        let choices = (0..<4).compactMap { j -> (Int,A.State,Double)? in
            guard hand.upper[j] - start.x[j] > 0.25 else { return nil }
            var next = start
            next.x[j] += 0.24
            next.refreshArm(hand)
            return (j,next,simd_distance(start.p,next.p))
        }
        let (axis, travel, _) = try #require(choices.max { $0.2 < $1.2 })
        var velocity = A.Vars.zero
        velocity[axis] = 0.45
        let width = Double(stage.geometry.keys[49].width)
        #expect(A.turnTowardAttack(hand, from: start, incoming: velocity, ordinary: travel,
                                 target: travel, seconds: 0.24, elapsed: 0.08, keyWidth: width) == nil)
        var adjacent = start
        adjacent.x[axis] += 0.012
        adjacent.refreshArm(hand)
        let xz = SIMD2(adjacent.p.x - start.p.x, adjacent.p.z - start.p.z)
        #expect(simd_length(xz) > 0 && simd_length(xz) < width)
        #expect(A.turnTowardAttack(hand, from: start, incoming: -velocity, ordinary: start,
                                 target: adjacent, seconds: 0.24, elapsed: 0.08, keyWidth: width) == nil)
    }
}
