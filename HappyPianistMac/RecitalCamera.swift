import RealityKit
import simd
import SwiftUI

struct RecitalCamera: View {
    enum Angle: String, CaseIterable {
        case stage = "全景"
        case firstPerson = "第一人称"
        case keys = "俯视"
    }

    let root: Entity
    let head: RecitalHeadCamera?
    let angle: Angle
    let noteBeamsEnabled: Bool
    @Environment(\.appearsActive) private var active
    @FocusState private var focused: Bool
    @State private var rig = RecitalCameraRig()
    @State private var zoom = 1.0
    @GestureState private var magnification = 1.0

    var body: some View {
        GeometryReader { geometry in
            RealityView { content in
                content.camera = .virtual
                content.add(root)
                content.add(rig.camera)
                rig.connect(root: root)
                rig.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak cameraRig = rig] event in
                    cameraRig?.advance(seconds: Float(event.deltaTime))
                }
            } update: { _ in
                rig.frame(angle: angle, head: head, beams: noteBeamsEnabled,
                          aspect: Float(geometry.size.width / max(1, geometry.size.height)),
                          zoom: Float(clamp(zoom * magnification)))
            }
        }
        .contentShape(Rectangle())
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat, .up]) { press in
            guard active, let direction = RecitalFlight.Direction(press.key) else { return .ignored }
            let key = press.key.character.lowercased()
            if press.phase == .up {
                rig.flight.held.removeValue(forKey: key)
            } else {
                guard press.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
                if press.phase == .down { rig.flight.held[key] = direction }
            }
            return .handled
        }
        .onKeyPress(.escape) {
            zoom = 1
            rig.restore()
            return .handled
        }
        .gesture(MagnifyGesture()
            .updating($magnification) { gesture, value, _ in value = gesture.magnification }
            .onEnded { zoom = clamp(zoom * $0.magnification) })
        .simultaneousGesture(DragGesture(minimumDistance: 1)
            .onChanged { value in
                guard active else { return }
                focused = true
                rig.turn(translation: value.translation)
            }
            .onEnded { _ in rig.lastDrag = .zero })
        .onTapGesture(count: 2) { zoom = 1 }
        .simultaneousGesture(TapGesture().onEnded { focused = true })
        .onChange(of: angle, initial: true) {
            zoom = 1
            focused = true
        }
        .onChange(of: focused && active) { _, receivingInput in
            if !receivingInput { rig.clearInput() }
        }
        .onDisappear { rig.disconnect() }
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        min(3.5, max(0.75, value))
    }
}

@MainActor
final class RecitalCameraRig {
    let camera = PerspectiveCamera()
    var subscription: EventSubscription?
    var flight = RecitalFlight()
    var lastDrag = CGSize.zero

    private var stageTarget = SIMD3<Float>.zero
    private var keyTarget: SIMD3<Float>?
    private var tracking: RecitalHeadCamera?
    private var angle: RecitalCamera.Angle?
    private var preset = Transform.identity
    private var manual: Transform?
    private lazy var defaultNear = camera.camera.near

    func connect(root: Entity) {
        stageTarget = root.visualBounds(relativeTo: nil).center - [0, 0.12, 0]
        if let middleC = root.findEntity(named: "key_60") {
            let key = middleC.visualBounds(relativeTo: nil)
            keyTarget = [key.center.x, key.max.y, key.center.z]
        }
    }

    func disconnect() {
        subscription?.cancel()
        subscription = nil
        tracking = nil
        angle = nil
        manual = nil
        clearInput()
    }

    func clearInput() {
        flight.held.removeAll()
        lastDrag = .zero
    }

    func frame(angle: RecitalCamera.Angle, head: RecitalHeadCamera?,
               beams: Bool, aspect: Float, zoom: Float)
    {
        if angle != self.angle {
            self.angle = angle
            manual = nil
            clearInput()
        }

        let near = defaultNear
        tracking = angle == .firstPerson ? head : nil
        if tracking == nil { frameExterior(angle: angle, beams: beams, aspect: aspect) }
        let halfFOV: Float = tracking == nil ? 21 : 36
        camera.camera.near = tracking != nil && manual == nil ? 0.055 : near
        camera.camera.fieldOfViewInDegrees = 2 * atan(tan(halfFOV * .pi / 180) / zoom) * 180 / .pi
        camera.transform = manual ?? base
    }

    private var base: Transform {
        tracking?.worldTransform ?? preset
    }

    private func frameExterior(angle: RecitalCamera.Angle, beams: Bool, aspect: Float) {
        let target: SIMD3<Float>
        let offset: SIMD3<Float>
        if angle == .keys, let keyTarget {
            target = keyTarget + (beams ? [0, 0.06, -0.045] : [0, 0.04, 0])
            offset = beams ? [0, 1.31, 0.39] : [0, 1.45, 0.12]
        } else {
            target = stageTarget
            offset = [3.45, 1.3, 1.35]
        }
        camera.look(at: target, from: target + offset * max(1, 1.5 / max(0.5, aspect)), relativeTo: nil)
        preset = camera.transform
    }

    func advance(seconds: Float) {
        if !flight.held.isEmpty {
            var transform = manual ?? base
            let offset = flight.displacement(relativeTo: transform.rotation, seconds: seconds)
            if offset != .zero {
                transform.translation += offset
                takeControl(transform)
                return
            }
        }
        if manual == nil, let tracking { camera.transform = tracking.worldTransform }
    }

    func turn(translation: CGSize) {
        var transform = manual ?? base
        let horizontal = Float(translation.width - lastDrag.width)
        let vertical = Float(translation.height - lastDrag.height)
        transform.rotation = flight.turned(transform.rotation, horizontal: horizontal, vertical: vertical)
        lastDrag = translation
        takeControl(transform)
    }

    func restore() {
        manual = nil
        clearInput()
        camera.camera.near = tracking == nil ? defaultNear : 0.055
        camera.transform = base
    }

    private func takeControl(_ transform: Transform) {
        if manual == nil { camera.camera.near = defaultNear }
        manual = transform
        camera.transform = transform
    }
}

struct RecitalFlight {
    enum Direction: Hashable {
        case forward, backward, left, right, down, up

        init?(_ key: KeyEquivalent) {
            switch key {
            case "w", "W", .upArrow: self = .forward
            case "s", "S", .downArrow: self = .backward
            case "a", "A", .leftArrow: self = .left
            case "d", "D", .rightArrow: self = .right
            case "q", "Q": self = .down
            case "e", "E": self = .up
            default: return nil
            }
        }
    }

    var held: [String: Direction] = [:]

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
