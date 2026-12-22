import Library
import MusicXML
import PianoNotation
import ScorePreparation
import SwiftUI
import UniformTypeIdentifiers

/// Browsing the connected folder never starts an instrument or stage.
struct RecitalResourceLibraryView<SidebarHeader: View>: View {
    let library: SongLibraryViewModel
    let session: RecitalSession
    @Binding var selection: UUID?
    let modelPhysicalIdentity: String?
    let canOpenPerformance: Bool
    let sidebarHeader: SidebarHeader
    let onPlay: (@MainActor (RecitalCatalog.Entry) -> Void)?

    @Environment(\.scenePhase) private var scenePhase
    @State private var search = ""
    @State private var pickerOpen = false

    init(library: SongLibraryViewModel, session: RecitalSession, selection: Binding<UUID?>,
         modelPhysicalIdentity: String? = nil, canOpenPerformance: Bool = true,
         @ViewBuilder sidebarHeader: () -> SidebarHeader = { EmptyView() },
         onPlay: (@MainActor (RecitalCatalog.Entry) -> Void)? = nil) {
        self.library = library
        self.session = session
        _selection = selection
        self.modelPhysicalIdentity = modelPhysicalIdentity
        self.canOpenPerformance = canOpenPerformance
        self.sidebarHeader = sidebarHeader()
        self.onPlay = onPlay
    }

    var body: some View {
        navigation
            .fileImporter(isPresented: $pickerOpen, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let folder):
                    Task {
                        await library.connect(to: folder)
                        restoreRecentSelection()
                    }
                case .failure(let error):
                    library.errorMessage = "无法选择曲谱文件夹：\(error.localizedDescription)"
                }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active, !pickerOpen else { return }
                await refresh()
            }
    }

    private var navigation: some View {
        let entries = library.entries
        let browse = SongLibraryBrowseState(entries: entries, search: search, selection: selection)
        return NavigationSplitView {
            List(selection: $selection) {
                Section(library.folderName ?? "曲谱") {
                    ForEach(browse.visibleEntries) { entry in
                        Label(entry.resourceTitle, systemImage: "music.note")
                            .tag(entry.id)
                            .accessibilityIdentifier("library.song.\(entry.id.uuidString)")
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top, spacing: 0) { sidebarHeader }
            .navigationSplitViewColumnWidth(min: 180, ideal: 228, max: 360)
        } detail: {
            if entries.isEmpty {
                libraryStatus
            } else if browse.visibleEntries.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if let selectedEntry = browse.selectedEntry {
                RecitalResourceDetail(entry: selectedEntry, library: library, session: session,
                    modelPhysicalIdentity: modelPhysicalIdentity, canOpenPerformance: canOpenPerformance, onPlay: onPlay)
                    .id(selectedEntry.id)
            } else {
                ContentUnavailableView("选择一份曲谱", systemImage: "music.note.list",
                    description: Text("从左侧选择曲谱以预览乐谱和演奏版本。"))
            }
        }
        .navigationSplitViewStyle(.balanced)
        .searchable(text: $search, placement: .sidebar, prompt: "搜索曲谱")
        .safeAreaInset(edge: .top) {
            if !entries.isEmpty, let error = library.errorMessage {
                HStack {
                    Label(error, systemImage: "exclamationmark.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("刷新") { Task { await refresh(manual: true) } }
                        .disabled(library.isLoading)
                }
                .font(.callout)
                .padding(12)
                .background(.bar)
            }
        }
        .toolbar {
            ToolbarItem {
                Menu("曲谱文件夹", systemImage: "folder") {
                    chooseFolderButton
                        .accessibilityIdentifier("library.chooseFolderMenuItem")
                    Button("刷新", systemImage: "arrow.clockwise") { Task { await refresh(manual: true) } }
                        .disabled(!library.hasLinkedFolder || library.isLoading)
                        .accessibilityIdentifier("library.refresh")
                    Button("断开文件夹", systemImage: "link.badge.minus") {
                        library.disconnect()
                    }
                    .disabled(!library.hasLinkedFolder)
                    .accessibilityIdentifier("library.disconnect")
                }
                .accessibilityIdentifier("library.folderActions")
            }
        }
        .onChange(of: entries.map(\.id), initial: true) { _, _ in
            if !library.isLoading { selection = browse.selection }
        }
    }

    private var chooseFolderButton: some View {
        Button("选择曲谱文件夹…", systemImage: "folder") { pickerOpen = true }
    }

    @ViewBuilder private var libraryStatus: some View {
        if library.isLoading {
            ProgressView("正在读取曲谱文件夹…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = library.errorMessage {
            ContentUnavailableView {
                Label("无法读取曲谱文件夹", systemImage: "exclamationmark.circle")
            } description: {
                Text(error)
            } actions: {
                chooseFolderButton.accessibilityIdentifier("library.chooseFolder")
                if library.hasLinkedFolder {
                    Button("刷新") { Task { await refresh(manual: true) } }
                }
            }
        } else if library.folderName == nil {
            ContentUnavailableView {
                Label("还没有连接曲谱文件夹", systemImage: "folder")
            } description: {
                Text("选择存有 MusicXML 或 MXL 的文件夹。文件会保留在原来的位置。")
            } actions: {
                chooseFolderButton.accessibilityIdentifier("library.chooseFolder")
            }
            .accessibilityIdentifier("library.empty")
        } else {
            ContentUnavailableView {
                Label("文件夹中没有曲谱", systemImage: "music.note")
            } description: {
                Text("放入 MusicXML 或 MXL 后刷新。")
            } actions: {
                Button("刷新") { Task { await refresh(manual: true) } }
            }
            .accessibilityIdentifier("library.empty")
        }
    }

    private func refresh(manual: Bool = false) async {
        if manual {
            await library.refreshLibrary()
        } else {
            await library.loadLibrary()
        }
        guard !Task.isCancelled else { return }
        restoreRecentSelection()
    }

    private func restoreRecentSelection() {
        guard selection == nil, let recent = session.lastLibrarySelection,
              library.entries.contains(where: { $0.id == recent.songID }) else { return }
        selection = recent.songID
    }
}

struct SongLibraryBrowseState {
    let visibleEntries: [SongLibraryEntry]
    let selection: UUID?
    let selectedEntry: SongLibraryEntry?

    init(entries: [SongLibraryEntry], search: String, selection: UUID?) {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        visibleEntries = query.isEmpty ? entries : entries.filter {
            $0.resourceTitle.localizedStandardContains(query)
        }
        self.selection = entries.first { $0.id == selection }?.id
        selectedEntry = visibleEntries.first { $0.id == selection }
    }
}

private struct RecitalResourceDetail: View {
    let entry: SongLibraryEntry
    let library: SongLibraryViewModel
    let session: RecitalSession
    let modelPhysicalIdentity: String?
    let canOpenPerformance: Bool
    let onPlay: (@MainActor (RecitalCatalog.Entry) -> Void)?

    @State private var written: PreparedWrittenScore?
    @State private var versions: [RecitalCatalog.Entry] = []
    @State private var choice: String?
    @State private var scoreError: String?
    @State private var versionError: String?

    private var availableVersions: [RecitalCatalog.Entry] {
        versions.filter { $0.isAvailable(forModel: modelPhysicalIdentity) }
    }

    private var selectedVersion: RecitalCatalog.Entry? {
        let available = availableVersions
        return available.first { $0.id == choice }
            ?? session.lastLibrarySelection?.matching(in: available)
            ?? available.first
    }

    var body: some View {
        detail
            .toolbar { ToolbarItem(placement: .primaryAction) { playButton } }
            .task(id: library.revision) { await loadScore() }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                heading
                if written != nil {
                    VStack(alignment: .leading, spacing: 5) {
                        versionControl
                        versionStatus
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            scorePreview.padding(.horizontal, 24)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.resourceTitle).font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("library.selectedTitle")
            if let creators = written?.sourceScore.composers, !creators.isEmpty {
                Text(creators.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var versionControl: some View {
        let available = availableVersions
        if available.count > 1 {
            Picker("演奏版本", selection: Binding(get: { selectedVersion?.id }, set: { choice = $0 })) {
                ForEach(available) { version in
                    Text(verbatim: version.source?.performanceFile == nil ? "按谱播放" : version.title)
                        .tag(Optional(version.id))
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 300, alignment: .leading)
            .accessibilityIdentifier("library.version")
        }
    }

    @ViewBuilder private var versionStatus: some View {
        if let versionError {
            Label(versionError, systemImage: "exclamationmark.circle").font(.callout)
        } else if let selectedVersion {
            let hasPerformanceFile = selectedVersion.source?.performanceFile != nil
            Label(hasPerformanceFile ? "欣赏时验证演奏文件" : "仅音乐与琴键",
                  systemImage: hasPerformanceFile ? "doc.text" : "pianokeys")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("library.motionStatus")
        } else {
            ProgressView("正在读取演奏版本…").controlSize(.small)
        }
    }

    @ViewBuilder private var scorePreview: some View {
        if let written {
            GrandStaffNotationView(projection: written.notationProjection, measureSpans: written.measureSpans,
                context: written.attributeTimeline.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: 0) })
                .accessibilityLabel("曲谱预览")
                .accessibilityIdentifier("library.scorePreview")
        } else if let scoreError {
            ContentUnavailableView("无法显示曲谱", systemImage: "music.note",
                description: Text(scoreError))
        } else {
            ProgressView("正在读取曲谱…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var playButton: some View {
        if let onPlay, let selectedVersion {
            Button("欣赏", systemImage: "play") { onPlay(selectedVersion) }
                .disabled(!canOpenPerformance)
                .accessibilityIdentifier("library.recital")
        }
    }

    private func loadScore() async {
        written = nil
        scoreError = nil
        versionError = nil
        versions = []
        do {
            let resolved = try await library.resolve(songID: entry.id).get()
            let score = try await RecitalArchiveLoader.previewLinkedScore(resolved)
            try Task.checkCancellation()
            written = score
            do {
                let matches = try await session.loader.libraryChoices(for: resolved.scoreURL, songID: entry.id,
                    title: entry.resourceTitle, folderURL: resolved.folderURL,
                    scoreRevision: score.identity.scoreRevision)
                try Task.checkCancellation()
                versions = matches
            } catch {
                guard !Task.isCancelled else { return }
                versionError = "无法读取演奏版本：\(error.localizedDescription)"
            }
        } catch {
            guard !Task.isCancelled else { return }
            scoreError = error.localizedDescription
        }
    }
}
