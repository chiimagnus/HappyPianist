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
    @State private var models: Result<[MacRecitalModel], any Error>?
    @State private var requestedModelURL: URL?
    @State private var showsSkeleton = false

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            MacRecitalView(session: session, owner: stageOwner, library: library,
                           requestedModelURL: $requestedModelURL, showsSkeleton: $showsSkeleton)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
                .task {
                    do {
                        let available = try await MacRecitalModel.bundled()
                        try Task.checkCancellation()
                        models = .success(available)
                    } catch is CancellationError {
                    } catch {
                        if !Task.isCancelled { models = .failure(error) }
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
            CommandMenu("模型") {
                if let models {
                    switch models {
                    case .success(let installed):
                        let active = session.modelConfigurationURL
                        let stageIsOpen = active != nil && session.presentationID == stageOwner
                        ForEach(installed) { model in
                            Toggle(isOn: Binding(get: { active == model.configurationURL }, set: { selected in
                                if selected, active != model.configurationURL {
                                    requestedModelURL = model.configurationURL
                                }
                            })) { Text(verbatim: model.title) }
                                .disabled(!stageIsOpen || requestedModelURL != nil || session.isLoading)
                        }
                        Divider()
                        Toggle("显示骨架", isOn: $showsSkeleton)
                            .disabled(!stageIsOpen || installed.first { $0.configurationURL == active }?.supportsSkeleton != true)
                    case .failure(let error):
                        Text("无法读取模型配置").help(error.localizedDescription)
                    }
                } else {
                    Text("正在读取模型配置")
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
