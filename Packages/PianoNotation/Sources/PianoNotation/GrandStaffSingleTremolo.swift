import MusicCore
import SwiftUI

/// A written sign attached to a chord occurrence. Duplicate declarations on chord
/// members share ink but retain every source notation identity.
struct GrandStaffSingleTremolo: Equatable {
    let symbol: ScoreSingleTremolo
    let placement: ScorePlacement?
    let sourceIDs: [ScoreNotationSourceID]
    let editorial: GrandStaffEditorialStyle
    let fontSizeRatio: Double?
    let argb: UInt32?

    init?(notation: ScorePerformanceNotation, metrics: GrandStaffEngravingMetrics = .init()) {
        guard notation.isPrintObjectVisible, let symbol = notation.writtenSingleTremolo else { return nil }
        if case .measured(strokes: 0) = symbol { return nil }
        let ratio = metrics.explicitMusicSizeRatio(notation.style.fontSize)
        guard ratio != 0 else { return nil }
        self.symbol = symbol
        fontSizeRatio = ratio
        argb = notation.style.color
        placement = notation.style.placement
        sourceIDs = notation.sourceID.map { [$0] } ?? []
        editorial = .init([notation.editorial], metrics: metrics)
    }

    private init(symbol: ScoreSingleTremolo, placement: ScorePlacement?, sourceIDs: [ScoreNotationSourceID],
                 editorial: GrandStaffEditorialStyle, fontSizeRatio: Double?, argb: UInt32?) {
        self.symbol = symbol
        self.placement = placement
        self.sourceIDs = sourceIDs
        self.editorial = editorial
        self.fontSizeRatio = fontSizeRatio
        self.argb = argb
    }

    static func merged(_ signs: [Self]) -> [Self] {
        var result: [Self] = []
        for sign in signs {
            if let index = result.firstIndex(where: {
                $0.symbol == sign.symbol && $0.placement == sign.placement && $0.editorial == sign.editorial
                    && $0.fontSizeRatio == sign.fontSizeRatio && $0.argb == sign.argb
            }) {
                let existing = result[index]
                let identities = Set(existing.sourceIDs + sign.sourceIDs).sorted { $0.description < $1.description }
                result[index] = .init(symbol: sign.symbol, placement: sign.placement,
                    sourceIDs: identities, editorial: sign.editorial,
                    fontSizeRatio: sign.fontSizeRatio, argb: sign.argb)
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

    struct Run {
        let glyphs: [Glyph]
        let enclosure: Path
        let argb: UInt32?
    }

    let runs: [Run]
    var glyphs: [Glyph] { runs.flatMap(\.glyphs) }
    let height: Double
    let horizontalExtent: Double

    init(signs: [GrandStaffSingleTremolo], metrics: GrandStaffEngravingMetrics,
         inheritedMusicRatio: Double? = nil) {
        // The surrounding chord supplies the reference em. A local declaration
        // replaces that music size rather than multiplying it a second time.
        let inherited = inheritedMusicRatio ?? metrics.musicSizeRatio
        var runs: [Run] = []
        var cursor = 0.0
        var extent = 0.0
        for sign in signs {
            guard inherited > 0 else { break }
            let ratio = sign.fontSizeRatio.map { $0 / inherited } ?? 1
            let scale = sign.editorial.scale * ratio
            guard scale > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([scale, scale * inherited]) else { continue }
            let tokens: [GrandStaffGlyphToken]
            switch sign.symbol {
            case .measured(let strokes):
                tokens = Array(repeating: .tremolo1, count: strokes)
            case .unmeasured(let glyph):
                tokens = GrandStaffGlyphToken(rawValue: glyph.rawValue).map { [$0] } ?? []
            }
            let measured = tokens.compactMap { token in metrics.bounds(for: token).map { (token, $0) } }
            guard !measured.isEmpty, measured.count == tokens.count else { continue }
            let width = measured.map { $0.1.width * scale }.max() ?? 0
            let height = measured.reduce(0) { $0 + $1.1.height * scale }
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([width, height, cursor + height + 0.3]) else { continue }
            if !runs.isEmpty { cursor += 0.3 }
            let start = cursor
            var glyphs = measured.map { token, bounds in
                let height = bounds.height * scale
                defer { cursor += height }
                return Glyph(token: token, bounds: bounds, centerY: cursor + height / 2, scale: scale)
            }
            let body = CGRect(x: -width / 2, y: -cursor, width: width, height: cursor - start)
            var path = sign.editorial.enclosure(bounds: body, metrics: metrics)
            if !path.isEmpty {
                let bounds = path.boundingRect.union(body)
                let topPadding = max(0, bounds.maxY + start)
                if topPadding > 0 {
                    glyphs = glyphs.map { .init(token: $0.token, bounds: $0.bounds, centerY: $0.centerY + topPadding, scale: $0.scale) }
                }
                path = path.applying(.init(translationX: 0, y: -topPadding))
                cursor = max(cursor, -bounds.minY) + topPadding
                extent = max(extent, abs(bounds.minX), abs(bounds.maxX))
            }
            extent = max(extent, width / 2)
            runs.append(.init(glyphs: glyphs, enclosure: path, argb: sign.argb))
        }
        height = cursor
        horizontalExtent = extent
        self.runs = runs.map { run in
            .init(glyphs: run.glyphs.map { .init(token: $0.token, bounds: $0.bounds, centerY: $0.centerY - cursor / 2, scale: $0.scale) },
                  enclosure: run.enclosure.isEmpty ? Path() : run.enclosure.applying(.init(translationX: 0, y: cursor / 2)),
                  argb: run.argb)
        }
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
        let ink = GrandStaffSingleTremoloEngraving(signs: singleTremolos, metrics: metrics, inheritedMusicRatio: musicSizeRatio)
        return max(metrics.defaultStemLength,
            ink.minimumFreeStemLength(occupiedTip: tremoloOccupiedTip(beamed: beamed, metrics: metrics))
                + doubleTremoloClearance(metrics: metrics))
    }
}
