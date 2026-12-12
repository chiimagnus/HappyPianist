import RealityKit
import SwiftUI

/// Move the camera, never the calibrated performer or the piano.
struct RecitalCamera: View {
    enum Angle: String, CaseIterable {
        case stage = "全景"
        case hands = "双手"
        case keys = "俯视"
    }

    let root: Entity
    let angle: Angle
    let noteBeamsEnabled: Bool
    @State private var camera = PerspectiveCamera()
    @State private var zoom = 1.0
    @GestureState private var magnification = 1.0

    var body: some View {
        GeometryReader { geometry in
            RealityView { content in
                content.camera = .virtual
                content.add(root)
                content.add(camera)
            } update: { _ in
                let aspect = Float(geometry.size.width / max(1, geometry.size.height))
                frameScene(aspect: max(0.5, aspect), zoom: Float(clamp(zoom * magnification)))
            }
        }
        .gesture(MagnifyGesture()
            .updating($magnification) { gesture, value, _ in value = gesture.magnification }
            .onEnded { zoom = clamp(zoom * $0.magnification) })
        .onChange(of: angle) { zoom = 1 }
        .onTapGesture(count: 2) { zoom = 1 }
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        min(3.5, max(0.75, value))
    }

    private func frameScene(aspect: Float, zoom: Float) {
        let target: SIMD3<Float>
        let offset: SIMD3<Float>
        switch angle {
        case .stage:
            let bounds = root.visualBounds(relativeTo: nil)
            target = bounds.center - [0, 0.12, 0]
            offset = [3.45, 1.3, 1.35]
        case .hands, .keys:
            guard let middleC = root.findEntity(named: "key_60") else { return }
            let key = middleC.visualBounds(relativeTo: nil)
            // A vertical beam seen end-on collapses to a dot. Keep its full run in the overhead view.
            if angle == .keys && noteBeamsEnabled {
                target = [key.center.x, key.max.y + 0.06, key.center.z - 0.045]
                offset = [0, 1.31, 0.39]
            } else {
                target = [key.center.x, key.max.y + 0.04, key.center.z]
                offset = angle == .hands ? [0.7, 0.44, 0.52] : [0, 1.45, 0.12]
            }
        }
        camera.camera.fieldOfViewInDegrees = 42
        camera.look(at: target, from: target + offset * (max(1, 1.5 / aspect) / zoom), relativeTo: nil)
    }
}
