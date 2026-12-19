import Library
import MusicXML
import PianoNotation
import ScorePreparation
import SwiftUI
import UniformTypeIdentifiers

/// Browsing the connected folder never starts an instrument or stage.
struct RecitalResourceLibraryView: View {
    let library: SongLibraryViewModel
    let resolver: any SongLibraryEntryResolving
    let session: RecitalSession
    @Binding var selection: UUID?
    var onPlay: (@MainActor (SongLibraryEntry, RecitalCatalog.Entry) -> Void)?

    @Environment(\.scenePhase) private var scenePhase
    @State private var search = ""
    @State private var pickerOpen = false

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
            .navigationSplitViewColumnWidth(min: 180, ideal: 228, max: 360)
        } detail: {
            if entries.isEmpty {
                libraryStatus
            } else if browse.visibleEntries.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if let selectedEntry = browse.selectedEntry {
                RecitalResourceDetail(entry: selectedEntry, resolver: resolver, session: session,
                    revision: library.revision, onPlay: onPlay)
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
    let resolver: any SongLibraryEntryResolving
    let session: RecitalSession
    let revision: Int
    let onPlay: (@MainActor (SongLibraryEntry, RecitalCatalog.Entry) -> Void)?

    @State private var written: PreparedWrittenScore?
    @State private var versions: [RecitalCatalog.Entry] = []
    @State private var choice: String?
    @State private var usesRestoredChoice = false
    @State private var motion: RecitalResourceMotion?
    @State private var scoreError: String?
    @State private var versionError: String?

    private var selectedVersion: RecitalCatalog.Entry? { versions.first { $0.id == choice } }

    var body: some View {
        detail
            .toolbar { ToolbarItem(placement: .primaryAction) { playButton } }
            .task(id: revision) { await loadScore() }
            .task(id: selectedVersion) { await inspectMotion() }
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
        if versions.count > 1 {
            Picker("演奏版本", selection: Binding(get: { choice }, set: { newChoice in
                guard choice != newChoice else { return }
                selectVersion(newChoice)
            })) {
                ForEach(versions) { version in
                    Text(verbatim: version.source?.performanceFile == nil && version.source != nil
                        ? "按谱播放" : version.title).tag(Optional(version.id))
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
        } else if let motion {
            VStack(alignment: .leading, spacing: 4) {
                Label(motion.title, systemImage: motion.symbol)
                    .accessibilityIdentifier("library.motionStatus")
                if let detail = motion.detail { Text(detail) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        } else if written != nil {
            ProgressView("正在检查演奏版本…").controlSize(.small)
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
            Button("欣赏", systemImage: "play") { onPlay(entry, selectedVersion) }
                .disabled(motion?.hasPreparedMusic != true)
                .accessibilityIdentifier("library.recital")
        }
    }

    private func selectVersion(_ versionID: String?) {
        usesRestoredChoice = false
        motion = nil
        choice = versionID
    }

    private func loadScore() async {
        let previousChoice = choice
        let previouslyRestored = usesRestoredChoice
        written = nil
        scoreError = nil
        versionError = nil
        versions = []
        choice = nil
        motion = nil
        do {
            let resolved = try await resolver.resolve(songID: entry.id).get()
            let score = try await RecitalArchiveLoader.previewLinkedScore(resolved)
            try Task.checkCancellation()
            written = score
            let loader = session.loader
            do {
                let matches = try await loader.libraryChoices(for: resolved.scoreURL, songID: entry.id,
                    title: entry.resourceTitle, folderURL: resolved.folderURL)
                try Task.checkCancellation()
                guard matches.first?.source?.scoreHash == score.identity.scoreRevision else {
                    written = nil
                    scoreError = "曲谱在读取时变更了，请刷新曲库。"
                    return
                }
                versions = matches
                if let previous = matches.first(where: { $0.id == previousChoice }) {
                    usesRestoredChoice = previouslyRestored
                    choice = previous.id
                } else {
                    let restored = session.lastLibrarySelection?.matching(in: matches)
                    usesRestoredChoice = restored != nil && restored != matches.first
                    choice = restored?.id ?? matches.first?.id
                }
            } catch is CancellationError { return }
            catch {
                guard !Task.isCancelled else { return }
                versionError = "无法核对演奏版本：\(error.localizedDescription)"
            }
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled else { return }
            scoreError = error.localizedDescription
        }
    }

    private func inspectMotion() async {
        guard let selectedVersion else { return }
        do {
            let result = try await RecitalResourceMotion.inspect(selectedVersion, using: session.loader)
            guard !Task.isCancelled, self.selectedVersion == selectedVersion else { return }
            motion = result
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, self.selectedVersion == selectedVersion else { return }
            if usesRestoredChoice {
                selectVersion(versions.first?.id)
            } else {
                motion = .unavailable(error.localizedDescription)
            }
        }
    }
}
