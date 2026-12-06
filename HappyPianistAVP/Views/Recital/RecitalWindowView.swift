import MusicXML
import Notation
import Practice
import SwiftUI

struct RecitalWindowView: View {
    @Bindable var session: RecitalSession
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var seekPosition = 0.0
    @State private var isSeeking = false

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button("返回曲库", systemImage: "chevron.backward") {
                    Task {
                        await session.close()
                        dismissWindow(id: WindowID.recital)
                    }
                }
                Spacer()
                Text("欣赏").font(.title2)
                Spacer()
                if !session.catalog.isEmpty {
                    Picker("曲目", selection: Binding(get: { session.selectedID ?? "" }, set: { id in
                        if let entry = session.catalog.first(where: { $0.id == id }) { session.select(entry) }
                    })) {
                        ForEach(session.catalog) { entry in Text(entry.title).tag(entry.id) }
                    }
                    .frame(maxWidth: 300)
                }
            }
            if let message = session.errorMessage {
                HStack {
                    Label(message, systemImage: "exclamationmark.triangle")
                    Spacer()
                    Button("重试") { session.retry() }
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .combine)
            }
            if session.isLoading {
                Spacer()
                ProgressView("正在准备演出…")
                Spacer()
            } else if let program = session.program {
                VStack(spacing: 5) {
                    Text(program.entry.title).font(.title)
                    Text(program.entry.composer).foregroundStyle(.secondary)
                }
                RecitalNotationView(
                    projection: program.prepared.notationProjection,
                    overlay: program.notationOverlay(at: session.positionSeconds),
                    measureSpans: program.prepared.measureSpans,
                    context: program.notationContext(at: session.positionSeconds),
                    scrollTick: program.notationTick(at: session.positionSeconds),
                    measureNumber: program.measure(at: session.positionSeconds)?.number
                )
                .equatable()
                .frame(minHeight: 350, maxHeight: .infinity)
                playbackControls
            } else if session.errorMessage == nil {
                ContentUnavailableView("暂无完整演出", systemImage: "pianokeys",
                    description: Text("通过验收的完整曲目将在这里提供欣赏。"))
            } else {
                Spacer()
            }
        }
        .padding(28)
        .frame(minWidth: 800, idealWidth: 1100, minHeight: 620, idealHeight: 760)
        .task { await session.loadCatalog() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.suspend() }
        }
        .onDisappear { Task { await session.close() } }
    }

    private var playbackControls: some View {
        VStack(spacing: 14) {
            HStack {
                Text(timeText(isSeeking ? seekPosition : session.positionSeconds)).monospacedDigit()
                Slider(value: Binding(get: { isSeeking ? seekPosition : session.positionSeconds },
                                      set: { seekPosition = $0 }),
                       in: 0...max(0.001, session.durationSeconds),
                       onEditingChanged: { editing in
                    if editing { seekPosition = session.positionSeconds }
                    isSeeking = editing
                    if !editing { session.seek(to: seekPosition) }
                })
                .disabled(session.isBusy)
                .accessibilityLabel("播放位置")
                Text(timeText(session.durationSeconds)).monospacedDigit()
            }
            HStack(spacing: 24) {
                Button("重播", systemImage: "backward.end.fill") { session.replay() }
                Button(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill") {
                    session.togglePlayback()
                }
                .keyboardShortcut(.space, modifiers: [])
                .buttonStyle(.borderedProminent)
                Picker("速度", selection: Binding(get: { session.playbackRate }, set: { session.setRate($0) })) {
                    Text("0.5×").tag(0.5)
                    Text("0.75×").tag(0.75)
                    Text("1×").tag(1.0)
                    Text("1.25×").tag(1.25)
                }
                .frame(width: 170)
                Toggle("静音", isOn: Binding(get: { session.isMuted }, set: { session.setMuted($0) }))
                    .toggleStyle(.button)
            }
            .disabled(!session.canPlay)
        }
    }

    private func timeText(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// Transport snapshots change more often than the score's visible facts.
/// Keep the provider value-only so observing the sample clock cannot rebuild
/// the full notation layout while tick, highlighting and attributes are equal.
private struct RecitalNotationView: View, Equatable {
    let projection: ScoreNotationProjection
    let overlay: ScoreNotationProjection.Overlay
    let measureSpans: [MusicXMLMeasureSpan]
    let context: GrandStaffNotationContext?
    let scrollTick: Int
    let measureNumber: Int?

    var body: some View {
        GrandStaffNotationView(
            projection: projection,
            overlay: overlay,
            measureSpans: measureSpans,
            context: context,
            scrollTickProvider: { Double(scrollTick) }
        )
        .accessibilityLabel("演奏乐谱")
        .accessibilityValue(measureNumber.map { "第 \($0) 小节" } ?? "")
    }
}
