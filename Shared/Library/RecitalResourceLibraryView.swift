import Library
import MusicXML
import PianoNotation
import ScorePreparation
import SwiftUI
import UniformTypeIdentifiers

/// This window browses stored scores and validated motion. Only the host's
/// explicit recital action can select an instrument or start a stage.
struct RecitalResourceLibraryView: View {
    let library: SongLibraryViewModel
    let resolver: any SongLibraryEntryResolving
    let session: RecitalSession
    @Binding var selection: UUID?
    @State private var search = ""
    var onPlay: (@MainActor (SongLibraryEntry, RecitalCatalog.Entry) -> Void)?
    @State private var conflictID: UUID?
    @State private var deletion: SongLibraryEntry?
    @State private var pickerOpen = false

    var body: some View {
        navigation
        .safeAreaInset(edge: .top) {
            if library.importState.isActive {
                LibraryImportStatusView(state: library.importState, onReviewConflict: { conflictID = $0 },
                    onCancelCurrent: { id in Task { await library.cancelPendingImport(operationID: id) } },
                    onContinue: { Task { await library.continueAfterImportFailure() } },
                    onCancelAll: { Task { await library.cancelAllImports() } })
                    .padding()
            }
        }
        .fileImporter(isPresented: $pickerOpen, allowedContentTypes: [.xml, .musicXML, .compressedMusicXML],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await library.importMusicXML(from: urls) }
            case .failure(let error): library.errorMessage = error.localizedDescription
            }
        }
        .alert("无法完成操作", isPresented: Binding(
            get: { library.errorMessage != nil }, set: { if !$0 { library.dismissError() } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(library.errorMessage ?? "")
        }
        .confirmationDialog("处理同名曲谱", isPresented: Binding(
            get: { pendingImport != nil }, set: { if !$0 { conflictID = nil } }
        ), titleVisibility: .visible, presenting: pendingImport) { pending in
            let presentation = SongLibraryImportConflictPresentation(conflict: pending.conflict)
            if let action = presentation.actionTitle {
                Button(action, role: presentation.actionRole) {
                    Task { await library.confirmPendingImport(operationID: pending.id) }
                }
            }
            Button("跳过此项", role: .cancel) {
                Task { await library.cancelPendingImport(operationID: pending.id) }
            }
        } message: { pending in
            Text(SongLibraryImportConflictPresentation(conflict: pending.conflict).message)
        }
        .alert("删除曲谱？", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { entry in
            Button("删除", role: .destructive) { Task { await library.deleteEntry(entryID: entry.id) } }
            Button("取消", role: .cancel) {}
        } message: { entry in
            Text("将从资源库删除“\(entry.displayName)”。")
        }
        .task {
            await library.loadLibrary()
            guard !Task.isCancelled, selection == nil, let recent = session.lastLibrarySelection,
                  library.entries.contains(where: { $0.id == recent.songID }) else { return }
            selection = recent.songID
        }
        .onDisappear {
            Task { @MainActor in
                await library.cancelAllImports()
                await library.flushPendingSelectionPersistence()
            }
        }
    }

    private var navigation: some View {
        let entries = library.entries
        let browse = SongLibraryBrowseState(entries: entries, search: search, selection: selection)
        return NavigationSplitView {
            List(browse.visibleEntries, selection: $selection) { entry in
                Label(entry.resourceTitle, systemImage: "music.note")
                    .tag(entry.id)
                    .accessibilityIdentifier("library.song.\(entry.id.uuidString)")
                    .contextMenu { deleteButton(for: entry) }
            }
            .listStyle(.sidebar)
            #if os(macOS)
            .onDeleteCommand(perform: deleteCommand(for: browse.selectedEntry))
            #endif
            .navigationSplitViewColumnWidth(min: 180, ideal: 228, max: 360)
        } detail: {
            if library.bootstrapState != .ready || entries.isEmpty {
                libraryStatus
            } else if browse.visibleEntries.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if let selectedEntry = browse.selectedEntry {
                RecitalResourceDetail(entry: selectedEntry, resolver: resolver, session: session,
                    canModifyLibrary: library.canModifyLibrary, onImportScore: { pickerOpen = true },
                    onVersionsChanged: library.didChangeRecitalVersions, onPlay: onPlay,
                    onDelete: canDelete(selectedEntry) ? { deletion = selectedEntry } : nil)
                    .id(selectedEntry.scoreFileVersionID)
            } else {
                ContentUnavailableView("选择一份曲谱", systemImage: "music.note.list",
                    description: Text("从左侧选择曲谱以预览乐谱和演奏版本。"))
            }
        }
        .navigationSplitViewStyle(.balanced)
        .searchable(text: $search, placement: .sidebar, prompt: "搜索曲谱")
        .toolbar {
            if browse.selectedEntry == nil {
                ToolbarItem {
                    LibraryAddMenu(canImport: library.canModifyLibrary, onImportScore: { pickerOpen = true })
                }
            }
        }
        .onChange(of: entries.map(\.id), initial: true) { _, _ in
            if library.bootstrapState == .ready { selection = browse.selection }
        }
    }

    #if os(macOS)
    private func deleteCommand(for entry: SongLibraryEntry?) -> (() -> Void)? {
        guard let entry, canDelete(entry) else { return nil }
        return { deletion = entry }
    }
    #endif

    private func canDelete(_ entry: SongLibraryEntry) -> Bool {
        library.canModifyLibrary && entry.isBundled != true
    }

    private func deleteButton(for entry: SongLibraryEntry) -> some View {
        Button("删除曲谱…", systemImage: "trash", role: .destructive) { deletion = entry }
            .disabled(!canDelete(entry))
    }

    private var pendingImport: SongLibraryPendingImport? {
        guard case let .awaitingConfirmation(pending, _, _) = library.importState,
              pending.id == conflictID else { return nil }
        return pending
    }

    @ViewBuilder private var libraryStatus: some View {
        switch library.bootstrapState {
        case .pending, .loading:
            ProgressView("正在加载曲谱…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView {
                Label("无法加载曲谱", systemImage: "exclamationmark.circle")
            } actions: {
                Button("重试") { Task { await library.loadLibrary() } }
            }
        case .ready:
            ContentUnavailableView {
                Label("还没有曲谱", systemImage: "music.note")
            } description: {
                Text("用工具栏的「＋」导入 MusicXML 或 MXL。")
            }
            .accessibilityIdentifier("library.empty")
        }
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

private struct LibraryAddMenu: View {
    let canImport: Bool
    let onImportScore: () -> Void
    var onImportVersion: (() -> Void)?

    var body: some View {
        Menu("添加", systemImage: "plus") {
            Button("导入曲谱…", systemImage: "music.note", action: onImportScore)
            Button("添加演奏版本…", systemImage: "music.note.list") { onImportVersion?() }
                .disabled(onImportVersion == nil)
        }
        .disabled(!canImport)
        .accessibilityIdentifier("library.import")
    }
}

private struct RecitalResourceDetail: View {
    let entry: SongLibraryEntry
    let resolver: any SongLibraryEntryResolving
    let session: RecitalSession
    let canModifyLibrary: Bool
    let onImportScore: () -> Void
    let onVersionsChanged: @MainActor () -> Void
    let onPlay: (@MainActor (SongLibraryEntry, RecitalCatalog.Entry) -> Void)?
    let onDelete: (() -> Void)?

    @State private var written: PreparedWrittenScore?
    @State private var showAdditionalPicker = false
    @State private var versionDeletion: RecitalCatalog.Entry?
    @State private var editInFlight = false
    @State private var editError: String?
    @State private var refresh = 0
    @State private var versions: [RecitalCatalog.Entry] = []
    @State private var choice: String?
    @State private var usesRestoredChoice = false
    @State private var motion: RecitalResourceMotion?
    @State private var scoreError: String?
    @State private var versionError: String?

    private var selectedVersion: RecitalCatalog.Entry? { versions.first { $0.id == choice } }

    var body: some View {
        detail
        .toolbar {
            ToolbarItem {
                LibraryAddMenu(canImport: canModifyLibrary && !editInFlight, onImportScore: onImportScore,
                    onImportVersion: written == nil ? nil : { showAdditionalPicker = true })
            }
            ToolbarItem {
                Menu("曲谱操作", systemImage: "ellipsis.circle") {
                    Button("删除当前演奏版本…", systemImage: "trash", role: .destructive) {
                        versionDeletion = selectedVersion
                    }
                    .disabled(!canModifyLibrary || editInFlight || selectedVersion?.source?.performanceFile == nil)
                    Button("删除曲谱…", systemImage: "trash", role: .destructive) { onDelete?() }
                        .disabled(onDelete == nil || editInFlight)
                }
                .accessibilityIdentifier("library.scoreActions")
            }
            ToolbarItem(placement: .primaryAction) { playButton }
        }
        .fileImporter(isPresented: $showAdditionalPicker,
                      allowedContentTypes: [UTType(filenameExtension: RecitalPerformanceFile.fileExtension) ?? .data]) { result in
            Task { await importPerformance(result) }
        }
        .alert("删除演奏版本？", isPresented: Binding(
            get: { versionDeletion != nil }, set: { if !$0 { versionDeletion = nil } }
        ), presenting: versionDeletion) { version in
            Button("删除", role: .destructive) { Task { await deletePerformance(version) } }
            Button("取消", role: .cancel) {}
        } message: { version in
            Text("将删除“\(version.title)”。原谱及其他演奏版本会保留。")
        }
        .alert("无法修改演奏版本", isPresented: Binding(get: { editError != nil }, set: { if !$0 { editError = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(editError ?? "")
        }
        .task(id: entry.scoreFileVersionID) { await loadScore() }
        .task(id: LoadKey(versionID: choice, refresh: refresh)) { await inspectMotion() }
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
            .disabled(editInFlight)
            .accessibilityIdentifier("library.version")
        }
    }

    @ViewBuilder private var versionStatus: some View {
        if editInFlight {
            ProgressView("正在更新演奏版本…").controlSize(.small)
        } else if let versionError {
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
                .disabled(editInFlight || motion?.hasPreparedMusic != true)
                .accessibilityIdentifier("library.recital")
        }
    }

    private func selectVersion(_ versionID: String?) {
        usesRestoredChoice = false
        motion = nil
        choice = versionID
    }

    private struct LoadKey: Equatable {
        let versionID: String?
        let refresh: Int
    }

    private func loadScore() async {
        written = nil
        scoreError = nil
        versionError = nil
        versions = []
        choice = nil
        motion = nil
        do {
            let resolved = try await resolver.resolve(songID: entry.id).get()
            let score = try await ScorePreparationService().prepareWritten(songID: entry.id, from: resolved.scoreURL)
            try Task.checkCancellation()
            written = score
            let loader = session.loader
            do {
                let matches = try await loader.libraryChoices(for: resolved.scoreURL, songID: entry.id, title: entry.resourceTitle)
                try Task.checkCancellation()
                versions = matches
                let restored = session.lastLibrarySelection?.matching(in: matches)
                usesRestoredChoice = restored != nil && restored != matches.first
                choice = restored?.id ?? matches.first?.id
            } catch is CancellationError { return }
            catch {
                guard !Task.isCancelled else { return }
                versionError = "无法核对演出版本：\(error.localizedDescription)"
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
            let loader = session.loader
            let result = try await RecitalResourceMotion.inspect(selectedVersion, using: loader)
            try Task.checkCancellation()
            motion = result
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, choice == selectedVersion.id else { return }
            if usesRestoredChoice {
                selectVersion(versions.first?.id)
            } else {
                motion = .unavailable(error.localizedDescription)
            }
        }
    }

    private func importPerformance(_ result: Result<URL, any Error>) async {
        await editVersions { owner in
            let url = try result.get()
            let loader = session.loader
            let imported = try await loader.importVersion(from: url, for: entry.id, ownerScoreURL: owner.scoreURL)
            onVersionsChanged()
            versions = try await loader.libraryChoices(for: owner.scoreURL, songID: entry.id, title: entry.resourceTitle)
            versionError = nil
            selectVersion(imported.id)
            refresh += 1
        }
    }

    private func deletePerformance(_ version: RecitalCatalog.Entry) async {
        await editVersions { owner in
            try await session.loader.deleteVersion(version, for: entry.id, ownerScoreURL: owner.scoreURL)
            versions.removeAll { $0.id == version.id }
            if choice == version.id { selectVersion(versions.first?.id) }
            onVersionsChanged()
        }
    }

    private func editVersions(_ edit: (ResolvedSongLibraryEntry) async throws -> Void) async {
        guard canModifyLibrary, !editInFlight else { return }
        editInFlight = true
        defer { editInFlight = false }
        do {
            let owner = try await resolver.resolve(songID: entry.id).get()
            guard owner.entry.scoreFileVersionID == entry.scoreFileVersionID else {
                throw RecitalArchiveError.inconsistentPerformance
            }
            try await edit(owner)
        } catch is CancellationError { return }
        catch { editError = error.localizedDescription }
    }

}

private struct LibraryImportStatusView: View {
    let state: SongLibraryImportState
    let onReviewConflict: (UUID) -> Void
    let onCancelCurrent: (UUID) -> Void
    let onContinue: () -> Void
    let onCancelAll: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
            }

            Text(statusText)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)

            switch state {
            case let .awaitingConfirmation(pending, _, _):
                Button("处理此项") { onReviewConflict(pending.id) }
                    .buttonStyle(.borderedProminent)
                Button("取消此项") { onCancelCurrent(pending.id) }
                Button("取消剩余导入", role: .cancel, action: onCancelAll)
            case .itemFailure:
                Button("继续下一项", action: onContinue)
                    .buttonStyle(.borderedProminent)
                Button("取消剩余导入", role: .cancel, action: onCancelAll)
            case .cancelling:
                EmptyView()
            case .idle, .staging, .processing:
                // 父视图仅在导入进行中创建此视图。
                Button("取消导入", role: .cancel, action: onCancelAll)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
    }

    private var showsProgress: Bool {
        switch state {
        case .staging, .processing, .cancelling:
            true
        case .idle, .awaitingConfirmation, .itemFailure:
            false
        }
    }

    private var statusText: String {
        switch state {
        case .cancelling:
            "正在安全取消导入…"
        case let .staging(count):
            "正在暂存 \(count) 项曲谱…"
        case let .processing(_, index, count):
            "正在导入第 \(index)/\(count) 项…"
        case let .awaitingConfirmation(pending, index, count):
            "第 \(index)/\(count) 项“\(pending.fileName)”需要确认后才能继续。"
        case let .itemFailure(failure, index, count):
            "第 \(index)/\(count) 项“\(failure.fileName)”失败：\(failure.message)"
        case .idle:
            ""
        }
    }
}

struct SongLibraryImportConflictPresentation {
    let actionTitle: String?
    let actionRole: ButtonRole?
    let message: String

    init(conflict: SongLibraryImportConflictKind) {
        switch conflict {
        case .indexedTarget:
            actionTitle = "替换现有曲谱"
            actionRole = .destructive
            message = "将替换现有曲谱文件并保留曲目名称和曲库位置。"
        case .indexedMissingTarget:
            actionTitle = "修复缺失曲谱"
            actionRole = nil
            message = "曲库条目仍在，但曲谱文件缺失。将用所选文件修复该曲目。"
        case .filesystemOrphan:
            actionTitle = "替换并加入曲库"
            actionRole = .destructive
            message = "同名文件尚未加入曲库。将替换该文件并创建新的曲库条目。"
        case .none:
            actionTitle = "继续导入"
            actionRole = nil
            message = "冲突已消失，将按新曲谱导入。"
        case .ambiguousIndexedTargets:
            actionTitle = nil
            actionRole = nil
            message = "多个曲库条目指向同一文件，无法安全判断要更新哪一项。"
        }
    }
}
