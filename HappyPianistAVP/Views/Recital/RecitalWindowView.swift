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
    @Environment(\.surfaceSnappingInfo) private var snappingInfo
    @State private var volumeSettings = RecitalVolumeSettings()
    @State private var renderedPlacement: RecitalVolumeLayout.Placement?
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
                                       settings: volumeSettings, renderedPlacement: $renderedPlacement)
            } else {
                Color.clear
            }
        }
        .ornament(visibility: session.libraryRequest == nil ? .hidden : .visible, attachmentAnchor: .scene(.bottomFront), contentAlignment: .topBack) {
            controls
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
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
        .onChange(of: snappingInfo.isSnapped) {
            // A new surface/free placement establishes a new recommended height.
            volumeSettings.heightAdjustment = 0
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

    private var playbackReady: Bool { session.canPlay && session.spatialState == .open }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.libraryRequest?.title ?? "欣赏")
                        .font(.title3)
                        .lineLimit(2)
                        .accessibilityIdentifier("recital.title")
                    if let program = session.program, !program.entry.composer.isEmpty {
                        Text(program.entry.composer)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                #if DEBUG
                if let program = session.program, !program.availableResearchMotions.isEmpty {
                    motionMenu(program)
                }
                #endif
                RecitalStageControls(settings: $volumeSettings, placement: renderedPlacement,
                                     hasProgram: session.program != nil)
                    .disabled(session.spatialState != .open)
                Button {
                    Self.returnToLibrary(session: session, presentationID: presentationID, openLibrary: {
                        presentationID = nil
                        openWindow(id: WindowID.library)
                    }, dismissRecital: {
                        dismissWindow(id: WindowID.recital)
                    })
                } label: {
                    Label("关闭", systemImage: "xmark").labelStyle(.iconOnly)
                        .frame(minWidth: 60, minHeight: 60)
                }
                .buttonStyle(.borderless)
                .controlSize(.extraLarge)
                .accessibilityIdentifier("recital.close")
            }
            if let error = session.errorMessage ?? session.spatialError {
                HStack {
                    Text(error)
                        .font(.subheadline)
                        .accessibilityIdentifier("recital.error")
                    Spacer()
                    Button("重试") { attempt += 1 }
                        .accessibilityIdentifier("recital.retry")
                        .controlSize(.extraLarge)
                }
            } else if session.isLoading || session.spatialState == .opening {
                ProgressView("正在准备欣赏…")
                    .frame(minHeight: 60)
                    .accessibilityIdentifier("recital.loading")
            } else if let program = session.program {
                HStack(spacing: 6) {
                    Button {
                        session.togglePlayback()
                    } label: {
                        Label(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill")
                            .labelStyle(.iconOnly)
                            .font(.title2)
                            .frame(minWidth: 60, minHeight: 60)
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.extraLarge)
                    .accessibilityIdentifier("recital.playPause")
                    .disabled(!playbackReady)
                    Button {
                        session.replay()
                    } label: {
                        Label("重播", systemImage: "arrow.counterclockwise").labelStyle(.iconOnly)
                            .frame(minWidth: 60, minHeight: 60)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.extraLarge)
                    .accessibilityIdentifier("recital.replay")
                    .disabled(!playbackReady)
                    RecitalPlaybackProgress(session: session)
                        .disabled(!playbackReady)
                    Button {
                        showsScore.toggle()
                    } label: {
                        Label("乐谱", systemImage: "music.note.list").labelStyle(.iconOnly)
                            .frame(minWidth: 60, minHeight: 60)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.extraLarge)
                    .accessibilityIdentifier("recital.score")
                    .popover(isPresented: $showsScore) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(program.entry.title).font(.headline)
                                Spacer()
                                Button("关闭乐谱", systemImage: "xmark") { showsScore = false }
                                    .labelStyle(.iconOnly)
                                    .controlSize(.extraLarge)
                                    .accessibilityIdentifier("recital.scoreClose")
                            }
                            RecitalScorePlaybackView(session: session, program: program)
                        }
                        .frame(width: 640, height: 360)
                        .padding()
                    }
                }
                HStack(spacing: 8) {
                    RecitalPlaybackStatusView(session: session)
                    Spacer(minLength: 0)
                    programStatus
                }
            } else {
                Text("当前曲谱尚无同版完整演出")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("recital.noArchive")
                Text("静态预览 · 人物动作尚未完成")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("recital.staticPreview")
            }
        }
        .frame(width: 560)
        .accessibilityElement(children: .contain)
    }

    #if DEBUG
    private func motionMenu(_ program: LoadedRecital) -> some View {
        Menu {
            Picker("演奏动作版本", selection: Binding(
                get: { program.researchMotionID },
                set: { session.selectResearchMotion($0) }
            )) {
                Text("仅音乐与琴键").tag(nil as String?)
                ForEach(program.availableResearchMotions) { candidate in
                    Text(candidate.title).tag(Optional(candidate.id))
                }
            }
        } label: {
            Label("演奏动作版本", systemImage: "person.crop.rectangle")
                .labelStyle(.iconOnly)
                .frame(minWidth: 60, minHeight: 60)
        }
        .buttonStyle(.borderless)
        .controlSize(.extraLarge)
        .accessibilityIdentifier("recital.motionVersion")
        .accessibilityLabel("演奏动作版本")
        .accessibilityValue(program.researchMotion?.title ?? "仅音乐与琴键")
        .disabled(!playbackReady)
    }
    #endif

    @ViewBuilder
    private var programStatus: some View {
        if session.program?.hasPerformerMotion == true {
            #if DEBUG
            if let clip = session.program?.researchMotion {
                Text("研究 · \(clip.title)")
                    .lineLimit(1)
                    .accessibilityIdentifier("recital.researchDemo")
                    .accessibilityLabel("研究样例")
                    .accessibilityValue(clip.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            #endif
        } else if session.program?.researchMotionUnavailableForScore == true {
            Text("仅音乐与琴键")
                .accessibilityIdentifier("recital.researchMotionUnavailable")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            Text("人物动作尚未完成")
                .accessibilityIdentifier("recital.staticPreview")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

/// Only this leaf observes the transport position for the status text.
/// The control surface and its popovers do not depend on the 30 Hz clock.
private struct RecitalPlaybackStatusView: View {
    let session: RecitalSession

    var body: some View {
        Text(playbackStatus)
            .font(.subheadline)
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
    let placement: RecitalVolumeLayout.Placement?
    let hasProgram: Bool
    @State private var showsHeight = false

    var body: some View {
        HStack(spacing: 2) {
            if let renderedScale = placement?.scale {
                Text(renderedScale, format: .percent.precision(.fractionLength(0)))
                    .fixedSize(horizontal: true, vertical: false)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("recital.scale")
                    .accessibilityLabel("当前人物和钢琴的实际比例")
                    .accessibilityValue(renderedScale.formatted(.percent.precision(.fractionLength(0))))
                    .help(settings.lifeSize && renderedScale < 0.999 ? "受系统空间限制，已显示最大完整尺寸。" : "实际比例")
            }
            Toggle(isOn: $settings.lifeSize) {
                Label("真实大小", systemImage: "ruler").labelStyle(.iconOnly)
                    .frame(minWidth: 60, minHeight: 60)
            }
            .toggleStyle(.button)
            .buttonBorderShape(.circle)
            .controlSize(.extraLarge)
            .accessibilityIdentifier("recital.lifeSize")
            if settings.lifeSize, let height = placement?.height {
                Button {
                    showsHeight.toggle()
                } label: {
                    Label("高度", systemImage: "arrow.up.and.down")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 60, minHeight: 60)
                }
                .buttonStyle(.borderless)
                .controlSize(.extraLarge)
                .accessibilityIdentifier("recital.height")
                .accessibilityValue(height.adjustment.formatted(.number.sign(strategy: .always()).precision(.fractionLength(2))) + " 米")
                .accessibilityHint("调节钢琴和人物的整体高度")
                .popover(isPresented: $showsHeight) {
                    heightControls(height)
                }
            }
            Toggle(isOn: $settings.illuminateKeys) {
                Label("琴键提示", systemImage: "pianokeys").labelStyle(.iconOnly)
                    .frame(minWidth: 60, minHeight: 60)
            }
            .toggleStyle(.button)
            .buttonBorderShape(.circle)
            .controlSize(.extraLarge)
            .accessibilityIdentifier("recital.keyHints")
            .accessibilityValue(settings.illuminateKeys ? "开启" : "关闭")
            .disabled(!hasProgram)
        }
    }

    private func heightControls(_ height: RecitalVolumeLayout.Height) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("舞台高度").font(.headline)
                Spacer()
                Text("\(Int((height.adjustment * 100).rounded())) cm")
                    .monospacedDigit()
                    .accessibilityIdentifier("recital.heightValue")
            }
            if height.range.lowerBound < height.range.upperBound {
                Slider(value: Binding(get: { height.adjustment }, set: { settings.heightAdjustment = $0 }),
                       in: height.range) {
                    Text("相对推荐高度")
                }
                .accessibilityIdentifier("recital.heightSlider")
            }
            Button("恢复推荐高度", systemImage: "arrow.counterclockwise") {
                settings.heightAdjustment = 0
            }
            .disabled(height.adjustment == 0)
            .accessibilityIdentifier("recital.heightReset")
            Text(height.isSnapped
                 ? "已吸附表面。可向上微调，不能穿过表面。"
                 : "拖动系统窗口条靠近地面可吸附；高度微调受可用空间限制。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 320)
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
        HStack(spacing: 8) {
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
            .frame(minHeight: 60)
            .disabled(session.isBusy)
            .accessibilityLabel("播放位置")
            .accessibilityIdentifier("recital.progress")
            Text(timeText(session.durationSeconds))
                .monospacedDigit()
                .accessibilityIdentifier("recital.duration")
        }
        .font(.subheadline)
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
