import Library
import RealityKit
import RecitalAssets
import SwiftUI

struct MacRecitalView: View {
    let session: RecitalSession
    let owner: UUID
    let library: SongLibraryViewModel
    let modelPhysicalIdentity: String?
    @Binding var requestedModelURL: URL?
    @Binding var modelSwitchError: String?
    @Binding var showsSkeleton: Bool

    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    private var loader: RecitalArchiveLoader { session.loader }

    @State private var stage: RecitalSpatialRuntime?
    @State private var displayedModelURL: URL?
    @State private var headCamera: RecitalHeadCamera?
    @State private var stageScoreRequest: StageScoreRequest?
    @State private var loadedVersions: (request: VersionRequest, entries: [RecitalCatalog.Entry])?
    @State private var retry = 0
    @State private var showsScore = false
    @State private var viewpoint = RecitalCamera.Viewpoint.firstPerson

    var body: some View {
        let programID = session.hasSelection ? session.spatialProgramID : nil
        ZStack {
            RadialGradient(colors: [Color(white: 0.29), Color(white: 0.07)],
                           center: .center, startRadius: 0, endRadius: 760)
                .ignoresSafeArea()
            recitalStageContent
        }
        .overlay(alignment: .bottom) {
            if stage != nil {
                controls
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
                    .frame(maxWidth: 720)
                    .padding(20)
            }
        }
        .task(id: retry) { await load() }
        .task(id: requestedModelURL) { [requestedModelURL] in
            if let requestedModelURL { await switchModel(to: requestedModelURL) }
        }
        .task(id: requestedModelURL == nil ? scenePhase : .inactive) {
            guard scenePhase == .active, requestedModelURL == nil else { return }
            await library.loadLibrary()
            guard requestedModelURL == nil else { return }
            await session.restoreLastLibrarySelection { songID in
                try await library.resolve(songID: songID).get()
            }
        }
        .task(id: versionRequest) { [request = versionRequest] in
            await updateCurrentVersions(request)
        }
        .task(id: stageScoreRequest?.id) { [request = stageScoreRequest] in
            if let request, requestedModelURL == nil {
                let song = request.song
                await session.loadLibrarySource(presentation: owner) {
                    try await library.resolve(songID: song.id).get()
                }
            }
        }
        .onChange(of: viewpoint) {
            if session.ownsStage(owner) { stage?.setHandsFront(viewpoint == .handsFront) }
        }
        .onChange(of: showsSkeleton) { updateSkeleton() }
        .onChange(of: programID) { bindCurrentProgram() }
        .task(id: PaperRequest(stage: stage.map(ObjectIdentifier.init), scoreHash: session.program?.scoreHash)) {
            await updatePaper()
        }
        .onDisappear {
            session.releaseStage(owner: owner, transferring: false)
            session.endPresentation(owner)
            stage = nil
        }
    }

    @ViewBuilder
    private var recitalStageContent: some View {
        if let stage, let content = stage.performer?.parent {
            RecitalCamera(root: stage.root, stage: content, head: headCamera, viewpoint: viewpoint,
                          handsFraming: stage.handsFraming,
                          togglePlayback: togglePlayback, seekPlayback: { offset in
                              if playbackReady { session.seek(by: offset) }
                          })
                .id(ObjectIdentifier(stage))
                .ignoresSafeArea()
        }
        if let error = session.spatialError ?? session.errorMessage {
            VStack(spacing: 12) {
                Text(error).multilineTextAlignment(.center)
                if session.requiresReloadAfterError {
                    Button("重试") { retry += 1 }
                }
            }
            .padding(24)
            .background(.regularMaterial, in: .rect(cornerRadius: 18))
        } else if stage == nil || session.isLoading || requestedModelURL != nil {
            ProgressView(stage == nil ? "准备舞台" : (requestedModelURL != nil ? "准备模型" : "准备演奏"))
                .padding(20)
                .background(.regularMaterial, in: .rect(cornerRadius: 18))
        }
    }

    private func selectProgram(_ entry: RecitalCatalog.Entry) {
        guard requestedModelURL == nil, entry.isAvailable(forModel: modelPhysicalIdentity) else { return }
        stageScoreRequest = nil
        showsScore = false
        if !session.requests(entry) || (!session.hasSelection && !session.isLoading) {
            session.select(entry)
        }
    }

    private func load() async {
        session.present(owner)
        session.spatialError = nil
        do {
            let loaded = try await session.acquireStage(owner: owner)
            try Task.checkCancellation()
            try present(loaded)
            if session.hasSelection {
                bindCurrentProgram()
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            session.spatialError = error.localizedDescription
        }
    }

    private func switchModel(to url: URL) async {
        defer { if requestedModelURL == url { requestedModelURL = nil } }
        do {
            let loaded = try await session.switchModel(to: url, owner: owner)
            guard session.ownsStage(owner), session.modelConfigurationURL == url else { return }
            try present(loaded)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, session.ownsStage(owner) else { return }
            modelSwitchError = error.localizedDescription
        }
    }

    private func present(_ runtime: RecitalSpatialRuntime) throws {
        guard let performer = runtime.performer else { throw RecitalArchiveError.inconsistentSpatialAssets }
        displayedModelURL = session.modelConfigurationURL
        headCamera = RecitalHeadCamera(performer: performer)
        if headCamera == nil, viewpoint == .firstPerson { viewpoint = .audience }
        runtime.setHandsFront(viewpoint == .handsFront)
        stage = runtime
        if !runtime.supportsSkeleton { showsSkeleton = false }
        updateSkeleton()
    }

    private func updateSkeleton() {
        guard session.ownsStage(owner), let stage else { return }
        if showsSkeleton && viewpoint == .firstPerson { viewpoint = .audience }
        stage.setSkeletonVisible(showsSkeleton)
    }

    private func bindCurrentProgram() {
        guard let stage, session.ownsStage(owner), displayedModelURL == session.modelConfigurationURL else { return }
        guard let program = session.programForStage else { return }
        let id = session.spatialProgramID
        do {
            try stage.bind(program, id: id, at: session.positionSeconds)
            session.spatialState = .open
        } catch {
            session.spatialError = error.localizedDescription
            session.spatialState = .closed
            session.suspend()
        }
    }

    private func updatePaper() async {
        guard let stage, session.ownsStage(owner) else { return }
        stage.root.findEntity(named: RecitalScorePaper.entityName)?.removeFromParent()
        guard let paper = session.program?.scorePaper else { return }
        do {
            guard let desk = stage.root.findEntity(named: paper.layout.node) else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            let pages = try await RecitalScorePaper.make(paper)
            guard !Task.isCancelled, session.ownsStage(owner), self.stage === stage else { return }
            desk.addChild(pages)
        } catch {
            guard !Task.isCancelled, session.ownsStage(owner), self.stage === stage else { return }
            session.spatialError = error.localizedDescription
        }
    }

    private struct StageScoreRequest: Identifiable {
        let id = UUID()
        let song: SongLibraryEntry
    }

    private struct VersionRequest: Equatable {
        let song: SongLibraryEntry?
        let revision: Int
    }

    private struct PaperRequest: Equatable {
        let stage: ObjectIdentifier?
        let scoreHash: String?
    }

    private var versionRequest: VersionRequest {
        let owner = session.requestedArchive?.source?.songID
        return .init(song: library.entries.first { $0.id == owner },
                     revision: library.revision)
    }

    private func updateCurrentVersions(_ request: VersionRequest) async {
        guard let song = request.song,
              case let .success(resolved) = await library.resolve(songID: song.id),
              let entries = try? await loader.libraryChoices(for: resolved.scoreURL, songID: song.id,
                  title: song.resourceTitle, folderURL: resolved.folderURL),
              !Task.isCancelled, versionRequest == request else { return }
        loadedVersions = (request, entries)
    }

    private func versionToggle(_ entry: RecitalCatalog.Entry, title: String? = nil) -> some View {
        Toggle(isOn: Binding(get: { session.requests(entry) },
                    set: { if $0 { selectProgram(entry) } })) {
            Text(verbatim: title ?? entry.title)
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 16) {
                Menu {
                    Button("曲谱资源库…", systemImage: "music.note.list") {
                        openWindow(id: HappyPianistMacApp.libraryWindowID)
                    }
                    if !library.entries.isEmpty { Divider() }
                    let request = versionRequest
                    ForEach(library.entries) { song in
                        if let versions = loadedVersions, versions.request == request, song.id == request.song?.id {
                            let available = versions.entries.filter { $0.isAvailable(forModel: modelPhysicalIdentity) }
                            if available.count == 1, let only = available.first {
                                versionToggle(only, title: song.resourceTitle)
                            } else {
                                Menu {
                                    ForEach(available) { version in
                                        versionToggle(version, title: version.source?.performanceFile == nil ? "按谱播放" : nil)
                                    }
                                } label: {
                                    Label(song.resourceTitle, systemImage: "checkmark").accessibilityAddTraits(.isSelected)
                                }
                            }
                        } else {
                            Button(song.resourceTitle) {
                                guard requestedModelURL == nil else { return }
                                showsScore = false
                                stageScoreRequest = .init(song: song)
                            }
                        }
                    }
                } label: {
                    Text(selectionTitle).font(.headline).lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .disabled(requestedModelURL != nil)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("曲目与版本")
                .accessibilityValue(selectionTitle)
                Spacer(minLength: 0)
                if let program = session.program {
                    RecitalMotionControls(session: session)
                    Toggle("音符光柱", systemImage: "waveform.path", isOn: Binding(
                        get: { session.noteBeamsEnabled }, set: { session.setNoteBeamsEnabled($0) }
                    ))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("音符光柱")
                    .accessibilityIdentifier("recital.noteBeams")
                    Button("乐谱", systemImage: "music.note.list") { showsScore.toggle() }
                        .labelStyle(.iconOnly)
                        .popover(isPresented: $showsScore) {
                            RecitalScorePlaybackView(session: session, program: program)
                                .frame(width: 600, height: 300).padding()
                        }
                }
                if stage != nil {
                    Picker("视角", selection: $viewpoint) {
                        ForEach(RecitalCamera.Viewpoint.allCases.filter {
                            $0 != .firstPerson || (headCamera != nil && !showsSkeleton)
                        },
                                id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityIdentifier("recital.viewpoint")
                    .fixedSize()
                }
            }
            HStack(spacing: 16) {
                Button(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill",
                       action: togglePlayback)
                .font(.title2)
                Button("重播", systemImage: "arrow.counterclockwise") { session.replay() }
                RecitalPlaybackProgress(session: session)
                RecitalPlaybackSpeed(session: session)
            }
            .labelStyle(.iconOnly)
            .disabled(!playbackReady)
        }
        .buttonStyle(.borderless)
        .controlSize(.large)
    }

    private var playbackReady: Bool { session.spatialState == .open && session.canPlay }

    private func togglePlayback() {
        if playbackReady { session.togglePlayback() }
    }

    private var selectionTitle: String {
        session.requestedArchive?.title ?? "曲目"
    }
}
