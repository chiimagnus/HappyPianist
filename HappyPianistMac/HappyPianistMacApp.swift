import Library
import RealityKit
import SwiftUI

@main
struct HappyPianistMacApp: App {
    static let libraryWindowID = "score-resources"
    @Environment(\.openWindow) private var openWindow
    @State private var session = RecitalSession()
    @State private var stageOwner = UUID()
    @State private var library = SongLibraryServices.make()
    @State private var librarySelection: UUID?

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            MacRecitalView(session: session, owner: stageOwner, library: library) { songID in
                if let songID { librarySelection = songID }
                openWindow(id: Self.libraryWindowID)
            }
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
                .task {
                    await session.restoreLastLibrarySelection { songID in
                        await library.viewModel.loadLibrary()
                        return try await library.resolver.resolve(songID: songID).get()
                    }
                }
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
            RecitalResourceLibraryView(library: library.viewModel, resolver: library.resolver, session: session,
                selection: $librarySelection) { _, version in
                session.select(version)
                openWindow(id: "recital")
            }
            .frame(minWidth: 660, minHeight: 480)
        }
        .defaultSize(width: 980, height: 650)
        .defaultLaunchBehavior(.suppressed)
    }
}
