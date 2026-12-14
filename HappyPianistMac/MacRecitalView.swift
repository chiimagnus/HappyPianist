import RecitalAssets
import RealityKit
import SwiftUI

struct MacRecitalView: View {
    let loader: RecitalArchiveLoader
    let session: RecitalSession

    @State private var owner = UUID()
    @State private var stage: RecitalSpatialRuntime?
    @State private var catalog: [RecitalCatalog.Entry] = []
    @State private var retry = 0
    @State private var showsScore = false
    @State private var angle = RecitalCamera.Angle.stage

    var body: some View {
        let programID = session.program == nil ? nil : session.spatialProgramID
        ZStack {
            RadialGradient(colors: [Color(white: 0.29), Color(white: 0.07)],
                           center: .center, startRadius: 0, endRadius: 760)
                .ignoresSafeArea()
            if let stage {
                RecitalCamera(root: stage.root, angle: angle, noteBeamsEnabled: session.noteBeamsEnabled)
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
        .onChange(of: programID) {
            guard let stage, session.ownsStage(owner), let programID else { return }
            do {
                try stage.bind(session.program, id: programID, at: session.positionSeconds)
                session.spatialState = .open
            } catch {
                session.spatialError = error.localizedDescription
                session.spatialState = .closed
                session.suspend()
            }
        }
        .task(id: session.program?.manifest.score.sha256) { await updatePaper() }
        .onDisappear {
            session.releaseStage(owner: owner, transferring: false)
            stage = nil
            Task { [owner] in await session.close(presentation: owner) }
        }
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
            stage = loaded
            catalog = entries
            session.select(entries.first { $0.id == session.selectedID } ?? first)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            session.spatialError = error.localizedDescription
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

    private var controls: some View {
        let ready = session.spatialState == .open && session.canPlay
        return VStack(spacing: 6) {
            HStack(spacing: 16) {
                Menu {
                    ForEach(catalog) { entry in
                        Button("\(entry.title) · \(entry.composer)") { session.select(entry) }
                    }
                } label: {
                    Text(catalog.first { $0.id == session.selectedID }?.title ?? "曲目")
                        .font(.headline).lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("曲目")
                Spacer(minLength: 0)
                if let program = session.program {
                    motionSelector(program)
                    Toggle("音符光柱", systemImage: "waveform.path", isOn: Binding(
                        get: { session.noteBeamsEnabled }, set: { session.setNoteBeamsEnabled($0) }
                    ))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("音符光柱")
                    .accessibilityIdentifier("recital.noteBeams")
                    #if DEBUG
                    RecitalTouchToggle(session: session)
                    #endif
                    Button("乐谱", systemImage: "music.note.list") { showsScore.toggle() }
                        .labelStyle(.iconOnly)
                        .popover(isPresented: $showsScore) {
                            RecitalScorePlaybackView(session: session, program: program)
                                .frame(width: 600, height: 300).padding()
                        }
                }
                Picker("视角", selection: $angle) {
                    ForEach(RecitalCamera.Angle.allCases, id: \.self) { angle in
                        Text(angle.rawValue).tag(angle)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            HStack(spacing: 16) {
                Button(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill") {
                    session.togglePlayback()
                }
                .font(.title2)
                .keyboardShortcut(.space, modifiers: [])
                Button("重播", systemImage: "arrow.counterclockwise") { session.replay() }
                RecitalPlaybackProgress(session: session)
            }
            .labelStyle(.iconOnly)
            .disabled(!ready)
            #if DEBUG
            RecitalTouchStatus(session: session)
            #endif
        }
        .buttonStyle(.borderless)
        .controlSize(.large)
    }

    @ViewBuilder
    private func motionSelector(_ program: LoadedRecital) -> some View {
        #if DEBUG
            if !program.availableResearchMotions.isEmpty {
                Menu {
                    Picker("演奏动作版本", selection: Binding(
                        get: { program.researchMotionID }, set: { session.selectResearchMotion($0) }
                    )) {
                        Text("仅音乐与琴键").tag(nil as String?)
                        ForEach(program.availableResearchMotions) { candidate in
                            Text(candidate.title).tag(Optional(candidate.id))
                        }
                    }
                } label: {
                    Text(program.researchMotionID == nil ? "仅音乐与琴键" : "实验动作")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(!session.canPlay)
            } else if !program.hasPerformerMotion {
                Text("仅音乐与琴键").foregroundStyle(.secondary)
            }
        #else
            if !program.hasPerformerMotion {
                Text("仅音乐与琴键").foregroundStyle(.secondary)
            }
        #endif
    }
}
