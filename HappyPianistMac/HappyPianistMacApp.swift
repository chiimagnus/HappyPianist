import RealityKit
import SwiftUI

@main
struct HappyPianistMacApp: App {
    @State private var performers = RecitalPerformerSelection()

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            let presentation = performers.presentation
            MacRecitalView(loader: presentation.loader, session: presentation.session,
                owner: presentation.id, initialSongID: presentation.initialSongID,
                usesBundledPerformer: presentation.roleID == nil, poseWarning: performers.poseWarning)
                .id(presentation.id)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
                .recitalPerformerImporter(performers)
                .task { await performers.restore() }
                .onDisappear { performers.cancelChange() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandMenu("人物") {
                RecitalPerformerMenuItems(selection: performers)
            }
        }
    }
}
