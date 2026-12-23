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

    @Test func anIsolatedPressureCanKeepItsEndpointsAndUseTheActualKeyTravel() async throws {
        typealias Motion = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await Motion.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let hand = hands[1]
        let event = try Motion.Event(id: "strike", attackEventIDs: ["strike"], midi: 67, hand: .right,
            finger: 3, start: 0.10, strike: 0.135, release: 0.25, end: 0.295)
        let other = try Motion.Event(id: "previous", attackEventIDs: ["previous"], midi: 65, hand: .right,
            finger: 2, start: 0.035, strike: 0.07, release: 0.20, end: 0.245)
        let key = RecitalMotionKey(stage.geometry.keys[event.midi - 21])
        let cap = try A.ContactCap(engine.keyboard.keys[event.midi - 21])
        let times = [event.start, 0.10875, 0.1175, 0.12625, event.strike]
        let keyMotion = try RecitalKeyMotion(notes: [.init(id: event.id, attackEventIDs: event.attackEventIDs,
            midi: event.midi, time: event.strike, release: event.release, velocity: 64, hand: .right,
            finger: event.finger, attackStart: event.start, releaseEnd: event.end)])
        func section(alsoHolding: Bool = false, complete: Bool = true) -> A.HandGesture.Section {
            let goals = times.map { t in
                let depth = keyMotion.keyDepths(at: t)[event.midi - 21]
                let turn = A.Q(angle: Double(cap.angle * depth), axis: A.keyAxis)
                var targets = [A.Target?](repeating: nil, count: 5)
                targets[2] = .init(event: event, key: key, cap: cap, turn: turn, weight: 1,
                    center: key.restingContact(finger: event.finger), normal: turn.act(-A.down),
                    phase: 0, duty: event.handDuty(at: t), followsRearm: false, keyDepth: depth)
                if alsoHolding {
                    targets[1] = .init(event: other, key: key, cap: cap, turn: turn, weight: 1,
                        center: key.restingContact(finger: other.finger), normal: turn.act(-A.down),
                        phase: 0, duty: .hold, followsRearm: false)
                }
                return A.Goal(t: t, blackFront: key.front, whiteTop: key.top, blackTop: key.top,
                    targets: targets, anchor: t == event.strike, seed: .init(), nominal: hand.wrist,
                    carry: 0, transport: false, bearingInterval: nil)
            }
            return A.HandGesture(hand: hand, plan: goals, clock: times, repeating: [])
                .section(from: 0, through: complete ? 4 : 3, following: 4)
        }
        var start = A.State()
        start.limit(hand)
        var finish = start
        let knuckle = 15
        let direction: Double = hand.upper[knuckle] - start.x[knuckle] >= start.x[knuckle] - hand.lower[knuckle] ? 1 : -1
        finish.x[knuckle] += 0.018 * direction
        let steady = A.Vars.zero
        let segment = A.HandSegment(poses: times.indices.map { i in
            var pose = start
            pose.x = start.x + (finish.x - start.x) * (Double(i) / 4)
            return pose
        }, outgoing: steady)
        let mechanical = try #require(try section().rephasingPressure(segment, incoming: steady, checkBudget: {}))
        #expect(mechanical.poses.first?.x == segment.poses.first?.x)
        #expect(mechanical.poses.last?.x == segment.poses.last?.x)
        #expect(mechanical.outgoing == steady)
        #expect(mechanical.poses[1].x[knuckle] != segment.poses[1].x[knuckle])
        let progress = (mechanical.poses[1].x[knuckle] - start.x[knuckle]) /
            (finish.x[knuckle] - start.x[knuckle])
        #expect(abs(progress - Double(keyMotion.keyDepths(at: times[1])[event.midi - 21])) < 0.000001)
        #expect(progress < 0.25)
        let compensated = try #require(try section().rephasingPressure(segment, incoming: steady,
            compensatingChord: true, checkBudget: {}))
        let adjusted = (compensated.poses[1].x[knuckle] - start.x[knuckle]) /
            (finish.x[knuckle] - start.x[knuckle])
        #expect(adjusted > 0 && adjusted < progress)
        #expect(compensated.poses.first?.x == mechanical.poses.first?.x)
        #expect(compensated.poses.last?.x == mechanical.poses.last?.x)
        #expect(try section(alsoHolding: true).rephasingPressure(segment, incoming: steady, checkBudget: {}) == nil)
        #expect(try section(complete: false).rephasingPressure(segment, incoming: steady, checkBudget: {}) == nil)
        var alreadyMoving = steady
        alreadyMoving[0] = 0.2
        #expect(try section().rephasingPressure(segment, incoming: alreadyMoving, checkBudget: {}) == nil)
    }

    @Test func routeObservationsIdentifyOnlyTheCheckedEdgesAndBacktrackedPairs() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let clock = [0.0, 0.02, 0.04, 0.06, 0.08]
        let seam = clock[2]
        let key = stage.geometry.keys[40]
        let goals = hands.map { hand in
            clock.map { time in
                A.Goal(t: time, blackFront: Double(key.front), whiteTop: Double(key.top), blackTop: Double(key.top),
                       targets: Array(repeating: nil, count: 5), anchor: time == seam, seed: .init(),
                       nominal: hand.wrist + .init(!hand.left && time > 0 ? 0.10 : 0, 0, 0),
                       carry: 0, transport: false, bearingInterval: nil)
            }
        }
        func rejection(_ before: A.Sample, _ after: A.Sample) -> A.EdgeRejection? {
            before.time == 0 && before.values[27..<34] != after.values[27..<34] ? .encodedMidpoint : nil
        }
        let baseline = try A.author(hands, goals, clock, evidence: rejection, checkBudget: {})
        var proposed = [Int: A.RouteProposal]()
        var checked = [Int: [Double]]()
        var admitted = Set<Int>()
        var retained = Set<Int>()
        var selected = [Int]()
        var active: Int?
        var rejections = 0
        let traced = try A.author(hands, goals, clock, evidence: { before, after in
            let id = try #require(active)
            checked[id, default: []].append(after.time)
            return rejection(before, after)
        }, observeRoute: { observation in
            switch observation {
            case .proposed(let proposal):
                #expect(proposed[proposal.id] == nil)
                proposed[proposal.id] = proposal
            case .attempted(let id):
                #expect(proposed[id] != nil && active == nil)
                active = id
            case .rejected(let id, let edge, let cause):
                let proposal = try #require(proposed[id])
                #expect(id == active && edge == 1 && cause == .encodedMidpoint)
                #expect(checked[id] == [proposal.poses[edge].time])
                active = nil
                rejections += 1
            case .admitted(let id):
                let proposal = try #require(proposed[id])
                #expect(id == active && checked[id] == proposal.poses.dropFirst().map(\.time))
                admitted.insert(id)
                active = nil
            case .retained(let frontier, let reserve):
                let next = frontier + (reserve.map { [$0] } ?? [])
                #expect(next.allSatisfy(admitted.contains))
                retained.formUnion(next)
            case .selected(let ids):
                selected = ids
            }
        }, checkBudget: {})
        #expect(rejections > 0)
        #expect(selected.count == 2)
        #expect(selected.allSatisfy(retained.contains))
        let pairs = try selected.map { try #require(proposed[$0]) }
        #expect(pairs.map(\.section) == [0, 1])
        #expect(pairs.map(\.parentID) == [nil, selected.first])
        let selectedPoses = [try #require(pairs.first?.poses.first)] + pairs.flatMap { $0.poses.dropFirst() }
        #expect(selectedPoses.map(\.time) == traced.map(\.time))
        #expect(selectedPoses.map(\.values) == traced.map(\.values))
        #expect(baseline.map(\.values) == traced.map(\.values))
    }

    @Test func aDeferredSupportPairIsNotReportedAsRejectedWhenUntried() async throws {
        typealias Motion = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await Motion.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let held = try Motion.Event(id: "held", attackEventIDs: ["held"], midi: 48, hand: .left,
                                    finger: 2, start: 0, strike: 0.03, release: 0.09, end: 0.12)
        let clock = [0.05, 0.07, held.release]
        let key = RecitalMotionKey(stage.geometry.keys[held.midi - 21])
        let cap = try A.ContactCap(engine.keyboard.keys[held.midi - 21])
        let turn = A.Q(angle: Double(cap.angle), axis: A.keyAxis)
        let goals = hands.map { hand in
            clock.map { time in
                var targets = [A.Target?](repeating: nil, count: 5)
                if hand.left {
                    targets[held.finger - 1] = .init(event: held, key: key, cap: cap, turn: turn, weight: 1,
                        center: key.restingContact(finger: held.finger), normal: turn.act(-A.down),
                        phase: 0, duty: held.handDuty(at: time), followsRearm: false)
                }
                return A.Goal(t: time, blackFront: key.front, whiteTop: key.top, blackTop: key.top,
                    targets: targets, anchor: false, seed: .init(), nominal: hand.wrist, carry: 0,
                    transport: false, bearingInterval: nil)
            }
        }
        for rejectOrdinary in [false, true] {
            var deferred = Set<Int>()
            var attempted = Set<Int>()
            var rejected = Set<Int>()
            var selected = [Int]()
            var active: Int?
            let path = try A.author(hands, goals, clock, evidence: { _, _ in
                let id = try #require(active)
                return rejectOrdinary && !deferred.contains(id) ? .incomingPose : nil
            }, observeRoute: { observation in
                switch observation {
                case .proposed(let candidate) where candidate.kind == .supportOnly: deferred.insert(candidate.id)
                case .attempted(let id):
                    active = id
                    attempted.insert(id)
                case .rejected(let id, _, _): rejected.insert(id)
                case .selected(let ids): selected = ids
                default: break
                }
            }, checkBudget: {})
            #expect(path.map(\.time) == clock)
            #expect(!deferred.isEmpty && selected.count == 1)
            #expect(deferred.isDisjoint(with: rejected))
            #expect(deferred.isDisjoint(with: attempted) == !rejectOrdinary)
            #expect(deferred.isDisjoint(with: selected) == !rejectOrdinary)
        }
    }
}
