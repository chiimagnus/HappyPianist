import RealityKit
import SwiftUI

@main
struct HappyPianistMacApp: App {
    static let libraryWindowID = "score-resources"
    @Environment(\.openWindow) private var openWindow
    @State private var session = RecitalSession()
    @State private var stageOwner = UUID()
    @State private var library = SongLibraryServices.make()
    @State private var libraryPath: [UUID] = []

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            MacRecitalView(session: session, owner: stageOwner, library: library)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandMenu("曲谱") {
                Button("曲谱资源库…", systemImage: "music.note.list") { openWindow(id: Self.libraryWindowID) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
        }

        Window("曲谱资源库", id: Self.libraryWindowID) {
            RecitalResourceLibraryView(library: library.viewModel, resolver: library.resolver, session: session, path: $libraryPath) { _, version in
                session.select(version)
                openWindow(id: "recital")
            }
            .frame(minWidth: 460, minHeight: 480)
        }
        .defaultSize(width: 760, height: 630)
        .defaultLaunchBehavior(.suppressed)
    }
}
