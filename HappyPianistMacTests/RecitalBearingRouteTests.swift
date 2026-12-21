import PianoPerformance
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalBearingRouteTests {
    private typealias Bearing = RecitalEventMotion.HandBearing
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
        let keys = stage.geometry.keys.map(A.Key.init)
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
        let alone = try Bearing(hand: leftHand, keys: keys, events: [left]).route(through: times, checkBudget: {})
        let both = try Bearing(hand: leftHand, keys: keys, events: [left, right, repeated]).route(through: times, checkBudget: {})
        let black = try Bearing(hand: rightHand, keys: keys, events: [left, right, repeated]).route(through: times, checkBudget: {})
        #expect(alone.map(\.bearing) == both.map(\.bearing))
        #expect(black[6].carry == 0 && black[7].carry == 0 && black[8].carry == 0)
        let support = try #require(black[8].bearingInterval)
        #expect(support.contains(black[8].bearing.x))
        #expect(abs(black[7].bearing.x - black[6].bearing.x) < 0.0002)
    }

    @Test func sameHandPressureSharesAnAvailableRegionWithoutReplacingItsHold() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let rig = try await G.Engine.capture(stage: stage)
        let hands = try rig.eventHands()
        let right = try #require(hands.last)
        let keys = stage.geometry.keys.map(A.Key.init)
        let times = [0.0, 0.10, 0.16, 0.195, 0.30, 0.36, 0.3775, 0.395, 0.455, 0.50, 0.62]
        let midpoint = 6
        let old = try G.Event(id: "bearing", attackEventIDs: ["bearing"], midi: 60, hand: .right,
            finger: 1, start: 0.16, strike: 0.195, release: 0.455, end: 0.50)
        func next(_ key: Int) throws -> G.Event {
            try .init(id: "pressure-\(key)", attackEventIDs: ["pressure-\(key)"], midi: key, hand: .right,
                finger: 3, start: 0.36, strike: 0.395, release: 0.50, end: 0.545)
        }
        func sample(_ events: [G.Event]) throws -> Bearing.Sample {
            try Bearing(hand: right, keys: keys, events: events).route(through: times, checkBudget: {})[midpoint]
        }
        let onlyHold = try sample([old])
        let current = try #require(onlyHold.bearingInterval)
        var near: (G.Event, Bearing.Interval)?
        for key in 61...69 {
            let incoming = try next(key)
            let incomingGuide = try sample([incoming])
            let target = try #require(incomingGuide.bearingInterval)
            let lower = max(current.lowerBound, target.lowerBound)
            let upper = min(current.upperBound, target.upperBound)
            if lower <= upper && (lower != current.lowerBound || upper != current.upperBound) {
                near = (incoming, lower...upper)
                break
            }
        }
        let (neighbor, shared) = try #require(near)
        let nearGuide = try sample([old, neighbor])
        #expect(nearGuide.bearingInterval == shared)
        #expect(nearGuide.bearing.z == onlyHold.bearing.z)
        #expect(nearGuide.effort == onlyHold.effort)

        let far = try next(81)
        let onlyFar = try sample([far])
        let separate = try #require(onlyFar.bearingInterval)
        #expect(separate.lowerBound > current.upperBound)
        let farGuide = try sample([old, far])
        #expect(farGuide.bearingInterval == current)
        #expect(farGuide.bearing.z == onlyHold.bearing.z)
    }

    private func checkSpeed(_ x: [Double], times: [Double], limit: Double) {
        for i in x.indices.dropFirst() {
            #expect(abs(x[i] - x[i - 1]) <= limit * (times[i] - times[i - 1]) + 1e-12)
        }
    }
}
