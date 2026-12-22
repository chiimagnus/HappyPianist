import PianoPerformance
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalPlayingHandFormTests {
    private typealias A = RecitalEventMotion
    private typealias V = SIMD3<Double>

    @Test func palmCalibrationMeasuresSkinRatherThanKnuckleAxes() throws {
        let knuckles: [V] = [[0.033, 0, -0.058], [0.011, 0, -0.063],
                             [-0.011, 0, -0.063], [-0.033, 0, -0.058]]
        let points: [V] = (-5...5).flatMap { x in
            (1...9).flatMap { z in
                [-0.004, 0.004].map { V(Double(x) * 0.006, $0, -Double(z) * 0.006) }
            }
        }
        let tilt = simd_quatd(angle: 0.38, axis: V(0, 0, 1))
        let flat = try A.PlayingHandForm(wrist: .zero, knuckles: knuckles, palm: points)
        let rolled = try A.PlayingHandForm(wrist: .zero, knuckles: knuckles, palm: points.map(tilt.act))
        #expect(simd_dot(flat.normal, V(0, 1, 0)) > 0.99)
        #expect(simd_dot(flat.normal, rolled.normal) < 0.96)
        #expect(simd_dot(rolled.normal, tilt.act(flat.normal)) > 0.98)
    }

    @Test func linQiuPalmCalibrationUsesTheCoveredPalmRatherThanWristSideSamples() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        for hand in try engine.eventHands() {
            let index = hand.digits[1].pivots[0]
            let little = hand.digits[4].pivots[0]
            let along = (index + little) * 0.5 - hand.wrist
            var anatomicalNormal = simd_normalize(simd_cross(along, index - little))
            if simd_dot(anatomicalNormal, -A.down) < 0 { anatomicalNormal = -anatomicalNormal }
            #expect(simd_dot(hand.form.normal, anatomicalNormal) > cos(.pi / 6))
            #expect(simd_dot(hand.form.forward, simd_normalize(along)) > 0.85)
            #expect(abs(simd_dot(hand.form.normal, hand.form.forward)) < 1e-10)
        }
    }

    @Test func bothNativePalmsCanImproveTheirPlaneWithoutDrivingTheFingers() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        #expect(hands.count == 2)
        for hand in hands {
            var pose = A.State()
            pose.x[4] = hand.left ? 0.24 : -0.24
            pose.refreshArm(hand)
            let goal = A.Goal(t: 0, blackFront: 0, whiteTop: 0, blackTop: 0,
                              targets: Array(repeating: nil, count: 5), anchor: false,
                              seed: pose, nominal: pose.p, carry: 0, transport: false,
                              bearingInterval: nil)
            var update = A.PalmUpdate()
            update.reset(.zero)
            hand.form.present(hand, A.ArmFrame(hand, pose.x), goal, nil, &update)
            let change = update.step(hand, pose)
            let before = hand.form.orientationLoss(pose.q, goal)
            for axis in 0..<7 { pose.x[axis] += change[axis] * 0.5 }
            pose.limit(hand)
            pose.refreshArm(hand)
            #expect(hand.form.orientationLoss(pose.q, goal) < before)
            #expect((7..<27).allSatisfy { pose.x[$0] == 0 })
        }
    }

    @Test func nativeFingerArchMeasuresCurvatureAndPadDropIndependently() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        for (side, hand) in try engine.eventHands().enumerated() {
            let digit = 2
            let landmarks = try #require(hand.digits[digit].arch)
            let first = 7 + digit * 4
            func observe(_ pose: A.State) throws -> A.FingerMaterialArch.Measure {
                try #require(landmarks.measure(pose.forward(hand, digit),
                    forward: pose.q.act(hand.form.forward), normal: pose.q.act(hand.form.normal)))
            }
            var straight = A.State()
            straight.limit(hand)
            var relaxed = straight
            relaxed.x[first] = 0.18
            relaxed.x[first + 2] = 0.30
            relaxed.x[first + 3] = 0.16
            let restDigit = try observe(straight)
            let curvedDigit = try observe(relaxed)
            let nativeHand = RecitalSkinSurface.Hand.allCases[side]
            let pad = try #require(engine.pads.first { $0.hand == nativeHand && $0.finger == digit + 1 })
            func nativeDrop(_ pose: A.State) throws -> Double {
                var values = Array(repeating: 0.0, count: engine.parameters.count)
                for j in 0..<27 { values[side * 27 + j] = pose.x[j] }
                let worlds = try engine.kinematics.pose(values: values, points: []).worldMatrices
                let skin = try engine.rig.skin.deform(engine.rig.nativePose(worlds: worlds))
                let down = -pose.q.act(hand.form.normal)
                return try #require(pad.vertices.map {
                    simd_dot(V(skin[$0.part].positions[$0.index]) - pose.p, down)
                }.max())
            }
            let lowerRest = try nativeDrop(straight)
            let lowerCurved = try nativeDrop(relaxed)
            #expect(lowerCurved > lowerRest)
            #expect(curvedDigit.rise > restDigit.rise)
            #expect(curvedDigit.drop > restDigit.drop)
            #expect(restDigit.deficit(to: curvedDigit) ==
                SIMD2(curvedDigit.rise - restDigit.rise, curvedDigit.drop - restDigit.drop))
            #expect(curvedDigit.deficit(to: restDigit) == SIMD2.zero)

            // A real transfer reorients the hand without itself flattening
            // or curling its unoccupied fingers.
            relaxed.x[0] = 0.13
            relaxed.x[2] = -0.12
            relaxed.x[3] = 0.20
            relaxed.x[5] = -0.16
            relaxed.refreshArm(hand)
            let transferred = try observe(relaxed)
            // Bind axes originate in Float; a rigid pose may differ by
            // nanometres, not by a visible change in the hand shape.
            #expect(abs(transferred.drop - curvedDigit.drop) < 1e-7)
            #expect(abs(transferred.rise - curvedDigit.rise) < 1e-7)
        }
    }

    @Test func passiveFingerFitUsesTheLocalReferenceArchAndCannotChangeItsPalm() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        for hand in try engine.eventHands() {
            var palm = A.State()
            palm.limit(hand)
            var reference = palm
            reference.setDigitAngles(.init(0.18, 0, 0.30, 0.16), for: 2)
            var tiltedReference = reference
            tiltedReference.x[2] = 0.30
            tiltedReference.x[5] = -0.35
            tiltedReference.limitArm(hand)

            func fit(_ shape: A.State) throws -> A.State {
                let goal = A.Goal(t: 0, blackFront: 0, whiteTop: 0, blackTop: 0,
                    targets: Array(repeating: nil, count: 5), anchor: false,
                    seed: shape, nominal: palm.p, carry: 0, transport: false, bearingInterval: nil)
                return try A.fingerPose(hand, goal, palm, shape, steps: 8)
            }
            let baseline = try fit(reference)
            let tilted = try fit(tiltedReference)
            #expect(baseline.digitAngles(2) != palm.digitAngles(2))
            #expect(simd_length(tilted.digitAngles(2) - baseline.digitAngles(2)) < 1e-10)
            #expect(tilted.p == palm.p)
            #expect(tilted.q.vector == palm.q.vector)
            #expect((0..<7).allSatisfy { tilted.x[$0] == palm.x[$0] })
        }
    }

    @Test func anAlreadySupportingHandKeepsItsOwnReferenceIfUsualArticulationCannotContinue() async throws {
        typealias G = RecitalNativeMotionGeneration
        let stage = try await RecitalStageResources.bundled()
        let engine = try await G.Engine.capture(stage: stage)
        let hands = try engine.eventHands()
        let begin = 0.075, end = 0.127, dt = end - begin
        let clock = [begin, end]
        let prior = hands.map { hand in
            var state = A.State()
            state.setDigitAngles(.init(0.17, 0, 0.28, 0.13), for: 2)
            state.limit(hand)
            return state
        }
        let goals = try prior.enumerated().map { side, current in
            let hand: RecitalSkinSurface.Hand = side == 0 ? .left : .right
            let key = RecitalMotionKey(stage.geometry.keys[(side == 0 ? 48 : 69) - 21])
            let midi = side == 0 ? 48 : 69
            let note = try G.Event(id: "held-\(side)", attackEventIDs: ["held-\(side)"], midi: midi, hand: hand,
                                   finger: 4, start: 0, strike: 0.035, release: 0.3, end: 0.345)
            let cap = try A.ContactCap(engine.keyboard.keys[midi - 21])
            let turn = A.Q(angle: Double(cap.angle), axis: A.keyAxis)
            let approaching = try G.Event(id: "next-\(side)", attackEventIDs: ["next-\(side)"], midi: midi + 4, hand: hand,
                                          finger: 5, start: 0.19, strike: 0.225, release: 0.4, end: 0.445)
            let nextKey = RecitalMotionKey(stage.geometry.keys[approaching.midi - 21])
            let nextCap = try A.ContactCap(engine.keyboard.keys[approaching.midi - 21])
            var form = current
            form.setDigitAngles(.init(0.31, 0, 0.52, 0.34), for: 2)
            form.limit(hands[side])
            return clock.map { time in
                let held = A.Target(event: note, key: key, cap: cap, turn: turn, weight: 1,
                    center: key.restingContact(finger: note.finger), normal: turn.act(-A.down), phase: 0,
                    duty: note.handDuty(at: time), followsRearm: false)
                let pending = A.Target(event: approaching, key: nextKey, cap: nextCap,
                    turn: A.Q(angle: 0, axis: A.keyAxis), weight: 1,
                    center: nextKey.restingContact(finger: approaching.finger), normal: -A.down,
                    phase: approaching.start - time, duty: approaching.handDuty(at: time), followsRearm: false)
                return A.Goal(t: time, blackFront: 0, whiteTop: 0, blackTop: 0,
                    targets: [nil, nil, nil, held, nil], anchor: time == end, seed: form,
                    nominal: current.p, carry: 0, transport: false, bearingInterval: nil, upcoming: [pending])
            }
        }
        let initial = A.Sample(time: begin, values: prior.flatMap { state in (0..<27).map { state.x[$0] } })
        var continued = [Double](), ordinary = [Double]()
        for (side, hand) in hands.enumerated() {
            let current = prior[side], goal = goals[side][1]
            let continuation = try A.fingerPose(hand, goal, current, current, steps: 8)
            let restarted = try A.fingerPose(hand, goal, current, goal.seed, steps: 8)
            let measured = A.connectedFingers(from: current, toward: continuation, over: dt)
            let old = A.connectedFingers(from: current, toward: restarted, over: dt)
            #expect(measured.digitAngles(2) != old.digitAngles(2))
            continued.append(contentsOf: (0..<27).map { measured.x[$0] })
            ordinary.append(contentsOf: (0..<27).map { old.x[$0] })
        }
        let usual = try A.author(hands, goals, clock, continuing: initial, evidence: { _, after in
            #expect(after.values != continued)
            return after.values == ordinary ? nil : .outgoingPose
        }, checkBudget: {})
        #expect(usual.last?.values == ordinary)
        let recovered = try A.author(hands, goals, clock, continuing: initial, evidence: { _, after in
            after.values == continued ? nil : .outgoingPose
        }, checkBudget: {})
        #expect(recovered.last?.values == continued)
    }

    @Test func aReturningFingerUsesTheClosedNeighborNotTheProjectedCap() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let keyboard = engine.keyboard
        let depths = Array(repeating: Float(0), count: 88)
        let deck = try #require(try A.PassiveKeyDeck.frames(keyboard, depths: [depths], checkBudget: {}).first)
        let raised = try keyboard.posedKey(midi: 61, depth: 0)
        let bounds = raised.surface.maximum - raised.surface.minimum
        // Find original closed material outside the black key's playing plateau.
        var sample: V?
        search: for x in [0.05, 0.10, 0.90, 0.95] {
            for y in [0.25, 0.45, 0.65] {
                for z in [0.10, 0.30, 0.50, 0.70, 0.85] {
                    let p = raised.surface.minimum + V(x, y, z) * bounds
                    let distance = try raised.surface.signedDistance(to: p)
                    if distance.isInside, distance.gradient.y >= 0, try raised.cap.verticalContact(at: p) == nil {
                        sample = p
                        break search
                    }
                }
            }
        }
        let bodyPoint = try #require(sample)
        let wanted = try raised.surface.signedDistance(to: bodyPoint)
        let exit = try #require(try deck.returnExit([bodyPoint], excluding: 60))
        #expect(exit.direction == wanted.gradient)
        #expect(exit.distance == -wanted.signedDistanceMeters)
        #expect(try deck.returnExit([bodyPoint], excluding: 61) == nil)

        var lowSample: V?
        bottom: for x in [0.3, 0.5, 0.7] {
            for z in [0.3, 0.5, 0.7] {
                for y in [0.02, 0.06, 0.10] {
                    let p = raised.surface.minimum + V(x, y, z) * bounds
                    let near = try raised.surface.signedDistance(to: p)
                    guard near.isInside, near.gradient.y < 0 else { continue }
                    let insideNeighbor = try deck.resting.contains { key in
                        guard key.midi != 61 else { return false }
                        return try key.surface.signedDistance(to: p).isInside
                    }
                    if !insideNeighbor {
                        lowSample = p
                        break bottom
                    }
                }
            }
        }
        let insideBelow = try #require(lowSample)
        #expect(try deck.returnExit([insideBelow], excluding: 60) == nil)
    }

    @Test func passiveFingerClearanceUsesTheFiniteCapAndFollowsKeyDepth() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        let keyboard = engine.keyboard
        let rest = Array(repeating: Float(0), count: 88)
        var pressed = rest
        pressed[60 - 21] = 1
        pressed[61 - 21] = 0.5
        let frames = try A.PassiveKeyDeck.frames(keyboard, depths: [rest, pressed, rest], checkBudget: {})
        let white = try keyboard.posedKey(midi: 60, depth: 0).cap
        let black = try keyboard.posedKey(midi: 61, depth: 0).cap
        let z = (black.minimum.z + black.maximum.z) / 2
        func under(_ cap: PianoContactGeometry.KeyCap) -> V {
            V((cap.minimum.x + cap.maximum.x) / 2, white.minimum.y - 0.015, z)
        }
        let whitePoint = under(white)
        let blackPoint = under(black)
        let clearance = 0.006
        let whiteRest = try #require(try white.verticalContact(at: whitePoint))
        let blackRest = try #require(try black.verticalContact(at: blackPoint))
        let whiteLift = try #require(try frames[0].clearance(of: [whitePoint], preferred: clearance))
        let blackLift = try #require(try frames[0].clearance(of: [blackPoint], preferred: clearance))
        #expect(abs(whiteLift.lift - (clearance - whiteRest.signedVerticalGapMeters)) < 1e-8)
        #expect(abs(blackLift.lift - (clearance - blackRest.signedVerticalGapMeters)) < 1e-8)
        #expect(blackLift.lift - whiteLift.lift > 0.005)
        // The white point is lower in world space, yet the higher point
        // on the same pad is the one obstructed by the raised black key.
        let raisedPoint = blackPoint + V(0, 0.002, 0)
        let across = try #require(try frames[0].clearance(of: [whitePoint, raisedPoint], preferred: clearance))
        #expect(across.point == 1)
        #expect(abs(across.lift - (blackLift.lift - 0.002)) < 1e-8)
        let unoccupied = V(whitePoint.x, 0, white.maximum.z + 0.01)
        #expect(try frames[0].clearance(of: [unoccupied], preferred: clearance) == nil)
        let alreadyClear = V(whitePoint.x, whiteRest.point.y + 0.012, z)
        #expect(try frames[0].clearance(of: [alreadyClear], preferred: clearance) == nil)

        for (midi, point) in [(60, whitePoint), (61, blackPoint)] {
            let liveCap = try keyboard.posedKey(midi: midi, depth: pressed[midi - 21]).cap
            let live = try #require(try liveCap.verticalContact(at: point))
            let lift = try #require(try frames[1].clearance(of: [point], preferred: clearance))
            #expect(abs(lift.lift - (clearance - live.signedVerticalGapMeters)) < 1e-8)
            #expect(lift.gradient == live.gradient)
            let again = try #require(try frames[2].clearance(of: [point], preferred: clearance))
            let original = try #require(try frames[0].clearance(of: [point], preferred: clearance))
            #expect(again.lift == original.lift)
            #expect(lift.lift < original.lift)
        }
    }
}
