import MusicCore

/// An explicit note font affects its body, flag and default components. A
/// notehead-specific declaration affects only head ink and its attachment.
struct GrandStaffNoteMusicSize: Equatable, Sendable {
    let note: Double?
    let head: Double?

    init(note: Double? = nil, head: Double? = nil) {
        self.note = note
        self.head = head
    }

    init(_ appearance: ScoreNoteAppearance, metrics: GrandStaffEngravingMetrics) {
        note = metrics.explicitMusicSizeRatio(appearance.noteStyle.fontSize)
        head = metrics.explicitMusicSizeRatio(appearance.noteheadStyle.fontSize)
    }

    var headOverride: Double? { head ?? note }

    func bodyScale(size: ScoreNoteSize, metrics: GrandStaffEngravingMetrics) -> Double {
        metrics.glyphScale(size: size, musicSizeRatio: note)
    }

    func headScale(size: ScoreNoteSize, metrics: GrandStaffEngravingMetrics) -> Double {
        metrics.glyphScale(size: size, musicSizeRatio: headOverride)
    }
}
