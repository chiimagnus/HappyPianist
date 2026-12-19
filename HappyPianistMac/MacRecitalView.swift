import Library
import RealityKit
import RecitalAssets
import SwiftUI

struct MacRecitalView: View {
    let loader: RecitalArchiveLoader
    let session: RecitalSession
    let owner: UUID
    let initialArchive: RecitalCatalog.Entry?
    let library: SongLibraryServices
    let usesBundledPerformer: Bool
    let poseWarning: String?

    @State private var stage: RecitalSpatialRuntime?
    @State private var headCamera: RecitalHeadCamera?
    @State private var catalog: [RecitalCatalog.Entry] = []
    @State private var importedChoices: [ScoreChoice] = []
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
            if !catalog.isEmpty {
                controls
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
                    .frame(maxWidth: 720)
                    .padding(20)
            }
        }
        .task(id: retry) { await load() }
        .task { await library.viewModel.loadLibrary() }
        .task(id: LibraryRevision(entries: library.viewModel.entries, versions: library.viewModel.versionRevision)) {
            await updateImportedChoices()
        }
        .onChange(of: programID) { bindCurrentProgram() }
        .task(id: session.program?.manifest.score.sha256) { await updatePaper() }
        .onDisappear {
            session.releaseStage(owner: owner, transferring: false)
            stage = nil
            Task { [owner] in await session.close(presentation: owner) }
        }
    }

    @ViewBuilder
    private var recitalStageContent: some View {
        if let stage, let content = stage.performer?.parent {
            RecitalCamera(root: stage.root, stage: content, head: headCamera, viewpoint: viewpoint,
                          togglePlayback: togglePlayback)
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
        } else if stage == nil || session.isLoading {
            ProgressView(stage == nil ? "准备舞台" : "准备演奏")
                .padding(20)
                .background(.regularMaterial, in: .rect(cornerRadius: 18))
        }
    }

    private func selectProgram(_ entry: RecitalCatalog.Entry) {
        showsScore = false
        if session.program?.entry.id != entry.id { session.select(entry) }
    }

    private func load() async {
        session.present(owner)
        session.spatialError = nil
        do {
            let entries = try await loader.catalog()
            guard let first = entries.first else { throw RecitalArchiveError.invalidCatalog }
            try Task.checkCancellation()
            let loaded = try await session.acquireStage(owner: owner)
            try Task.checkCancellation()
            guard let performer = loaded.performer else { throw RecitalArchiveError.inconsistentSpatialAssets }
            headCamera = usesBundledPerformer ? RecitalHeadCamera(performer: performer) : nil
            if headCamera == nil { viewpoint = .audience }
            stage = loaded
            catalog = entries
            if session.hasSelection {
                bindCurrentProgram()
            } else if session.selectedID == nil {
                session.select(initialArchive ?? first)
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            session.spatialError = error.localizedDescription
        }
    }

    private func bindCurrentProgram() {
        guard let stage, session.ownsStage(owner), session.hasSelection else { return }
        let id = session.spatialProgramID
        do {
            if let replay = session.referenceReplay {
                try stage.bind(replay, id: id, at: session.positionSeconds)
            } else {
                try stage.bind(session.program, id: id, at: session.positionSeconds)
            }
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
            guard !Task.isCancelled, session.ownsStage(owner) else { return }
            desk.addChild(pages)
        } catch {
            guard !Task.isCancelled, session.ownsStage(owner) else { return }
            session.spatialError = error.localizedDescription
        }
    }

    private struct ScoreChoice: Identifiable {
        let id: UUID
        let title: String
        let archives: [RecitalCatalog.Entry]
    }

    private struct LibraryRevision: Equatable {
        let entries: [SongLibraryEntry]
        let versions: UInt
    }

    private func updateImportedChoices() async {
        var choices: [ScoreChoice] = []
        for score in library.viewModel.entries {
            guard !Task.isCancelled else { return }
            guard case let .success(resolved) = await library.resolver.resolve(songID: score.id),
                  let archives = try? await loader.catalog(matching: resolved.scoreURL, songID: score.id),
                  !archives.isEmpty else { continue }
            choices.append(ScoreChoice(id: score.id, title: score.resourceTitle,
                                      archives: archives))
        }
        guard !Task.isCancelled else { return }
        importedChoices = choices
    }

    private func versionToggle(_ entry: RecitalCatalog.Entry, title: String? = nil) -> some View {
        Toggle(isOn: Binding(get: { session.selectedID == entry.id },
                    set: { if $0 { selectProgram(entry) } })) {
            Text(verbatim: title ?? entry.title)
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            if let poseWarning {
                RecitalSeatNotice(message: poseWarning)
            }
            HStack(spacing: 16) {
                Menu {
                    ForEach(catalog.filter { entry in
                        !importedChoices.contains { choice in choice.archives.contains(where: { $0.id == entry.id }) }
                    }) { entry in
                        versionToggle(entry)
                    }
                    ForEach(importedChoices) { choice in
                        if choice.archives.count == 1, let first = choice.archives.first {
                            versionToggle(first, title: choice.title)
                        } else {
                            Menu {
                                ForEach(choice.archives) { version in versionToggle(version) }
                            } label: {
                                if choice.archives.contains(where: { $0.id == session.selectedID }) {
                                    Label(choice.title, systemImage: "checkmark").accessibilityAddTraits(.isSelected)
                                } else {
                                    Text(verbatim: choice.title)
                                }
                            }
                        }
                    }
                    if usesBundledPerformer, let reference = MacUnravelReplay.local {
                        Toggle(MacUnravelReplay.title, isOn: Binding(
                            get: { session.referenceReplay != nil },
                            set: { selected in
                                if selected {
                                    showsScore = false
                                    session.selectReference(reference)
                                }
                            }
                        ))
                    }
                } label: {
                    Text(selectionTitle).font(.headline).lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("曲目与版本")
                Spacer(minLength: 0)
                if session.referenceReplay != nil {
                    Text("动作重演 · 触键未核验").foregroundStyle(.secondary)
                }
                if let program = session.program {
                    RecitalMotionControls(session: session)
                    Toggle("音符光柱", systemImage: "waveform.path", isOn: Binding(
                        get: { session.noteBeamsEnabled }, set: { session.setNoteBeamsEnabled($0) }
                    ))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("音符光柱")
                    .accessibilityIdentifier("recital.noteBeams")
                    RecitalTouchToggle(session: session)
                    Button("乐谱", systemImage: "music.note.list") { showsScore.toggle() }
                        .labelStyle(.iconOnly)
                        .popover(isPresented: $showsScore) {
                            RecitalScorePlaybackView(session: session, program: program)
                                .frame(width: 600, height: 300).padding()
                        }
                }
                if headCamera != nil {
                    Picker("视角", selection: $viewpoint) {
                        ForEach(RecitalCamera.Viewpoint.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            HStack(spacing: 16) {
                Button(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill",
                       action: togglePlayback)
                .font(.title2)
                Button("重播", systemImage: "arrow.counterclockwise") { session.replay() }
                RecitalPlaybackProgress(session: session)
            }
            .labelStyle(.iconOnly)
            .disabled(!playbackReady)
            RecitalTouchStatus(session: session)
        }
        .buttonStyle(.borderless)
        .controlSize(.large)
    }

    private var playbackReady: Bool { session.spatialState == .open && session.canPlay }

    private func togglePlayback() {
        if playbackReady { session.togglePlayback() }
    }

    private var selectionTitle: String {
        if session.referenceReplay != nil { return MacUnravelReplay.title }
        return session.program?.entry.title ?? catalog.first { $0.id == session.selectedID }?.title ?? "曲目"
    }
}
