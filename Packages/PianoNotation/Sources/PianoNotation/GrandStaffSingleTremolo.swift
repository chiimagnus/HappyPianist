import MusicCore
import SwiftUI

/// A written sign attached to a chord occurrence. Duplicate declarations on chord
/// members share ink but retain every source notation identity.
struct GrandStaffSingleTremolo: Equatable {
    let symbol: ScoreSingleTremolo
    let placement: ScorePlacement?
    private(set) var sourceIDs: [ScoreNotationSourceID]
    let position: GrandStaffWrittenPosition?
    let ownerID: String?
    let editorial: GrandStaffEditorialStyle
    let fontSizeRatio: Double?
    let argb: UInt32?

    init?(notation: ScorePerformanceNotation, ownerID: String? = nil, metrics: GrandStaffEngravingMetrics = .init()) {
        guard notation.isPrintObjectVisible, let symbol = notation.writtenSingleTremolo else { return nil }
        if case .measured(strokes: 0) = symbol { return nil }
        let ratio = metrics.explicitMusicSizeRatio(notation.style.fontSize)
        guard ratio != 0 else { return nil }
        position = GrandStaffWrittenPosition(notation.style)
        self.ownerID = position?.defaultX != nil || position?.defaultY != nil ? ownerID : nil
        self.symbol = symbol
        fontSizeRatio = ratio
        argb = notation.style.color
        placement = notation.style.placement
        sourceIDs = notation.sourceID.map { [$0] } ?? []
        editorial = .init([notation.editorial], metrics: metrics)
    }


    static func merged(_ signs: [Self]) -> [Self] {
        var result: [Self] = []
        for sign in signs {
            if let index = result.firstIndex(where: {
                $0.symbol == sign.symbol && $0.placement == sign.placement && $0.editorial == sign.editorial
                    && $0.fontSizeRatio == sign.fontSizeRatio && $0.argb == sign.argb
                    && $0.position == sign.position && $0.ownerID == sign.ownerID
            }) {
                result[index].sourceIDs = Set(result[index].sourceIDs + sign.sourceIDs)
                    .sorted { $0.description < $1.description }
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
        let sign: GrandStaffSingleTremolo
        var argb: UInt32? { sign.argb }
        var centerY: Double { ((glyphs.first?.centerY ?? 0) + (glyphs.last?.centerY ?? 0)) / 2 }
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
            let reference = inherited > 0 ? inherited : 1
            let scale = sign.editorial.scale * ((sign.fontSizeRatio ?? inherited) / reference)
            guard scale > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([scale, scale * reference]) else { continue }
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
            runs.append(.init(glyphs: glyphs, enclosure: path, sign: sign))
        }
        height = cursor
        horizontalExtent = extent
        self.runs = runs.map { run in
            .init(glyphs: run.glyphs.map { .init(token: $0.token, bounds: $0.bounds, centerY: $0.centerY - cursor / 2, scale: $0.scale) },
                  enclosure: run.enclosure.isEmpty ? Path() : run.enclosure.applying(.init(translationX: 0, y: cursor / 2)),
                  sign: run.sign)
        }
    }

    func minimumFreeStemLength(occupiedTip: Double) -> Double {
        height + 0.85 + occupiedTip
    }
}

extension GrandStaffNotationItem {
    func tremoloOriginX(metrics: GrandStaffEngravingMetrics, dimensions: GrandStaffStaffGeometry.Dimensions) -> Double {
        let left = (noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds).minX
        return dimensions.globalInk((noteheadXOffset * metrics.noteheadColumnWidth + left) * glyphScale(metrics: metrics))
    }
}

extension GrandStaffNotationChord {
    // Keep a reference em for local signs when the inherited body has zero ink.
    func tremoloReferenceScale(metrics: GrandStaffEngravingMetrics) -> Double {
        (musicSizeRatio ?? metrics.musicSizeRatio) > 0 ? glyphScale(metrics: metrics) : metrics.noteSizeRatio(noteSize)
    }

    func writtenTremoloBounds(items: [String: GrandStaffNotationItem], staffLayout: ScoreStaffLayout,
                              metrics: GrandStaffEngravingMetrics) -> ClosedRange<Double>? {
        guard singleTremolos.contains(where: { $0.position?.hasHorizontal == true }),
              let base = items[stem.startItemID] else { return nil }
        func dimensions(_ item: GrandStaffNotationItem) -> GrandStaffStaffGeometry.Dimensions {
            .init(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick, atSource: item.sourceLocation))
        }
        let scale = dimensions(base).globalInk(tremoloReferenceScale(metrics: metrics))
        let automatic = stem.isVisible && noteType.grandStaffHasStem && glyphScale(metrics: metrics) > 0
            ? stem.xOffset * metrics.noteheadColumnWidth * scale : 0
        let ink = GrandStaffSingleTremoloEngraving(signs: singleTremolos, metrics: metrics, inheritedMusicRatio: musicSizeRatio)
        let radius = ink.horizontalExtent * scale
        let offsets = ink.runs.compactMap { run -> Double? in
            guard let position = run.sign.position, position.hasHorizontal else { return nil }
            let item = run.sign.ownerID.flatMap { items[$0] } ?? base
            let origin = item.tremoloOriginX(metrics: metrics, dimensions: dimensions(item))
            let x = position.x(automatic: automatic, origin: origin)
            return GrandStaffStaffGeometry.Dimensions.canRepresent([x - radius, x + radius]) ? x : nil
        }
        guard let lo = offsets.min(), let hi = offsets.max() else { return nil }
        return (lo - radius)...(hi + radius)
    }

    func doubleTremoloClearance(metrics: GrandStaffEngravingMetrics) -> Double {
        guard let doubleTremolo else { return 0 }
        let reference = tremoloReferenceScale(metrics: metrics)
        return (reference > 0 ? doubleTremolo.height / reference : 0) + (singleTremolos.isEmpty ? 0 : 0.35)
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
