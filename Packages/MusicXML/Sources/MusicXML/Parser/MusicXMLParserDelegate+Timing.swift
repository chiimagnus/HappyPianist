import Foundation

extension MusicXMLParserDelegate {
    var currentDivisions: MusicXMLDivisions {
        state.partDivisionDeclarations[state.currentPartID]
            ?? MusicXMLDivisions(unitsPerQuarter: max(1, state.partDivisions[state.currentPartID] ?? 1))
    }

    func moveCurrentTick(by delta: Int) {
        let current = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        guard let sum = checkedTickSum(current, delta) else { return }
        let moved = max(state.currentMeasureStartTick, sum)
        state.partTick[state.currentPartID] = moved
        let currentMax = state.partMeasureMaxTick[state.currentPartID] ?? state.currentMeasureStartTick
        state.partMeasureMaxTick[state.currentPartID] = max(currentMax, moved)
    }

    func normalizeDuration(_ rawDuration: Int) -> Int {
        let divisions = max(1, state.partDivisions[state.currentPartID] ?? 1)
        let normalized = Double(rawDuration) * Double(state.normalizedTicksPerQuarter) / Double(divisions)
        guard let result = Int(exactly: normalized.rounded()) else {
            recordWrittenRhythmError(.invalidDuration)
            return 0
        }
        return max(0, result)
    }

    func normalizeSignedDuration(_ rawDuration: Int) -> Int {
        if rawDuration == 0 {
            return 0
        }
        let divisions = max(1, state.partDivisions[state.currentPartID] ?? 1)
        let magnitude = Double(rawDuration.magnitude) * Double(state.normalizedTicksPerQuarter) / Double(divisions)
        let signed = rawDuration < 0 ? -magnitude.rounded() : magnitude.rounded()
        guard let result = Int(exactly: signed) else {
            recordWrittenRhythmError(.invalidDuration)
            return 0
        }
        return result
    }

    func checkedTickSum(_ lhs: Int, _ rhs: Int) -> Int? {
        let result = lhs.addingReportingOverflow(rhs)
        guard !result.overflow else {
            recordWrittenRhythmError(.invalidDuration)
            return nil
        }
        return result.partialValue
    }

    func parseMeterBeatGroups(_ raw: String) -> [Int]? {
        let groups = raw.split(separator: "+").compactMap { token -> Int? in
            let value = Int(token.trimmingCharacters(in: .whitespacesAndNewlines))
            return value.flatMap { $0 > 0 ? $0 : nil }
        }
        return groups.isEmpty ? nil : groups
    }

    func makeCurrentMeter() -> MusicXMLMeter? {
        let primary = state.primaryMeter
        let attributes = state.timeAttributes
        let editorial = state.editorial.editorial(for: "attributes")
        let printObject = normalizedMetadataToken(attributes["print-object"])
        if let senzaText = state.timeSenzaMisuraText {
            return MusicXMLMeter(components: [], symbolToken: primary.symbolToken,
                isSenzaMisura: true, approximation: nil,
                separatorToken: primary.separatorToken, printObjectToken: printObject,
                senzaMisuraText: senzaText, attributes: attributes, editorial: editorial)
        }
        func components(_ signature: MusicXMLParserDelegateState.PendingMeterSignature) -> [MusicXMLMeter.Component] {
            guard let fallbackBeatType = signature.beatTypes.last else { return [] }
            return signature.beatGroups.enumerated().map { index, groups in
                MusicXMLMeter.Component(beatGroups: groups, beatType: signature.beatTypes.indices.contains(index)
                    ? signature.beatTypes[index] : fallbackBeatType)
            }
        }

        let primaryComponents = components(primary)
        guard !primaryComponents.isEmpty else { return nil }
        let alternate = state.interchangeableMeter.map {
            MusicXMLMeter.Interchangeable(components: components($0), symbolToken: $0.symbolToken,
                separatorToken: $0.separatorToken, relationToken: state.timeRelationToken)
        }
        let approximation: String?
        if primary.beatGroups.count != primary.beatTypes.count {
            approximation = "beat-group-count-mismatch"
        } else if let signature = state.interchangeableMeter,
                  signature.beatGroups.isEmpty || signature.beatGroups.count != signature.beatTypes.count {
            approximation = "interchangeable-beat-group-count-mismatch"
        } else {
            approximation = nil
        }
        return MusicXMLMeter(components: primaryComponents, symbolToken: primary.symbolToken,
            isSenzaMisura: false, approximation: approximation,
            separatorToken: primary.separatorToken, printObjectToken: printObject,
            interchangeable: alternate, attributes: attributes, editorial: editorial)
    }
}
