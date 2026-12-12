import Foundation
import MusicCore

extension MusicXMLParserDelegate {
    func moveCurrentTick(by delta: Int) {
        let current = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        let moved = max(state.currentMeasureStartTick, current + delta)
        state.partTick[state.currentPartID] = moved
        let currentMax = state.partMeasureMaxTick[state.currentPartID] ?? state.currentMeasureStartTick
        state.partMeasureMaxTick[state.currentPartID] = max(currentMax, moved)
    }

    func normalizeDuration(_ rawDuration: Int) -> Int {
        let divisions = max(1, state.partDivisions[state.currentPartID] ?? 1)
        let normalized = Double(rawDuration) * Double(state.normalizedTicksPerQuarter) / Double(divisions)
        return max(0, Int(normalized.rounded()))
    }

    func normalizeSignedDuration(_ rawDuration: Int) -> Int {
        if rawDuration == 0 {
            return 0
        }
        let sign = rawDuration >= 0 ? 1 : -1
        let normalized = normalizeDuration(abs(rawDuration))
        return sign * normalized
    }

    func parseMeterBeatGroups(_ raw: String) -> [Int]? {
        let groups = raw.split(separator: "+").compactMap { token -> Int? in
            let value = Int(token.trimmingCharacters(in: .whitespacesAndNewlines))
            return value.flatMap { $0 > 0 ? $0 : nil }
        }
        return groups.isEmpty ? nil : groups
    }

    func makeCurrentMeter() -> ScoreMeter? {
        let primary = state.primaryMeter
        let attributes = state.timeAttributes
        let editorial = state.editorial.editorial(for: "attributes")
        let printObject = normalizedMetadataToken(attributes["print-object"])
        if let senzaText = state.timeSenzaMisuraText {
            return ScoreMeter(components: [], symbolToken: primary.symbolToken,
                isSenzaMisura: true, approximation: nil,
                separatorToken: primary.separatorToken, printObjectToken: printObject,
                senzaMisuraText: senzaText, attributes: attributes, editorial: editorial)
        }
        func components(_ signature: MusicXMLParserDelegateState.PendingMeterSignature) -> [ScoreMeter.Component] {
            guard let fallbackBeatType = signature.beatTypes.last else { return [] }
            return signature.beatGroups.enumerated().map { index, groups in
                ScoreMeter.Component(beatGroups: groups, beatType: signature.beatTypes.indices.contains(index)
                    ? signature.beatTypes[index] : fallbackBeatType)
            }
        }

        let primaryComponents = components(primary)
        guard !primaryComponents.isEmpty else { return nil }
        let alternate = state.interchangeableMeter.map {
            ScoreMeter.Interchangeable(components: components($0), symbolToken: $0.symbolToken,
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
        return ScoreMeter(components: primaryComponents, symbolToken: primary.symbolToken,
            isSenzaMisura: false, approximation: approximation,
            separatorToken: primary.separatorToken, printObjectToken: printObject,
            interchangeable: alternate, attributes: attributes, editorial: editorial)
    }
}
