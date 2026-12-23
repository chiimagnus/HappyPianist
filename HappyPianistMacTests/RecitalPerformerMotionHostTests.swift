import AppKit
import Foundation
import PianoPerformance
import RealityKit
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPerformerMotionHostTests {

    @Test func fingerIntentMovesOnlyTheSupportForARemoteKey() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await G.Engine.capture(stage: stage)
        let hand = try #require(engine.eventHands().last)
        var wrist = A.State()
        wrist.limit(hand)
        let finger = 2
        let idlePad = wrist.forward(hand, finger).samples(hand.digits[finger], -A.down).hit
        let keys = stage.geometry.keys.map(RecitalMotionKey.init)
        let closest = try #require(keys.indices.min {
            abs(keys[$0].x - idlePad.x) < abs(keys[$1].x - idlePad.x)
        })
        let remote = closest < 62 ? closest + 12 : closest - 12
        let event = try G.Event(id: "key-intent", attackEventIDs: ["key-intent"], midi: remote + 21,
            hand: .right, finger: finger + 1, start: 0.1, strike: 0.135, release: 0.22, end: 0.265)
        let key = keys[remote]
        let cap = try A.ContactCap(engine.keyboard.keys[remote])
        let turn = A.Q(angle: Double(cap.angle), axis: A.keyAxis)
        let rest = key.restingContact(finger: event.finger)
        let goal = A.Goal(t: 0.135, blackFront: key.front, whiteTop: key.top, blackTop: key.top,
            targets: Array(repeating: nil, count: 5), anchor: true, seed: wrist, nominal: wrist.p,
            carry: 0, transport: false, bearingInterval: nil)
        var update = A.PalmUpdate()
        let idle = try A.coordinatedSupport(hand, goal, wrist, &update)
        #expect(idle.x == wrist.x)
        var active = goal
        active.targets[finger] = .init(event: event, key: key, cap: cap, turn: turn, weight: 1,
            center: cap.origin + turn.act(rest - cap.origin), normal: turn.act(-A.down), phase: 0,
            duty: event.handDuty(at: goal.t), followsRearm: false)
        let moved = try A.coordinatedSupport(hand, active, wrist, &update)
        let reach = moved.forward(hand, finger).samples(hand.digits[finger], -A.down).hit
        #expect(abs(reach.x - key.x) < abs(idlePad.x - key.x))
        #expect((0..<4).contains { wrist.x[$0] != moved.x[$0] })
        #expect((7..<27).allSatisfy { wrist.x[$0] == moved.x[$0] })
        #expect(A.requiredSupportLoss(hand, active, wrist).total > 0)
        #expect(A.requiredSupportLoss(hand, active, moved).total < A.requiredSupportLoss(hand, active, wrist).total)
        var waiting = goal
        waiting.upcoming = active.supportTargets
        #expect(A.requiredSupportLoss(hand, waiting, wrist).total == 0)

        func returning(at time: Double) -> A.Goal {
            var targets = goal.targets
            targets[finger] = .init(event: event, key: key, cap: cap, turn: turn, weight: 1,
                center: cap.origin + turn.act(rest - cap.origin), normal: turn.act(-A.down), phase: 0,
                duty: event.handDuty(at: time), followsRearm: false)
            return .init(t: time, blackFront: key.front, whiteTop: key.top, blackTop: key.top,
                targets: targets, anchor: true, seed: wrist, nominal: wrist.p, carry: 0, transport: false,
                bearingInterval: nil)
        }
        let lastSupport = returning(at: event.release)
        #expect(A.requiredSupportLoss(hand, lastSupport, wrist).total > 0)
        let retained = try A.coordinatedSupport(hand, lastSupport, wrist, &update)
        let retainedPad = retained.forward(hand, finger).samples(hand.digits[finger], -A.down).hit
        #expect(abs(retainedPad.x - key.x) < abs(idlePad.x - key.x))
        let after = returning(at: event.release.nextUp)
        #expect(A.requiredSupportLoss(hand, after, wrist).total == 0)
        #expect(try A.coordinatedSupport(hand, after, wrist, &update).x == wrist.x)
    }


    @Test func onlyTheReleasingFingerMayLeaveDuringTheOtherHandsHold() throws {
        typealias G = RecitalNativeMotionGeneration
        let arriving = try G.Event(id: "arriving", attackEventIDs: ["arriving"], midi: 50, hand: .left,
            finger: 2, start: 0.965, strike: 1, release: 1.5, end: 1.545)
        let departing = try G.Event(id: "departing", attackEventIDs: ["departing"], midi: 55, hand: .left,
            finger: 1, start: 0.1, strike: 0.135, release: 1, end: 1.045)
        let held = try G.Event(id: "held", attackEventIDs: ["held"], midi: 66, hand: .right,
            finger: 2, start: 0.2, strike: 0.235, release: 1.2, end: 1.245)
        let events = [departing, held, arriving]

        func observed(_ t: Double, missing: Set<String>, onRail: Bool = false) throws -> G.Measurement {
            let status = onRail ? "violation" : "clear"
            let surface = try JSONDecoder().decode(G.SurfaceReview.self, from: Data(
                #"{"clear":true,"skinStatus":"clear","crossingPairs":[],"crossingKinds":[],"keyWitnesses":[],"issues":[],"reviewedKeyFaces":0,"depthBoundFacetTests":0,"frontRail":{"status":"\#(status)","intersections":[],"issues":[],"testedPairs":0}}"#.utf8))
            let contacts = events.filter { $0.start <= t && t <= $0.end }.map { e in
                let distance = missing.contains(e.id) ? 0.03 : 0.00018
                return G.ContactMeasurement(occurrenceID: e.id, hand: e.hand.rawValue, finger: e.finger,
                    midi: e.midi, depth: 1, coreDistanceMeters: distance, nativeDistanceMeters: distance,
                    coreProjectionInside: distance < 0.0004, nativeProjectionInside: distance < 0.0004,
                    coreNormalDot: -1, nativeNormalDot: -1, coreNormalY: -1, nativeNormalY: -1, duty: e.handDuty(at: t),
                    compactTriangleIndex: 0, sourceModelID: "fixture", sourcePartID: "fixture",
                    sourceTriangle: 0, sourceKeyCapTriangle: 0,
                    nativeSupport: missing.contains(e.id) ? nil : .init(distanceMeters: distance,
                        compactTriangleIndex: 0, sourceModelID: "fixture", sourcePartID: "fixture",
                        sourceTriangle: 0, sourceKeyCapTriangle: 0,
                        material: .init(barycentric: [1, 0, 0], corePoint: [0, distance, 0],
                            nativePoint: [0, distance, 0], capPoint: .zero)))
            }
            return .init(maximumCoreNativeDifferenceMeters: 0, lowestCoreVertexY: 1, lowestNativeVertexY: 1,
                highestKeyCapY: 0, contacts: contacts, surface: surface)
        }

        #expect(arriving.handDuty(at: 0.9) == .free)
        #expect(arriving.handDuty(at: 0.965) == .press)
        #expect(!((try observed(1.0.nextDown, missing: ["departing"])).passesGeometry))
        // The end of the loaded edge still shares the old contact. Once
        // the spring moves, that finger is free; the other roles are unchanged.
        let release = try observed(1, missing: [])
        #expect(release.contacts.count == 3)
        #expect(release.covers(events, at: 1))
        #expect(release.passesGeometry)
        #expect(!((try observed(1, missing: ["departing"])).passesGeometry))
        #expect(!((try observed(1, missing: ["held"])).passesGeometry))
        #expect(!((try observed(1, missing: ["arriving"])).passesGeometry))
        #expect((try observed(1.0.nextUp, missing: ["departing"])).passesGeometry)
        #expect(!((try observed(1.0.nextUp, missing: ["departing"], onRail: true)).passesGeometry))

        let lower = 1.014, upper = 1.016
        let t = (lower + upper) / 2
        let between = try observed(t, missing: ["departing"])
        let edge = G.InterpolationSample(time: t, lowerTime: lower, upperTime: upper,
            measurement: between, failure: nil)
        #expect(edge.verified(for: events))
        let lostHold = try observed(t, missing: ["held"])
        let rejectedEdge = G.InterpolationSample(time: t, lowerTime: lower, upperTime: upper,
            measurement: lostHold, failure: nil)
        #expect(!rejectedEdge.verified(for: events))
        let wrongTime = G.InterpolationSample(time: t.nextUp, lowerTime: lower, upperTime: upper,
            measurement: between, failure: nil)
        #expect(!wrongTime.verified(for: events))
        let fakePhase = try observed(1.0.nextUp, missing: [])
        #expect(!fakePhase.covers(events, at: 1))

        let unknownRail = try JSONDecoder().decode(G.SurfaceReview.self, from: Data(
            #"{"clear":true,"skinStatus":"clear","crossingPairs":[],"crossingKinds":[],"keyWitnesses":[],"issues":[],"reviewedKeyFaces":0,"depthBoundFacetTests":0}"#.utf8))
        let withoutEvidence = G.Measurement(maximumCoreNativeDifferenceMeters: 0, lowestCoreVertexY: 1,
            lowestNativeVertexY: 1, highestKeyCapY: 0, contacts: release.contacts, surface: unknownRail)
        #expect(!withoutEvidence.passesGeometry)

        let repeated = try G.Event(id: "repeat", attackEventIDs: ["repeat"], midi: departing.midi, hand: .left,
            finger: 1, start: departing.end, strike: 1.08, release: 1.16, end: 1.205)
        #expect(departing.handDuty(at: repeated.start) == .release(1))
        #expect(repeated.handDuty(at: repeated.start).requiresContact)
        #expect(repeated.handDuty(at: repeated.strike) == .hold)
        #expect(RecitalEventMotion.fingerCursor([departing, repeated], from: 0, at: repeated.start.nextDown) == 0)
        #expect(RecitalEventMotion.fingerCursor([departing, repeated], from: 0, at: repeated.start) == 1)

        let tap = try G.Event(id: "tap", attackEventIDs: ["tap"], midi: 70, hand: .right,
            finger: 3, start: 0.165, strike: 0.2, release: 0.2, end: 0.245)
        #expect(tap.handDuty(at: tap.strike) == .hold)
        #expect(!tap.handDuty(at: tap.strike.nextUp).requiresContact)
    }

    @Test func onlyImmediateSameFingerRetapsShareTheReturnOfThePhysicalKey() throws {
        typealias G = RecitalNativeMotionGeneration
        func event(_ id: String, key: Int = 67, finger: Int = 3,
                   start: Double, strike: Double, release: Double, end: Double) throws -> G.Event {
            try .init(id: id, attackEventIDs: [id], midi: key, hand: .right,
                      finger: finger, start: start, strike: strike, release: release, end: end)
        }
        let first = try event("first", start: 0.1, strike: 0.135, release: 0.48, end: 0.525)
        let next = try event("next", start: 0.525078125, strike: 0.560078125, release: 0.8, end: 0.845)
        let pause = try event("pause", start: 0.565, strike: 0.6, release: 0.8, end: 0.845)
        let alternate = try event("alternate", finger: 4, start: 0.525078125, strike: 0.560078125,
                                  release: 0.8, end: 0.845)
        let differentKey = try event("other", key: 69, start: 0.525078125, strike: 0.560078125,
                                     release: 0.8, end: 0.845)
        // A compressed stroke of another finger breaks the relationship
        // even if the two surrounding same-finger gates are very close.
        let intervening = try event("between", finger: 4, start: 0.5251, strike: 0.5252,
                                    release: 0.5253, end: 0.5254)
        let following = try event("following", start: 0.5255, strike: 0.5605, release: 0.8, end: 0.845)
        #expect(RecitalEventMotion.sharedRearms([first, next]) == ["first": "next"])
        #expect(RecitalEventMotion.sharedRearms([first, pause]).isEmpty)
        #expect(RecitalEventMotion.sharedRearms([first, alternate]).isEmpty)
        #expect(RecitalEventMotion.sharedRearms([first, differentKey]).isEmpty)
        #expect(RecitalEventMotion.sharedRearms([first, intervening, following]).isEmpty)

        // An intervening stroke on another key also interrupts the returning
        // finger's job, but not if a different finger handled that stroke.
        let transfer = try event("transfer", key: 69, start: 0.5251, strike: 0.5252,
                                 release: 0.5253, end: 0.5254)
        let independent = try event("independent", key: 69, finger: 4, start: 0.5251, strike: 0.5252,
                                    release: 0.5253, end: 0.5254)
        try RecitalEventMotion.validateFingerTransfers([first, transfer, following])
        #expect(RecitalEventMotion.sharedRearms([first, transfer, following]).isEmpty)
        #expect(RecitalEventMotion.sharedRearms([first, independent, following]) == ["first": "following"])
        #expect(first.handDuty(at: first.end) == .release(1))
        #expect(next.handDuty(at: next.start) == .press)
    }

    @Test func aStillLoadedHandCanKeepItsSupportUntilItsKeyBeginsToRise() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await G.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let held = try G.Event(id: "held", attackEventIDs: ["held"], midi: 66, hand: .right,
                              finger: 3, start: 0.04, strike: 0.075, release: 0.14, end: 0.185)
        let pending = try G.Event(id: "pending", attackEventIDs: ["pending"], midi: 78, hand: .right,
                                 finger: 4, start: 0.185, strike: 0.22, release: 0.4, end: 0.445)
        let keys = stage.geometry.keys.map(RecitalMotionKey.init)
        func target(_ event: G.Event, at time: Double, depth: Float, followsRearm: Bool = false) throws -> A.Target {
            let key = keys[event.midi - 21]
            let cap = try A.ContactCap(engine.keyboard.keys[event.midi - 21])
            let turn = A.Q(angle: Double(cap.angle * depth), axis: A.keyAxis)
            return .init(event: event, key: key, cap: cap, turn: turn, weight: 1,
                center: key.restingContact(finger: event.finger), normal: turn.act(-A.down),
                phase: max(0, event.start - time), duty: event.handDuty(at: time), followsRearm: followsRearm)
        }
        func author(until end: Double, otherStarting: Bool = false, otherRearming: Bool = false,
                    ordinaryAllowed: Bool = false) throws -> [A.Sample] {
            let clock = [0.10, 0.12, end]
            let goals = try hands.enumerated().map { side, hand in
                try clock.map { t -> A.Goal in
                    var roles = [A.Target?](repeating: nil, count: 5)
                    var upcoming = [A.Target]()
                    if side == 1 {
                        roles[2] = try target(held, at: t, depth: 1)
                        upcoming = [try target(pending, at: t, depth: 0)]
                        if otherRearming {
                            roles[3] = try target(pending, at: t, depth: 0, followsRearm: true)
                        } else if t != end { roles[3] = upcoming.first }
                        if t == end, otherStarting {
                            let arrives = try G.Event(id: "another", attackEventIDs: ["another"], midi: 69,
                                hand: .right, finger: 4, start: end, strike: end + 0.035, release: 0.3, end: 0.345)
                            roles[3] = try target(arrives, at: t, depth: 0)
                        }
                    }
                    return .init(t: t, blackFront: 0.1, whiteTop: 0.7, blackTop: 0.71,
                        targets: roles, anchor: t == end, seed: .init(), nominal: hand.wrist,
                        carry: 0, transport: false, bearingInterval: nil, upcoming: upcoming)
                }
            }
            let values = hands.flatMap { hand in (0..<27).map { A.clamp(0, hand.lower[$0], hand.upper[$0]) } }
            let initial = A.Sample(time: clock[0], values: values)
            // Isolate candidate generation. Real geometry is checked by the native author.
            return try A.author(hands, goals, clock, continuing: initial, evidence: { _, destination in
                let stationary = destination.values.suffix(27).elementsEqual(values.suffix(27))
                if ordinaryAllowed, destination.time == end { #expect(!stationary) }
                return ordinaryAllowed || stationary ? nil : .outgoingPose
            }, checkBudget: {})
        }
        #expect(try author(until: held.release).map(\.time) == [0.10, 0.12, held.release])
        // An anticipated stroke may inform preparation, but only real
        // duties can invalidate the last support-only candidate.
        let stillHolding = held.release - 0.005
        #expect(try author(until: stillHolding).last?.time == stillHolding)
        #expect(try author(until: stillHolding, ordinaryAllowed: true).last?.time == stillHolding)
        #expect(throws: G.Failure.self) { try author(until: stillHolding, otherStarting: true) }
        #expect(throws: G.Failure.self) { try author(until: stillHolding, otherRearming: true) }
        #expect(try author(until: held.release, ordinaryAllowed: true).last?.time == held.release)
        #expect(throws: G.Failure.self) { try author(until: held.release.nextUp) }
        #expect(throws: G.Failure.self) { try author(until: held.release, otherStarting: true) }
        #expect(throws: G.Failure.self) { try author(until: held.release, otherRearming: true) }
    }

    @Test func aPreparedSingleFingerCanFollowTheKeyWithoutRefittingTheHand() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await G.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let press = try G.Event(id: "press", attackEventIDs: ["press"], midi: 81, hand: .right,
            finger: 3, start: 0.1, strike: 0.135, release: 0.25, end: 0.295)
        let another = try G.Event(id: "other", attackEventIDs: ["other"], midi: 77, hand: .right,
            finger: 4, start: 0.035, strike: 0.07, release: 0.20, end: 0.245)
        let keys = stage.geometry.keys.map(RecitalMotionKey.init)
        func target(_ event: G.Event, at time: Double, depth: Float, rearming: Bool = false,
                    placedCap: A.ContactCap? = nil) throws -> A.Target {
            let key = keys[event.midi - 21]
            let cap = try placedCap ?? A.ContactCap(engine.keyboard.keys[event.midi - 21])
            let turn = A.Q(angle: Double(cap.angle * depth), axis: A.keyAxis)
            return .init(event: event, key: key, cap: cap, turn: turn, weight: 1,
                center: key.restingContact(finger: event.finger), normal: turn.act(-A.down),
                phase: 0, duty: rearming ? .free : event.handDuty(at: time), followsRearm: rearming)
        }
        let clock = [press.start, 0.10875, 0.1175, 0.12625, press.strike]
        let seeds = hands.map { hand in
            (0..<27).map { A.clamp(0, hand.lower[$0], hand.upper[$0]) }
        }
        let initial = A.Sample(time: clock[0], values: seeds[0] + seeds[1])
        func path(holding: Bool = false, rearming: Bool = false, admitEdge: Bool = true,
                  ordinaryAllowed: Bool = false, placedCap: A.ContactCap? = nil,
                  requiredTerminalHeight: Double? = nil) throws -> [A.Sample] {
            let goals = try hands.enumerated().map { side, hand in
                try clock.map { t -> A.Goal in
                    var targets = [A.Target?](repeating: nil, count: 5)
                    if side == 1 {
                        let amount = (t - press.start) / (press.strike - press.start)
                        targets[2] = try target(press, at: t, depth: Float(A.smooth(amount)), placedCap: placedCap)
                        if holding || rearming {
                            targets[3] = try target(another, at: t, depth: 1, rearming: rearming)
                        }
                    }
                    return .init(t: t, blackFront: 0.1, whiteTop: 0.7, blackTop: 0.71,
                        targets: targets, anchor: t == press.strike, seed: .init(), nominal: hand.wrist,
                        carry: 0, transport: false, bearingInterval: nil)
                }
            }
            // Isolate which responsibilities this route may change.
            // Native contact and interpolation are checked by GestureReview.
            return try A.author(hands, goals, clock, continuing: initial, evidence: { _, end in
                if ordinaryAllowed { return nil }
                guard end.values.suffix(20).elementsEqual(initial.values.suffix(20)),
                      !end.values[27..<34].elementsEqual(initial.values[27..<34]) else {
                    return .outgoingPose
                }
                if end.time == press.strike, let requiredTerminalHeight,
                   A.preparationState(hands[1], end, side: 1).p.y <= requiredTerminalHeight {
                    return .outgoingPose
                }
                return admitEdge ? nil : .encodedMidpoint
            }, checkBudget: {})
        }
        let fitted = try path()
        #expect(fitted.map(\.time) == clock)
        #expect(fitted.first?.values == initial.values)
        let ordinary = try path(ordinaryAllowed: true)
        #expect(zip(fitted, ordinary).allSatisfy { $0.values.prefix(27).elementsEqual($1.values.prefix(27)) })
        #expect(ordinary.dropFirst().contains { !$0.values.suffix(20).elementsEqual(initial.values.suffix(20)) })
        #expect(throws: G.Failure.self) { try path(holding: true) }
        #expect(throws: G.Failure.self) { try path(rearming: true) }
        #expect(throws: G.Failure.self) { try path(admitEdge: false) }

        // Place the real cap under the fixture's known pad to exercise a
        // geometrically nonempty contact band. Acceptance here isolates the
        // authoring choice; the native stage verifies the actual surfaces.
        let key = engine.keyboard.keys[press.midi - 21]
        let cap = try A.ContactCap(key)
        let center = cap.outline.prefix(3).reduce(A.V.zero, +) / 3
        let hand = hands[1], start = A.preparationState(hand, initial, side: 1)
        let pad = start.forward(hand, 2).samples(hand.digits[2], -A.down).hit
        let p = pad - center - A.V(0, 0.00015, 0)
        var transform = key.restTransform
        transform.columns.3 = .init(Float(p.x), Float(p.y), Float(p.z), 1)
        let placed = try A.ContactCap(.init(midi: key.midi, restTransform: transform, maxAngle: key.maxAngle,
                                           triangles: key.triangles, capTriangleIndices: key.capTriangleIndices))
        let nominal = try path(placedCap: placed)
        let nominalEnd = try #require(nominal.last)
        let height = A.preparationState(hand, nominalEnd, side: 1).p.y
        let cleared = try path(placedCap: placed, requiredTerminalHeight: height + 0.00004)
        #expect(cleared.map(\.time) == clock)
        #expect(cleared.first?.values == initial.values)
        #expect(cleared.allSatisfy { $0.values.suffix(20).elementsEqual(initial.values.suffix(20)) })
        #expect(zip(cleared, nominal).allSatisfy { $0.values.prefix(27).elementsEqual($1.values.prefix(27)) })
        let clearedEnd = try #require(cleared.last)
        #expect(A.preparationState(hand, clearedEnd, side: 1).p.y > height + 0.00004)
        #expect(throws: G.Failure.self) { try path(placedCap: placed, requiredTerminalHeight: height + 0.001) }
    }

    @Test func fingerContactCannotMoveThePalmAndAnUnreachableContinuationCanUseTheOtherPrefix() async throws {
        typealias A = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await G.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let clock = [0.0, 0.04, 0.08]
        let event = try G.Event(id: "remote", attackEventIDs: ["remote"], midi: 94, hand: .right,
            finger: 2, start: 0.04, strike: 0.075, release: 0.15, end: 0.195)
        let key = RecitalMotionKey(stage.geometry.keys[event.midi - 21])
        let cap = try A.ContactCap(engine.keyboard.keys[event.midi - 21])
        let guide = hands[1].wrist + .init(0.10, 0, 0)
        let goals = hands.enumerated().map { side, hand in
            clock.map { t -> A.Goal in
                var targets = [A.Target?](repeating: nil, count: 5)
                if side == 1 && t >= event.start {
                    targets[1] = .init(event: event, key: key, cap: cap, turn: A.Q(angle: 0, axis: A.keyAxis),
                        weight: 1, center: key.restingContact(finger: 2), normal: -A.down, phase: 0,
                        duty: event.handDuty(at: t), followsRearm: false)
                }
                return .init(t: t, blackFront: key.front, whiteTop: key.top, blackTop: key.top,
                    targets: targets, anchor: true, seed: .init(), nominal: side == 1 && t > 0 ? guide : hand.wrist,
                    carry: 0, transport: false, bearingInterval: nil)
            }
        }
        func wrist(_ pose: A.Sample) -> [Double] { Array(pose.values[27..<34]) }

        // A controlled witness: the moving prefix is initially admissible,
        // but cannot support the next interval. This tests the choice, not
        // whether this synthetic note was physically playable by the performer.
        var parked: [Double]?
        var preparedAnotherPalm = false
        var lostContinuation = false
        let path = try A.author(hands, goals, clock, evidence: { a, b in
            if parked == nil { parked = wrist(a) }
            if b.time == clock[1] {
                preparedAnotherPalm = preparedAnotherPalm || wrist(b) != parked
                return nil
            }
            if wrist(a) != parked || wrist(b) != parked {
                lostContinuation = lostContinuation || wrist(a) != parked
                return .outgoingPose
            }
            return nil
        }, checkBudget: {})
        #expect(preparedAnotherPalm)
        #expect(lostContinuation)
        #expect(path.map(\.time) == clock)
        #expect(path.allSatisfy { wrist($0) == parked })
        let first = try #require(path.first)
        let last = try #require(path.last)
        #expect(Array(first.values[38..<42]) != Array(last.values[38..<42]))

        // A clean endpoint on either side is insufficient: an encoded
        // midpoint can still cross the held key. Never use that tail as a
        // new origin or make subsequent geometry appear to recover it.
        var auditedDestinations = Set<Double>()
        let blocked = clock[0]...clock[1]
        #expect(throws: G.Failure.noConnectedGesture(section: blocked, edge: blocked, cause: .encodedMidpoint)) {
            try A.author(hands, goals, clock, evidence: { _, b in
                auditedDestinations.insert(b.time)
                return b.time == clock[1] ? .encodedMidpoint : nil
            }, checkBudget: {})
        }
        #expect(auditedDestinations == [clock[1]])

        // A vertical arm alternative is sourced from this physical key's
        // motion, not from how far the fitted finger is from its target.
        let baseline = goals[1][1]
        let atRest = A.Q(angle: 0, axis: A.keyAxis)
        let halfway = A.Q(angle: Double(cap.angle) * 0.5, axis: A.keyAxis)
        let down = A.Q(angle: Double(cap.angle), axis: A.keyAxis)
        func travel(turn: A.Q, duty: G.Event.HandDuty) -> Double {
            var g = baseline
            g.targets[1] = .init(event: event, key: key, cap: cap, turn: turn,
                weight: 1, center: key.restingContact(finger: 2), normal: -A.down,
                phase: 0, duty: duty, followsRearm: false)
            return g.keyTravel
        }
        let pressTravel = travel(turn: down, duty: .press)
        let partialReturn = travel(turn: halfway, duty: .release(0.5))
        #expect(partialReturn > 0 && partialReturn < pressTravel)
        #expect(travel(turn: atRest, duty: .release(1)) == 0)
        #expect(travel(turn: down, duty: .free) == 0)

        var ready = A.State()
        ready.refreshArm(hands[1])
        let reachable = try #require(A.palmRegion(hands[1], baseline, at: ready))
        let constrained = reachable.project(baseline.nominal)
        #expect(constrained != baseline.nominal)
        #expect(reachable.project(constrained) == constrained)

        let other = try G.Event(id: "other-key", attackEventIDs: ["other-key"], midi: 41, hand: .right,
            finger: 4, start: event.start, strike: event.strike, release: event.release, end: event.end)
        let otherKey = RecitalMotionKey(stage.geometry.keys[other.midi - 21])
        let otherCap = try A.ContactCap(engine.keyboard.keys[other.midi - 21])
        var disjoint = baseline
        disjoint.targets[3] = .init(event: other, key: otherKey, cap: otherCap,
            turn: A.Q(angle: 0, axis: A.keyAxis), weight: 1, center: otherKey.restingContact(finger: 4),
            normal: -A.down, phase: 0, duty: .press, followsRearm: false)
        #expect(A.palmRegion(hands[1], disjoint, at: ready) == nil)

        var preparing = baseline
        let future = A.Target(event: other, key: otherKey, cap: otherCap, turn: atRest, weight: 0,
            center: otherKey.restingContact(finger: 4), normal: -A.down, phase: 0.06, duty: .free,
            followsRearm: false)
        preparing.upcoming = [future]
        #expect(preparing.supportTargets.map(\.event.id) == ["remote"])
        #expect(preparing.sharedSupportTargets.map(\.event.id) == ["remote", "other-key"])
        #expect(preparing.targets[3] == nil)

        let sameFinger = try #require(baseline.targets[1])
        preparing.upcoming = [sameFinger]
        #expect(preparing.sharedSupportTargets.map(\.event.id) == ["remote"])
        #expect(try A.supportedHandoff(hands[1], preparing, from: ready, at: event.start) == nil)

        let upcoming = try G.Event(id: "arrival", attackEventIDs: ["arrival"], midi: 41, hand: .right, finger: 4,
            start: event.start + 0.035, strike: event.strike + 0.035,
            release: event.release + 0.035, end: event.end + 0.035)
        preparing.upcoming = [.init(event: upcoming, key: otherKey, cap: otherCap, turn: atRest, weight: 0,
            center: otherKey.restingContact(finger: 4), normal: -A.down, phase: 0.035, duty: .free, followsRearm: false)]
        let handoff = try #require(try A.supportedHandoff(hands[1], preparing, from: ready, at: event.start))
        #expect(preparing.supportTargets.map(\.event.id) == ["remote"])
        #expect(handoff.carry(handoff.bearing) == handoff.bearing)
        #expect(simd_distance(handoff.carry(ready.p), ready.p) > 0)
        #expect(abs(simd_distance(handoff.carry(ready.p), handoff.bearing)
                  - simd_distance(ready.p, handoff.bearing)) < 1e-10)

        let handover = try G.Event(id: "handover", attackEventIDs: ["handover"], midi: other.midi, hand: .right,
            finger: other.finger, start: event.release - 0.035, strike: event.release,
            release: event.release + 0.15, end: event.release + 0.195)
        func crossing(at time: Double) -> A.Goal {
            var roles = baseline.targets
            roles[1] = .init(event: event, key: key, cap: cap, turn: down, weight: 1,
                center: key.restingContact(finger: 2), normal: -A.down, phase: 0,
                duty: event.handDuty(at: time), followsRearm: false)
            roles[3] = .init(event: handover, key: otherKey, cap: otherCap, turn: halfway, weight: 1,
                center: otherKey.restingContact(finger: other.finger), normal: -A.down, phase: 0,
                duty: handover.handDuty(at: time), followsRearm: false)
            return .init(t: time, blackFront: key.front, whiteTop: key.top, blackTop: key.top, targets: roles,
                         anchor: true, seed: .init(), nominal: baseline.nominal, carry: 0, transport: false,
                         bearingInterval: nil)
        }
        let descent = crossing(at: handover.start + 0.02)
        let release = crossing(at: event.release)
        #expect(A.handoffDuties(descent, from: handover.start)?.held.event.id == "remote")
        #expect(A.handoffDuties(descent, from: handover.start)?.incoming.event.id == "handover")
        #expect(release.supportTargets.map(\.event.id) == ["handover"])
        #expect(!release.contestedBearing && release.targets[1]?.followsRearm == false)
        #expect(release.targets[1]?.duty.closesHeldEdge == true)
        #expect(release.targets[1]?.bearsKey == true)
        #expect(release.targets[1]?.followsKey == true)
        #expect(release.sharedSupportTargets.map(\.event.id) == ["remote", "handover"])
        let duringReturn = crossing(at: event.release.nextUp)
        #expect(duringReturn.targets[1]?.duty.closesHeldEdge == false)
        #expect(duringReturn.targets[1]?.followsKey == false)
        #expect(duringReturn.sharedSupportTargets.map(\.event.id) == ["handover"])
        #expect(A.handoffDuties(release, from: handover.start)?.held.event.id == "remote")
        #expect(A.handoffDuties(release, from: event.release) == nil)

        let companion = try G.Event(id: "companion", attackEventIDs: ["companion"], midi: 43, hand: .right,
            finger: 5, start: handover.start, strike: handover.strike, release: handover.release, end: handover.end)
        let companionKey = RecitalMotionKey(stage.geometry.keys[companion.midi - 21])
        let companionCap = try A.ContactCap(engine.keyboard.keys[companion.midi - 21])
        var chord = descent
        chord.targets[4] = .init(event: companion, key: companionKey, cap: companionCap, turn: halfway, weight: 1,
            center: companionKey.restingContact(finger: companion.finger), normal: -A.down, phase: 0,
            duty: companion.handDuty(at: descent.t), followsRearm: false)
        #expect(A.handoffDuties(chord, from: handover.start) == nil)

        let retap = try G.Event(id: "retap", attackEventIDs: ["retap"], midi: event.midi, hand: .right,
            finger: event.finger, start: event.end, strike: event.end + 0.035,
            release: event.end + 0.15, end: event.end + 0.195)
        var reattack = baseline
        reattack.targets[1] = .init(event: retap, key: key, cap: cap, turn: atRest, weight: 1,
            center: key.restingContact(finger: retap.finger), normal: -A.down, phase: 0,
            duty: .press, followsRearm: false)
        #expect(A.handoffDuties(reattack, from: event.end.nextDown) == nil)




    }

    @Test func fingerSpeedConstraintChecksTheActualRoundedAngles() async throws {
        typealias A = RecitalEventMotion
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let hand = hands[1]
        var a = A.State(), b = A.State()
        a.x[13] = 0.5
        b.x[13] = 0.7
        a.refreshArm(hand)
        b.refreshArm(hand)
        let dt = 32.57651785714286 - 32.572142857142865
        let next = A.connectedFingers(from: a, toward: b, over: dt)
        #expect(next.x[13] > a.x[13])
        #expect(next.x[13] < b.x[13])
        #expect((0..<7).allSatisfy { next.x[$0] == b.x[$0] })
        #expect(A.canConnect(hand, a, next, dt))
    }

    @Test func aLongFingerCanOpenAtItsKeyWithoutPreferringAnIsolatedHook() {
        typealias A = RecitalEventMotion
        let ready = A.V(0.15, 0.33, 0.17)
        let compact = A.FingerArc(reference: ready)
        let opening = ready * 0.55
        let hook = A.V(0.02, 0.03, 0.46)
        #expect(compact.loss(opening) < 1e-12)
        #expect(compact.loss(hook) > compact.loss(opening))

        let wideChord = A.FingerArc(reference: opening)
        #expect(wideChord.loss(opening) < 1e-12)
        #expect(wideChord.loss(hook) > wideChord.loss(opening))
    }

    @Test func anOpenHandIsAllowedButThreeJointsCannotHideADeepHookByMatchingTheirRatio() {
        typealias A = RecitalEventMotion
        // Right ring finger's ready shape, in relative armature angles.
        let reference = A.V(0.220, 0.375, 0.175)
        let arc = A.FingerArc(reference: reference)
        let deep = reference * 1.5
        #expect(arc.loss(reference * 0.55) < 1e-12)
        #expect(arc.loss(reference) < 1e-12)
        #expect(arc.loss(deep) > 0.01)
    }

    @Test func calibratedPalmCurveDistinguishesItsControlPointsFromActualExcursions() {
        let domain = RecitalEventMotion.PalmSegment.certifiesCalibration
        let actual = [-0.2977449472723209, -0.30037970799680674, -0.29893444461649166, -0.29893444461649166]
        let cases: [(String, [Double], Double, Double, Bool)] = [
            ("real K.2 curve with an external control", actual, -0.3, 0.3, true),
            ("real curve altered to cross its domain", [actual[0], -0.304, actual[2], actual[3]], -0.3, 0.3, false),
            ("external control above", [0.28, 0.31, 0.28, 0.28], -0.3, 0.3, true),
            ("external control below", [-0.28, -0.31, -0.28, -0.28], -0.3, 0.3, true),
            ("actual interior overshoot above", [0.28, 0.46, 0.28, 0.28], -0.3, 0.3, false),
            ("actual interior overshoot below", [-0.28, -0.46, -0.28, -0.28], -0.3, 0.3, false),
            ("stationary at the limit", [0.3, 0.3, 0.3, 0.3], -0.3, 0.3, true),
            ("endpoint outside", [0.301, 0.27, 0.24, 0.29], -0.3, 0.3, false),
            ("NaN control", [0, .nan, 0, 0], -0.3, 0.3, false),
            ("infinite control", [0, .infinity, 0, 0], -0.3, 0.3, false),
            ("infinite calibration bound", [0, 0, 0, 0], 0, .infinity, false),
            ("reversed calibration", [0, 0, 0, 0], 0.3, -0.3, false),
        ]
        for (name, controls, lower, upper, expected) in cases {
            #expect(domain(controls, lower, upper) == expected, Comment(rawValue: name))
        }
    }

    @Test func anExternalK2WristControlDoesNotChangeTheLegalRequestedArmPath() async throws {
        typealias A = RecitalEventMotion
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hand = try #require(engine.eventHands().first)
        // Isolate the left wrist scalar and the actual K.2 allocation of time
        // that previously rejected it. All remaining axes start at rest.
        let times = [13.366428571428571, 13.43142857142857, 13.506428571428572, 13.594285714285714, 13.682142857142857]
        let end = times.count - 2
        let duration = times[end] - times[0]
        let axis = 6
        var initial = A.State()
        initial.limit(hand)
        initial.x[axis] = -0.2977449472723209
        var ending = initial.x
        ending[axis] = -0.29893444461649166

        func request(control: Double) -> A.PalmSegment {
            var incoming = A.Vars.zero
            incoming[axis] = (control - initial.x[axis]) * 3 / duration
            return .init(first: initial.x, last: ending, incoming: incoming, outgoing: .zero, seconds: duration)
        }
        func fit(_ requested: A.PalmSegment) throws -> (poses: [A.State], outgoing: A.Vars)? {
            try A.fitPalmCurve(hand, requested, initial, clock: times, start: 0, end: end,
                               following: times[end + 1] - times[end], checkBudget: {})
        }
        func samples(_ curve: A.PalmSegment) -> [A.Vars] {
            times[0...end].map { curve.pose(at: ($0 - times[0]) / duration) }
        }

        let legal = request(control: -0.30037970799680674)
        #expect(legal.first[axis] + legal.incoming[axis] * duration / 3 < hand.lower[axis])
        let exact = try #require(try fit(legal))
        #expect(exact.poses.map(\.x) == samples(legal))
        #expect(exact.outgoing == legal.outgoing)
        for i in 1..<exact.poses.count {
            #expect(A.canConnect(hand, exact.poses[i - 1], exact.poses[i], times[i] - times[i - 1]))
        }

        // The continuous excursion occurs between original clock nodes.
        // A different, legal braking curve may still be selected.
        let crossing = request(control: -0.3022)
        let crossingSamples = samples(crossing).map { A.State(x: $0) }
        #expect(crossingSamples.allSatisfy { hand.lower[axis] <= $0.x[axis] && $0.x[axis] <= hand.upper[axis] })
        for i in 1..<crossingSamples.count {
            #expect(A.canConnect(hand, crossingSamples[i - 1], crossingSamples[i], times[i] - times[i - 1]))
        }
        #expect(crossing.pose(at: 0.425)[axis] < hand.lower[axis])
        if let fallback = try fit(crossing) {
            #expect(fallback.poses.map(\.x) != samples(crossing))
        }
    }

    @Test func palmCurveCarriesAnExitThatCanEnterTheRealShortFollowingEdge() async throws {
        typealias A = RecitalEventMotion
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hand = try #require(engine.eventHands().last)
        var start = A.State()
        start.limit(hand)
        var incoming = A.Vars.zero
        incoming[2] = 0.3
        var end = start.x
        end[0] = 0.04
        end[2] = 0.065
        var requested = A.Vars.zero
        requested[2] = 8
        let stroke = 0.035
        let rearm = 0.000078125
        let times = (0...8).map { stroke * Double($0) / 8 } + [stroke + rearm]
        let wanted = A.PalmSegment(first: start.x, last: end, incoming: incoming, outgoing: requested,
                                   seconds: stroke)
        let nextStep = times[9] - times[8]
        let requestedCoast = A.State(x: end + requested * nextStep)
        #expect(!A.canConnect(hand, A.State(x: end), requestedCoast, nextStep))

        let proposed = try A.fitPalmCurve(hand, wanted, start, clock: times, start: 0, end: 8,
                                           following: nextStep, checkBudget: {})
        let fitted = try #require(proposed)
        #expect(fitted.poses.count == 9)
        #expect(fitted.poses.first?.x == start.x)
        #expect(fitted.poses.last?.x != start.x)
        #expect(fitted.outgoing[2] > 0 && fitted.outgoing[2] < requested[2])
        let ending = try #require(fitted.poses.last)
        let coast = A.State(x: ending.x + fitted.outgoing * nextStep)
        #expect(A.canConnect(hand, ending, coast, nextStep))
        for i in 1..<fitted.poses.count {
            #expect(A.canConnect(hand, fitted.poses[i - 1], fitted.poses[i], times[i] - times[i - 1]))
        }
    }

    @Test func aMechanicalRearmInTheMiddleOfArmTravelKeepsTheVelocityOfThePreviousSegment() throws {
        typealias A = RecitalEventMotion
        var velocity = A.Vars.zero
        velocity[0] = 0.8
        let end = velocity * 0.08
        let approach = A.PalmSegment(first: .zero, last: end, incoming: .zero, outgoing: velocity, seconds: 0.10)
        // Exact gap between the two documented K.2 mechanical strokes.
        let gap = 8.465 - 8.464921875
        let across = try #require(A.PalmSegment.coasting(first: end, velocity: velocity, over: gap,
                                                        lower: .init(repeating: -1), upper: .init(repeating: 1)))
        let h = 0.000001
        let fromBefore = (approach.pose(at: 1)[0] - approach.pose(at: 1 - h / approach.seconds)[0]) / h
        let fromAfter = (across.pose(at: h / gap)[0] - across.pose(at: 0)[0]) / h
        #expect(abs(fromBefore - fromAfter) < 0.00004)
        #expect(abs(across.pose(at: 1)[0] - across.pose(at: 0)[0] - velocity[0] * gap) < 1e-12)
        #expect(across.pose(at: 0.5)[0] > across.pose(at: 0)[0])
        #expect(A.PalmSegment.tangent(chord: 0.8, next: 1.0) > 0)
        #expect(A.PalmSegment.tangent(chord: 0.8, next: -1.0) == 0)
        var bound = A.Vars(repeating: 1)
        bound[0] = end[0] + 0.00005
        #expect(A.PalmSegment.coasting(first: end, velocity: velocity, over: gap,
                                      lower: .init(repeating: -1), upper: bound) == nil)
        bound[0] = across.last[0]
        #expect(A.PalmSegment.coasting(first: end, velocity: velocity, over: gap, following: 0.04,
                                      lower: .init(repeating: -1), upper: bound) == nil)

        var limit = A.Vars.zero
        limit[6] = 0.6
        let fixed = A.PalmSegment(first: limit, last: limit, incoming: .zero, outgoing: .zero, seconds: 0.1)
        #expect(fixed.pose(at: 0.0019)[6] == limit[6])

    }

    @Test func frontRailCaptureUsesActualNestedMeshInstances() throws {
        let piano = Entity()
        #expect(throws: RecitalPianoContactSurface.Failure.invalidFrontRail) {
            try RecitalPianoContactSurface.FrontRail.capture(piano: piano)
        }
        let rail = Entity()
        rail.name = "donor_Key_Slip"
        rail.position = [2, 3, 4]
        piano.addChild(rail)
        var descriptor = MeshDescriptor(name: "railFace")
        descriptor.positions = .init([[0, 0, 0], [1, 0, 0], [0, 1, 0]])
        descriptor.primitives = .triangles([0, 1, 2])
        let base = try MeshResource.generate(from: [descriptor])
        var contents = base.contents
        let model = try #require(contents.models.first)
        let instance = Transform(scale: [-2, 1, 1], translation: [1, 2, 3]).matrix
        contents.instances = .init([.init(id: "reflected-rail", model: model.id, at: instance)])
        let native = try MeshResource.generate(from: contents)
        let child = ModelEntity(mesh: native, materials: [SimpleMaterial()])
        child.name = "Geometry"
        child.position = [-1, -1, -2]
        rail.addChild(child)
        child.components.set(OpacityComponent(opacity: 0))
        let captured = try RecitalPianoContactSurface.FrontRail.capture(piano: piano)
        let face = try #require(captured.facets.first)
        #expect(face == [[2, 4, 5], [0, 4, 5], [2, 5, 5]])
        #expect(captured.sourceFaces.count == 1)
        #expect(captured.sourceFaces.first?.instance == "reflected-rail")
        #expect(captured.sourceFaces.first?.triangle == 0)
        let duplicate = Entity()
        duplicate.name = rail.name
        piano.addChild(duplicate)
        #expect(throws: RecitalPianoContactSurface.Failure.invalidFrontRail) {
            try RecitalPianoContactSurface.FrontRail.capture(piano: piano)
        }
    }

    @Test func bundledPianoCapturesTheFrontRailApartFromThe88Keys() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        #expect(engine.keyboard.keys.map(\.midi) == Array(21...108))
        let rail = engine.keyboard.frontRail
        #expect(rail.facets.count == 200)
        #expect(rail.sourceFaces.count == rail.facets.count)
        #expect(rail.sourceFaces.allSatisfy { $0.node.hasPrefix("donor_Key_Slip") })
        let surfaces = try engine.rig.skin.deform(engine.rig.rest)
        let rest = try rail.review(vertices: surfaces.flatMap(\.positions), triangles: engine.triangles)
        #expect(rest.status == "clear")
        #expect(rest.intersections.isEmpty && rest.issues.isEmpty && rest.testedPairs == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_FRONT_RAIL_ARCHIVE"] != nil))
    func frontRailEvidenceMatchesNativeDecodedPerformance() async throws {
        let environment = ProcessInfo.processInfo.environment
        let archive = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_FRONT_RAIL_ARCHIVE"]))
        let score = archive.deletingLastPathComponent().appending(path: "K.2 Trinity（整曲）.musicxml")
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
            stageConfigurationURL: try #require(RecitalStageResources.bundledConfigurationURL))
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "Trinity rail evidence")
        let selected = try #require(entries.first { $0.source?.performanceFile == archive })
        let program = try await loader.load(selected)
        let stage = try #require(program.stage)
        let motion = try #require(program.researchMotion)
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let request = try RecitalNativeMotionGeneration.Request(program: program)
        let names = try motion.binding.jointPaths()
        let rail = engine.keyboard.frontRail
        let fixed = rail.facets.flatMap { $0 }
        let count = engine.triangles.count
        let topology = try PianoHandSurfaceConstraints.Topology(
            pointIndices: Array(engine.materials.indices), triangles: engine.triangles,
            materialVertexIDs: engine.rig.skin.materialVertexIDs.flatMap { $0 }, parts: engine.parts,
            referenceVertices: engine.rig.skin.deform(engine.rig.rest).flatMap(\.positions))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let poses: [(Double, Bool)] = [(28.50, false), (39.54080357142857, true), (47.02017857142857, true)]
        for (time, crossing) in poses {
            let pose = try #require(try motion.pose(at: time))
            let native = try engine.playbackGeometry(joints: pose.joints, names: names).native
            let surfaces = try engine.rig.skin.deform(native)
            let byIndex = surfaces.flatMap(\.positions)
            let flat = engine.triangles.flatMap { t in [byIndex[t.x], byIndex[t.y], byIndex[t.z]] }
            let whole = flat + fixed
            let model = try PianoSkinSurfaceReview(triangles: (0..<(whole.count / 3)).map {
                .init($0 * 3, $0 * 3 + 1, $0 * 3 + 2)
            }, materialVertexIDs: Array(whole.indices))
            let exhaustive = model.review(vertices: whole)
            #expect(exhaustive.issues.isEmpty)
            let expected = exhaustive.intersections.filter {
                $0.firstTriangleIndex < count && count <= $0.secondTriangleIndex
            }.map { hit in
                RecitalPianoContactSurface.FrontRail.Evidence.Hit(handTriangle: hit.firstTriangleIndex,
                    railTriangle: hit.secondTriangleIndex - count, kind: hit.kind.rawValue)
            }
            let measured = try engine.playbackMeasurement(pose, paths: names, request: request)
            let railEvidence = try #require(measured.surface.frontRail)
            #expect(railEvidence.intersections == expected)
            #expect(railEvidence.issues.isEmpty)
            #expect((railEvidence.status == "violation") == crossing)
            #expect(railEvidence.testedPairs < count * rail.facets.count)
            #expect(measured.covers(request.events, at: time))
            #expect(measured.passesGeometry == (measured.surface.clear &&
                measured.surface.frontRail?.status == "clear" && measured.passesContacts))
            let depths = request.keyMotion.keyDepths(at: time)
            let bodies = try engine.keyboard.keys.map {
                try RecitalPianoContactSurface.reviewKey($0, depth: depths[$0.midi - 21]).body
            }
            let old = try PianoHandSurfaceConstraints(topology: topology, keys: bodies) { _ in byIndex }
            let oldStart = ContinuousClock.now
            let trace = try old.review(values: []).trace
            let oldCost = oldStart.duration(to: .now)
            let oldReport = RecitalNativeMotionGeneration.SurfaceReview(trace)
            #expect(try encoder.encode(measured.surface.keyWitnesses) == encoder.encode(oldReport.keyWitnesses))
            #expect(try encoder.encode(measured.surface.issues) == encoder.encode(oldReport.issues))
            #expect(measured.surface.crossingPairs == oldReport.crossingPairs)
            #expect(measured.surface.crossingKinds == oldReport.crossingKinds)
            #expect(measured.surface.clear == oldReport.clear)

            let started = ContinuousClock.now
            for _ in 0..<16 {
                let repeated = try rail.review(vertices: byIndex, triangles: engine.triangles)
                #expect(repeated == railEvidence)
            }
            let railCost = started.duration(to: .now) / 16
            print("NATIVE_FRONT_RAIL", time, railEvidence.status, railEvidence.testedPairs, expected.count,
                  "railSeconds", railCost, "originalKeyAndSkinSeconds", oldCost)
        }
    }

    @Test func padVertexMovesWithEveryWeightedFingerJoint() {
        let pad = RecitalEventMotion.PadVertex(a: [2, 0, 0], b: [0, 3, 0], wa: 0.25, wb: 0.25,
            proximal: [0, 0, 4], proximalWeight: 0.5)
        let rotate = simd_double3x3(columns: ([0, 1, 0], [-1, 0, 0], [0, 0, 1]))
        let position = pad.point([4, 0, 0], [0, 8, 0], [0, 0, 12],
            rotate, rotate, matrix_identity_double3x3)
        #expect(position == [2, 7, 7])
        #expect(pad.middleLever(at: position, root: [4, 0, 0], mid: [0, 8, 0], baseRotation: rotate) == [0, 3, 3])
    }

    @Test func handsFrontKeepsTheWholeKeyboardAndRestoresTheStageAppearance() async throws {
        let session = RecitalSession()
        let owner = UUID()
        let stage = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let content = try #require(stage.performer?.parent)
        let framing = try #require(stage.handsFraming)
        let lid = try #require(stage.root.findEntity(named: "lid"))
        let desk = try #require(stage.root.findEntity(named: "music_desk"))
        let lowKey = try #require(stage.root.findEntity(named: "key_21"))
        let highKey = try #require(stage.root.findEntity(named: "key_108"))
        let initialLid = lid.components[OpacityComponent.self]
        defer {
            if let initialLid { lid.components.set(initialLid) }
            else { lid.components.remove(OpacityComponent.self) }
        }
        let originalOpacity = OpacityComponent(opacity: 0.8)
        lid.components.set(originalOpacity)

        let rig = RecitalCameraRig()
        rig.connect(head: nil, stage: content, handsFraming: framing, viewpoint: .audience)
        let audience = rig.camera.transform.matrix
        #expect(rig.select(.handsFront))
        let front = rig.camera.transform.matrix
        #expect(rig.camera.position.z < framing.target.z)
        #expect(abs(rig.camera.position.x - framing.target.x) < 0.001)
        let halfHorizontal = tan(rig.camera.camera.fieldOfViewInDegrees * .pi / 360)
        for key in [lowKey, highKey] {
            let bounds = key.visualBounds(relativeTo: nil)
            for x in [bounds.min.x, bounds.max.x] {
                for z in [bounds.min.z, bounds.max.z] {
                    let view = front.inverse * SIMD4(x, bounds.max.y, z, 1)
                    #expect(view.z < 0 && abs(view.x / view.z) < halfHorizontal)
                    // At the minimum window size, reserve the lower quarter for controls.
                    let depth = -view.z
                    let verticalLimit = halfHorizontal * 480 / 720
                    #expect((-0.5 * verticalLimit...verticalLimit).contains(view.y / depth))
                }
            }
        }

        for _ in 1...3 {
            stage.setHandsFront(true)
            stage.setHandsFront(true)
            #expect(abs((lid.components[OpacityComponent.self]?.opacity ?? 0) - 0.096) < 0.0001)
            #expect(desk.components[OpacityComponent.self]?.opacity == 0)
            #expect(lowKey.components[OpacityComponent.self] == nil)
            #expect(highKey.components[OpacityComponent.self] == nil)
            #expect(stage.performer?.components[OpacityComponent.self] == nil)
            stage.setHandsFront(false)
            #expect(lid.components[OpacityComponent.self] == originalOpacity)
            #expect(desk.components[OpacityComponent.self] == nil)
        }
        #expect(rig.select(.audience))
        #expect(rig.camera.transform.matrix == audience)
        #expect(rig.select(.handsFront))
        #expect(rig.camera.transform.matrix == front)
        stage.setHandsFront(true)
        stage.clearProgram()
        #expect(desk.components[OpacityComponent.self]?.opacity == 0)
        stage.detachPresentation()
        #expect(lid.components[OpacityComponent.self] == originalOpacity)
        #expect(desk.components[OpacityComponent.self] == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMER_MOTION_OUTPUT"] != nil))
    func publishesAndPlaysTheOpeningStrokeOnTheNativeStage() async throws {
        typealias Generation = RecitalNativeMotionGeneration
        let environment = ProcessInfo.processInfo.environment
        let output = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_PERFORMER_MOTION_OUTPUT"]))
        let configuration = try #require(environment["HAPPYPIANIST_PERFORMER_STAGE_CONFIGURATION"])
        let scoreURL = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_PERFORMER_MOTION_SCORE"]))
        let planURL = URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_PERFORMER_MOTION_PLAN"]))
        let stageURL = URL(fileURLWithPath: configuration)
        let input = try JSONDecoder().decode(RecitalPerformanceFile.self, from: Data(contentsOf: planURL))
        try #require(input.motion == nil && input.damperInterpretation == nil,
                     "The input must supply the frozen plan, not previously authored motion")
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
                                         stageConfigurationURL: stageURL)
        let songID = UUID()
        let choices = try await loader.libraryChoices(for: scoreURL, songID: songID, title: scoreURL.deletingPathExtension().lastPathComponent)
        let song = try #require(choices.first { $0.source?.performanceFile == planURL })
        let source = try await loader.load(song)
        try #require(!source.hasPerformerMotion && source.planHash == RecitalStageResources.digest(Data(input.planJSON.utf8)))
        let stage = try #require(source.stage)
        let opening = try #require(source.performance.notes.min(by: { $0.time < $1.time }))
        let requested = try Generation.Request(program: source,
            throughOccurrenceID: environment["HAPPYPIANIST_PERFORMER_MOTION_THROUGH"] ?? opening.id)
        let startID = environment["HAPPYPIANIST_PERFORMER_MOTION_FROM"] ?? opening.id
        let first = try #require(requested.events.first(where: { $0.id == startID }))
        try #require(first.end <= requested.window.upperBound, "The requested start must include a full stroke")
        let request = startID == opening.id ? requested : try Generation.Request(
            restricting: requested, to: first.start...requested.window.upperBound)
        let engine = try await Generation.Engine.capture(stage: stage)
        let worker = Task.detached { try await engine.generate(request: request, stage: stage, budget: .init()) }
        let report = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        let written = try Generation.WrittenReport(report, to: output.appendingPathComponent("report.json"))
        let publication = try engine.publication(source: written, stage: stage, title: stage.configuration.performer.title)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(publication.rejectedFrames).write(to: output.appendingPathComponent("publication-rejections.json"))

        let take = try #require(publication.clips.first(where: { clip in
            guard let start = clip.frames.first?.time, let end = clip.frames.last?.time else { return false }
            return start <= first.start && end >= request.window.upperBound
        }), "No verified clip spans the requested attack through the final release")
        let (cold, program) = try await coldReadNativeMotion(
            take, replacing: source, scoreAt: scoreURL, planJSON: input.planJSON,
            into: output, stageURL: stageURL, after: first.strike)
        let session = RecitalSession(loader: cold)
        let runtime = try RecitalSpatialRuntime(program: program, session: session)
        try await runtime.load()
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        let keySpec = try #require(stage.geometry.keys.first { $0.midi == first.midi })
        let key = try #require(runtime.root.findEntity(named: keySpec.node))
        let start = try #require(take.frames.first?.time)
        try runtime.bind(program, id: UUID(), at: start)
        let restPosition = key.transform
        let openingPose = model.jointTransforms
        try runtime.bind(program, id: UUID(), at: first.strike)
        try #require(key.transform.matrix != restPosition.matrix)
        try #require(model.jointTransforms.map(\.matrix) != openingPose.map(\.matrix))
        let depressed = key.transform
        try runtime.bind(program, id: UUID(), at: (first.strike + first.release) / 2)
        try #require(key.transform.matrix == depressed.matrix)
        try runtime.bind(program, id: UUID(), at: first.end)
        try #require(key.transform.matrix == restPosition.matrix)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_VARIANT_A"] != nil))
    func switchingNativeMotionVersionsKeepsTheScoreAndStage() async throws {
        let env = ProcessInfo.processInfo.environment
        let position = try #require(env["HAPPYPIANIST_VARIANT_TIME"].flatMap(Double.init))
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func fixture(_ key: String, name: String) throws -> URL {
            let source = URL(fileURLWithPath: try #require(env[key]))
            let copy = directory.appending(path: name)
            try FileManager.default.copyItem(at: source, to: copy)
            return copy
        }
        let score = try fixture("HAPPYPIANIST_VARIANT_SCORE", name: "score.musicxml")
        let aFile = try fixture("HAPPYPIANIST_VARIANT_A", name: "a.hpperformance")
        let bFile = try fixture("HAPPYPIANIST_VARIANT_B", name: "b.hpperformance")
        let preparation = ScorePreparationService()
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: preparation)
        let library = try await loader.libraryChoices(for: score, songID: UUID(), title: "Motion versions")
        let a = try #require(library.first { $0.source?.performanceFile == aFile })
        let b = try #require(library.first { $0.source?.performanceFile == bFile })
        let bare = try #require(library.first { $0.source?.performanceFile == nil })
        let suite = "recital-variant-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = RecitalSession(loader: loader, initiallyMuted: true, defaults: defaults)
        let owner = UUID()
        let stage = try await session.acquireStage(owner: owner)
        defer { session.releaseStage(owner: owner, transferring: false) }
        let model = try #require(stage.models.first)
        let rest = model.jointTransforms.map(\.matrix)

        func bind(_ entry: RecitalCatalog.Entry) async throws -> LoadedRecital {
            let task = try #require(session.select(entry))
            await task.value
            let program = try #require(session.program)
            #expect(program.entry.id == entry.id)
            let retained = try await session.acquireStage(owner: owner)
            #expect(retained === stage)
            try stage.bind(program, id: session.spatialProgramID, at: 0)
            session.spatialState = .open
            return program
        }
        func scrub(_ to: Double) async throws -> Double {
            let before = stage.metrics.frames
            session.seek(to: to)
            try await waitForRecitalState({
                stage.requestFrame()
                return stage.metrics.frames > before && abs(stage.metrics.lastMusicSeconds - to) < 0.0001
            })
            return stage.metrics.lastMusicSeconds
        }
        func sample(_ program: LoadedRecital, at time: Double) async throws -> [simd_float4x4] {
            let actual = try await scrub(time)
            let clip = try #require(program.researchMotion)
            let pose = try #require(try clip.pose(at: actual))
            let joints = Dictionary(uniqueKeysWithValues:
                zip(try clip.binding.jointPaths(), pose.joints.map(\.nativeTransform)))
            var expectedTransforms = try model.jointNames.map { try #require(joints[$0]) }
            if let foot = try program.stage?.sustainFoot?.bind(paths: model.jointNames) {
                let sustain = try RecitalPianoMotion(performance: program.performance).pedalDepth(at: actual)
                foot.compose(depth: sustain, into: &expectedTransforms)
            }
            let expected = expectedTransforms.map(\.matrix)
            let displayed = model.jointTransforms.map(\.matrix)
            #expect(displayed.count == expected.count)
            for (a, b) in zip(displayed, expected) {
                for j in 0..<4 { #expect(simd_length(a[j] - b[j]) < 0.00001) }
            }
            return displayed
        }

        do {
            let first = try await bind(a)
            let geometry = try #require(first.stage).geometry
            let keys = try geometry.keys.map { spec in try #require(stage.root.findEntity(named: spec.node)) }
            let pedal = try #require(stage.root.findEntity(named: geometry.sustain.node))
            let pedalOn = try #require(first.performance.pedals.firstIndex { $0.value > 0 })
            let pedalUp = try #require(first.performance.pedals.dropFirst(pedalOn + 1).first { $0.value == 0 })
            let pedalTime = (first.performance.pedals[pedalOn].time + pedalUp.time) * 0.5
            let firstPose = try await sample(first, at: position)
            let heldKeys = keys.map { $0.orientation.angle }
            #expect(heldKeys.contains { $0 > 0 })
            _ = try await sample(first, at: pedalTime)
            let firstPedal = pedal.orientation.angle
            #expect(firstPedal > 0)

            let second = try await bind(b)
            #expect(second.scoreHash == first.scoreHash && second.planHash == first.planHash)
            #expect(second.audioSequence.midiData == first.audioSequence.midiData)
            #expect(second.performance.pedals.map(\.time) == first.performance.pedals.map(\.time))
            #expect(second.performance.pedals.map(\.value) == first.performance.pedals.map(\.value))
            let secondPose = try await sample(second, at: position)
            #expect(secondPose != firstPose)
            #expect(keys.map { $0.orientation.angle } == heldKeys)
            _ = try await sample(second, at: pedalTime)
            #expect(pedal.orientation.angle == firstPedal)

            let returned = try await bind(a)
            let returnedPose = try await sample(returned, at: position)
            #expect(returnedPose == firstPose)

            try Data("{}".utf8).write(to: bFile, options: .atomic)
            await session.select(b)?.value
            #expect(session.errorMessage != nil && session.program == nil)
            #expect(stage.root.components[RecitalFrameComponent.self] == nil)
            #expect(model.jointTransforms.map(\.matrix) == rest)
            #expect(keys.allSatisfy { $0.orientation.angle == 0 })

            let scoreOnly = try await bind(bare)
            _ = try await scrub(position)
            #expect(!scoreOnly.hasPerformerMotion && !scoreOnly.audioSequence.midiData.isEmpty)
            #expect(model.jointTransforms.map(\.matrix) == rest)
            #expect(keys.contains { $0.orientation.angle > 0 })
        } catch {
            await session.retire()
            throw error
        }
        await session.retire()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_PERFORMANCE_FILE"] != nil))
    func embeddedClipRestoresThePerformerOutsideItsWindowAndKeepsTheFullScore() async throws {
        let env = ProcessInfo.processInfo.environment
        let file = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMANCE_FILE"]))
        let score = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMANCE_SCORE"]))
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let scoreFixture = temporary.appending(path: score.lastPathComponent)
        let performanceFixture = temporary.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: score, to: scoreFixture)
        try FileManager.default.copyItem(at: file, to: performanceFixture)
        let bad = temporary.appending(path: "invalid-envelope.hpperformance")
        try Data("{}".utf8).write(to: bad)
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let choices = try await loader.libraryChoices(for: scoreFixture, songID: UUID(), title: "Reference")
        #expect(choices.count == 2)
        let version = try #require(choices.first(where: { $0.source?.performanceFile == performanceFixture }))
        let suite = "recital-hands-test." + UUID().uuidString
        let settings = try #require(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let session = RecitalSession(loader: loader, initiallyMuted: true, defaults: settings)
        session.setNoteBeamsEnabled(true)
        await session.select(version)?.value
        let program = try #require(session.program)
        let clip = try #require(program.researchMotion)
        #expect(session.positionSeconds == 0)
        // The rendered audio includes the sampler's natural decay after the score.
        #expect(session.durationSeconds >= program.duration)
        #expect(session.durationSeconds - program.duration <= 30)
        #expect(clip.window.upperBound < program.duration)
        let inside = try #require(program.performance.notes.first {
            clip.window.contains($0.attackStart) && clip.window.contains($0.releaseEnd)
        })
        let after = try #require(program.performance.notes.first { $0.time > clip.window.upperBound })
        let stage = try #require(program.stage)
        let runtime = try await session.acquireStage(owner: UUID())
        let model = try #require(runtime.models.first)
        // A clip may start at time zero with a pose different from the stage rest pose.
        let restPose = model.jointTransforms.map(\.matrix)
        let id = session.spatialProgramID
        try runtime.bind(program, id: id, at: 0)
        session.spatialState = .open
        let spec = try #require(stage.geometry.keys.first { $0.midi == after.midi })
        let key = try #require(runtime.root.findEntity(named: spec.node))
        let restAngle = key.orientation.angle
        func seekAndSample(_ seconds: Double) async throws {
            session.seek(to: seconds)
            let clock = ContinuousClock()
            let end = clock.now + .seconds(5)
            while clock.now < end {
                runtime.requestFrame()
                try await Task.sleep(for: .milliseconds(10))
                if abs(runtime.metrics.lastMusicSeconds - seconds) < 0.001 { return }
            }
            Issue.record("Stage did not reach seek time \(seconds)")
        }
        do {
            try await seekAndSample((inside.time + inside.release) / 2)
            #expect(model.jointTransforms.map(\.matrix) != restPose)
            let original = session.positionSeconds
            session.setPlaybackRate(.half)
            let clock = ContinuousClock()
            let rateDeadline = clock.now + .seconds(3)
            while session.isBusy, clock.now < rateDeadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(!session.isBusy && session.playbackRate == .half)
            let framing = try #require(runtime.handsFraming)
            let content = try #require(runtime.performer?.parent)
            let rig = RecitalCameraRig()
            rig.connect(head: nil, stage: content, handsFraming: framing, viewpoint: .audience)
            for _ in 1...2 {
                #expect(rig.select(.handsFront))
                runtime.setHandsFront(true)
                #expect(session.positionSeconds == original)
                let beams = try #require(runtime.root.findEntity(named: "RecitalNoteBeams"))
                #expect(beams.components[OpacityComponent.self] == nil)
                #expect(rig.select(.audience))
                runtime.setHandsFront(false)
                #expect(session.positionSeconds == original && session.playbackRate == .half)
            }
            try await seekAndSample((after.time + after.release) / 2)
            #expect(model.jointTransforms.map(\.matrix) == restPose)
            #expect(abs(key.orientation.angle - restAngle - spec.maxAngle) < 0.00001)
            try await seekAndSample(0)
            #expect(abs(key.orientation.angle - restAngle) < 0.00001)
            #expect(session.errorMessage == nil && session.spatialError == nil)
            let input = RecitalCameraInputView(rig: rig, viewpoint: .audience, togglePlayback: {},
                seekPlayback: { session.seek(by: $0) })
            let left = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\u{f702}",
                charactersIgnoringModifiers: "\u{f702}", isARepeat: false, keyCode: 123))
            let right = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\u{f703}",
                charactersIgnoringModifiers: "\u{f703}", isARepeat: false, keyCode: 124))
            func waitForAudio() async throws {
                let deadline = clock.now + .seconds(3)
                while session.isBusy, clock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                try #require(!session.isBusy)
            }

            input.keyDown(with: left)
            try await waitForAudio()
            #expect(session.positionSeconds == 0 && !session.isPlaying)
            input.keyDown(with: right)
            try await waitForAudio()
            #expect(abs(session.positionSeconds - 5) < 1.0 / 44_100 && !session.isPlaying)
            session.togglePlayback()
            try await waitForAudio()
            #expect(session.isPlaying)
            input.keyDown(with: right)
            try await waitForAudio()
            #expect((10...10.8).contains(session.positionSeconds) && session.isPlaying)
            session.togglePlayback()
            try await waitForAudio()
            try await seekAndSample(session.durationSeconds - 1)
            input.keyDown(with: right)
            try await waitForAudio()
            #expect(session.positionSeconds == session.durationSeconds && !session.isPlaying)
        } catch {
            await session.retire()
            throw error
        }
        await session.retire()
    }
}
