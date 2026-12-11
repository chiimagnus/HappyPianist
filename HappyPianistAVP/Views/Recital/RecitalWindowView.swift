import Library
import MusicCore
import MusicXML
import PianoNotation
import Practice
import SwiftUI

struct RecitalWindowView: View {
    @Bindable var session: RecitalSession
    let resolver: any SongLibraryEntryResolving
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var volumeSettings = RecitalVolumeSettings()
    @State private var renderedScale: Float?
    @State private var presentationID: UUID?
    @State private var attempt = 0
    @State private var showsScore = false

    private struct LoadIdentity: Equatable {
        let requestID: UUID?
        let attempt: Int
    }

    var body: some View {
        let identity = LoadIdentity(requestID: session.libraryRequest?.id, attempt: attempt)
        Group {
            if let request = session.libraryRequest {
                RecitalVolumeStageView(session: session, requestID: request.id, attempt: attempt,
                                       settings: volumeSettings, renderedScale: $renderedScale)
            } else {
                Color.clear
            }
        }
        .ornament(visibility: session.libraryRequest == nil ? .hidden : .visible, attachmentAnchor: .scene(.bottom), contentAlignment: .top) {
            controls
                .padding(16)
                .glassBackgroundEffect()
        }
        .task(id: identity) {
            guard !Task.isCancelled, identity.requestID == session.libraryRequest?.id,
                  identity.attempt == attempt else { return }
            guard let request = session.libraryRequest else {
                dismissWindow(id: WindowID.recital)
                return
            }
            if presentationID != request.id {
                presentationID = request.id
                dismissWindow(id: WindowID.library)
            }
            showsScore = false
            await session.loadLibrarySong(request, resolver: resolver)
        }
        .onChange(of: scenePhase) { _, phase in
            guard let presentationID, phase == .background else { return }
            session.suspend(window: presentationID)
        }
        .onDisappear {
            Self.returnToLibrary(session: session, presentationID: presentationID, openLibrary: {
                presentationID = nil
                openWindow(id: WindowID.library)
            })
        }
    }

    /// Claim the current session before dispatching either window command.
    @MainActor
    static func returnToLibrary(session: RecitalSession, presentationID: UUID?,
                                openLibrary: () -> Void, dismissRecital: (() -> Void)? = nil) {
        guard let identity = presentationID, session.closeLibraryWindow(identity) != nil else { return }
        openLibrary()
        dismissRecital?()
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "pianokeys")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.libraryRequest?.title ?? "欣赏")
                        .accessibilityIdentifier("recital.title")
                        .font(.headline)
                        .lineLimit(1)
                    if let program = session.program {
                        Text(program.entry.composer).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("关闭", systemImage: "xmark") {
                    Self.returnToLibrary(session: session, presentationID: presentationID, openLibrary: {
                        presentationID = nil
                        openWindow(id: WindowID.library)
                    }, dismissRecital: {
                        dismissWindow(id: WindowID.recital)
                    })
                }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("recital.close")
            }
            if let error = session.errorMessage ?? session.spatialError {
                HStack {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("recital.error")
                    Spacer()
                    Button("重试") { attempt += 1 }
                        .accessibilityIdentifier("recital.retry")
                }
            } else if session.isLoading || session.spatialState == .opening {
                ProgressView("正在准备欣赏…")
                    .accessibilityIdentifier("recital.loading")
            } else if let researchLabel {
                Text(researchLabel)
                    .accessibilityIdentifier("recital.researchDemo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if session.program?.researchMotionUnavailableForScore == true {
                Text("本研究动作不适用于当前曲目 · 音乐、琴键与乐谱同步")
                    .accessibilityIdentifier("recital.researchMotionUnavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if session.program?.hasPerformerMotion != true {
                Text(session.program == nil ? "静态预览 · 人物动作尚未完成" : "音乐、琴键与乐谱 · 人物动作尚未提供")
                    .accessibilityIdentifier("recital.staticPreview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if session.program == nil {
                    Text("当前曲谱尚无同版完整演出")
                        .accessibilityIdentifier("recital.noArchive")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            #if DEBUG
            if let program = session.program, !program.availableResearchMotions.isEmpty {
                Menu {
                    Button {
                        session.selectResearchMotion(nil)
                    } label: {
                        if program.researchMotionID == nil {
                            Label("仅音乐与琴键", systemImage: "checkmark")
                        } else {
                            Text("仅音乐与琴键")
                        }
                    }
                    ForEach(program.availableResearchMotions) { candidate in
                        Button {
                            session.selectResearchMotion(candidate.id)
                        } label: {
                            if program.researchMotionID == candidate.id {
                                Label(candidate.title, systemImage: "checkmark")
                            } else {
                                Text(candidate.title)
                            }
                        }
                    }
                } label: {
                    Label(program.researchMotion?.title ?? "仅音乐与琴键", systemImage: "person.crop.rectangle")
                }
                .accessibilityIdentifier("recital.motionVersion")
                .accessibilityLabel("演奏动作版本")
                .accessibilityValue(program.researchMotion?.title ?? "仅音乐与琴键")
                .disabled(!session.canPlay || session.spatialState != .open)
            }
            #endif
            HStack {
                if session.program != nil {
                    RecitalPlaybackStatusView(session: session)
                }
                Spacer(minLength: 0)
                scaleLabel
            }
            if let program = session.program {
                HStack(spacing: 8) {
                    Button("重播", systemImage: "arrow.counterclockwise") { session.replay() }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("recital.replay")
                        .disabled(!session.canPlay || session.spatialState != .open)
                    Button(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill") {
                        session.togglePlayback()
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .buttonStyle(.borderedProminent)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("recital.playPause")
                    .disabled(!session.canPlay || session.spatialState != .open)
                    RecitalPlaybackProgress(session: session)
                        .disabled(!session.canPlay || session.spatialState != .open)
                    Button("乐谱", systemImage: "music.note.list") { showsScore.toggle() }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("recital.score")
                        .popover(isPresented: $showsScore) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(program.entry.title).font(.headline)
                                    Spacer()
                                    Button("关闭乐谱", systemImage: "xmark") { showsScore = false }
                                        .labelStyle(.iconOnly)
                                        .accessibilityIdentifier("recital.scoreClose")
                                }
                                RecitalScorePlaybackView(session: session, program: program)
                            }
                            .frame(width: 640, height: 360)
                            .padding()
                        }
                }
            }
            RecitalStageControls(settings: $volumeSettings, renderedScale: renderedScale,
                                 hasProgram: session.program != nil)
                .disabled(session.spatialState != .open)
        }
        .frame(width: 520)
        .accessibilityElement(children: .contain)
    }

    private var researchLabel: String? {
        #if DEBUG
        guard let clip = session.program?.researchMotion else { return nil }
        return String(format: "研究样例 · %.3f–%.3f 秒 · %@", clip.window.lowerBound, clip.window.upperBound, clip.title)
        #else
        return nil
        #endif
    }

    @ViewBuilder
    private var scaleLabel: some View {
        if let renderedScale {
            Text("实际比例 \(renderedScale, format: .percent.precision(.fractionLength(0)))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("recital.scale")
                .accessibilityLabel("当前人物和钢琴的实际比例")
                .accessibilityValue(renderedScale.formatted(.percent.precision(.fractionLength(0))))
        }
    }
}

/// Only this leaf observes the transport position for the status text.
/// The control surface and its popovers do not depend on the 30 Hz clock.
private struct RecitalPlaybackStatusView: View {
    let session: RecitalSession

    var body: some View {
        Text(playbackStatus)
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("recital.playbackStatus")
    }

    private var playbackStatus: String {
        if session.isBusy { return "正在更新播放…" }
        if session.isPlaying {
            if session.positionSeconds < (session.program?.manifest.leadInSeconds ?? 0) { return "演出准备" }
            return session.program?.hasPerformerMotion == true ? "正在演奏" : "正在播放音乐"
        }
        if session.durationSeconds > 0, session.positionSeconds >= session.durationSeconds { return "演奏结束" }
        return session.positionSeconds > 0 ? "已暂停" : "准备聆听"
    }

}

private struct RecitalStageControls: View {
    @Binding var settings: RecitalVolumeSettings
    let renderedScale: Float?
    let hasProgram: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Toggle("真实大小", systemImage: "ruler", isOn: $settings.lifeSize)
                    .toggleStyle(.button)
                    .accessibilityIdentifier("recital.lifeSize")
                Toggle("琴键提示", systemImage: "pianokeys", isOn: $settings.illuminateKeys)
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("recital.keyHints")
                    .accessibilityValue(settings.illuminateKeys ? "开启" : "关闭")
                    .disabled(!hasProgram)
            }
            if settings.lifeSize, let renderedScale, renderedScale < 0.999 {
                Text("受系统空间限制，已显示最大完整尺寸。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecitalScorePlaybackView: View {
    let session: RecitalSession
    let program: LoadedRecital

    var body: some View {
        let position = session.positionSeconds
        let measure = program.measure(at: position)?.number
        VStack(alignment: .leading, spacing: 12) {
            Text(measure.map { "第 \($0) 小节" } ?? "准备演奏")
                .font(.caption)
                .accessibilityIdentifier("recital.scoreMeasure")
            RecitalNotationView(
                projection: program.prepared.notationProjection,
                overlay: program.notationOverlay(at: position),
                measureSpans: program.prepared.measureSpans,
                context: program.notationContext(at: position),
                scrollTick: program.notationTick(at: position),
                measureNumber: measure
            )
            .equatable()
        }
    }
}

private struct RecitalPlaybackProgress: View {
    let session: RecitalSession
    @State private var seekPosition = 0.0
    @State private var isSeeking = false

    var body: some View {
        HStack {
            Text(timeText(isSeeking ? seekPosition : session.positionSeconds))
                .monospacedDigit()
                .accessibilityIdentifier("recital.position")
            Slider(value: Binding(get: { isSeeking ? seekPosition : session.positionSeconds },
                                  set: { value in
                if isSeeking { seekPosition = value }
                else { session.seek(to: value) }
            }),
                   in: session.playbackStartSeconds...max(session.playbackStartSeconds + 0.001, session.durationSeconds),
                   onEditingChanged: { editing in
                if editing { seekPosition = session.positionSeconds }
                isSeeking = editing
                if !editing { session.seek(to: seekPosition) }
            })
            .disabled(session.isBusy)
            .accessibilityLabel("播放位置")
            .accessibilityIdentifier("recital.progress")
            Text(timeText(session.durationSeconds))
                .monospacedDigit()
                .accessibilityIdentifier("recital.duration")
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
    let measureSpans: [ScoreMeasureSpan]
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
