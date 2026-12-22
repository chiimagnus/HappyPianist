import SwiftUI

struct RecitalMotionControls: View {
    let session: RecitalSession

    var body: some View {
        #if os(macOS)
        let projected = session.programForStage
        #else
        let projected = session.program
        #endif
        if let program = projected, let motion = program.researchMotion {
            let full = motion.window == 0...program.duration
            Image(systemName: "figure.seated.side")
                .help(full ? "模型动作覆盖整曲" : "仅此段有模型动作，音乐与琴键仍播放整首")
                .accessibilityLabel(full ? "模型动作覆盖整曲" : "模型动作片段")
        } else if projected?.spatial != nil {
            Image(systemName: "figure.seated.side")
                .help("模型动作覆盖整曲")
                .accessibilityLabel("模型动作覆盖整曲")
        } else if session.program?.hasPerformerMotion == true || session.program?.unboundResearchMotion != nil {
            Image(systemName: "exclamationmark.circle")
                .help("该演奏版本没有当前模型的动作，音乐和琴键仍继续。")
                .accessibilityLabel("该演奏版本没有当前模型的动作")
        }
    }
}
