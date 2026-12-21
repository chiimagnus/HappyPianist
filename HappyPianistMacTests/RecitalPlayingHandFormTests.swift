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
            var update = A.Update()
            update.reset(.zero)
            hand.form.present(hand, A.ArmFrame(hand, pose.x), goal, nil, &update)
            let change = update.step(hand, pose)
            let before = hand.form.orientationLoss(pose.q, goal)
            for axis in 0..<7 { pose.x[axis] += change[axis] * 0.5 }
            pose.limit(hand)
            pose.refreshArm(hand)
            #expect(hand.form.orientationLoss(pose.q, goal) < before)
            #expect((7..<27).allSatisfy { change[$0] == 0 })
        }
    }

    @Test func nativeFingerArcDistinguishesAnOpenHandFromAFlatFingerWithoutDependingOnTheArm() async throws {
        let stage = try await RecitalStageResources.bundled()
        let engine = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
        for hand in try engine.eventHands() {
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
            let flatHand = try observe(straight)
            let curvedDigit = try observe(relaxed)
            #expect(curvedDigit.drop > flatHand.drop)
            #expect(curvedDigit.rise > flatHand.rise)
            #expect(flatHand.deficit(to: curvedDigit).x > 0)
            #expect(flatHand.deficit(to: curvedDigit).y > 0)
            #expect(curvedDigit.deficit(to: flatHand) == .zero)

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
}
