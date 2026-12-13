import RealityKit
import SwiftUI

@main
struct HappyPianistAVPApp: App {
    @State private var graph: LiveAppGraph

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
        _graph = State(initialValue: LiveAppGraph.make())
    }

    var body: some SwiftUI.Scene {
        Window("Library", id: WindowID.library) {
            LibraryWindowRootView(graph: graph)
        }
        .windowResizability(.contentSize)

        WindowGroup("三角钢琴", id: WindowID.recital, for: UUID.self) { $presentationID in
            RecitalWindowView(graph: graph, presentationID: presentationID)
        }
        .windowStyle(.volumetric)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .volumeWorldAlignment(.gravityAligned)
        .defaultWorldScaling(.dynamic)
        .windowResizability(.contentSize)
        .defaultSize(width: RecitalVolumeLayout.width, height: RecitalVolumeLayout.height,
                     depth: RecitalVolumeLayout.depth, in: .meters)
    }
}
