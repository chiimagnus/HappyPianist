import MusicXML
import MusicCore
import Practice
struct PracticeMeasureMapItem: Equatable, Identifiable {
    let id: ScoreSourceMeasureID
    let displayNumber: String
    let state: MeasurePitchStepLearningState
    let isCurrentPassage: Bool
    let isCurrentMeasure: Bool
    let isHotspot: Bool
}

struct PracticeMeasureMapViewModel: Equatable {
    let items: [PracticeMeasureMapItem]

    init(
        measureSpans: [ScoreMeasureSpan],
        progress: SongPracticeProgress?,
        handMode: PracticeHandMode,
        currentPassage: PracticePassage?,
        currentMeasure: ScoreSourceMeasureID?,
        coachingDecision: CoachingDecision? = nil
    ) {
        let facts = progress?.measureFacts.filter { $0.handMode == handMode } ?? []
        let currentSourceMeasureIDs = Set(measureSpans.compactMap { span -> ScoreSourceMeasureID? in
            guard let currentPassage,
                  currentPassage.start.occurrenceIndex <= span.occurrenceIndex,
                  span.occurrenceIndex <= currentPassage.end.occurrenceIndex
            else { return nil }
            return span.occurrenceID.sourceMeasureID
        })
        let hotspot = PracticeHotspotPolicy().hotspot(for: coachingDecision)?.sourceMeasureID
        var seen: Set<ScoreSourceMeasureID> = []
        items = measureSpans.compactMap { span in
            let id = span.occurrenceID.sourceMeasureID
            guard seen.insert(id).inserted else { return nil }
            let state = facts.first { $0.sourceMeasureID == id }?.state ?? .notStarted
            return PracticeMeasureMapItem(
                id: id,
                displayNumber: id.sourceNumberToken ?? "\(id.sourceMeasureIndex + 1)",
                state: state,
                isCurrentPassage: currentSourceMeasureIDs.contains(id),
                isCurrentMeasure: id == currentMeasure,
                isHotspot: id == hotspot
            )
        }
    }
}
