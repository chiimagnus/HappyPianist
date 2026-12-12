import MusicCore
import SwiftUI

/// A written sign attached to a chord occurrence. Duplicate declarations on chord
/// members share ink but retain every source notation identity.
struct GrandStaffSingleTremolo: Equatable {
    let symbol: ScoreSingleTremolo
    let placementToken: String?
    let sourceIDs: [ScoreNotationSourceID]
    let editorial: GrandStaffEditorialStyle

    init?(notation: ScorePerformanceNotation, metrics: GrandStaffEngravingMetrics = .init()) {
        guard notation.isPrintObjectVisible, let symbol = notation.writtenSingleTremolo else { return nil }
        if case .measured(strokes: 0) = symbol { return nil }
        self.symbol = symbol
        placementToken = notation.placementToken
        sourceIDs = notation.sourceID.map { [$0] } ?? []
        editorial = .init([notation.editorial], metrics: metrics)
    }

    private init(symbol: ScoreSingleTremolo, placementToken: String?, sourceIDs: [ScoreNotationSourceID],
                 editorial: GrandStaffEditorialStyle) {
        self.symbol = symbol
        self.placementToken = placementToken
        self.sourceIDs = sourceIDs
        self.editorial = editorial
    }

    static func merged(_ signs: [Self]) -> [Self] {
        var result: [Self] = []
        for sign in signs {
            if let index = result.firstIndex(where: {
                $0.symbol == sign.symbol && $0.placementToken == sign.placementToken && $0.editorial == sign.editorial
            }) {
                let existing = result[index]
                let identities = Set(existing.sourceIDs + sign.sourceIDs).sorted { $0.description < $1.description }
                result[index] = .init(symbol: sign.symbol, placementToken: sign.placementToken,
                    sourceIDs: identities, editorial: sign.editorial)
            } else {
                result.append(sign)
            }
        }
        return result
    }
}

/// Geometry in staff spaces; one-note tremolos use the measured ink bounds
/// of the actual font, independent of the chord's normal flags or beams.
struct GrandStaffSingleTremoloEngraving {
    struct Glyph {
        let token: GrandStaffGlyphToken
        let bounds: GrandStaffGlyphBounds
        let centerY: Double
        let scale: Double
    }

    let glyphs: [Glyph]
    let height: Double
    let enclosure: Path
    let horizontalExtent: Double

    init(signs: [GrandStaffSingleTremolo], metrics: GrandStaffEngravingMetrics) {
        var glyphs: [Glyph] = []
        var cursor = 0.0
        var decorations = Path()
        var extent = 0.0
        for sign in signs {
            let tokens: [GrandStaffGlyphToken]
            switch sign.symbol {
            case .measured(let strokes):
                tokens = Array(repeating: .tremolo1, count: strokes)
            case .unmeasured(let glyph):
                tokens = GrandStaffGlyphToken(rawValue: glyph.rawValue).map { [$0] } ?? []
            }
            guard !tokens.isEmpty else { continue }
            if !glyphs.isEmpty { cursor += 0.3 }
            let start = cursor
            let firstGlyph = glyphs.count
            var width = 0.0
            for token in tokens {
                guard let bounds = metrics.bounds(for: token) else { continue }
                let scale = sign.editorial.scale
                let height = bounds.height * scale
                width = max(width, bounds.width * scale)
                glyphs.append(.init(token: token, bounds: bounds, centerY: cursor + height / 2, scale: scale))
                cursor += height
            }
            let body = CGRect(x: -width / 2, y: -cursor, width: width, height: cursor - start)
            let path = sign.editorial.enclosure(bounds: body, metrics: metrics)
            if !path.isEmpty {
                // Include the actual enclosure in the stack envelope before
                // positioning the following sign on the free stem.
                let bounds = path.boundingRect.union(body)
                let topPadding = max(0, bounds.maxY + start)
                if topPadding > 0 {
                    for index in firstGlyph..<glyphs.count {
                        let g = glyphs[index]
                        glyphs[index] = .init(token: g.token, bounds: g.bounds, centerY: g.centerY + topPadding, scale: g.scale)
                    }
                }
                decorations.addPath(path, transform: .init(translationX: 0, y: -topPadding))
                cursor = max(cursor, -bounds.minY) + topPadding
                extent = max(extent, abs(bounds.minX), abs(bounds.maxX))
            }
            extent = max(extent, width / 2)
        }
        height = cursor
        enclosure = decorations.isEmpty ? Path() : decorations.applying(.init(translationX: 0, y: cursor / 2))
        horizontalExtent = extent
        self.glyphs = glyphs.map { .init(token: $0.token, bounds: $0.bounds, centerY: $0.centerY - cursor / 2, scale: $0.scale) }
    }

    func minimumFreeStemLength(occupiedTip: Double) -> Double {
        height + 0.85 + occupiedTip
    }
}


extension GrandStaffNotationChord {
    func doubleTremoloClearance(metrics: GrandStaffEngravingMetrics) -> Double {
        GrandStaffDoubleTremoloLayout.stackHeight(strokes: doubleTremoloStrokes, metrics: metrics) * doubleTremoloEditorial.scale
            + (doubleTremoloStrokes > 0 && !singleTremolos.isEmpty ? 0.35 : 0)
    }

    func tremoloOccupiedTip(beamed: Bool, metrics: GrandStaffEngravingMetrics) -> Double {
        let count = noteType.grandStaffBeamCount
        let occupied = beamed
            ? (count == 0 ? 0.0 : Double(count - 1) * metrics.beamSpacing + metrics.beamThickness / 2)
            : (count == 0 ? 0.0 : 2.0 + Double(count - 1) * metrics.beamSpacing)
        return max(occupied + 0.35, hasGraceSlash ? 2.3 : 0)
    }

    func tremoloStemLength(beamed: Bool, metrics: GrandStaffEngravingMetrics) -> Double {
        guard !singleTremolos.isEmpty || doubleTremoloStrokes > 0 else { return metrics.defaultStemLength }
        let ink = GrandStaffSingleTremoloEngraving(signs: singleTremolos, metrics: metrics)
        return max(metrics.defaultStemLength,
            ink.minimumFreeStemLength(occupiedTip: tremoloOccupiedTip(beamed: beamed, metrics: metrics))
                + doubleTremoloClearance(metrics: metrics))
    }
}
