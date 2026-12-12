import MusicCore
import PianoNotation
import Practice
import SwiftUI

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
