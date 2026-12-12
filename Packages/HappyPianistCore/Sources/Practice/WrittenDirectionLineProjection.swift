import MusicCore
import MusicXML

/// Only raw written directions participate in engraved spans. In particular,
/// sound damper-pedal and performed octave transposition events cannot create
/// a line that the original score never declared.
enum WrittenDirectionLineProjection {
    static func pairing(source: MusicXMLScore, performed: MusicXMLScore,
                        displayStaff: (ScoreEventScope) -> Int?) -> ScoreDirectionLinePairing {
        func endpoints(in score: MusicXMLScore) -> [ScoreDirectionLineEndpoint] {
            let measuresBySource = Dictionary(grouping: score.measures, by: \.sourceMeasureID)
            return score.writtenDirections.compactMap { written in
                guard let family = ScoreDirectionLineEndpoint.Family(rawValue: written.element.name) else {
                    return nil
                }
                let source = written.sourceID
                let key = ScoreSourceMeasureID(partID: source.partID,
                    sourceMeasureIndex: source.sourceMeasureIndex,
                    sourceNumberToken: source.sourceMeasureNumberToken)
                let candidates = measuresBySource[key] ?? []
                // Unexpanded direction occurrences use index zero; their
                // containing written measure carries the visit identity.
                // In repeated material verify both the visit and measure origin.
                let sameOrigin = candidates.filter { $0.startTick == written.measureStartTick }
                let measure = sameOrigin.first { $0.occurrenceIndex == written.performedOccurrenceIndex }
                    ?? (sameOrigin.count == 1 ? sameOrigin.first : nil)
                guard let measure else { return nil }
                return .init(occurrenceID: .init(sourceID: source,
                        occurrenceIndex: measure.occurrenceIndex),
                    elementOrdinal: written.sourceElementOrdinal, family: family,
                    tick: written.tick, measureStartTick: written.measureStartTick,
                    scope: written.scope, voiceToken: written.voiceToken,
                    displayStaff: displayStaff(written.scope) ?? 1,
                    placementToken: written.placementToken, attributes: written.element.attributes, editorial: written.editorial)
            }
        }
        return ScoreDirectionLinePairing(source: endpoints(in: source),
            performed: endpoints(in: performed), measures: performed.measures)
    }
}
