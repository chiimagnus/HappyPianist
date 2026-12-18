import RecitalAssets
import MusicCore
import MusicXML
import PianoNotation
import SwiftUI

struct RecitalWindowView: View {
    let graph: LiveAppGraph
    let presentationID: UUID?

    private var session: RecitalSession { graph.recitalSession }
    private var request: LiveAppGraph.LibraryRequest? {
        guard let request = graph.libraryRequest, request.id == presentationID else { return nil }
        return request
    }
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.surfaceSnappingInfo) private var snappingInfo
    @State private var volumeSettings = RecitalVolumeSettings()
    @State private var renderedPlacement: RecitalVolumeLayout.Placement?
    @State private var attempt = 0
    @State private var showsScore = false

    private struct LoadIdentity: Equatable {
        let requestID: UUID?
        let attempt: Int
    }

    var body: some View {
        let identity = LoadIdentity(requestID: request?.id, attempt: attempt)
        Group {
            if let request {
                RecitalVolumeStageView(graph: graph, requestID: request.id, attempt: attempt,
                                       settings: volumeSettings, renderedPlacement: $renderedPlacement)
            } else {
                Color.clear
            }
        }
        .ornament(visibility: request == nil ? .hidden : .visible, attachmentAnchor: .scene(.topFront), contentAlignment: .bottomBack) {
            controls
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassBackgroundEffect()
        }
        .task(id: identity) {
            guard !Task.isCancelled, identity.requestID == request?.id,
                  identity.attempt == attempt else { return }
            guard let request else { return }
            showsScore = false
            await graph.loadLibrarySong(request)
        }
        .onChange(of: graph.libraryRequest?.id, initial: true) { _, currentID in
            guard let presentationID, let currentID, presentationID != currentID else { return }
            // A replaced scene retires only its own value, even before it becomes active.
            dismissWindow(id: WindowID.recital, value: presentationID)
        }
        .onChange(of: snappingInfo.isSnapped) {
            // A new surface/free placement establishes a new recommended height.
            volumeSettings.heightAdjustment = 0
        }
        .onChange(of: scenePhase == .active ? presentationID : nil, initial: true) { _, identity in
            graph.recitalWindowBecameActive(presentationID: identity) {
                dismissWindow(id: WindowID.library)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard let presentationID, phase == .background else { return }
            session.suspend(presentation: presentationID)
        }
        .onDisappear {
            graph.returnToLibrary(presentationID: presentationID, recitalIsClosing: true, openLibrary: {
                openWindow(id: WindowID.library)
            })
        }
    }

    private var playbackReady: Bool { session.canPlay && session.spatialState == .open }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(request?.title ?? "欣赏")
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
                                     session: session)
                    .disabled(session.spatialState != .open)
                Button {
                    graph.returnToLibrary(presentationID: presentationID, openLibrary: {
                        openWindow(id: WindowID.library)
                    })
                } label: {
                    Label("关闭", systemImage: "xmark").labelStyle(.iconOnly)
                        .frame(minWidth: 60, minHeight: 60)
                }
                .buttonStyle(.borderless)
                .controlSize(.extraLarge)
                .accessibilityIdentifier("recital.close")
            }
            if let warning = graph.performers.poseWarning {
                RecitalSeatNotice(message: warning)
            }
            if let error = session.spatialError ?? session.errorMessage, session.requiresReloadAfterError {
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
                if let issue = session.errorMessage {
                    Text(issue)
                        .font(.subheadline)
                        .accessibilityIdentifier("recital.error")
                }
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
                    #if DEBUG
                    RecitalTouchToggle(session: session)
                        .disabled(!playbackReady)
                    #endif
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
                #if DEBUG
                RecitalTouchStatus(session: session)
                #endif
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
        .frame(width: 624)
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
    let session: RecitalSession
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
            Group {
                Toggle(isOn: $settings.illuminateKeys) {
                    Label("琴键提示", systemImage: "pianokeys").labelStyle(.iconOnly)
                        .frame(minWidth: 60, minHeight: 60)
                }
                .accessibilityIdentifier("recital.keyHints")
                .accessibilityValue(settings.illuminateKeys ? "开启" : "关闭")
                Toggle(isOn: Binding(get: { session.noteBeamsEnabled },
                                     set: { session.setNoteBeamsEnabled($0) })) {
                    Label("音符光柱", systemImage: "waveform.path").labelStyle(.iconOnly)
                        .frame(minWidth: 60, minHeight: 60)
                }
                .accessibilityIdentifier("recital.noteBeams")
                .accessibilityValue(session.noteBeamsEnabled ? "开启" : "关闭")
                .help("音符光柱")
            }
            .toggleStyle(.button)
            .buttonBorderShape(.circle)
            .controlSize(.extraLarge)
            .disabled(session.program == nil)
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
