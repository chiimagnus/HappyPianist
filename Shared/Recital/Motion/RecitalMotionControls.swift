import SwiftUI

struct RecitalMotionControls: View {
    let session: RecitalSession

    var body: some View {
        if let program = session.program, let motion = program.researchMotion {
            let full = motion.window == 0...program.duration
            Image(systemName: "figure.seated.side")
                .help(full ? "人物动作覆盖整曲" : "仅此段有人物动作，音乐与琴键仍播放整首")
                .accessibilityLabel(full ? "人物动作覆盖整曲" : "人物动作片段")
        }
    }
}
