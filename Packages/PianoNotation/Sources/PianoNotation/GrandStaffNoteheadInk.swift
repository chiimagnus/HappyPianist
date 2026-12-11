import MusicCore
import SwiftUI

/// A written head can be a font glyph or native geometric ink. All bounds are
/// measured relative to the written pitch in unscaled staff spaces.
enum GrandStaffNoteheadInk: Equatable {
    struct ClusterSpan: Equatable, Sendable {
        let ownerID: String
        let minimumStaffStep: Int
        let maximumStaffStep: Int
    }

    case glyph(GrandStaffGlyphToken)
    case measuredGlyph(token: GrandStaffGlyphToken, path: Path)
    case rectangle(filled: Bool)
    case cluster(filled: Bool, span: ClusterSpan? = nil)
    case namedCluster(ScoreNamedClusterGlyph, span: ClusterSpan? = nil)
    case text(GrandStaffTextNoteheadInk)

    var glyphToken: GrandStaffGlyphToken? {
        switch self {
        case let .glyph(token), let .measuredGlyph(token, _): token
        case let .namedCluster(name, _): name.glyphToken
        default: nil
        }
    }

    var clusterSpan: ClusterSpan? {
        switch self {
        case let .cluster(_, span), let .namedCluster(_, span): span
        case let .text(ink): ink.clusterSpan
        default: nil
        }
    }

    var isCluster: Bool {
        switch self {
        case .cluster, .namedCluster: true
        case let .text(ink): ink.clusterSpan != nil
        default: false
        }
    }

    var primitive: (filled: Bool, rounded: Bool)? {
        switch self {
        case let .rectangle(filled): (filled, false)
        case let .cluster(filled, _): (filled, true)
        case let .namedCluster(name, _):
            if case let .primitive(rounded, filled) = name.kind { (filled, rounded) } else { nil }
        case .glyph, .measuredGlyph, .text: nil
        }
    }

    /// A measured body has its own stem attachment and collision edges.
    var measuredBodyBounds: GrandStaffGlyphBounds? {
        switch self {
        case let .text(ink): ink.bodyBounds
        case let .measuredGlyph(_, path):
            .init(minX: path.boundingRect.minX, minY: path.boundingRect.minY,
                  maxX: path.boundingRect.maxX, maxY: path.boundingRect.maxY)
        default: nil
        }
    }

    var isCompositeCluster: Bool {
        guard case let .namedCluster(name, span) = self, span != nil,
              case .component = name.kind else { return false }
        return true
    }

    func baseBounds(
        metrics: GrandStaffEngravingMetrics, staffStep: Int, noteSize: ScoreNoteSize
    ) -> GrandStaffGlyphBounds? {
        let halfWidth = metrics.noteheadColumnWidth / 2
        switch self {
        case let .text(ink):
            return ink.bounds
        case let .glyph(token):
            return metrics.bounds(for: token)
        case let .measuredGlyph(_, path):
            let bounds = path.boundingRect
            return .init(minX: bounds.minX, minY: bounds.minY, maxX: bounds.maxX, maxY: bounds.maxY)
        case .rectangle:
            return .init(minX: -halfWidth, minY: -0.44, maxX: halfWidth, maxY: 0.44)
        case let .cluster(_, span):
            let scale = metrics.glyphScale(size: noteSize)
            let low = Double((span?.minimumStaffStep ?? staffStep) - staffStep) / (2 * scale)
            let high = Double((span?.maximumStaffStep ?? staffStep) - staffStep) / (2 * scale)
            return .init(minX: -halfWidth, minY: low - 0.75, maxX: halfWidth, maxY: high + 0.75)
        case let .namedCluster(name, span):
            if case .primitive = name.kind {
                guard let token = name.glyphToken, let glyph = metrics.bounds(for: token) else { return nil }
                let scale = metrics.glyphScale(size: noteSize)
                let low = Double((span?.minimumStaffStep ?? staffStep) - staffStep) / (2 * scale)
                let high = Double((span?.maximumStaffStep ?? staffStep) - staffStep) / (2 * scale)
                return .init(minX: glyph.minX, minY: low - 0.5, maxX: glyph.maxX, maxY: high + 0.5)
            }
            return name.assembly(span: span, staffStep: staffStep, noteSize: noteSize, metrics: metrics)?.bounds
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
