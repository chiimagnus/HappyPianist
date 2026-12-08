import Library
import MusicXML
import Notation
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
        .onDisappear { returnToLibrary() }
    }

    private func returnToLibrary() {
        guard let identity = presentationID, session.closeLibraryWindow(identity) != nil else { return }
        presentationID = nil
        openWindow(id: WindowID.library)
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
                    returnToLibrary()
                    dismissWindow(id: WindowID.recital)
                }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("recital.close")
            }
            if let error = session.errorMessage ?? session.spatialError {
                HStack {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("重试") { attempt += 1 }
                        .accessibilityIdentifier("recital.retry")
                }
            } else if session.isLoading || session.isBusy || session.spatialState == .opening {
                ProgressView("正在准备欣赏…")
            } else if session.program?.spatial?.assets.motion == nil {
                Text("静态预览 · 人物动作尚未完成")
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
            volumeControls
            if let program = session.program {
                RecitalPlaybackProgress(session: session)
                    .disabled(!session.canPlay || session.spatialState != .open)
                HStack(spacing: 16) {
                    Button("重播", systemImage: "backward.end.fill") { session.replay() }
                        .labelStyle(.iconOnly)
                    Button(session.isPlaying ? "暂停" : "播放", systemImage: session.isPlaying ? "pause.fill" : "play.fill") {
                        session.togglePlayback()
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .buttonStyle(.borderedProminent)
                    .labelStyle(.iconOnly)
                    Picker("速度", selection: Binding(get: { session.playbackRate }, set: { session.setRate($0) })) {
                        Text("0.5×").tag(0.5)
                        Text("0.75×").tag(0.75)
                        Text("1×").tag(1.0)
                        Text("1.25×").tag(1.25)
                    }
                    .frame(width: 100)
                    Toggle("静音", systemImage: "speaker.slash", isOn: Binding(get: { session.isMuted }, set: { session.setMuted($0) }))
                        .toggleStyle(.button)
                        .labelStyle(.iconOnly)
                    Button("乐谱", systemImage: "music.note.list") { showsScore.toggle() }
                        .labelStyle(.iconOnly)
                        .popover(isPresented: $showsScore) {
                            RecitalScorePlaybackView(session: session, program: program)
                                .frame(width: 640, height: 360)
                                .padding()
                        }
                }
                .disabled(!session.canPlay || session.spatialState != .open)
            }
        }
        .frame(width: 520)
        .accessibilityElement(children: .contain)
    }

    private var volumeControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("真实大小", systemImage: "ruler", isOn: $volumeSettings.lifeSize)
                    .toggleStyle(.button)
                    .accessibilityIdentifier("recital.lifeSize")
                Spacer()
                if let renderedScale {
                    Text("实际比例 \(renderedScale, format: .percent.precision(.fractionLength(0)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("recital.scale")
                        .accessibilityLabel("当前人物和钢琴的实际比例")
                        .accessibilityValue(renderedScale.formatted(.percent.precision(.fractionLength(0))))
                }
            }
            if volumeSettings.lifeSize, let renderedScale, renderedScale < 0.999 {
                Text("受系统空间限制，已显示最大完整尺寸。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("观看角度", selection: $volumeSettings.viewpoint) {
                ForEach(RecitalVolumeSettings.Viewpoint.allCases) { viewpoint in
                    Text(viewpoint.rawValue)
                        .tag(viewpoint)
                        .accessibilityIdentifier("recital.angle.\(viewpoint.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("recital.viewpoint")
        }
        .disabled(session.spatialState != .open)
    }
}

private struct RecitalScorePlaybackView: View {
    let session: RecitalSession
    let program: LoadedRecital

    var body: some View {
        let position = session.positionSeconds
        RecitalNotationView(
            projection: program.prepared.notationProjection,
            overlay: program.notationOverlay(at: position),
            measureSpans: program.prepared.measureSpans,
            context: program.notationContext(at: position),
            scrollTick: program.notationTick(at: position),
            measureNumber: program.measure(at: position)?.number
        )
        .equatable()
    }
}

private struct RecitalPlaybackProgress: View {
    let session: RecitalSession
    @State private var seekPosition = 0.0
    @State private var isSeeking = false

    var body: some View {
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
