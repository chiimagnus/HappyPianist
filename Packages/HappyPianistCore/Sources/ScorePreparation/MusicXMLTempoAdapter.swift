import MusicCore
import MusicXML
import ScorePerformance

/// Selects source declarations; integration is owned by ScoreTempoMap.
public enum MusicXMLTempoAdapter {
    public struct TempoRamp: Equatable, Sendable {
        let scope: ScoreEventScope
        let event: ScorePerformanceTempoEvent

        init(
            startTick: Int,
            endTick: Int,
            startQuarterBPM: Double,
            endQuarterBPM: Double,
            scope: ScoreEventScope = ScoreEventScope(partID: "P1", staff: nil, voice: nil),
            sourceDirectionID: ScoreDirectionSourceID? = nil,
            performedOccurrenceIndex: Int = 0
        ) {
            self.scope = scope
            self.event = ScorePerformanceTempoEvent(
                sourceDirectionID: sourceDirectionID,
                performedOccurrenceIndex: max(0, performedOccurrenceIndex),
                tick: startTick, quarterBPM: startQuarterBPM,
                endTick: endTick, endQuarterBPM: endQuarterBPM
            )
        }
    }

    public static func makeMap(
        tempoEvents: [MusicXMLTempoEvent],
        tempoRamps: [TempoRamp] = [],
        defaultQuarterBPM: Double = 120,
        partID: String? = nil
    ) -> ScoreTempoMap {
        let effectivePartID = partID ?? tempoEvents.first?.scope.partID ?? "P1"
        var bestByTick: [Int: MusicXMLTempoEvent] = [:]
        for event in tempoEvents where event.scope.partID == effectivePartID
            && event.tick >= 0 && event.quarterBPM.isFinite && event.quarterBPM > 0 {
            if let existing = bestByTick[event.tick] {
                if prefersTempoEvent(event, over: existing) { bestByTick[event.tick] = event }
            } else {
                bestByTick[event.tick] = event
            }
        }
        return ScoreTempoMap(
            explicitTempoEvents: bestByTick.values.map {
                ScorePerformanceTempoEvent(
                    sourceDirectionID: $0.sourceID.map(MusicXMLCoreMapping.directionID),
                    performedOccurrenceIndex: $0.performedOccurrenceIndex,
                    tick: $0.tick, quarterBPM: $0.quarterBPM, endTick: nil, endQuarterBPM: nil
                )
            },
            tempoRamps: tempoRamps.filter { $0.scope.partID == effectivePartID }.map(\.event),
            defaultQuarterBPM: defaultQuarterBPM
        )
    }

    private static func prefersTempoEvent(_ candidate: MusicXMLTempoEvent, over existing: MusicXMLTempoEvent) -> Bool {
        switch (candidate.scope.staff, existing.scope.staff) {
        case (nil, .some):
            return true
        case (.some, nil):
            return false
        case let (.some(candidateStaff), .some(existingStaff)) where candidateStaff != existingStaff:
            return candidateStaff < existingStaff
        default:
            if (candidate.sourceID == nil) != (existing.sourceID == nil) {
                return candidate.sourceID != nil
            }
            let candidateSource = candidate.sourceID?.description ?? ""
            let existingSource = existing.sourceID?.description ?? ""
            if candidateSource != existingSource { return candidateSource < existingSource }
            if candidate.performedOccurrenceIndex != existing.performedOccurrenceIndex {
                return candidate.performedOccurrenceIndex < existing.performedOccurrenceIndex
            }
            return candidate.quarterBPM < existing.quarterBPM
        }
    }
}
