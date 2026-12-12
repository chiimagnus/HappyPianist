import RealityKit
import SwiftUI

@main
struct HappyPianistAVPApp: App {
    private let graph: LiveAppGraph

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
        graph = LiveAppGraph.make()
    }

    var body: some SwiftUI.Scene {
        Window("Library", id: WindowID.library) {
            LibraryWindowRootView(
                songLibraryViewModel: graph.songLibraryViewModel,
                diagnosticsViewModel: graph.diagnosticsViewModel,
                recitalSession: graph.recitalSession
            )
        }
        .windowResizability(.contentSize)

        Window("三角钢琴", id: WindowID.recital) {
            RecitalWindowView(session: graph.recitalSession, resolver: graph.songLibraryEntryResolver)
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
