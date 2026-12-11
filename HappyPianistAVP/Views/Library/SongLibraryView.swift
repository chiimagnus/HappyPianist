import Diagnostics
import Library
import MusicXML
import SwiftUI

struct SongLibraryView: View {
    @Bindable var viewModel: SongLibraryViewModel
    @Bindable var diagnosticsViewModel: DiagnosticsViewModel
    let isPracticeSetupReady: Bool
    let recitalSession: RecitalSession
    let onChoosePiano: @MainActor () -> Void
    let onStartPractice: @MainActor (UUID) -> Void
    let onStartRecital: @MainActor () -> Void

    @State private var pendingImportConfirmationID: UUID?
    @State private var pendingDeletion: SongLibraryEntry?
    @State private var isSongPickerPresented = false
    @State private var diagnosticsPresentation: DiagnosticsPresentation?
    @State private var pendingPracticeReset: SongPracticeLibraryUnavailable?
    @State private var isPracticeProgressPresented = false
    @State private var libraryViewHeight = LibraryWindowLayout.idealHeight

    var body: some View {
        let entries = viewModel.entries
        let selectedIndex = entries.firstIndex(where: { $0.id == viewModel.selectedEntryID })
        let selectedEntry = selectedIndex.map { entries[$0] }
        let selectedPresentation = selectedEntry.map { SongLibraryTrackPresentation(entry: $0) }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("选择钢琴", systemImage: "pianokeys", action: onChoosePiano)

                Spacer()

                Button("曲谱", systemImage: "music.note.list") {
                    isSongPickerPresented = true
                }
                .disabled(entries.isEmpty)
                .accessibilityIdentifier("library.chooseSong")
                .popover(isPresented: $isSongPickerPresented) {
                    VStack(spacing: 0) {
                        List(entries) { entry in
                            Button {
                                viewModel.selectEntry(entry.id)
                                isSongPickerPresented = false
                            } label: {
                                HStack {
                                    Text(SongLibraryTrackPresentation(entry: entry).title)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    if entry.id == viewModel.selectedEntryID {
                                        Image(systemName: "checkmark")
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(entry.id == viewModel.selectedEntryID ? .isSelected : [])
                            .accessibilityIdentifier("library.song.\(entry.id.uuidString)")
                        }
                        .listStyle(.plain)
                        if let selectedEntry, selectedEntry.isBundled != true {
                            Divider()
                            Button("删除当前曲目", systemImage: "trash", role: .destructive) {
                                pendingDeletion = selectedEntry
                            }
                            .disabled(viewModel.importState.isActive)
                            .accessibilityIdentifier("library.delete")
                            .padding(12)
                        }
                    }
                    .frame(width: 420, height: min(CGFloat(entries.count) * 72 + 80, 500))
                    .presentationBreakthroughEffect(.prominent)
                    .alert(
                        "删除曲目？",
                        isPresented: Binding(
                            get: { pendingDeletion != nil },
                            set: {
                                if !$0 {
                                    pendingDeletion = nil
                                    isSongPickerPresented = false
                                }
                            }
                        ),
                        presenting: pendingDeletion
                    ) { entry in
                        Button("删除", role: .destructive) {
                            Task { @MainActor in
                                await viewModel.deleteEntry(entryID: entry.id)
                            }
                        }
                        Button("取消", role: .cancel) {}
                    } message: { entry in
                        Text("将删除“\(entry.displayName)”及其练习记录。")
                    }
                }

                Button("导入曲谱", systemImage: "plus", action: viewModel.didTapImportMusicXML)
                    .disabled(viewModel.importState.isActive)
                    .accessibilityIdentifier("library.import")

                Toggle(isOn: $isPracticeProgressPresented) {
                    Label("练习记录", systemImage: "chart.bar")
                }
                .toggleStyle(.button)
                .disabled(viewModel.practiceSnapshotState == nil)
                .accessibilityIdentifier("library.practiceProgress")

                DiagnosticsMenu(viewModel: diagnosticsViewModel, presentation: $diagnosticsPresentation)
            }
            .padding()

            HStack(spacing: 12) {
                if let selectedIndex {
                    Button("上一首", systemImage: "chevron.left") {
                        viewModel.selectEntry(entries[selectedIndex - 1].id)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(selectedIndex == entries.startIndex)
                    .accessibilityIdentifier("library.previousSong")
                }

                LibraryStagePreview(isVisible: !hasModalPresentation, session: recitalSession)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let selectedIndex {
                    Button("下一首", systemImage: "chevron.right") {
                        viewModel.selectEntry(entries[selectedIndex + 1].id)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(selectedIndex == entries.count - 1)
                    .accessibilityIdentifier("library.nextSong")
                }
            }
            .padding(.horizontal, 24)

            if entries.isEmpty {
                Text("导入曲谱以开始欣赏")
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 24)
            }
        }
        .frame(
            minWidth: 780,
            idealWidth: 1140,
            maxWidth: 1240,
            minHeight: LibraryWindowLayout.minimumHeight,
            idealHeight: LibraryWindowLayout.idealHeight,
            maxHeight: LibraryWindowLayout.maximumHeight
        )
        .toolbar {
            ToolbarItemGroup(placement: .bottomOrnament) {
                if let selectedEntry, let selectedPresentation {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(selectedPresentation.title)
                            .font(.headline)
                            .lineLimit(1)
                            .accessibilityIdentifier("library.selectedTitle")
                        Text(selectedPresentation.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(minWidth: 180, maxWidth: 320, alignment: .leading)
                    .padding(.horizontal)

                    Button(action: onStartRecital) {
                        Label("欣赏", systemImage: "pianokeys")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.importState.isActive)
                    .accessibilityHint("欣赏当前选中的曲目")
                    .accessibilityIdentifier("library.recital")

                    Button {
                        viewModel.startPractice(entryID: selectedEntry.id, perform: onStartPractice)
                    } label: {
                        Label("开始练习", systemImage: "music.note")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.importState.isActive || !isPracticeSetupReady)
                    .accessibilityIdentifier("library.practice")
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
            libraryViewHeight = height
        }
        .safeAreaInset(edge: .top) {
            if viewModel.importState.isActive {
                LibraryImportStatusView(
                    state: viewModel.importState,
                    onReviewConflict: { operationID in
                        pendingImportConfirmationID = operationID
                    },
                    onCancelCurrent: { operationID in
                        Task { @MainActor in
                            await viewModel.cancelPendingImport(operationID: operationID)
                        }
                    },
                    onContinue: {
                        Task { @MainActor in
                            await viewModel.continueAfterImportFailure()
                        }
                    },
                    onCancelAll: {
                        Task { @MainActor in
                            await viewModel.cancelAllImports()
                        }
                    }
                )
                .padding(.horizontal)
            }
        }
        .ornament(
            visibility: isPracticeProgressPresented && viewModel.practiceSnapshotState != nil ? .visible : .hidden,
            attachmentAnchor: .scene(.trailing),
            contentAlignment: .leading
        ) {
            if isPracticeProgressPresented, let state = viewModel.practiceSnapshotState {
                LibraryPracticeProgressOrnamentView(
                    state: state,
                    height: libraryViewHeight,
                    onRetry: viewModel.retrySelectedPracticeSnapshot,
                    onRequestReset: { pendingPracticeReset = $0 }
                )
                .glassBackgroundEffect()
                .accessibilityIdentifier("library.practiceProgressPanel")
            }
        }
        .alert(
            "备份并重置练习记录？",
            isPresented: Binding(
                get: { pendingPracticeReset != nil },
                set: { if !$0 { pendingPracticeReset = nil } }
            ),
            presenting: pendingPracticeReset
        ) { unavailable in
            Button("备份并重置", role: .destructive) {
                Task { @MainActor in
                    guard viewModel.practiceSnapshotState == .unavailable(unavailable) else { return }
                    await viewModel.recoverCorruptedSelectedPracticeHistory()
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("仅在记录已确认损坏时使用。原文件会先备份，再创建空记录。")
        }
        .task {
            await viewModel.loadLibrary()
        }
        .onDisappear {
            Task { @MainActor in
                await viewModel.cancelAllImports()
                await viewModel.flushPendingSelectionPersistence()
            }
        }
        .onChange(of: viewModel.importState) { _, state in
            guard case let .awaitingConfirmation(pending, _, _) = state else {
                pendingImportConfirmationID = nil
                return
            }
            pendingImportConfirmationID = pending.id
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { isPresented in
                    if isPresented == false {
                        viewModel.dismissError()
                    }
                }
            )
        ) {
            Button("好", action: viewModel.dismissError)
        } message: {
            Text(viewModel.errorMessage ?? "未知错误")
        }
        .confirmationDialog(
            importConflictTitle,
            isPresented: Binding(
                get: { pendingImportConfirmationID != nil && pendingImport != nil },
                set: { isPresented in
                    if isPresented == false {
                        pendingImportConfirmationID = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            if let pendingImport {
                let presentation = SongLibraryImportConflictPresentation(conflict: pendingImport.conflict)
                if let actionTitle = presentation.actionTitle {
                    Button(actionTitle, role: presentation.actionRole) {
                        pendingImportConfirmationID = nil
                        Task { @MainActor in
                            await viewModel.confirmPendingImport(operationID: pendingImport.id)
                        }
                    }
                }
            }
            if let pendingImport {
                Button("跳过此项", role: .cancel) {
                    pendingImportConfirmationID = nil
                    Task { @MainActor in
                        await viewModel.cancelPendingImport(operationID: pendingImport.id)
                    }
                }
            }
        } message: {
            Text(importConflictPresentation?.message ?? "曲谱冲突状态已变化。")
        }
    }

    /// All foreground presentations share the same preview visibility.
    /// Read the existing presentation owners instead of maintaining a second set of flags.
    private var hasModalPresentation: Bool {
        isSongPickerPresented ||
        viewModel.isMusicXMLImporterPresented ||
        pendingDeletion != nil ||
        pendingImport != nil ||
        pendingPracticeReset != nil ||
        viewModel.errorMessage != nil ||
        diagnosticsPresentation != nil ||
        diagnosticsViewModel.errorMessage != nil
    }

    private var pendingImport: SongLibraryPendingImport? {
        guard case let .awaitingConfirmation(pending, _, _) = viewModel.importState,
              pending.id == pendingImportConfirmationID
        else { return nil }
        return pending
    }

    private var importConflictTitle: String {
        guard let pendingImport else { return "处理曲谱冲突" }
        return "处理“\(pendingImport.fileName)”"
    }

    private var importConflictPresentation: SongLibraryImportConflictPresentation? {
        pendingImport.map { SongLibraryImportConflictPresentation(conflict: $0.conflict) }
    }
}

private enum LibraryWindowLayout {
    static let minimumHeight: CGFloat = 620
    static let idealHeight: CGFloat = 720
    static let maximumHeight: CGFloat = 860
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
        case .staging, .processing:
            true
        case .idle, .awaitingConfirmation, .itemFailure:
            false
        }
    }

    private var statusText: String {
        switch state {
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

#Preview {
    let graph = LiveAppGraph.make()
    SongLibraryView(
        viewModel: graph.songLibraryViewModel,
        diagnosticsViewModel: graph.diagnosticsViewModel,
        isPracticeSetupReady: true,
        recitalSession: graph.recitalSession,
        onChoosePiano: {},
        onStartPractice: { _ in },
        onStartRecital: {}
    )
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
            message = "将替换现有曲谱文件并保留曲目名称、练习历史和曲库位置。"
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
