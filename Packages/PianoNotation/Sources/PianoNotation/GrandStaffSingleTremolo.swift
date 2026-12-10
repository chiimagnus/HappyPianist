import MusicCore

/// A written sign attached to a chord occurrence. Duplicate declarations on chord
/// members share ink but retain every source notation identity.
struct GrandStaffSingleTremolo: Equatable {
    let symbol: ScoreSingleTremolo
    let placementToken: String?
    let sourceIDs: [ScoreNotationSourceID]

    init?(notation: ScorePerformanceNotation) {
        guard notation.isPrintObjectVisible, let symbol = notation.writtenSingleTremolo else { return nil }
        if case .measured(strokes: 0) = symbol { return nil }
        self.symbol = symbol
        placementToken = notation.placementToken
        sourceIDs = notation.sourceID.map { [$0] } ?? []
    }

    private init(symbol: ScoreSingleTremolo, placementToken: String?, sourceIDs: [ScoreNotationSourceID]) {
        self.symbol = symbol
        self.placementToken = placementToken
        self.sourceIDs = sourceIDs
    }

    static func merged(_ signs: [Self]) -> [Self] {
        var result: [Self] = []
        for sign in signs {
            if let index = result.firstIndex(where: {
                $0.symbol == sign.symbol && $0.placementToken == sign.placementToken
            }) {
                let existing = result[index]
                let identities = Set(existing.sourceIDs + sign.sourceIDs).sorted { $0.description < $1.description }
                result[index] = .init(symbol: sign.symbol, placementToken: sign.placementToken, sourceIDs: identities)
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
    }

    let glyphs: [Glyph]
    let height: Double

    init(signs: [GrandStaffSingleTremolo], metrics: GrandStaffEngravingMetrics) {
        var glyphs: [Glyph] = []
        var cursor = 0.0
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
            for token in tokens {
                guard let bounds = metrics.bounds(for: token) else { continue }
                glyphs.append(.init(token: token, bounds: bounds, centerY: cursor + bounds.height / 2))
                cursor += bounds.height
            }
        }
        height = cursor
        self.glyphs = glyphs.map { .init(token: $0.token, bounds: $0.bounds, centerY: $0.centerY - cursor / 2) }
    }

    func minimumFreeStemLength(occupiedTip: Double) -> Double {
        height + 0.85 + occupiedTip
    }
}


extension GrandStaffNotationChord {
    func doubleTremoloClearance(metrics: GrandStaffEngravingMetrics) -> Double {
        GrandStaffDoubleTremoloLayout.stackHeight(strokes: doubleTremoloStrokes, metrics: metrics)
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
