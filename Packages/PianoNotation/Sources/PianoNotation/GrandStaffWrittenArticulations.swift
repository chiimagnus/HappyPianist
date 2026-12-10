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
        metrics: GrandStaffEngravingMetrics
    ) -> ClosedRange<Int> {
        let noteRange = item.staffStep...item.staffStep
        guard let shape = writtenArticulation, !shape.isPause,
              let chord, chord.stem.isVisible, chord.noteType.grandStaffHasStem,
              let end = stemEndItem, end.staffNumber == item.staffNumber else { return noteRange }
        let placement = resolvedPlacement(voice: item.voice)
        guard (placement == .above && chord.stem.direction == .up)
                || (placement == .below && chord.stem.direction == .down),
              let ink = metrics.bounds(for: shape.glyphToken(placement: placement)) else { return noteRange }
        let scale = metrics.glyphScale(size: chord.noteSize)
        let stemX = chord.stem.xOffset * metrics.noteheadColumnWidth * scale
        let halfStroke = metrics.stemThickness / 2
        guard ink.minX * metrics.ordinaryMarkScale <= stemX + halfStroke,
              ink.maxX * metrics.ordinaryMarkScale >= stemX - halfStroke
        else { return noteRange }
        let length = chord.tremoloStemLength(beamed: isBeamed, metrics: metrics) * scale
        let markGap = metrics.markNoteGap + Double(collisionLevel) * metrics.markCollisionStride
        let delta = Int((2 * max(0, length + halfStroke + metrics.articulationStemClearance - markGap)).rounded(.up))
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
        attachedRestID: String? = nil
    ) -> GrandStaffNotationMark? {
        guard isPrintObjectVisible, let shape = writtenArticulation else { return nil }
        let placement = resolvedPlacement(voice: voice)
        let token = shape.glyphToken(placement: placement)
        let bounds = GrandStaffEngravingMetrics().bounds(for: token)
        let offset = shape.isPause
            ? rightInkExtent + 0.4 + (bounds?.width ?? 1) * GrandStaffEngravingMetrics().ordinaryMarkScale / 2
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
