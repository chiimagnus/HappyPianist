import MusicCore

/// A written head can be a font glyph or native geometric ink. All bounds are
/// measured relative to the written pitch in unscaled staff spaces.
enum GrandStaffNoteheadInk: Equatable {
    struct ClusterSpan: Equatable {
        let ownerID: String
        let minimumStaffStep: Int
        let maximumStaffStep: Int
    }

    case glyph(GrandStaffGlyphToken)
    case rectangle(filled: Bool)
    case cluster(filled: Bool, span: ClusterSpan? = nil)

    var glyphToken: GrandStaffGlyphToken? {
        guard case let .glyph(token) = self else { return nil }
        return token
    }

    var clusterSpan: ClusterSpan? {
        guard case let .cluster(_, span) = self else { return nil }
        return span
    }

    func baseBounds(
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize
    ) -> GrandStaffGlyphBounds? {
        let halfWidth = metrics.noteheadColumnWidth / 2
        switch self {
        case let .glyph(token):
            return metrics.bounds(for: token)
        case .rectangle:
            return .init(minX: -halfWidth, minY: -0.44, maxX: halfWidth, maxY: 0.44)
        case let .cluster(_, span):
            let scale = metrics.glyphScale(size: noteSize)
            let low = Double((span?.minimumStaffStep ?? staffStep) - staffStep) / (2 * scale)
            let high = Double((span?.maximumStaffStep ?? staffStep) - staffStep) / (2 * scale)
            return .init(minX: -halfWidth, minY: low - 0.75, maxX: halfWidth, maxY: high + 0.75)
        }
    }

    func bounds(
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize,
        enclosures: [GrandStaffGlyphEnclosure]
    ) -> GrandStaffGlyphBounds? {
        guard let base = baseBounds(metrics: metrics, staffStep: staffStep, noteSize: noteSize) else { return nil }
        return enclosures.isEmpty ? base : metrics.enclosing(base, with: enclosures).bounds
    }
}
