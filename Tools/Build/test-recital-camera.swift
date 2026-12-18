import Foundation
import RealityKit
import simd

@main
enum RecitalCameraConsumer {
    @MainActor
    static func main() async throws {
        precondition(CommandLine.arguments.count == 3, "Expected performer.usdz and piano.usdz paths")
        let performer = try await Entity(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let piano = try await Entity(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
        let root = Entity()
        root.addChild(performer)
        root.addChild(piano)
        precondition(RecitalHeadCamera(performer: Entity()) == nil)
        let head = RecitalHeadCamera(performer: performer)!
        let rig = RecitalCameraRig()
        rig.connect(root: root)
        func frame(_ angle: RecitalCamera.Angle, beams: Bool = false,
                   aspect: Float = 1.5, zoom: Float = 1)
        {
            rig.frame(angle: angle, head: head, beams: beams, aspect: aspect, zoom: zoom)
        }

        frame(.firstPerson)
        let seat = rig.camera.transform
        let fieldOfView = rig.camera.camera.fieldOfViewInDegrees
        let forward = seat.rotation.act([0, 0, -1])
        precondition(seat.translation.y > 1.2 && seat.translation.y < 1.3 && seat.translation.z > 0.23)
        precondition(forward.y < -0.7 && forward.z < -0.4)
        for aspect: Float in [0.4, 1.5, 3] {
            for zoom: Float in [0.75, 1, 3.5] {
                frame(.firstPerson, aspect: aspect, zoom: zoom)
                precondition(rig.camera.transform == seat)
                precondition(abs(rig.camera.camera.fieldOfViewInDegrees - fieldOfView) < 0.001 || zoom != 1)
                precondition((rig.camera.camera.fieldOfViewInDegrees < fieldOfView) == (zoom > 1))
            }
        }

        let model = performer.findEntity(named: "RainPreviewSkeleton") as! ModelEntity
        let restingPose = model.jointTransforms
        var pose = restingPose
        let headIndex = model.jointNames.firstIndex(of: "RainRoot/DEF_Head")!
        let foreheadIndex = model.jointNames.firstIndex {
            $0.hasSuffix("/DEF_Forehead_1_M")
        }!
        pose[foreheadIndex].translation += [0.02, 0.01, 0]
        model.jointTransforms = pose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)
        pose[headIndex].translation += [0.08, 0, 0]
        model.jointTransforms = pose
        rig.advance(seconds: 1 / 60)
        precondition(abs(simd_distance(rig.camera.position, seat.translation) - 0.08) < 0.0001)
        pose[headIndex].rotation *= simd_quatf(angle: 0.25, axis: [0, 1, 0])
        model.jointTransforms = pose
        rig.advance(seconds: 1 / 60)
        precondition(simd_distance(rig.camera.orientation.act([0, 0, -1]), forward) > 0.1)
        model.jointTransforms = restingPose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)

        rig.flight.held = ["w": .forward, "s": .backward]
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)
        pose[headIndex].translation += [0.1, 0, 0]
        model.jointTransforms = pose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == head.worldTransform)
        rig.flight.held = ["d": .right]
        rig.advance(seconds: 1 / 60)
        let manual = rig.camera.transform
        model.jointTransforms = restingPose
        rig.clearInput()
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == manual)
        frame(.firstPerson, zoom: 2)
        precondition(rig.camera.transform == manual)
        rig.restore()
        precondition(rig.camera.transform == seat)

        for angle in RecitalCamera.Angle.allCases {
            frame(angle)
            let preset = rig.camera.position
            rig.flight.held = ["w": .forward, "d": .right, "e": .up]
            for _ in 0 ..< 60 {
                rig.advance(seconds: 1 / 60)
            }
            precondition(abs(simd_distance(rig.camera.position, preset) - 1.4) < 0.0001)
            let released = rig.camera.position
            rig.clearInput()
            rig.advance(seconds: 8)
            precondition(rig.camera.position == released)
            let orientation = rig.camera.orientation
            rig.turn(translation: CGSize(width: 100, height: -30))
            precondition(rig.camera.position == released && rig.camera.orientation != orientation)
            frame(angle, aspect: 2)
            precondition(rig.camera.position == released)
            rig.restore()
            precondition(rig.camera.position == preset)
        }

        frame(.keys)
        let overhead = rig.camera.position
        rig.flight.held = ["q": .down]
        rig.advance(seconds: 0.05)
        precondition(abs(rig.camera.position.y - overhead.y + 0.07) < 0.0001)
        frame(.stage)
        precondition(rig.flight.held.isEmpty)
        frame(.keys, beams: true)
        precondition(simd_distance(rig.camera.position - overhead, [0, -0.12, 0.225]) < 0.0001)
        precondition(performer.isEnabled && model.isEnabled && model.jointTransforms == restingPose)
        print("Recital camera consumer passed: actual skeletal mount, optical zoom, frame input, and preset restore")
    }
}
