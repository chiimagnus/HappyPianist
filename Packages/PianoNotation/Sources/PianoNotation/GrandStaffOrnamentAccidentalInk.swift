import MusicCore

/// Actual font ink, including editorial enclosures, at the declared symbol size.
/// Coordinates use staff spaces and a baseline with positive y upward.
struct GrandStaffAccidentalMarkInk: Equatable, Sendable {
    let appearance: ScoreWrittenAccidentalMark
    let token: GrandStaffGlyphToken
    let enclosures: [GrandStaffGlyphEnclosure]
    let scale: Double
    let bounds: GrandStaffGlyphBounds

    init?(_ appearance: ScoreWrittenAccidentalMark, metrics: GrandStaffEngravingMetrics) {
        guard appearance.isPrintObjectVisible, let token = appearance.kind.glyphToken else { return nil }
        var enclosures: [GrandStaffGlyphEnclosure] = []
        if appearance.parenthesized { enclosures.append(.accidentalParentheses) }
        if appearance.bracketed { enclosures.append(.accidentalBrackets) }
        guard let ink = metrics.bounds(for: token, enclosures: enclosures) else { return nil }
        let scale = appearance.size.map(metrics.glyphScale)
            ?? (appearance.attachment == .note ? metrics.ordinaryMarkScale : 0.55)
        self.appearance = appearance
        self.token = token
        self.enclosures = enclosures
        self.scale = scale
        self.bounds = .init(minX: ink.minX * scale, minY: ink.minY * scale,
            maxX: ink.maxX * scale, maxY: ink.maxY * scale)
    }

    var placement: GrandStaffNotationPlacement {
        appearance.placementToken == "below" ? .below : .above
    }

    func standaloneMark(occurrenceID: String, index: Int, tick: Int, staff: Int,
                        voice: Int, staffStep: Int, restID: String? = nil) -> GrandStaffNotationMark? {
        guard appearance.attachment == .note else { return nil }
        return .init(id: "\(occurrenceID):accidental-mark:\(appearance.sourceID?.sourceOrdinal ?? index)",
            tick: tick, xPosition: 0, staffNumber: staff, voice: voice,
            kind: .accidentalMark(self), text: nil, placement: placement, collisionLevel: 0,
            minimumStaffStep: staffStep, maximumStaffStep: staffStep,
            minimumStaffNumber: staff, maximumStaffNumber: staff, attachedRestID: restID,
            attachedItemID: restID == nil ? occurrenceID : nil)
    }
}

/// Keep each auxiliary accidental relative to its own ornament, not the note.
/// Multiple marks on one side form an ordered, centered row of nonoverlapping ink.
struct GrandStaffOrnamentAccidentalInk: Equatable, Sendable {
    struct Component: Equatable, Sendable {
        let ink: GrandStaffAccidentalMarkInk
        let x: Double
        let y: Double
    }

    let bounds: GrandStaffGlyphBounds
    let components: [Component]

    init?(ornament: GrandStaffGlyphToken, accidentals: [GrandStaffAccidentalMarkInk],
          metrics: GrandStaffEngravingMetrics) {
        guard !accidentals.isEmpty, let glyph = metrics.bounds(for: ornament) else { return nil }
        let scale = metrics.ordinaryMarkScale
        let base = GrandStaffGlyphBounds(minX: glyph.minX * scale, minY: glyph.minY * scale,
            maxX: glyph.maxX * scale, maxY: glyph.maxY * scale)
        let gap = 0.25
        var extent = base
        var components: [Component] = []
        for placement in [GrandStaffNotationPlacement.above, .below] {
            let row = accidentals.filter { $0.placement == placement }
            guard !row.isEmpty else { continue }
            let width = row.reduce(0) { $0 + $1.bounds.width } + Double(row.count - 1) * gap
            var left = -width / 2
            for ink in row {
                let x = left - ink.bounds.minX
                let y = placement == .above
                    ? base.maxY + gap - ink.bounds.minY
                    : base.minY - gap - ink.bounds.maxY
                components.append(.init(ink: ink, x: x, y: y))
                extent = .init(minX: min(extent.minX, x + ink.bounds.minX),
                    minY: min(extent.minY, y + ink.bounds.minY),
                    maxX: max(extent.maxX, x + ink.bounds.maxX),
                    maxY: max(extent.maxY, y + ink.bounds.maxY))
                left += ink.bounds.width + gap
            }
        }
        self.bounds = extent
        self.components = components
    }
}

extension GrandStaffNotationMark {
    func measuredInkBounds(metrics: GrandStaffEngravingMetrics) -> GrandStaffGlyphBounds? {
        if let ornamentAccidentalInk { return ornamentAccidentalInk.bounds }
        if case let .accidentalMark(ink) = kind { return ink.bounds }
        if case let .ornament(token) = kind, let glyph = metrics.bounds(for: token) {
            let scale = metrics.ordinaryMarkScale
            return .init(minX: glyph.minX * scale, minY: glyph.minY * scale,
                maxX: glyph.maxX * scale, maxY: glyph.maxY * scale)
        }
        return nil
    }

    /// Single and compound ornament ink share the same near-edge clearance.
    func measuredInkBaselineFromStaffBottom(metrics: GrandStaffEngravingMetrics) -> Double? {
        guard let bounds = measuredInkBounds(metrics: metrics) else { return nil }
        let gap = metrics.markNoteGap + Double(collisionLevel) * metrics.markCollisionStride
        switch placement {
        case .above:
            guard let step = maximumStaffStep else { return nil }
            return -Double(step) / 2 - gap + bounds.minY
        case .below:
            guard let step = minimumStaffStep else { return nil }
            return -Double(step) / 2 + gap + bounds.maxY
        case .left:
            return nil
        }
    }
}
