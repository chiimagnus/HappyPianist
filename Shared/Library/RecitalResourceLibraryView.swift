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
    let performers: RecitalPerformerSelection
    @Binding var path: [UUID]
    var onPlay: (@MainActor (SongLibraryEntry, RecitalCatalog.Entry, UUID?) -> Void)?
    @State private var conflictID: UUID?
    @State private var deletion: SongLibraryEntry?
    @State private var picker = PickerTarget.score
    @State private var pickerOpen = false
    @State private var performerPickerError: String?

    private enum PickerTarget: Equatable {
        case score, performer
        var types: [UTType] {
            switch self { case .score: [.xml, .musicXML, .compressedMusicXML]; case .performer: [.folder] }
        }
    }
    private let columns = [GridItem(.adaptive(minimum: 130), spacing: 20, alignment: .top)]

    var body: some View {
        NavigationStack(path: $path) {
            overview
                .navigationTitle("曲谱")
                .navigationDestination(for: UUID.self) { id in
                    if let entry = library.entries.first(where: { $0.id == id }) {
                        RecitalResourceDetail(entry: entry, resolver: resolver, performers: performers,
                            onVersionImported: library.didImportRecitalVersion, onPlay: onPlay)
                    } else {
                        ContentUnavailableView("曲谱已移除", systemImage: "music.note")
                    }
                }
                .toolbar {
                    ToolbarItemGroup {
                        Button("导入人物…", systemImage: "person.crop.circle.badge.plus") {
                            openPicker(.performer)
                        }
                        .disabled(!performers.isReady || performers.isChanging)
                        .accessibilityIdentifier("library.importPerformer")
                        Button("导入曲谱…", systemImage: "plus") { openPicker(.score) }
                            .disabled(!library.canModifyLibrary)
                            .accessibilityIdentifier("library.import")
                    }
                }
        }
        .safeAreaInset(edge: .top) {
            if library.importState.isActive {
                LibraryImportStatusView(state: library.importState, onReviewConflict: { conflictID = $0 },
                    onCancelCurrent: { id in Task { await library.cancelPendingImport(operationID: id) } },
                    onContinue: { Task { await library.continueAfterImportFailure() } },
                    onCancelAll: { Task { await library.cancelAllImports() } })
                    .padding()
            }
        }
        .fileImporter(isPresented: $pickerOpen, allowedContentTypes: picker.types, allowsMultipleSelection: picker == .score) { result in
            switch (picker, result) {
            case let (.score, .success(urls)):
                Task { await library.importMusicXML(from: urls) }
            case let (.performer, .success(urls)):
                guard let url = urls.first else { return }
                performers.importRole(from: url, requiresBinding: true, activateOnSuccess: false) {
                    performerPickerError = $0
                }
            case let (_, .failure(error)):
                library.errorMessage = error.localizedDescription
            }
        }
        .alert("无法完成操作", isPresented: Binding(
            get: { library.errorMessage != nil || performerPickerError != nil || performers.errorMessage != nil },
            set: { presented in
                if !presented { library.dismissError(); performerPickerError = nil; performers.errorMessage = nil }
            }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(library.errorMessage ?? performerPickerError ?? performers.errorMessage ?? "")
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
        .task { await library.loadLibrary() }
        .task { await performers.restore() }
        .onDisappear {
            Task { @MainActor in
                await library.cancelAllImports()
                await library.flushPendingSelectionPersistence()
            }
        }
    }

    private func openPicker(_ target: PickerTarget) {
        picker = target
        pickerOpen = true
    }

    private var pendingImport: SongLibraryPendingImport? {
        guard case let .awaitingConfirmation(pending, _, _) = library.importState,
              pending.id == conflictID else { return nil }
        return pending
    }

    @ViewBuilder private var overview: some View {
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
            if library.entries.isEmpty {
                ContentUnavailableView {
                    Label("还没有曲谱", systemImage: "music.note")
                } description: {
                    Text("导入 MusicXML 或 MXL。")
                } actions: {
                    Button("导入曲谱…") { openPicker(.score) }
                        .disabled(!library.canModifyLibrary)
                        .buttonStyle(.borderedProminent)
                }
                .accessibilityIdentifier("library.empty")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(library.entries) { entry in
                            NavigationLink(value: entry.id) {
                                RecitalScoreCover(title: entry.resourceTitle, entryID: entry.id)
                            }
                            .buttonStyle(.plain)
                            #if os(visionOS)
                            .hoverEffect(.highlight)
                            #endif
                            .accessibilityIdentifier("library.song.\(entry.id.uuidString)")
                            .contextMenu {
                                Button("删除曲谱…", systemImage: "trash", role: .destructive) { deletion = entry }
                                    .disabled(!library.canModifyLibrary || entry.isBundled == true)
                            }
                        }
                    }.padding(24)
                }
            }
        }
    }
}

private struct RecitalScoreCover: View {
    let title: String
    let entryID: UUID

    var body: some View {
        let colors: [Color] = [.pink, .teal, .indigo, .orange]
        let accent = colors[Int(entryID.uuid.0) % colors.count]
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 14)
                .fill(accent.opacity(0.15))
                .overlay {
                    Image(systemName: "music.note.list")
                        .font(.system(.largeTitle, design: .rounded, weight: .regular))
                        .foregroundStyle(accent)
                }
                .frame(width: 92, height: 110)
                .accessibilityHidden(true)
            Text(title).font(.callout).multilineTextAlignment(.center).lineLimit(2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 156, alignment: .top)
        .contentShape(Rectangle())
    }
}

private struct RecitalResourceDetail: View {
    let entry: SongLibraryEntry
    let resolver: any SongLibraryEntryResolving
    let performers: RecitalPerformerSelection
    let onVersionImported: @MainActor () -> Void
    let onPlay: (@MainActor (SongLibraryEntry, RecitalCatalog.Entry, UUID?) -> Void)?

    @State private var baseWritten: PreparedWrittenScore?
    @State private var written: PreparedWrittenScore?
    @State private var additionalResourceIsMotion = false
    @State private var showAdditionalPicker = false
    @State private var editInFlight = false
    @State private var editError: String?
    @State private var refresh = 0
    @State private var versions: [RecitalCatalog.Entry] = []
    @State private var choice: String?
    @State private var performerID: UUID?
    @State private var motion: RecitalResourceMotion?
    @State private var scoreError: String?
    @State private var versionError: String?

    private var selectedVersion: RecitalCatalog.Entry? { versions.first { $0.id == choice } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.resourceTitle).font(.title2.weight(.semibold))
                    .accessibilityIdentifier("library.selectedTitle")
                if let creators = written?.sourceScore.composers, !creators.isEmpty {
                    Text(creators.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 20) {
                if versions.count > 1 {
                    Picker("演奏版本", selection: $choice) {
                        ForEach(versions) { version in Text(verbatim: version.title).tag(Optional(version.id)) }
                    }
                    .accessibilityIdentifier("library.version")
                }
                Picker("预览人物", selection: $performerID) {
                    Text(verbatim: performers.bundledTitle).tag(nil as UUID?)
                    ForEach(performers.roles) { role in
                        Text(verbatim: role.profile.title).tag(Optional(role.id))
                    }
                }
                .accessibilityIdentifier("library.previewPerformer")
            }
            .pickerStyle(.menu)
            .disabled(editInFlight)
            if let selectedVersion, versions.count <= 1 {
                Text(verbatim: selectedVersion.title).font(.subheadline).foregroundStyle(.secondary)
            }
            if let versionError {
                Label(versionError, systemImage: "exclamationmark.circle").font(.callout)
            } else if let motion {
                Label(motion.title, systemImage: motion.symbol)
                    .font(.callout)
                    .accessibilityIdentifier("library.motionStatus")
                if let detail = motion.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            } else if written != nil {
                ProgressView("正在检查演奏版本…").controlSize(.small)
            }
            if editInFlight { ProgressView("正在校验…").controlSize(.small) }
            Divider()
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
            if let onPlay, let selectedVersion {
                Button("欣赏", systemImage: "pianokeys") { onPlay(entry, selectedVersion, performerID) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!performers.isReady || performers.isChanging || motion?.hasPreparedMusic != true)
                    .accessibilityIdentifier("library.recital")
            }
        }
        .padding(20)
        .navigationTitle("曲谱详情")
        .toolbar {
            ToolbarItem {
                Menu("添加到此曲谱", systemImage: "plus.circle") {
                    Button("导入演奏版本…", systemImage: "folder") { openAdditionalPicker(isMotion: false) }
                        .disabled(baseWritten == nil)
                    Button("导入动作…", systemImage: "figure.seated.side") { openAdditionalPicker(isMotion: true) }
                        .disabled(selectedVersion == nil || motion?.hasPreparedMusic != true)
                }
                .disabled(editInFlight)
            }
        }
        .fileImporter(isPresented: $showAdditionalPicker, allowedContentTypes: [additionalResourceIsMotion ? .json : .folder]) { result in
            let isMotion = additionalResourceIsMotion
            let archive = selectedVersion
            let roleID = performerID
            Task { await importResource(result, isMotion: isMotion, archive: archive, roleID: roleID) }
        }
        .alert("导入未完成", isPresented: Binding(get: { editError != nil }, set: { if !$0 { editError = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(editError ?? "")
        }
        .task(id: entry.scoreFileVersionID) { await loadScore() }
        .task(id: LoadKey(versionID: choice, roleID: performerID, motionRevision: performers.presentation.session.motionLibraryRevision, refresh: refresh)) {
            await inspectMotion()
        }
    }

    private struct LoadKey: Equatable {
        let versionID: String?
        let roleID: UUID?
        let motionRevision: UInt
        let refresh: Int
    }

    private func loadScore() async {
        baseWritten = nil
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
            baseWritten = score
            written = score
            let loader = try performers.previewLoader(roleID: nil)
            do {
                let matches = try await loader.catalog(matching: resolved.scoreURL, songID: entry.id)
                try Task.checkCancellation()
                versions = matches
                choice = matches.first?.id
                if matches.isEmpty { motion = .scoreOnly }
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
        guard let selectedVersion else {
            written = baseWritten
            return
        }
        motion = nil
        do {
            let loader = try performers.previewLoader(roleID: performerID)
            let score = try await loader.readVersionScore(selectedVersion, songID: entry.id)
            try Task.checkCancellation()
            written = score
            let result = try await RecitalResourceMotion.inspect(selectedVersion, using: loader)
            try Task.checkCancellation()
            motion = result
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled else { return }
            motion = .unavailable(error.localizedDescription)
        }
    }

    private func openAdditionalPicker(isMotion: Bool) {
        additionalResourceIsMotion = isMotion
        showAdditionalPicker = true
    }

    private func importResource(_ result: Result<URL, any Error>, isMotion: Bool,
                                archive: RecitalCatalog.Entry?, roleID: UUID?) async {
        guard !editInFlight else { return }
        editInFlight = true
        defer { editInFlight = false }
        do {
            let url = try result.get()
            if isMotion {
                guard let archive else { return }
                let loader = try performers.previewLoader(roleID: roleID)
                let program = try await loader.load(archive)
                _ = try await RecitalMotionLibrary().importMotion(from: url, for: program)
                refresh += 1
            } else {
                let owner = try await resolver.resolve(songID: entry.id).get()
                let loader = try performers.previewLoader(roleID: nil)
                let imported = try await loader.importVersion(from: url, for: entry.id, ownerScoreURL: owner.scoreURL)
                versions = try await loader.catalog(matching: owner.scoreURL, songID: entry.id)
                choice = imported.id
                refresh += 1
                onVersionImported()
            }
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
