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
    @State private var modelSwitchError: String?
    @State private var showsSkeleton = false

    private var activeModel: MacRecitalModel? {
        guard case .success(let installed) = models else { return nil }
        return installed.first { $0.configurationURL == session.modelConfigurationURL }
    }

    private var canChangeModel: Bool {
        requestedModelURL == nil && !session.isLoading
            && (session.hasLoadedModel || session.presentationID == nil)
    }

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            MacRecitalView(session: session, owner: stageOwner, library: library,
                           modelPhysicalIdentity: activeModel?.physicalIdentity,
                           requestedModelURL: $requestedModelURL, modelSwitchError: $modelSwitchError,
                           showsSkeleton: $showsSkeleton)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
                .task { await readModels() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandMenu("曲谱") {
                Button("曲谱资源库…", systemImage: "music.note.list") { openWindow(id: Self.libraryWindowID) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            CommandMenu("模型") {
                Toggle("显示骨架", isOn: $showsSkeleton)
                    .disabled(!session.hasLoadedModel || requestedModelURL != nil || activeModel?.supportsSkeleton != true)
            }
        }

        Window("曲谱资源库", id: Self.libraryWindowID) {
            RecitalResourceLibraryView(library: library, session: session, selection: $librarySelection,
                modelPhysicalIdentity: activeModel?.physicalIdentity,
                canOpenPerformance: requestedModelURL == nil && activeModel != nil,
                sidebarHeader: { modelPicker },
                onPlay: { version in
                    guard requestedModelURL == nil, let model = activeModel,
                          version.isAvailable(forModel: model.physicalIdentity) else { return }
                    session.present(stageOwner)
                    session.select(version)
                    openWindow(id: "recital")
                })
            .frame(minWidth: 660, minHeight: 480)
            .task { await readModels() }
            .alert("无法切换模型", isPresented: Binding(
                get: { modelSwitchError != nil },
                set: { if !$0 { modelSwitchError = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(verbatim: modelSwitchError ?? "")
            }
        }
        .defaultSize(width: 980, height: 650)
        .defaultLaunchBehavior(.suppressed)
    }

    private var modelPicker: some View {
        Group {
            switch models {
            case .success(let installed):
                Picker("模型", selection: Binding(get: { session.modelConfigurationURL }, set: { selectModel($0) })) {
                    ForEach(installed) { model in
                        Text(verbatim: model.title).tag(Optional(model.configurationURL))
                    }
                }
                .pickerStyle(.menu)
                .disabled(installed.count < 2 || !canChangeModel)
                .accessibilityIdentifier("library.model")
            case .failure(let error):
                Label("无法读取模型配置", systemImage: "exclamationmark.circle")
                    .help(error.localizedDescription)
            case nil:
                ProgressView("正在读取模型配置").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func selectModel(_ url: URL?) {
        guard canChangeModel, let url, url != session.modelConfigurationURL,
              case .success(let installed) = models,
              installed.contains(where: { $0.configurationURL == url }) else { return }
        if session.hasLoadedModel {
            requestedModelURL = url
        } else {
            session.selectModelWhileClosed(url)
        }
    }

    private func readModels() async {
        guard models == nil else { return }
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
