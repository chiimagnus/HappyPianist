import Foundation
import MusicCore
import MusicXML

public enum PracticeMeasureIndexDiagnostic: Error, Equatable, Sendable {
    case passageBoundaryNotFound
    case passageOrderInvalid
    case noStepsInPassage
}

public struct PracticeMeasureIndex: Equatable, Sendable {
    public let steps: [PracticeStep]
    public let measureSpans: [ScoreMeasureSpan]

    public init(steps: [PracticeStep], measureSpans: [ScoreMeasureSpan]) {
        self.steps = steps
        self.measureSpans = measureSpans.sorted { lhs, rhs in
            if lhs.startTick != rhs.startTick { return lhs.startTick < rhs.startTick }
            return lhs.occurrenceIndex < rhs.occurrenceIndex
        }
    }

    public func occurrenceID(forStepIndex stepIndex: Int) -> ScoreMeasureOccurrenceID? {
        guard steps.indices.contains(stepIndex) else { return nil }
        let tick = steps[stepIndex].tick
        return measureSpans.first { tick >= $0.startTick && tick < $0.endTick }?.occurrenceID
    }

    public func stepRange(forOccurrenceRange occurrenceRange: Range<Int>) throws -> Range<Int> {
        guard occurrenceRange.isEmpty == false,
              measureSpans.indices.contains(occurrenceRange.lowerBound),
              measureSpans.indices.contains(occurrenceRange.upperBound - 1)
        else {
            throw PracticeMeasureIndexDiagnostic.passageBoundaryNotFound
        }

        let startTick = measureSpans[occurrenceRange.lowerBound].startTick
        let endTick = measureSpans[occurrenceRange.upperBound - 1].endTick
        // PracticeStep is an instantaneous tick; playback schedules resolve duration overlap.
        let matching = steps.indices.filter { index in
            let tick = steps[index].tick
            return tick >= startTick && tick < endTick
        }
        guard let first = matching.first, let last = matching.last else {
            throw PracticeMeasureIndexDiagnostic.noStepsInPassage
        }
        return first ..< (last + 1)
    }

    public func resolve(_ passage: PracticePassage) throws -> PracticeActiveRange {
        guard let startIndex = measureSpans.firstIndex(where: { $0.occurrenceID == passage.start }),
              let endIndex = measureSpans.firstIndex(where: { $0.occurrenceID == passage.end })
        else {
            throw PracticeMeasureIndexDiagnostic.passageBoundaryNotFound
        }
        guard startIndex <= endIndex else {
            throw PracticeMeasureIndexDiagnostic.passageOrderInvalid
        }

        let occurrenceRange = startIndex ..< (endIndex + 1)
        let stepRange = try stepRange(forOccurrenceRange: occurrenceRange)
        let spans = Array(measureSpans[occurrenceRange])
        return PracticeActiveRange(
            passage: passage,
            occurrenceRange: occurrenceRange,
            stepRange: stepRange,
            tickRange: spans[0].startTick ..< spans[spans.count - 1].endTick,
            measureSpans: spans
        )
    }
}
