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
}
