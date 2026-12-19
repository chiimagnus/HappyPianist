import RealityKit
import SwiftUI

@main
struct HappyPianistMacApp: App {
    static let libraryWindowID = "score-resources"
    @Environment(\.openWindow) private var openWindow
    @State private var performers = RecitalPerformerSelection()
    @State private var library = SongLibraryServices.make()
    @State private var libraryPath: [UUID] = []

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            let presentation = performers.presentation
            MacRecitalView(loader: presentation.loader, session: presentation.session,
                owner: presentation.id, initialArchive: presentation.initialArchive, library: library,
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
            CommandMenu("曲谱") {
                Button("曲谱资源库…", systemImage: "music.note.list") { openWindow(id: Self.libraryWindowID) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            CommandMenu("人物") {
                RecitalPerformerMenuItems(selection: performers)
            }
        }

        Window("曲谱资源库", id: Self.libraryWindowID) {
            RecitalResourceLibraryView(library: library.viewModel, resolver: library.resolver, performers: performers, path: $libraryPath) { _, version, performerID in
                Task { @MainActor in
                    guard await performers.activateForRecital(roleID: performerID) else { return }
                    performers.presentation.session.select(version)
                    openWindow(id: "recital")
                }
            }
            .frame(minWidth: 460, minHeight: 480)
        }
        .defaultSize(width: 760, height: 630)
        .defaultLaunchBehavior(.suppressed)
    }
}
