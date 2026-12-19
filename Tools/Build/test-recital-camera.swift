import AppKit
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
        let stage = Entity()
        stage.addChild(performer)
        stage.addChild(piano)
        precondition(RecitalHeadCamera(performer: Entity()) == nil)
        let staticRig = RecitalCameraRig()
        staticRig.connect(head: nil, stage: stage, handsFraming: nil)
        precondition(!staticRig.select(.firstPerson))
        let fixedView = staticRig.camera.transform
        staticRig.turn(horizontal: 36, vertical: 12)
        staticRig.flight.held = [13: .forward]
        staticRig.advance(seconds: 1 / 60)
        precondition(staticRig.camera.position != fixedView.translation)
        precondition(staticRig.camera.orientation != fixedView.rotation)

        let head = RecitalHeadCamera(performer: performer)!
        let rig = RecitalCameraRig()
        rig.connect(head: head, stage: stage, handsFraming: nil)
        var playbackToggles = 0
        var seeks: [Double] = []
        let input = RecitalCameraInputView(rig: rig, viewpoint: .firstPerson,
            togglePlayback: { playbackToggles += 1 }, seekPlayback: { seeks.append($0) })

        let seat = rig.camera.transform
        let fieldOfView = rig.camera.camera.fieldOfViewInDegrees
        let forward = seat.rotation.act([0, 0, -1])
        precondition(seat.translation.y > 1.2 && seat.translation.y < 1.3 && seat.translation.z > 0.23)
        let middleKey = piano.findEntity(named: "key_60")!.visualBounds(relativeTo: nil).center
        precondition(simd_dot(forward, simd_normalize(middleKey - seat.translation)) > 0.99999)
        let halfAngle = fieldOfView * .pi / 360
        for name in ["key_43", "key_60", "key_77"] {
            let key = piano.findEntity(named: name)!.visualBounds(relativeTo: nil).center
            let cameraPoint = seat.rotation.inverse.act(key - seat.translation)
            precondition(cameraPoint.z < -rig.camera.camera.near)
            precondition(abs(cameraPoint.y / cameraPoint.z) < tan(halfAngle))
            precondition(abs(cameraPoint.x / cameraPoint.z) < tan(halfAngle))
        }
        for zoom: Float in [0.75, 1, 3.5] {
            rig.setZoom(zoom)
            precondition(rig.camera.transform == seat)
            precondition(abs(rig.camera.camera.fieldOfViewInDegrees - fieldOfView) < 0.001 || zoom != 1)
            precondition((rig.camera.camera.fieldOfViewInDegrees < fieldOfView) == (zoom > 1))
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
        let orientationAgreement = abs(simd_dot(rig.camera.orientation.vector, seat.rotation.vector))
        precondition(abs(orientationAgreement - cos(0.25 / 2)) < 0.0001)
        model.jointTransforms = restingPose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)

        rig.flight.held = [13: .forward, 1: .backward]
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)
        pose[headIndex].translation += [0.1, 0, 0]
        model.jointTransforms = pose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == head.worldTransform)
        rig.flight.held = [2: .right]
        rig.advance(seconds: 1 / 60)
        let manual = rig.camera.transform
        model.jointTransforms = restingPose
        rig.flight.held.removeAll()
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == manual)
        rig.setZoom(2)
        precondition(rig.camera.transform == manual)
        input.select(.firstPerson)
        precondition(rig.camera.transform == manual && rig.camera.camera.fieldOfViewInDegrees < fieldOfView)
        input.select(.audience)
        input.select(.firstPerson)
        precondition(rig.camera.transform == seat)
        precondition(rig.camera.camera.fieldOfViewInDegrees == fieldOfView)

        func pointer(_ type: NSEvent.EventType, _ location: NSPoint, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                               windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }
        func key(_ type: NSEvent.EventType, _ characters: String, code: UInt16,
                 modifiers: NSEvent.ModifierFlags = []) -> NSEvent
        {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: 0,
                             windowNumber: 0, context: nil, characters: characters,
                             charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        }

        input.handleKey(key(.keyDown, "w", code: 13))
        input.mouseDown(with: pointer(.leftMouseDown, .zero))
        input.mouseDragged(with: pointer(.leftMouseDragged, NSPoint(x: 100, y: 30)))
        input.handleKey(key(.keyDown, "d", code: 2))
        let turned = rig.camera.orientation
        precondition(rig.camera.position == seat.translation && turned != seat.rotation)
        rig.advance(seconds: 1 / 60)
        let firstStep = rig.camera.position
        precondition(abs(simd_distance(firstStep, seat.translation) - 1.4 / 60) < 0.0001)
        precondition(rig.camera.orientation == turned)
        input.mouseDragged(with: pointer(.leftMouseDragged, NSPoint(x: 120, y: 45)))
        input.handleKey(key(.keyUp, "d", code: 2))
        rig.advance(seconds: 1 / 60)
        precondition(simd_distance(rig.camera.position, firstStep) > 0 && rig.camera.orientation != turned)
        input.handleKey(key(.keyUp, "w", code: 13))
        let released = rig.camera.position
        let lastPoint = NSPoint(x: 150, y: 60)
        input.mouseDragged(with: pointer(.leftMouseDragged, lastPoint))
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.position == released)
        input.mouseUp(with: pointer(.leftMouseUp, lastPoint))

        rig.magnify(by: 0.5)
        input.mouseDown(with: pointer(.leftMouseDown, .zero, clicks: 2))
        precondition(rig.camera.camera.fieldOfViewInDegrees == fieldOfView && rig.camera.position == released)
        input.handleKey(key(.keyDown, "q", code: 12))
        rig.advance(seconds: 0.05)
        precondition(abs(rig.camera.position.y - released.y + 0.07) < 0.0001)
        let lowered = rig.camera.transform
        precondition(!input.handleKey(key(.keyDown, "\u{1b}", code: 53)))
        precondition(rig.camera.transform == lowered)
        input.select(.audience)
        input.select(.firstPerson)
        precondition(rig.camera.transform == seat)
        input.handleKey(key(.keyDown, "w", code: 13))
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.position != seat.translation)
        input.select(.audience)
        input.select(.firstPerson)
        precondition(rig.flight.held.isEmpty)
        precondition(rig.camera.transform == seat)
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)
        input.handleKey(key(.keyDown, "w", code: 13))
        input.mouseDown(with: pointer(.leftMouseDown, .zero))
        _ = input.resignFirstResponder()
        input.mouseDragged(with: pointer(.leftMouseDragged, lastPoint))
        rig.advance(seconds: 1 / 60)
        precondition(rig.flight.held.isEmpty && rig.camera.transform == seat)
        precondition(input.handleKey(key(.keyDown, " ", code: 49)) && playbackToggles == 1)
        input.keyDown(with: key(.keyDown, "\u{f702}", code: 123))
        input.keyDown(with: key(.keyDown, "\u{f703}", code: 124))
        precondition(seeks == [-5, 5] && rig.flight.held.isEmpty)
        precondition(!input.handleKey(key(.keyDown, "\u{f700}", code: 126)))
        precondition(!input.handleKey(key(.keyDown, "\u{f701}", code: 125)))

        precondition(!input.handleKey(key(.keyDown, "w", code: 13, modifiers: .command)))

        input.select(.audience)
        let audience = rig.camera.transform
        let audienceFieldOfView = rig.camera.camera.fieldOfViewInDegrees
        precondition((1.3 ... 1.7).contains(audience.translation.x) && (0.9 ... 1.35).contains(audience.translation.y))
        precondition(abs(audience.rotation.act([0, 0, -1]).y) < 0.1)
        precondition(audience.rotation.act([0, 0, -1]).x < -0.8)
        precondition(audienceFieldOfView < fieldOfView)
        model.jointTransforms = pose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == audience)
        input.handleKey(key(.keyDown, "w", code: 13))
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform != audience)
        rig.setZoom(2)
        let movedAudience = rig.camera.transform
        input.select(.audience)
        precondition(rig.camera.transform == movedAudience && rig.camera.camera.fieldOfViewInDegrees < audienceFieldOfView)
        input.select(.firstPerson)
        input.select(.audience)
        precondition(rig.camera.transform == audience && rig.camera.camera.fieldOfViewInDegrees == audienceFieldOfView)
        precondition(rig.flight.held.isEmpty)
        input.select(.firstPerson)
        precondition(rig.camera.transform == head.worldTransform && rig.camera.camera.fieldOfViewInDegrees == fieldOfView)
        model.jointTransforms = restingPose
        rig.advance(seconds: 1 / 60)
        precondition(rig.camera.transform == seat)
        precondition(performer.isEnabled && model.isEnabled && model.jointTransforms == restingPose)
        print("Recital camera consumer passed: close audience and skeletal framing, native view switching, zoom, mouse and keys")
    }
}
