import MusicCore

extension MusicXMLParserDelegate {
    /// Attribute blocks precede the next rhythmic event. Move reference
    /// declarations out of the effective timeline, but retain their measured
    /// source position and every typed written attribute.
    func finalizeEditorialAttributes() {
        defer { state.attributeGroupOrdinal += 1 }
        guard let editorial = state.editorial.editorial(for: "attributes"),
              editorial.isReference else { return }
        let start = state.attributeGroupStart
        let measure = ScoreSourceMeasureID(partID: state.currentPartID,
            sourceMeasureIndex: state.currentMeasureIndex,
            sourceNumberToken: state.currentMeasureNumberToken)
        let offset = (state.partTick[state.currentPartID] ?? state.currentMeasureStartTick)
            - state.currentMeasureStartTick
        state.referenceAttributes.append(.init(sourceMeasureID: measure,
            sourceOrdinal: state.attributeGroupOrdinal, offsetTicks: offset, editorial: editorial,
            meters: Array(state.timeSignatureEvents[start.meters...]),
            keys: Array(state.keySignatureEvents[start.keys...]),
            clefs: Array(state.clefEvents[start.clefs...]),
            transposes: Array(state.transposeEvents[start.transposes...]),
            layout: Array(state.writtenAttributes[start.layout...])))
        state.timeSignatureEvents.removeSubrange(start.meters...)
        state.keySignatureEvents.removeSubrange(start.keys...)
        state.clefEvents.removeSubrange(start.clefs...)
        state.transposeEvents.removeSubrange(start.transposes...)
        state.writtenAttributes.removeSubrange(start.layout...)
    }

    func finalizeEditorialDirection() {
        guard let editorial = state.editorial.editorial(for: "direction"),
              let id = state.currentDirectionSourceID else { return }
        if editorial.isReference { state.referenceDirectionIDs.insert(id) }
        for index in state.fermataEvents.indices.reversed() {
            guard state.fermataEvents[index].sourceID == id else { break }
            state.fermataEvents[index].editorial = editorial
        }
    }

    /// A level follows direction-type. Resolve the owner before reducing
    /// competing tempos and controller declarations into effective events.
    func excludeEditorialReferenceDirections() {
        let ids = state.referenceDirectionIDs
        guard !ids.isEmpty else { return }
        func reference(_ id: ScoreDirectionSourceID?) -> Bool {
            id.map(ids.contains) == true
        }
        for part in Array(state.rawTempoEventsByPart.keys) {
            state.rawTempoEventsByPart[part]?.removeAll { reference($0.sourceID) }
        }
        state.soundDirectives.removeAll { reference($0.sourceID) }
        state.pedalEvents.removeAll { reference($0.sourceID) }
        state.dynamicEvents.removeAll { reference($0.sourceID) }
        state.octaveShiftEvents.removeAll { reference($0.sourceID) }
        state.wordsEvents.removeAll { reference($0.sourceID) }
    }
}
