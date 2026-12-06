import MusicXML
import Notation
import Practice
import SwiftUI

struct RecitalWindowView: View {
    @Bindable var session: RecitalSession
    let appState: AppState
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var spaceRequest: Task<Void, Never>?
    @State private var spaceClaim: AppState.ImmersiveSpaceClaim?
    @State private var spaceCloser = PracticeImmersiveCloseCoordinator()
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var presentationID = UUID()

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button("返回曲库", systemImage: "chevron.backward") {
                    Task {
                        await closeSpace()
                        guard await session.close(window: presentationID) else { return }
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
            if let message = session.spatialError {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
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
                    if let spatial = program.spatial, spatial.assets.motion == nil {
                        Text("研发候选：人物动作尚未通过完整演出验收。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                RecitalScorePlaybackView(session: session, program: program)
                    .frame(maxHeight: .infinity)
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
        .task {
            guard !Task.isCancelled else { return }
            session.presentWindow(presentationID)
            await session.loadCatalog()
        }
        .onChange(of: scenePhase) { _, phase in
            guard session.windowPresentationID == presentationID else { return }
            if phase != .active { session.suspend(window: presentationID) }
            if phase == .background { Task { await closeSpace() } }
        }
        .onDisappear {
            Task {
                await closeSpace()
                await session.close(window: presentationID)
            }
        }
    }

    private var playbackControls: some View {
        VStack(spacing: 14) {
            RecitalPlaybackProgress(session: session)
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
                if session.program?.spatial != nil {
                    Button(session.spatialState == .open ? "退出空间" : "空间观看",
                           systemImage: "visionpro") { toggleSpace() }
                        .disabled(session.spatialState == .opening || session.spatialState == .closing)
                }
                Toggle("静音", isOn: Binding(get: { session.isMuted }, set: { session.setMuted($0) }))
                    .toggleStyle(.button)
            }
            .disabled(!session.canPlay)
            if session.spatialState == .open {
                Picker("观看方向", selection: $session.spatialViewpoint) {
                    ForEach(RecitalSession.SpatialViewpoint.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            }
        }
    }

    private func toggleSpace() {
        guard spaceRequest == nil, session.windowPresentationID == presentationID else { return }
        spaceRequest = Task {
            defer { spaceRequest = nil }
            if session.spatialState == .open {
                if let spaceClaim { await dismissClaim(spaceClaim) }
                return
            }
            guard !Task.isCancelled, session.windowPresentationID == presentationID,
                  session.program?.spatial != nil else { return }
            guard appState.immersiveSpaceClaim == nil,
                  let claim = appState.claimImmersiveSpace(id: WindowID.recitalSpace) else {
                session.spatialError = "请先结束当前练习或校准空间，再进入欣赏空间。"
                return
            }
            spaceClaim = claim
            let identity = session.spatialProgramID
            session.spatialError = nil
            session.spatialState = .opening
            let result = await openImmersiveSpace(id: WindowID.recitalSpace)
            guard appState.immersiveSpaceClaim == claim else { return }
            guard session.windowPresentationID == presentationID else {
                if case .opened = result { await dismissClaim(claim) }
                else { appState.releaseImmersiveSpace(claim) }
                if spaceClaim == claim { spaceClaim = nil }
                return
            }
            switch result {
            case .opened:
                if Task.isCancelled || session.spatialProgramID != identity || session.windowPresentationID != presentationID {
                    await dismissClaim(claim)
                } else {
                    session.spatialState = .open
                }
            case .userCancelled:
                appState.releaseImmersiveSpace(claim)
                spaceClaim = nil
                session.spatialState = .closed
            case .error:
                appState.releaseImmersiveSpace(claim)
                spaceClaim = nil
                session.spatialState = .closed
                session.spatialError = "暂时无法打开欣赏空间，请关闭其他空间后重试。"
            @unknown default:
                appState.releaseImmersiveSpace(claim)
                spaceClaim = nil
                session.spatialState = .closed
                session.spatialError = "系统未能打开欣赏空间。"
            }
        }
    }

    private func closeSpace() async {
        let claim = spaceClaim
        let pending = spaceRequest
        pending?.cancel()
        await pending?.value
        if let claim { await dismissClaim(claim) }
    }

    private func dismissClaim(_ claim: AppState.ImmersiveSpaceClaim) async {
        await spaceCloser.closeIfNeeded(
            isClosed: appState.immersiveSpaceClaim != claim,
            close: {
                guard appState.beginImmersiveDismiss(claim) else { return }
                if session.windowPresentationID == presentationID {
                    session.spatialState = .closing
                    session.suspend(window: presentationID)
                }
                await dismissImmersiveSpace()
                appState.finishImmersiveDismiss(claim)
                if spaceClaim == claim {
                    spaceClaim = nil
                    if session.windowPresentationID == presentationID { session.spatialState = .closed }
                }
            },
            recover: {}
        )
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
