import Library
import RealityKit
import SwiftUI

@main
struct HappyPianistMacApp: App {
    static let libraryWindowID = "score-resources"
    @Environment(\.openWindow) private var openWindow
    @State private var session = RecitalSession()
    @State private var stageOwner = UUID()
    @State private var library = SongLibraryViewModel()
    @State private var librarySelection: UUID?
    @State private var performerChoice = RecitalPerformerDisplay.Choice.linQiu
    @State private var requestsDemo = false

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            MacRecitalView(session: session, owner: stageOwner, library: library,
                           performerChoice: performerChoice, requestsDemo: $requestsDemo)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandMenu("曲谱") {
                Button("曲谱资源库…", systemImage: "music.note.list") { openWindow(id: Self.libraryWindowID) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("载入双手 Demo") {
                    performerChoice = .hands
                    requestsDemo = true
                    openWindow(id: "recital")
                }
            }
            CommandMenu("人物") {
                ForEach(RecitalPerformerDisplay.Choice.allCases, id: \.self) { choice in
                    Toggle(choice.rawValue, isOn: Binding(
                        get: { performerChoice == choice },
                        set: { if $0 { performerChoice = choice } }
                    ))
                }
            }
        }

        Window("曲谱资源库", id: Self.libraryWindowID) {
            RecitalResourceLibraryView(library: library, session: session, selection: $librarySelection) { version in
                session.select(version)
                openWindow(id: "recital")
            }
            .frame(minWidth: 660, minHeight: 480)
        }
        .defaultSize(width: 980, height: 650)
        .defaultLaunchBehavior(.suppressed)
    }
}
