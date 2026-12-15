import MusicCore
import SwiftUI

/// Actual font ink, including editorial enclosures, at the declared symbol size.
/// Coordinates use staff spaces and a baseline with positive y upward.
struct GrandStaffAccidentalMarkInk: Equatable, Sendable {
    let appearance: ScoreWrittenAccidentalMark
    let glyphInk: GrandStaffAccidentalInk
    let scale: Double
    let bounds: GrandStaffGlyphBounds

    init?(_ appearance: ScoreWrittenAccidentalMark, metrics: GrandStaffEngravingMetrics,
          dimensions: GrandStaffStaffGeometry.Dimensions = .standard) {
        guard appearance.isPrintObjectVisible, dimensions.inkScale > 0 else { return nil }
        var enclosures: [GrandStaffGlyphEnclosure] = []
        if appearance.parenthesized { enclosures.append(.accidentalParentheses) }
        if appearance.bracketed { enclosures.append(.accidentalBrackets) }
        guard let ink = GrandStaffAccidentalInk(appearance.accidental, enclosures: enclosures, metrics: metrics) else { return nil }
        let fontSizeRatio = metrics.musicFontRatio(appearance.style.fontSize)
        let scale = (appearance.size.map(metrics.noteSizeRatio)
            ?? (appearance.attachment == .note ? metrics.ordinaryMarkScale : 0.55)) * fontSizeRatio * dimensions.inkScale
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([scale,
            ink.bounds.minX * scale, ink.bounds.maxX * scale, ink.bounds.minY * scale, ink.bounds.maxY * scale]) else { return nil }
        self.appearance = appearance
        self.fontSizeRatio = fontSizeRatio
        self.glyphInk = ink
        self.scale = scale
        let bounds = ink.bounds
        self.bounds = .init(minX: bounds.minX * scale, minY: bounds.minY * scale,
            maxX: bounds.maxX * scale, maxY: bounds.maxY * scale)
    }

    let fontSizeRatio: Double
    var argb: UInt32? { appearance.style.color }
    var writtenPosition: GrandStaffWrittenPosition? { .init(appearance.style) }

    var placement: GrandStaffNotationPlacement {
        appearance.style.placement == .below ? .below : .above
    }

    func standaloneMark(occurrenceID: String, index: Int, tick: Int, staff: Int,
                        voice: Int, staffStep: Int, restID: String? = nil,
                        dimensions: GrandStaffStaffGeometry.Dimensions = .standard) -> GrandStaffNotationMark? {
        guard appearance.attachment == .note else { return nil }
        return .init(id: "\(occurrenceID):accidental-mark:\(appearance.sourceID?.sourceOrdinal ?? index)",
            tick: tick, xPosition: 0, staffNumber: staff, voice: voice,
            kind: .accidentalMark(self), text: nil, placement: placement, collisionLevel: 0,
            minimumStaffStep: staffStep, maximumStaffStep: staffStep,
            minimumStaffNumber: staff, maximumStaffNumber: staff, attachedRestID: restID,
            attachedItemID: restID == nil ? occurrenceID : nil, dimensions: dimensions)
    }
}

/// One measured group for single or assembled glyphs and their own auxiliary accidentals.
struct GrandStaffOrnamentInk: Equatable, Sendable {
    struct GlyphComponent: Equatable, Sendable {
        let token: GrandStaffGlyphToken
        let x: Double
        let reflectedHorizontally: Bool
    }

    struct AccidentalComponent: Equatable, Sendable {
        let ink: GrandStaffAccidentalMarkInk
        let x: Double
        let y: Double
    }

    let timing: ScoreWrittenOrnament.Timing
    let argb: UInt32?
    let writtenPosition: GrandStaffWrittenPosition?
    let fontSizeRatio: Double
    let scale: Double
    let glyphs: [GlyphComponent]
    let accidentals: [AccidentalComponent]
    let enclosure: Path
    let bounds: GrandStaffGlyphBounds

    var glyphToken: GrandStaffGlyphToken? {
        guard glyphs.count == 1, glyphs[0].reflectedHorizontally == false else { return nil }
        return glyphs[0].token
    }

    init?(_ ornament: ScoreWrittenOrnament, accidentals: [GrandStaffAccidentalMarkInk],
          metrics: GrandStaffEngravingMetrics, argb: UInt32? = nil,
          writtenPosition: GrandStaffWrittenPosition? = nil, fontSizeRatio: Double? = nil,
          editorial: ScoreEditorial? = nil,
          dimensions: GrandStaffStaffGeometry.Dimensions = .standard) {
        guard dimensions.inkScale > 0 else { return nil }
        let fontSizeRatio = (fontSizeRatio ?? metrics.musicSizeRatio) * metrics.editorialScale(editorial)
        let scale = dimensions.globalInk(metrics.ordinaryMarkScale * fontSizeRatio)
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([scale]) else { return nil }
        let glyphs: [GlyphComponent]
        switch ornament.shape {
        case let .glyph(glyph):
            glyphs = [.init(token: glyph.glyphToken, x: 0, reflectedHorizontally: false)]
        case .invertedSlashedTurn:
            glyphs = [.init(token: .ornamentTurnSlash, x: 0, reflectedHorizontally: true)]
        case let .compoundMordent(inverted, long, approach, departure):
            var tokens: [GrandStaffGlyphToken] = []
            if let approach {
                tokens.append(approach == .above ? .ornamentTopLeftConvexStroke : .ornamentBottomLeftConcaveStroke)
            }
            tokens.append(contentsOf: Array(repeating: .ornamentZigZagLineNoRightEnd, count: long ? 2 : 1))
            if !inverted { tokens.append(.ornamentMiddleVerticalStroke) }
            switch departure {
            case .above: tokens.append(.ornamentTopRightConvexStroke)
            case .below: tokens.append(.ornamentBottomRightConcaveStroke)
            case nil: tokens.append(.ornamentZigZagLineWithRightEnd)
            }
            let advances = tokens.compactMap(metrics.ornamentCombiningAdvance)
            guard advances.count == tokens.count else { return nil }
            var pen = -advances.reduce(0, +) * scale / 2
            glyphs = zip(tokens, advances).map { token, advance in
                let width = advance * scale
                defer { pen += width }
                return .init(token: token, x: pen + width / 2, reflectedHorizontally: false)
            }
        }

        let glyphBounds = glyphs.compactMap { glyph -> GrandStaffGlyphBounds? in
            guard let ink = metrics.bounds(for: glyph.token) else { return nil }
            let minX = glyph.reflectedHorizontally ? -ink.maxX : ink.minX
            let maxX = glyph.reflectedHorizontally ? -ink.minX : ink.maxX
            return .init(minX: minX * scale + glyph.x, minY: ink.minY * scale,
                maxX: maxX * scale + glyph.x, maxY: ink.maxY * scale)
        }
        guard glyphBounds.count == glyphs.count, let first = glyphBounds.first else { return nil }
        let base = glyphBounds.dropFirst().reduce(first, Self.union)
        let gap = dimensions.globalInk(0.25)
        var extent = base
        var components: [AccidentalComponent] = []
        for placement in [GrandStaffNotationPlacement.above, .below] {
            let row = accidentals.filter { $0.placement == placement }
            guard !row.isEmpty else { continue }
            let width = row.reduce(0) { $0 + $1.bounds.width } + Double(row.count - 1) * gap
            var left = -width / 2
            for ink in row {
                let automaticX = left - ink.bounds.minX
                let automaticY = placement == .above
                    ? base.maxY + gap - ink.bounds.minY
                    : base.minY - gap - ink.bounds.maxY
                // Attached accidental positions are relative to the ornament,
                // not to its note or staff. Use its ink left edge and baseline.
                let position = ink.writtenPosition
                let x = position?.x(automatic: automaticX, origin: base.minX) ?? automaticX
                let y = position?.y(automatic: automaticY, origin: 0) ?? automaticY
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([x, y,
                    x + ink.bounds.minX, x + ink.bounds.maxX, y + ink.bounds.minY, y + ink.bounds.maxY]) else { return nil }
                components.append(.init(ink: ink, x: x, y: y))
                extent = Self.union(extent, .init(minX: x + ink.bounds.minX, minY: y + ink.bounds.minY,
                    maxX: x + ink.bounds.maxX, maxY: y + ink.bounds.maxY))
                left += ink.bounds.width + gap
            }
        }
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([extent.minX, extent.maxX,
            extent.minY, extent.maxY, extent.width, extent.height]) else { return nil }
        self.timing = ornament.timing
        self.argb = argb
        self.writtenPosition = writtenPosition
        self.fontSizeRatio = fontSizeRatio
        self.scale = scale
        self.glyphs = glyphs
        let enclosure = metrics.editorialEnclosurePath(
            bounds: CGRect(x: dimensions.localInk(extent.minX), y: dimensions.localInk(extent.minY),
                width: dimensions.localInk(extent.width), height: dimensions.localInk(extent.height)),
            editorial: editorial).applying(.init(scaleX: dimensions.inkScale, y: dimensions.inkScale))
        self.enclosure = enclosure
        if !enclosure.isEmpty {
            let box = enclosure.boundingRect
            extent = Self.union(extent, .init(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY))
        }
        self.bounds = extent
        self.accidentals = components
    }

    private static func union(_ lhs: GrandStaffGlyphBounds, _ rhs: GrandStaffGlyphBounds) -> GrandStaffGlyphBounds {
        .init(minX: min(lhs.minX, rhs.minX), minY: min(lhs.minY, rhs.minY),
            maxX: max(lhs.maxX, rhs.maxX), maxY: max(lhs.maxY, rhs.maxY))
    }
}

extension GrandStaffNotationMark {
    var writtenARGB: UInt32? {
        switch kind {
        case let .ornament(ink): ink.argb
        case let .accidentalMark(ink): ink.argb
        default: pointInk?.source.style.color ?? fermataAppearance?.style.color ?? articulationAppearance?.style.color
        }
    }

    var writtenPosition: GrandStaffWrittenPosition? {
        switch kind {
        case let .ornament(ink): ink.writtenPosition
        case let .accidentalMark(ink): ink.writtenPosition
        default:
            (pointInk?.source.style ?? fermataAppearance?.style ?? articulationAppearance?.style).flatMap(GrandStaffWrittenPosition.init)
        }
    }

    var writtenXOffset: Double? {
        guard let position = writtenPosition, position.hasHorizontal else { return nil }
        return position.x(automatic: rightOffsetStaffSpaces ?? 0, origin: pointReferenceLeft)
    }

    func pointFontSizeRatio(metrics: GrandStaffEngravingMetrics) -> Double {
        switch kind {
        case let .ornament(ink): ink.fontSizeRatio
        case let .accidentalMark(ink): ink.fontSizeRatio
        default: metrics.musicFontRatio((fermataAppearance?.style ?? articulationAppearance?.style)?.fontSize) * metrics.editorialScale(articulationAppearance?.editorial)
        }
    }

    func hasWrittenPointGeometry(metrics: GrandStaffEngravingMetrics) -> Bool {
        pointInk != nil || pitchGestureInk != nil || writtenPosition != nil || dimensions != .standard
            || pointFontSizeRatio(metrics: metrics) != 1
            || !GrandStaffGlyphEnclosure.editorial(articulationAppearance?.editorial).isEmpty
            || ornamentInk?.enclosure.isEmpty == false
            || ornamentInk?.accidentals.contains { $0.ink.writtenPosition != nil || $0.ink.fontSizeRatio != 1 } == true
    }

    func ordinaryPointScale(metrics: GrandStaffEngravingMetrics) -> Double {
        dimensions.globalInk(metrics.ordinaryMarkScale * pointFontSizeRatio(metrics: metrics))
    }

    var ornamentInk: GrandStaffOrnamentInk? {
        if case let .ornament(ink) = kind { return ink }
        return nil
    }

    var pitchGestureInk: GrandStaffPitchGestureInk? {
        if case let .pitchGesture(ink) = kind { return ink }
        return nil
    }

    var followsNotePitch: Bool {
        pitchGestureInk != nil && articulationAppearance?.style.placement == nil
    }

    var measuredInkBounds: GrandStaffGlyphBounds? {
        switch kind {
        case let .ornament(ink): ink.bounds
        case let .accidentalMark(ink): ink.bounds
        case let .pitchGesture(ink): ink.bounds
        default: pointInk?.bounds
        }
    }

    /// Single and compound ornament ink share the same near-edge clearance.
    func measuredInkBaselineFromStaffBottom(metrics: GrandStaffEngravingMetrics) -> Double? {
        if let baseline = pointInk?.harmonicBaseline { return baseline }
        guard let bounds = measuredInkBounds else { return nil }
        let gap = dimensions.globalInk(metrics.markNoteGap + Double(collisionLevel) * metrics.markCollisionStride)
        let automatic: Double
        if followsNotePitch, let step = minimumStaffStep {
            automatic = dimensions.baseline(step)
        } else {
            switch placement {
            case .above:
                guard let step = maximumStaffStep else { return nil }
                automatic = dimensions.baseline(step) + gap - bounds.minY
            case .below:
                guard let step = minimumStaffStep else { return nil }
                automatic = dimensions.baseline(step) - gap - bounds.maxY
            case .left:
                return nil
            }
        }
        return -(writtenPosition?.y(automatic: automatic, origin: dimensions.height) ?? automatic)
    }

    func ordinaryBaselineFromStaffBottom(metrics: GrandStaffEngravingMetrics) -> Double {
        let level = dimensions.globalInk(Double(collisionLevel) * metrics.markCollisionStride)
        var baseline: Double
        if articulationAppearance?.writtenArticulation?.isPause == true {
            baseline = placement == .below ? dimensions.globalInk(0.35) + level
                : -dimensions.height - dimensions.globalInk(0.35) - level
        } else {
            switch placement {
            case .above:
                baseline = (maximumStaffStep.map { -dimensions.baseline($0) - dimensions.globalInk(metrics.markNoteGap) }
                    ?? -dimensions.height - dimensions.globalInk(4.2)) - level
            case .below:
                baseline = (minimumStaffStep.map { -dimensions.baseline($0) + dimensions.globalInk(metrics.markNoteGap) }
                    ?? dimensions.globalInk(2.2)) + level
            case .left:
                baseline = -dimensions.height / 2
            }
        }
        if articulationAppearance != nil, let token = glyphToken, let bounds = metrics.bounds(for: token, enclosures: GrandStaffGlyphEnclosure.editorial(articulationAppearance?.editorial)) {
            let edge = placement == .below ? bounds.maxY : bounds.minY
            if abs(edge) > 0.02 || pointFontSizeRatio(metrics: metrics) != 1 { baseline += edge * ordinaryPointScale(metrics: metrics) }
        }
        return writtenPosition.map { -$0.y(automatic: -baseline, origin: dimensions.height) } ?? baseline
    }

    /// The exact positioned ink is used by horizontal spacing and canvas bounds.
    /// Keep the existing default margins for ordinary, unpositioned marks.
    func pointInkBounds(metrics: GrandStaffEngravingMetrics) -> GrandStaffGlyphBounds? {
        if let measuredInkBounds { return measuredInkBounds }
        guard hasWrittenPointGeometry(metrics: metrics), let token = glyphToken, let bounds = metrics.bounds(for: token, enclosures: GrandStaffGlyphEnclosure.editorial(articulationAppearance?.editorial)) else { return nil }
        let scale = ordinaryPointScale(metrics: metrics)
        let inverted = token == .curlewSign && placement == .below
        return .init(minX: bounds.minX * scale, minY: (inverted ? -bounds.maxY : bounds.minY) * scale,
            maxX: bounds.maxX * scale, maxY: (inverted ? -bounds.minY : bounds.maxY) * scale)
    }

    func hasRepresentablePointGeometry(metrics: GrandStaffEngravingMetrics) -> Bool {
        // Grouped vertical marks retain their existing geometry owner. Reject
        // impossible composed endpoints before their enclosure paths are built.
        if let ink = arpeggioInk {
            return GrandStaffStaffGeometry.Dimensions.canRepresent([ink.upper.yStaffSpaces,
                ink.lower.yStaffSpaces, (ink.absoluteX ?? ink.automaticRight) + ink.relativeX,
                ink.editorial.scale])
        }
        if let ink = nonArpeggiateInk {
            return GrandStaffStaffGeometry.Dimensions.canRepresent([ink.upper.x, ink.lower.x,
                ink.upper.yStaffSpaces, ink.lower.yStaffSpaces, ink.editorial.scale])
        }
        // Bitmap extents are global distances, independent of the local glyph scale.
        guard pointInk?.imageInk != nil || dimensions.inkScale > 0 else { return false }
        let x = writtenXOffset ?? rightOffsetStaffSpaces ?? 0
        let y = pointBaselineFromStaffBottom(metrics: metrics)
        var values = [x, y]
        if let bounds = pointInkBounds(metrics: metrics) {
            values += [x + bounds.minX, x + bounds.maxX, y - bounds.minY, y - bounds.maxY,
                bounds.width, bounds.height]
        }
        return GrandStaffStaffGeometry.Dimensions.canRepresent(values)
    }

    func pointBaselineFromStaffBottom(metrics: GrandStaffEngravingMetrics) -> Double {
        measuredInkBaselineFromStaffBottom(metrics: metrics) ?? ordinaryBaselineFromStaffBottom(metrics: metrics)
    }
}
