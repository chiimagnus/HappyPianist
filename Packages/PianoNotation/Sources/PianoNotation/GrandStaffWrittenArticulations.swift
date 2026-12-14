import MusicCore

extension ScoreWrittenArticulation {
    func glyphToken(placement: GrandStaffNotationPlacement) -> GrandStaffGlyphToken? {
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
        case .scoop, .plop, .doit, .falloff: nil
        }
    }
}

extension ScoreArticulationAppearance {
    func resolvedPlacement(voice: Int) -> GrandStaffNotationPlacement {
        if style.placement == nil, writtenArticulation?.isPause == true { return .above }
        return .vertical(placement: style.placement, voice: voice)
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
        metrics: GrandStaffEngravingMetrics,
        dimensions: GrandStaffStaffGeometry.Dimensions = .standard
    ) -> ClosedRange<Int>? {
        let noteRange = item.staffStep...item.staffStep
        guard let shape = writtenArticulation, !shape.isPause,
              let end = stemEndItem,
              let token = shape.glyphToken(placement: resolvedPlacement(voice: item.voice)),
              let ink = metrics.bounds(for: token, enclosures: GrandStaffGlyphEnclosure.editorial(editorial))
        else { return noteRange }
        let placement = resolvedPlacement(voice: item.voice)
        let scale = dimensions.globalInk(metrics.ordinaryMarkScale * metrics.musicFontRatio(style.fontSize) * metrics.editorialScale(editorial))
        guard let clearance = metrics.stemTipClearance(
            inkMinX: ink.minX * scale + horizontalOffset,
            inkMaxX: ink.maxX * scale + horizontalOffset,
            placement: placement, item: item, chord: chord, stemEndItem: end, isBeamed: isBeamed, dimensions: dimensions
        ) else { return noteRange }
        let markGap = dimensions.globalInk(metrics.markNoteGap + Double(collisionLevel) * metrics.markCollisionStride)
        // A zero-height staff has no pitch-step displacement. Its marks clear
        // stems through the global collision lane computed by positionMarks.
        guard dimensions.staffScale > 0 else { return noteRange }
        let excess = max(0, clearance - markGap)
        guard let delta = dimensions.staffSteps(lower: excess, upper: excess).last else { return nil }
        let (anchor, overflow) = placement == .above
            ? end.staffStep.addingReportingOverflow(delta) : end.staffStep.subtractingReportingOverflow(delta)
        guard !overflow else { return nil }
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
        leftInkExtent: Double = 0,
        attachedRestID: String? = nil,
        metrics: GrandStaffEngravingMetrics = .init(),
        dimensions: GrandStaffStaffGeometry.Dimensions = .standard
    ) -> GrandStaffNotationMark? {
        guard isPrintObjectVisible, let shape = writtenArticulation else { return nil }
        let placement = resolvedPlacement(voice: voice)
        if let ink = GrandStaffPitchGestureInk(appearance: self, metrics: metrics, dimensions: dimensions) {
            let offset = ink.precedesNote ? dimensions.globalInk(-leftInkExtent - 0.25) - ink.bounds.maxX
                : dimensions.globalInk(rightInkExtent + 0.25) - ink.bounds.minX
            return GrandStaffNotationMark(
                id: "\(occurrenceID):articulation:\(sourceID?.sourceOrdinal ?? index)",
                tick: tick, xPosition: 0, staffNumber: staffNumber, voice: voice,
                kind: .pitchGesture(ink), text: nil, placement: placement, collisionLevel: 0,
                minimumStaffStep: minimumStaffStep, maximumStaffStep: maximumStaffStep,
                minimumStaffNumber: staffNumber, maximumStaffNumber: staffNumber,
                attachedRestID: attachedRestID, articulationAppearance: self, rightOffsetStaffSpaces: offset,
                attachedItemID: attachedRestID == nil ? occurrenceID : nil, dimensions: dimensions)
        }
        guard let token = shape.glyphToken(placement: placement) else { return nil }
        let bounds = metrics.bounds(for: token, enclosures: GrandStaffGlyphEnclosure.editorial(editorial))
        let scale = dimensions.globalInk(metrics.ordinaryMarkScale * metrics.musicFontRatio(style.fontSize) * metrics.editorialScale(editorial))
        guard dimensions.inkScale > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([scale]) else { return nil }
        let offset = shape.isPause
            ? dimensions.globalInk(rightInkExtent + 0.4) + (bounds?.width ?? 1) * scale / 2
            : nil
        return GrandStaffNotationMark(
            id: "\(occurrenceID):articulation:\(sourceID?.sourceOrdinal ?? index)",
            tick: tick, xPosition: 0, staffNumber: staffNumber, voice: voice,
            kind: .articulation(token), text: nil, placement: placement, collisionLevel: 0,
            minimumStaffStep: minimumStaffStep, maximumStaffStep: maximumStaffStep,
            minimumStaffNumber: staffNumber, maximumStaffNumber: staffNumber,
            attachedRestID: attachedRestID, articulationAppearance: self, rightOffsetStaffSpaces: offset,
            attachedItemID: attachedRestID == nil ? occurrenceID : nil, dimensions: dimensions
        )
    }
}
