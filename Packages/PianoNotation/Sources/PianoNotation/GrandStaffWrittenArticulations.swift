import MusicCore

extension ScoreWrittenArticulation {
    func glyphToken(placement: GrandStaffNotationPlacement) -> GrandStaffGlyphToken {
        let above = placement == .above
        return switch self {
        case .accent: above ? .articulationAccentAbove : .articulationAccentBelow
        case .strongAccentUp: .articulationMarcatoAbove
        case .strongAccentDown: .articulationMarcatoBelow
        case .staccato: above ? .articulationStaccatoAbove : .articulationStaccatoBelow
        case .tenuto: above ? .articulationTenutoAbove : .articulationTenutoBelow
        case .detachedLegato: above ? .articulationTenutoStaccatoAbove : .articulationTenutoStaccatoBelow
        case .staccatissimo: above ? .articulationStaccatissimoAbove : .articulationStaccatissimoBelow
        case .spiccato: above ? .articulationStaccatissimoStrokeAbove : .articulationStaccatissimoStrokeBelow
        case .stress: above ? .articulationStressAbove : .articulationStressBelow
        case .unstress: above ? .articulationUnstressAbove : .articulationUnstressBelow
        case .softAccent: above ? .articulationSoftAccentAbove : .articulationSoftAccentBelow
        case .breathComma: .breathMarkComma
        case .breathTick: .breathMarkTick
        case .breathUpbow: .breathMarkUpbow
        case .breathSalzedo: .breathMarkSalzedo
        case .caesuraNormal: .caesura
        case .caesuraThick: .caesuraThick
        case .caesuraShort: .caesuraShort
        case .caesuraCurved: .caesuraCurved
        case .caesuraSingle: .caesuraSingleStroke
        }
    }
}

extension ScoreArticulationAppearance {
    func resolvedPlacement(voice: Int) -> GrandStaffNotationPlacement {
        if placementToken == nil, writtenArticulation?.isPause == true { return .above }
        return .vertical(sourceToken: placementToken, voice: voice)
    }

    /// The normal note-centered anchor is retained when the scaled mark clears
    /// the stem shaft. Otherwise, on the stem side, anchor beyond its tip.
    func staffStepRange(
        item: GrandStaffNotationItem,
        chord: GrandStaffNotationChord?,
        stemEndItem: GrandStaffNotationItem?,
        isBeamed: Bool,
        collisionLevel: Int,
        horizontalOffset: Double = 0,
        metrics: GrandStaffEngravingMetrics
    ) -> ClosedRange<Int> {
        let noteRange = item.staffStep...item.staffStep
        guard let shape = writtenArticulation, !shape.isPause,
              let end = stemEndItem,
              let ink = metrics.bounds(for: shape.glyphToken(placement: resolvedPlacement(voice: item.voice)), enclosures: GrandStaffGlyphEnclosure.editorial(editorial))
        else { return noteRange }
        let placement = resolvedPlacement(voice: item.voice)
        let scale = metrics.ordinaryMarkScale * metrics.musicFontRatio(attributes["font-size"]) * metrics.editorialScale(editorial)
        guard let clearance = metrics.stemTipClearance(
            inkMinX: ink.minX * scale + horizontalOffset,
            inkMaxX: ink.maxX * scale + horizontalOffset,
            placement: placement, item: item, chord: chord, stemEndItem: end, isBeamed: isBeamed
        ) else { return noteRange }
        let markGap = metrics.markNoteGap + Double(collisionLevel) * metrics.markCollisionStride
        let delta = Int((2 * max(0, clearance - markGap)).rounded(.up))
        let anchor = end.staffStep + (placement == .above ? delta : -delta)
        return min(anchor, item.staffStep)...max(anchor, item.staffStep)
    }

    func notationMark(
        occurrenceID: String,
        index: Int,
        tick: Int,
        staffNumber: Int,
        voice: Int,
        minimumStaffStep: Int,
        maximumStaffStep: Int,
        rightInkExtent: Double,
        attachedRestID: String? = nil,
        metrics: GrandStaffEngravingMetrics = .init()
    ) -> GrandStaffNotationMark? {
        guard isPrintObjectVisible, let shape = writtenArticulation else { return nil }
        let placement = resolvedPlacement(voice: voice)
        let token = shape.glyphToken(placement: placement)
        let bounds = metrics.bounds(for: token, enclosures: GrandStaffGlyphEnclosure.editorial(editorial))
        let scale = metrics.ordinaryMarkScale * metrics.musicFontRatio(attributes["font-size"]) * metrics.editorialScale(editorial)
        let offset = shape.isPause
            ? rightInkExtent + 0.4 + (bounds?.width ?? 1) * scale / 2
            : nil
        return GrandStaffNotationMark(
            id: "\(occurrenceID):articulation:\(sourceID?.sourceOrdinal ?? index)",
            tick: tick, xPosition: 0, staffNumber: staffNumber, voice: voice,
            kind: .articulation(token), text: nil, placement: placement, collisionLevel: 0,
            minimumStaffStep: minimumStaffStep, maximumStaffStep: maximumStaffStep,
            minimumStaffNumber: staffNumber, maximumStaffNumber: staffNumber,
            attachedRestID: attachedRestID, articulationAppearance: self, rightOffsetStaffSpaces: offset,
            attachedItemID: attachedRestID == nil ? occurrenceID : nil
        )
    }
}
