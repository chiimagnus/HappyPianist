import RealityKit
import simd
import SwiftUI

struct RecitalCamera: View {
    let root: Entity
    let head: RecitalHeadCamera
    let resetID: Int
    let togglePlayback: () -> Void
    @State private var rig = RecitalCameraRig()

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.add(root)
            content.add(rig.camera)
            rig.connect(head: head)
            rig.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak cameraRig = rig] event in
                cameraRig?.advance(seconds: Float(event.deltaTime))
            }
        }
        .overlay {
            RecitalCameraInput(rig: rig, resetID: resetID, togglePlayback: togglePlayback)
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
    private var head: RecitalHeadCamera?
    private var followsHead = true
    private var zoom: Float = 1

    init() {
        let camera = PerspectiveCamera()
        self.camera = camera
        freeNear = camera.camera.near
    }

    func connect(head: RecitalHeadCamera) {
        self.head = head
        restore()
    }

    func disconnect() {
        subscription?.cancel()
        subscription = nil
        head = nil
        flight.held.removeAll()
    }

    func setZoom(_ zoom: Float) {
        self.zoom = min(3.5, max(0.75, zoom))
        camera.camera.fieldOfViewInDegrees = 2 * atan(tan(36 * .pi / 180) / self.zoom) * 180 / .pi
    }

    func magnify(by amount: Float) {
        setZoom(zoom * (1 + amount))
    }

    func advance(seconds: Float) {
        guard let head else { return }
        if followsHead { camera.transform = head.worldTransform }
        guard !flight.held.isEmpty else { return }
        let offset = flight.displacement(relativeTo: camera.orientation, seconds: seconds)
        guard offset != .zero else { return }
        takeControl()
        camera.position += offset
    }

    func turn(horizontal: Float, vertical: Float) {
        guard let head else { return }
        if followsHead { camera.transform = head.worldTransform }
        takeControl()
        camera.orientation = flight.turned(camera.orientation, horizontal: horizontal, vertical: vertical)
    }

    func restore() {
        flight.held.removeAll()
        followsHead = true
        camera.camera.near = 0.055
        setZoom(1)
        if let head { camera.transform = head.worldTransform }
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
