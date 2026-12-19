import MusicCore
import PianoNotation
import ScorePreparation
import SwiftUI

struct RecitalTouchToggle: View {
    let session: RecitalSession

    var body: some View {
        if session.program?.researchMotion?.touches != nil {
            Toggle(isOn: Binding(get: { session.touchesEnabled }, set: { session.setTouchesEnabled($0) })) {
                Label("指腹触点", systemImage: "hand.point.down.fill")
                    .labelStyle(.iconOnly)
                    #if os(visionOS)
                    .frame(minWidth: 60, minHeight: 60)
                    #endif
            }
            .toggleStyle(.button)
            #if os(visionOS)
            .buttonBorderShape(.circle)
            .controlSize(.extraLarge)
            #endif
            .accessibilityIdentifier("recital.touches")
            .accessibilityValue(session.touchesEnabled ? "开启" : "关闭")
            .help("指腹触点")
        }
    }
}

struct RecitalTouchStatus: View {
    let session: RecitalSession

    var body: some View {
        if session.touchesEnabled, let program = session.program, let track = program.researchMotion?.touches {
            Group {
                if let frame = track.frame(at: session.positionSeconds) {
                    let summary = frame.comparison(planned: program.activeKeys(at: frame.time))
                    HStack(spacing: 12) {
                        Text("对应 \(summary.matching.count)").foregroundStyle(.teal)
                        Text("谱外 \(summary.extra.count)").foregroundStyle(.purple)
                        Text("穿模 \(summary.penetrating.count)").foregroundStyle(.orange)
                        Text("待定 \(summary.uncertain.count)").foregroundStyle(.secondary)
                        if !summary.absent.isEmpty {
                            Text("未触 " + summary.absent.sorted().map(noteName).joined(separator: " "))
                        }
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                } else {
                    Text("此段没有触点测量数据")
                }
            }
            .font(.caption)
            .accessibilityIdentifier("recital.touchStatus")
        }
    }

    private func noteName(_ midi: Int) -> String {
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return names[midi % 12] + String(midi / 12 - 1)
    }
}

struct RecitalScorePlaybackView: View {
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

struct RecitalPlaybackSpeed: View {
    let session: RecitalSession

    var body: some View {
        Picker("播放速度", selection: Binding(get: { session.playbackRate },
                                              set: { session.setPlaybackRate($0) })) {
            ForEach(RecitalPlaybackRate.allCases, id: \.self) { rate in
                Text(title(rate)).tag(rate)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        #if os(visionOS)
        .frame(minWidth: 60, minHeight: 60)
        #endif
        .accessibilityLabel("播放速度")
        .accessibilityValue(title(session.playbackRate))
        .accessibilityIdentifier("recital.playbackSpeed")
        .help("播放速度")
    }

    private func title(_ rate: RecitalPlaybackRate) -> String { "\(rate.multiplier)×" }
}

struct RecitalPlaybackProgress: View {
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
            #if os(visionOS)
            .frame(minHeight: 60)
            #endif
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
