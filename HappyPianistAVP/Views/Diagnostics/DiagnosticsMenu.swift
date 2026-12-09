import Diagnostics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum DiagnosticsPresentation {
    case summary
    case export
    case clear
}

struct DiagnosticsMenu: View {
    let viewModel: DiagnosticsViewModel
    @Binding var presentation: DiagnosticsPresentation?
    @State private var isClearing = false

    var body: some View {
        Menu(menuTitle, systemImage: "stethoscope") {
            Button("日志概况…", systemImage: "info.circle") {
                Task {
                    await viewModel.reload()
                    if viewModel.errorMessage == nil { presentation = .summary }
                }
            }
            .accessibilityIdentifier("diagnostics.summary")

            Button {
                Task {
                    if await viewModel.prepareExport() {
                        presentation = .export
                    }
                }
            } label: {
                Label("导出诊断日志…", systemImage: "square.and.arrow.up")
                Text("仅导出脱敏诊断事件")
            }
            .accessibilityIdentifier("diagnostics.export")

            Divider()

            Button("清除诊断日志…", systemImage: "trash", role: .destructive) {
                presentation = .clear
            }
            .accessibilityIdentifier("diagnostics.clear")
        }
        .disabled(viewModel.isLoading || viewModel.isExporting || isClearing || presentation != nil)
        .accessibilityIdentifier("library.diagnostics")
        .alert("诊断日志", isPresented: isPresented(.summary)) {
            Button("好", role: .cancel) {}
        } message: {
            Text(summaryText)
        }
        .fileExporter(
            isPresented: isPresented(.export),
            document: viewModel.pendingArchive.map { DiagnosticsArchiveDocument(data: $0.data) },
            contentTypes: [.zip],
            defaultFilename: viewModel.pendingArchive?.fileName ?? "HappyPianist-Diagnostics.zip"
        ) { result in
            viewModel.finishExport(result)
        } onCancellation: {
            viewModel.finishExport(.failure(CocoaError(.userCancelled)))
        }
        .alert("清除最近 7 天的诊断日志？", isPresented: isPresented(.clear)) {
            Button("清除", role: .destructive) {
                isClearing = true
                Task {
                    defer { isClearing = false }
                    await viewModel.clearLogs()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作只删除可导出的诊断日志，不会删除曲谱、录音或练习进度。")
        }
        .alert(
            "诊断错误",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.dismissError() } }
            )
        ) {
            Button("好", action: viewModel.dismissError)
        } message: {
            Text(viewModel.errorMessage ?? "未知错误")
        }
    }

    private func isPresented(_ kind: DiagnosticsPresentation) -> Binding<Bool> {
        Binding(
            get: { presentation == kind },
            set: { visible in
                if visible { presentation = kind }
                else if presentation == kind { presentation = nil }
            }
        )
    }

    private var menuTitle: String {
        if isClearing { return "正在清除…" }
        if viewModel.isExporting { return "正在导出…" }
        if viewModel.isLoading { return "正在读取…" }
        return "诊断"
    }

    private var summaryText: String {
        let summary = viewModel.summary
        let bytes = ByteCountFormatStyle(style: .file).format(summary.totalBytes)
        return """
        保留时间：7 天
        事件数量：\(summary.eventCount.formatted())
        日志大小：\(bytes)
        覆盖范围：\(coverageText)

        导出包不包含曲谱、音频、逐音 MIDI、AI 对话、密钥或本机绝对路径。
        """
    }

    private var coverageText: String {
        guard let start = viewModel.summary.coverageStart,
              let end = viewModel.summary.coverageEnd
        else {
            return "暂无日志"
        }
        return "\(start.formatted(date: .abbreviated, time: .shortened)) – \(end.formatted(date: .abbreviated, time: .shortened))"
    }
}
