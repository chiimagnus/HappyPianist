import SwiftUI
import UniformTypeIdentifiers

struct RecitalMotionControls: View {
    let session: RecitalSession
    @State private var importsMotion = false
    @State private var importerError: String?

    var body: some View {
        if let program = session.program, program.stage?.nativeImportContract != nil {
            Menu {
                if session.isPreparingMotion {
                    Button("取消准备演奏", systemImage: "xmark.circle") { session.cancelMotion() }
                } else {
                    Button("准备整曲动作", systemImage: "pianokeys") { session.prepareMotion() }
                    Button("从文件导入动作…", systemImage: "square.and.arrow.down") { importsMotion = true }
                    if program.researchMotion == nil {
                        Button("使用已保存动作", systemImage: "folder") { session.useSavedMotion() }
                    } else {
                        Button("仅音乐与琴键", systemImage: "music.note") { session.playWithoutMotion() }
                    }
                }
                if let motion = program.researchMotion {
                    Text(motion.window.lowerBound == 0 && motion.window.upperBound == program.duration
                        ? "整曲动作" : "动作片段")
                }
            } label: {
                if session.isPreparingMotion {
                    ProgressView().accessibilityLabel("正在准备动作")
                } else {
                    Label("演奏动作", systemImage: "pianokeys").labelStyle(.iconOnly)
                }
            }
            .accessibilityIdentifier("recital.motion")
            .fileImporter(isPresented: $importsMotion, allowedContentTypes: [.json]) { result in
                switch result {
                case let .success(file): session.importMotion(from: file)
                case let .failure(error): importerError = error.localizedDescription
                }
            }
            .alert("演奏动作", isPresented: Binding(
                get: { importerError != nil || session.motionMessage != nil },
                set: { if !$0 { importerError = nil; session.motionMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(importerError ?? session.motionMessage ?? "")
            }
        }
    }
}
