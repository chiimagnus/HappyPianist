import Foundation
import PianoPerformance
import ScorePreparation
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalBearingRouteTests {
    private typealias Bearing = RecitalHandBearing
    private typealias Knot = Bearing.LateralKnot

    @Test func reservesTheNextSupportBeforeTheMechanicalBoundary() throws {
        let attack = 0.100078125
        let knots: [Knot] = [
            .init(time: 0, nominal: 0, support: 0...0.08),
            .init(time: 0.06, nominal: 0, support: 0...0.08),
            .init(time: 0.10, nominal: 0, support: 0...0.08),
            .init(time: attack, nominal: 0.08, support: 0.07...0.11),
        ]
        let x = try Bearing.lateralRoute(knots, startingAt: 0, speed: 1.1, checkBudget: {})
        #expect(x[0] == 0)
        #expect(x[1] > 0.025)
        #expect((0...0.08).contains(x[2]))
        #expect((0.07...0.11).contains(x[3]))
        checkSpeed(x, times: knots.map(\.time), limit: 1.1)
    }

    @Test func incompatibleNextSupportDoesNotTakeTheCurrentOne() throws {
        let knots: [Knot] = [
            .init(time: 0, nominal: 0, support: 0...0.01),
            .init(time: 0.10, nominal: 0, support: 0...0.01),
            .init(time: 0.100078125, nominal: 0.15, support: 0.15...0.18),
            .init(time: 0.30, nominal: 0.16, support: 0.15...0.18),
        ]
        let x = try Bearing.lateralRoute(knots, startingAt: 0, speed: 1.1, checkBudget: {})
        #expect((0...0.01).contains(x[1]))
        #expect(x[2] < 0.011)
        #expect((0.15...0.18).contains(x[3]))
        checkSpeed(x, times: knots.map(\.time), limit: 1.1)
    }

    @Test func anExtraObservationDoesNotAdvancePreparationOnTheSameSupport() throws {
        let first = Knot(time: 0, nominal: 0, support: 0...0.10, nextSupport: 0.08...0.10)
        let before = Knot(time: 0.05, nominal: 0, support: 0...0.10,
                          nextSupport: 0.08...0.10, preparation: 0.25)
        let middle = Knot(time: 0.10, nominal: 0, support: 0...0.10,
                          nextSupport: 0.08...0.10, preparation: 0.50)
        let contact = Knot(time: 0.20, nominal: 0.08, support: 0.08...0.10)
        let sparse = [first, middle, contact]
        let dense = [first, before, middle, contact]
        let sparsePositions = try Bearing.lateralRoute(sparse, startingAt: 0, speed: 1.1, checkBudget: {})
        let densePositions = try Bearing.lateralRoute(dense, startingAt: 0, speed: 1.1, checkBudget: {})

        #expect(abs(sparsePositions[1] - 0.04) < 1e-12)
        #expect(abs(densePositions[2] - sparsePositions[1]) < 1e-12)
        #expect((0.08...0.10).contains(densePositions[3]))
        checkSpeed(densePositions, times: dense.map(\.time), limit: 1.1)
    }

    @Test func quietSpaceCanCarryTheHandWithoutMovingARepeatedSupport() throws {
        let knots: [Knot] = [
            .init(time: 0, nominal: 0.04, support: 0...0.06),
            .init(time: 0.045, nominal: 0.04, support: 0...0.06),
            .init(time: 0.045078125, nominal: 0.04, support: 0...0.06),
            .init(time: 0.090078125, nominal: 0.04, support: 0...0.06),
            .init(time: 0.14, nominal: 0.06, support: nil),
            .init(time: 0.19, nominal: 0.13, support: nil),
            .init(time: 0.24, nominal: 0.18, support: 0.17...0.21),
        ]
        let x = try Bearing.lateralRoute(knots, startingAt: 0.04, speed: 1.1, checkBudget: {})
        #expect(Array(x.prefix(4)) == [0.04, 0.04, 0.04, 0.04])
        #expect(x[4] > x[3] && x[5] > x[4])
        #expect((0.17...0.21).contains(x[6]))
        checkSpeed(x, times: knots.map(\.time), limit: 1.1)
    }

    @Test func aRealBlackKeyCanRepeatWhileTheOtherHandKeepsItsOwnBearing() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await G.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let keys = stage.geometry.keys.map(RecitalMotionKey.init)
        #expect(keys[70 - 21].black)
        let right = try G.Event(id: "black", attackEventIDs: ["black"], midi: 70, hand: .right,
            finger: 4, start: 0.15, strike: 0.185, release: 0.30, end: 0.345)
        let repeated = try G.Event(id: "black-again", attackEventIDs: ["black-again"], midi: 70, hand: .right,
            finger: 4, start: 0.345078125, strike: 0.380078125, release: 0.50, end: 0.545)
        let left = try G.Event(id: "other-hand", attackEventIDs: ["other-hand"], midi: 48, hand: .left,
            finger: 2, start: 0.15, strike: 0.185, release: 0.50, end: 0.545)
        let times = [0, 0.10, 0.15, 0.185, 0.25, 0.30, 0.345, 0.345078125, 0.380078125, 0.50, 0.545]
        let leftCandidate = hands.first { $0.left }
        let rightCandidate = hands.first { !$0.left }
        let leftHand = try #require(leftCandidate)
        let rightHand = try #require(rightCandidate)
        let alone = try A.supportGuide(for: leftHand, keys: keys, events: [left]).route(through: times, checkBudget: {})
        let both = try A.supportGuide(for: leftHand, keys: keys, events: [left, right, repeated]).route(through: times, checkBudget: {})
        let black = try A.supportGuide(for: rightHand, keys: keys, events: [left, right, repeated]).route(through: times, checkBudget: {})
        #expect(alone.map(\.bearing) == both.map(\.bearing))
        #expect(black[6].carry == 0 && black[7].carry == 0 && black[8].carry == 0)
        let support = try #require(black[8].bearingInterval)
        #expect(support.contains(black[8].bearing.x))
        #expect(abs(black[7].bearing.x - black[6].bearing.x) < 0.0002)

        let releaseTimes = [right.start, right.strike, right.release, right.release.nextUp, right.end]
        let single = try A.supportGuide(for: rightHand, keys: keys, events: [right])
            .route(through: releaseTimes, checkBudget: {})
        #expect(!single[2].contestedBearing)
        #expect(single[2].bearingInterval == single[1].bearingInterval)
        #expect(single[2].bearingInterval != nil)
        #expect(single[3].bearingInterval == nil)
    }

    @Test func sameHandPressureSharesAnAvailableRegionWithoutReplacingItsHold() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let rig = try await G.Engine.capture(stage: stage)
        let hands = try rig.eventHands()
        let right = try #require(hands.last)
        let keys = stage.geometry.keys.map(RecitalMotionKey.init)
        let times = [0.0, 0.10, 0.16, 0.195, 0.30, 0.36, 0.3775, 0.395, 0.455, 0.50, 0.62]
        let midpoint = 6
        let old = try G.Event(id: "bearing", attackEventIDs: ["bearing"], midi: 60, hand: .right,
            finger: 1, start: 0.16, strike: 0.195, release: 0.455, end: 0.50)
        func next(_ key: Int) throws -> G.Event {
            try .init(id: "pressure-\(key)", attackEventIDs: ["pressure-\(key)"], midi: key, hand: .right,
                finger: 3, start: 0.36, strike: 0.395, release: 0.50, end: 0.545)
        }
        func sample(_ events: [G.Event]) throws -> Bearing.Sample {
            try A.supportGuide(for: right, keys: keys, events: events).route(through: times, checkBudget: {})[midpoint]
        }
        let onlyHold = try sample([old])
        let current = try #require(onlyHold.bearingInterval)
        var near: (G.Event, Bearing.Interval)?
        var shortGap: G.Event?
        for key in 61...78 {
            let incoming = try next(key)
            let incomingGuide = try sample([incoming])
            let target = try #require(incomingGuide.bearingInterval)
            let lower = max(current.lowerBound, target.lowerBound)
            let upper = min(current.upperBound, target.upperBound)
            if near == nil && lower <= upper && (lower != current.lowerBound || upper != current.upperBound) {
                near = (incoming, lower...upper)
            }
            let gap = target.lowerBound - current.upperBound
            if shortGap == nil && gap > 0.042 && gap < 0.065 { shortGap = incoming }
            if near != nil && shortGap != nil { break }
        }
        let (neighbor, shared) = try #require(near)
        let nearGuide = try sample([old, neighbor])
        #expect(nearGuide.bearingInterval == shared)
        #expect(!nearGuide.contestedBearing)
        #expect(nearGuide.bearing.z == onlyHold.bearing.z)
        #expect(nearGuide.effort == onlyHold.effort)

        let close = try #require(shortGap)
        let closeGuide = try sample([old, close])
        #expect(closeGuide.bearingInterval == current)
        #expect(!closeGuide.contestedBearing)

        let ending = try G.Event(id: old.id, attackEventIDs: old.attackEventIDs, midi: old.midi,
            hand: old.hand, finger: old.finger, start: old.start, strike: old.strike,
            release: close.strike, end: close.strike + 0.045)
        let handoff = try A.supportGuide(for: right, keys: keys, events: [ending, close])
            .route(through: [old.start, old.strike, close.start, close.strike, close.strike.nextUp], checkBudget: {})
        #expect(!handoff[3].contestedBearing)
        #expect(handoff[3].bearingInterval == current)
        let receiving = try sample([close])
        #expect(handoff[4].bearingInterval == receiving.bearingInterval)

        let far = try next(81)
        let onlyFar = try sample([far])
        let separate = try #require(onlyFar.bearingInterval)
        #expect(separate.lowerBound > current.upperBound)
        let farGuide = try sample([old, far])
        #expect(farGuide.bearingInterval == current)
        #expect(farGuide.contestedBearing)
        #expect(farGuide.bearing.z == onlyHold.bearing.z)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["TEST_RUNNER_HAPPYPIANIST_BEARING_K2_SCORE"] != nil))
    func aRemoteAttackCannotPullTheOldFingerOffBeforeRelease() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let environment = ProcessInfo.processInfo.environment
        let score = URL(filePath: try #require(environment["TEST_RUNNER_HAPPYPIANIST_BEARING_K2_SCORE"]))
        let performance = URL(filePath: try #require(environment["TEST_RUNNER_HAPPYPIANIST_BEARING_K2_PERFORMANCE"]))
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "K.2 Trinity")
        let selected = try #require(entries.first { $0.source?.performanceFile == performance })
        let program = try await loader.load(selected)
        let stage = try #require(program.stage)
        let request = try G.Request(program: program)
        let incoming = try #require(request.events.first { note in
            note.hand == .left && note.midi == 57 && request.events.contains { old in
                old.hand == .left && old.midi == 41 && old.release == note.strike
            }
        })
        let departing = try #require(request.events.first {
            $0.hand == .left && $0.midi == 41 && $0.release == incoming.strike
        })
        let engine = try await G.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let intent = try A.gestureScore(hands, request: request, geometry: stage.geometry,
            keyboard: engine.keyboard, duration: request.duration, checkBudget: {})
        let window = (departing.start - 0.18)...(incoming.strike + 0.30)
        let indices = intent.clock.indices.filter { window.contains(intent.clock[$0]) }
        let goals = intent.goals.map { hand in indices.map { hand[$0] } }
        let clock = indices.map { intent.clock[$0] }
        let authored = try A.author(hands, goals, clock, repeating: intent.repeating, evidence: { _, _ in nil },
            checkBudget: {})
        let before = try #require(clock.lastIndex { $0 < departing.release })
        let release = try #require(clock.firstIndex(of: departing.release))
        let after = try #require(clock.lastIndex { $0 < window.upperBound })

        func gap(at index: Int, event: G.Event) throws -> Double {
            let target = try #require(goals[0][index].targets[event.finger - 1])
            try #require(target.event.id == event.id)
            let pose = A.preparationState(hands[0], authored[index], side: 0)
            let contact = pose.forward(hands[0], event.finger - 1)
                .samples(hands[0].digits[event.finger - 1], target.normal).hit
            let error = try target.bearingError(at: contact)
            return hypot(error.edge, error.rise)
        }
        let beforeRelease = try gap(at: before, event: departing)
        let atRelease = try gap(at: release, event: departing)
        let afterTravel = try gap(at: after, event: incoming)
        #expect(beforeRelease < 0.006)
        #expect(atRelease < 0.006)
        #expect(afterTravel < 0.012)
    }

    private func checkSpeed(_ x: [Double], times: [Double], limit: Double) {
        for i in x.indices.dropFirst() {
            #expect(abs(x[i] - x[i - 1]) <= limit * (times[i] - times[i - 1]) + 1e-12)
        }
    }
}
