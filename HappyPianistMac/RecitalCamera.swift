import RealityKit
import simd
import SwiftUI

/// Front study view uses the calibrated keyboard, looking from the piano's far side.
struct RecitalHandsFraming {
    let eye: SIMD3<Float>
    let target: SIMD3<Float>
}

struct RecitalCamera: View {
    enum Viewpoint: String, CaseIterable {
        case firstPerson = "第一人称"
        case audience = "观众视角"
        case handsFront = "正面看手"
    }

    let root: Entity
    let stage: Entity
    let head: RecitalHeadCamera?
    let viewpoint: Viewpoint
    let handsFraming: RecitalHandsFraming?
    let togglePlayback: () -> Void
    let seekPlayback: (Double) -> Void
    @State private var rig = RecitalCameraRig()

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.add(root)
            content.add(rig.camera)
            rig.connect(head: head, stage: stage, handsFraming: handsFraming, viewpoint: viewpoint)
            rig.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak cameraRig = rig] event in
                cameraRig?.advance(seconds: Float(event.deltaTime))
            }
        }
        .overlay {
            RecitalCameraInput(rig: rig, viewpoint: viewpoint, togglePlayback: togglePlayback, seekPlayback: seekPlayback)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onDisappear { rig.disconnect() }
    }
}

@MainActor
final class RecitalCameraRig {
    let camera: PerspectiveCamera
    var subscription: EventSubscription?
    var flight = RecitalFlight()

    private let freeNear: Float
    private let freeFieldOfViewOrientation: CameraFieldOfViewOrientation
    private var handsFraming: RecitalHandsFraming?
    private var head: RecitalHeadCamera?
    private var audience = Transform.identity
    private var viewpoint = RecitalCamera.Viewpoint.firstPerson
    private var followsHead = true
    private var zoom: Float = 1

    init() {
        let camera = PerspectiveCamera()
        self.camera = camera
        freeNear = camera.camera.near
        freeFieldOfViewOrientation = camera.camera.fieldOfViewOrientation
    }

    func connect(head: RecitalHeadCamera?, stage: Entity, handsFraming: RecitalHandsFraming?, viewpoint: RecitalCamera.Viewpoint = .firstPerson) {
        self.head = head
        self.handsFraming = handsFraming
        self.viewpoint = viewpoint == .firstPerson && head == nil ? .audience : viewpoint
        let keyboard = stage.findEntity(named: "key_60")?.visualBounds(relativeTo: stage).center
            ?? stage.visualBounds(relativeTo: stage).center
        let target = keyboard + [0, 0.23, 0.10]
        camera.look(at: target, from: target + [1.48, 0.12, 0.32], relativeTo: stage)
        audience = camera.transform
        frameViewpoint()
    }

    func disconnect() {
        subscription?.cancel()
        subscription = nil
        head = nil
        flight.held.removeAll()
    }

    func setZoom(_ zoom: Float) {
        self.zoom = min(3.5, max(0.75, zoom))
        let halfFieldOfView: Float = viewpoint == .firstPerson ? 36 : (viewpoint == .handsFront ? 24 : 21)
        camera.camera.fieldOfViewInDegrees = 2 * atan(tan(halfFieldOfView * .pi / 180) / self.zoom) * 180 / .pi
    }

    func magnify(by amount: Float) {
        setZoom(zoom * (1 + amount))
    }

    func advance(seconds: Float) {
        if followsHead, let head { camera.transform = head.worldTransform }
        guard !flight.held.isEmpty else { return }
        let offset = flight.displacement(relativeTo: camera.orientation, seconds: seconds)
        guard offset != .zero else { return }
        takeControl()
        camera.position += offset
    }

    func turn(horizontal: Float, vertical: Float) {
        if followsHead, let head { camera.transform = head.worldTransform }
        takeControl()
        camera.orientation = flight.turned(camera.orientation, horizontal: horizontal, vertical: vertical)
    }

    @discardableResult
    func select(_ viewpoint: RecitalCamera.Viewpoint) -> Bool {
        guard self.viewpoint != viewpoint, viewpoint != .firstPerson || head != nil else { return false }
        self.viewpoint = viewpoint
        frameViewpoint()
        return true
    }

    private func frameViewpoint() {
        flight.held.removeAll()
        followsHead = viewpoint == .firstPerson
        camera.camera.near = followsHead ? 0.055 : freeNear
        camera.camera.fieldOfViewOrientation = viewpoint == .handsFront ? .horizontal : freeFieldOfViewOrientation
        setZoom(1)
        if followsHead {
            if let head { camera.transform = head.worldTransform }
        } else if viewpoint == .handsFront, let handsFraming {
            camera.look(at: handsFraming.target, from: handsFraming.eye, relativeTo: nil)
        } else {
            camera.transform = audience
        }
    }

    private func takeControl() {
        if followsHead { camera.camera.near = freeNear }
        followsHead = false
    }
}

struct RecitalFlight {
    enum Direction {
        case forward, backward, left, right, down, up
    }

    var held: [UInt16: Direction] = [:]

    private func heading(relativeTo orientation: simd_quatf) -> simd_quatf {
        let forward = orientation.act([0, 0, -1])
        return simd_quatf(angle: atan2(-forward.x, -forward.z), axis: [0, 1, 0])
    }

    func turned(_ orientation: simd_quatf, horizontal: Float, vertical: Float) -> simd_quatf {
        let pitch = asin(min(1, max(-1, orientation.act([0, 0, -1]).y)))
        let nextPitch = min(1.55, max(-1.55, pitch - vertical * 0.004))
        let right = heading(relativeTo: orientation).act([1, 0, 0])
        return simd_normalize(simd_quatf(angle: -horizontal * 0.004, axis: [0, 1, 0])
            * simd_quatf(angle: nextPitch - pitch, axis: right) * orientation)
    }

    func displacement(relativeTo orientation: simd_quatf, seconds: Float) -> SIMD3<Float> {
        func axis(_ positive: Direction, _ negative: Direction) -> Float {
            (held.values.contains(positive) ? 1 : 0) - (held.values.contains(negative) ? 1 : 0)
        }
        let direction: SIMD3<Float> = [axis(.right, .left), axis(.up, .down), axis(.backward, .forward)]
        let distance = 1.4 * min(max(0, seconds), 0.05)
        return heading(relativeTo: orientation).act(direction) * (distance / max(1, simd_length(direction)))
    }
}
