import PianoNotation
import RecitalAssets
import RealityKit
import ScorePreparation
import SwiftUI

struct MacRecitalView: View {
    let loader: RecitalArchiveLoader
    let session: RecitalSession

    @State private var owner = UUID()
    @State private var stage: RecitalSpatialRuntime?
    @State private var headCamera: RecitalHeadCamera?
    @State private var catalog: [RecitalCatalog.Entry] = []
    @State private var retry = 0
    @State private var showsScore = false
    @State private var angle = RecitalCamera.Angle.stage
    @State private var studyIndex: MacStudyIndex?
    @State private var selectedStudyScore: MacStudyIndex.Score?
    @State private var songOptions: [String: [RecitalStageConfiguration.ResearchMotion]] = [:]

    var body: some View {
        let programID = session.hasSelection ? session.spatialProgramID : nil
        ZStack {
            RadialGradient(colors: [Color(white: 0.29), Color(white: 0.07)],
                           center: .center, startRadius: 0, endRadius: 760)
                .ignoresSafeArea()
            if let item = selectedStudyScore {
                MacStudyScoreView(item: item) { selectedStudyScore = nil }
                    .id(item.id)
                    .padding(.bottom, 96)
            } else {
                recitalStageContent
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
                #if os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH
                if let replay = session.referenceReplay {
                    try stage.bind(replay, id: programID, at: session.positionSeconds)
                } else {
                    try stage.bind(session.program, id: programID, at: session.positionSeconds)
                }
                #else
                try stage.bind(session.program, id: programID, at: session.positionSeconds)
                #endif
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

    @ViewBuilder
    private var recitalStageContent: some View {
        if let stage {
            RecitalCamera(root: stage.root, head: headCamera, angle: angle,
                          noteBeamsEnabled: session.noteBeamsEnabled)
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

    private func selectProgram(_ entry: RecitalCatalog.Entry, motionID: String?) {
        selectedStudyScore = nil
        showsScore = false
        #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
        if session.program?.entry.id == entry.id, session.canPlay {
            session.selectResearchMotion(motionID)
            return
        }
        #endif
        session.select(entry, initialMotion: .specified(motionID))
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
            headCamera = loaded.performer.flatMap(RecitalHeadCamera.init(performer:))
            if headCamera == nil, angle == .firstPerson { angle = .stage }
            stage = loaded
            catalog = entries
            studyIndex = try await MacStudyIndex.bundled()
            #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
            songOptions = try await loader.researchOptions(for: entries)
            #endif
            try Task.checkCancellation()
            let initial = entries.first { $0.id == session.selectedID } ?? first
            #if DEBUG
            session.select(initial)
            #else
            session.select(initial, initialMotion: .specified(nil))
            #endif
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
        let ready = selectedStudyScore == nil && session.spatialState == .open && session.canPlay
        return VStack(spacing: 6) {
            HStack(spacing: 16) {
                Menu {
                    ForEach(catalog.filter { studyIndex?.variants[$0.id] == nil }) { entry in
                        let options = versions(for: entry)
                        if options.count == 1, let only = options.first {
                            versionToggle(only, title: entry.title)
                        } else {
                            Menu {
                                ForEach(options) { option in
                                    versionToggle(option, title: option.title)
                                }
                            } label: {
                                if options.contains(where: isSelected) {
                                    Label(entry.title, systemImage: "checkmark")
                                        .accessibilityAddTraits(.isSelected)
                                } else {
                                    Text(entry.title)
                                }
                            }
                            .labelStyle(.titleAndIcon)
                        }
                    }
                    #if os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH
                    if let reference = MacUnravelReplay.bundled {
                        Toggle(MacUnravelReplay.title, isOn: Binding(
                            get: { selectedStudyScore == nil && session.referenceReplay != nil },
                            set: { selected in
                                if selected {
                                    selectedStudyScore = nil
                                    showsScore = false
                                    session.selectReference(reference)
                                }
                            }
                        ))
                    }
                    #endif
                    if let scores = studyIndex?.scores, !scores.isEmpty {
                        Section("仅乐谱，不播放") {
                            ForEach(scores) { score in
                                Toggle(score.title, isOn: Binding(
                                    get: { selectedStudyScore?.id == score.id },
                                    set: { selected in
                                        guard selected else { return }
                                        showsScore = false
                                        session.suspend()
                                        selectedStudyScore = score
                                    }
                                ))
                            }
                        }
                    }
                } label: {
                    Text(selectionTitle).font(.headline).lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("曲目与版本")
                Spacer(minLength: 0)
                #if os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH
                if selectedStudyScore == nil, session.referenceReplay != nil {
                    Text("动作重演 · 触键未核验").foregroundStyle(.secondary)
                }
                #endif
                if selectedStudyScore == nil, let program = session.program {
                    if !program.hasPerformerMotion {
                        Text("仅音乐与琴键").foregroundStyle(.secondary)
                    }
                    #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
                    if program.researchMotionID != nil {
                        Text("研究动作").foregroundStyle(.secondary)
                    }
                    #endif
                    Toggle("音符光柱", systemImage: "waveform.path", isOn: Binding(
                        get: { session.noteBeamsEnabled }, set: { session.setNoteBeamsEnabled($0) }
                    ))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("音符光柱")
                    .accessibilityIdentifier("recital.noteBeams")
                    #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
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
                    ForEach(RecitalCamera.Angle.allCases.filter { $0 != .firstPerson || headCamera != nil }, id: \.self) { angle in
                        Text(angle.rawValue).tag(angle)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("WASD 或方向键移动，Q/E 升降，拖动转向，Esc 恢复视角")
                .disabled(stage == nil || selectedStudyScore != nil)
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
            #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
            if selectedStudyScore == nil { RecitalTouchStatus(session: session) }
            #endif
        }
        .buttonStyle(.borderless)
        .controlSize(.large)
    }

    private var selectionTitle: String {
        if let selectedStudyScore { return selectedStudyScore.title }
        #if os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH
        if session.referenceReplay != nil { return MacUnravelReplay.title }
        #endif
        return catalog.first { $0.id == session.selectedID }?.title ?? "曲目"
    }

    private struct VersionChoice: Identifiable {
        let archive: RecitalCatalog.Entry
        let motionID: String?
        let title: String
        var id: String { archive.id + "/" + (motionID ?? "") }
    }

    private func versions(for original: RecitalCatalog.Entry) -> [VersionChoice] {
        let alternatives = catalog.filter { studyIndex?.variants[$0.id] == original.id }
        return [VersionChoice(archive: original, motionID: nil, title: "仅音乐与琴键")]
            + (songOptions[original.id] ?? []).map { VersionChoice(archive: original, motionID: $0.id, title: $0.title) }
            + alternatives.flatMap { entry in
                let motions = songOptions[entry.id] ?? []
                if motions.isEmpty { return [VersionChoice(archive: entry, motionID: nil, title: entry.title)] }
                return motions.map {
                    VersionChoice(archive: entry, motionID: $0.id, title: motions.count == 1 ? entry.title : $0.title)
                }
            }
    }

    private func isSelected(_ option: VersionChoice) -> Bool {
        guard selectedStudyScore == nil, let program = session.program,
              program.entry.id == option.archive.id else { return false }
        #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
        return program.researchMotionID == option.motionID
        #else
        return option.motionID == nil
        #endif
    }

    private func versionToggle(_ option: VersionChoice, title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { isSelected(option) },
            set: { if $0 { selectProgram(option.archive, motionID: option.motionID) } }
        ))
    }
}

struct MacStudyIndex: Decodable, Sendable {
    struct Score: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let file: String
    }

    let scores: [Score]
    let variants: [String: String]

    @concurrent
    static func bundled() async throws -> Self? {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json",
                                        subdirectory: "MacStudyScores") else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

private struct MacStudyScoreView: View {
    let item: MacStudyIndex.Score
    let close: () -> Void
    @State private var prepared: PreparedWrittenScore?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(item.title).font(.headline)
                Text("仅乐谱").foregroundStyle(.secondary)
                Spacer()
                Button("返回演奏", action: close).keyboardShortcut(.cancelAction)
            }
            if let prepared {
                GrandStaffNotationView(projection: prepared.notationProjection,
                    measureSpans: prepared.measureSpans,
                    context: prepared.attributeTimeline.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: 0) })
            } else if let errorMessage {
                Text(errorMessage)
            } else {
                ProgressView("正在准备乐谱")
            }
        }
        .padding()
        .frame(minWidth: 680, minHeight: 440)
        .task(id: item.id) {
            do {
                guard let root = Bundle.main.resourceURL?.appending(path: "MacStudyScores") else {
                    throw RecitalArchiveError.invalidCatalog
                }
                let url = try RecitalArchiveLoader.containedURL(item.file, relativeTo: root, root: root)
                prepared = try await ScorePreparationService().prepareWritten(songID: UUID(), from: url)
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
