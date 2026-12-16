/// Two-note tremolo notation associates written chords, not generated playback notes.
/// Staff is deliberately not part of the lane: one voice may cross staves.
public struct ScoreDoubleTremoloPairing: Equatable, Sendable {
    public struct Endpoint: Equatable, Sendable {
        public let sourceNoteID: ScoreSourceNoteID
        public let notation: ScorePerformanceNotation
        public let isVisible: Bool
        public let isEditorialReference: Bool

        public init(sourceNoteID: ScoreSourceNoteID, notation: ScorePerformanceNotation,
                    isVisible: Bool = true, isEditorialReference: Bool = false) {
            self.sourceNoteID = sourceNoteID
            self.notation = notation
            self.isVisible = isVisible
            self.isEditorialReference = isEditorialReference
        }
    }

    public struct Span: Equatable, Sendable {
        public let startChordID: ScoreSourceNoteID
        public let stopChordID: ScoreSourceNoteID
        public let startTick: Int
        public let stopTick: Int
        public let strokes: Int
        public let startEndpoints: [Endpoint]
        public let stopEndpoints: [Endpoint]

        public init(startChordID: ScoreSourceNoteID, stopChordID: ScoreSourceNoteID,
                    startTick: Int, stopTick: Int, strokes: Int,
                    startEndpoints: [Endpoint], stopEndpoints: [Endpoint]) {
            self.startChordID = startChordID
            self.stopChordID = stopChordID
            self.startTick = startTick
            self.stopTick = stopTick
            self.strokes = strokes
            self.startEndpoints = startEndpoints
            self.stopEndpoints = stopEndpoints
        }

        public var isVisible: Bool {
            (startEndpoints + stopEndpoints).contains(where: \.isVisible)
        }
    }

    public struct Occurrence: Equatable, Sendable {
        public let span: Span
        public let startChordID: ScoreNoteOccurrenceID
        public let stopChordID: ScoreNoteOccurrenceID
        public let startTick: Int
        public let stopTick: Int
    }

    private struct Visit: Hashable {
        let chordID: ScoreNoteOccurrenceID
        let tick: Int
    }

    public let spans: [Span]
    public let occurrences: [Occurrence]
    public let invalidEndpoints: [Endpoint]
    public let unpairedChordOccurrences: [ScoreNoteOccurrenceID]

    public init(sourceSpans: [Span], invalidEndpoints: [Endpoint] = [],
                sourceNotes: [ScoreNotationProjection.SourceNote],
                performedOccurrences: [ScoreNotationProjection.PerformedOccurrence]) {
        guard !sourceSpans.isEmpty else {
            self.init(sourceSpans: [], invalidEndpoints: invalidEndpoints, performedChordVisits: [])
            return
        }
        let relevant = Set(sourceSpans.flatMap { [$0.startChordID, $0.stopChordID] })
        let chordByNoteID = Dictionary(uniqueKeysWithValues: sourceNotes.filter {
            relevant.contains($0.chordID)
        }.map { ($0.id, $0.chordID) })
        let visits: [(ScoreNoteOccurrenceID, Int)] = performedOccurrences.compactMap { occurrence in
            guard let chord = chordByNoteID[occurrence.sourceNoteID] else { return nil }
            return (.init(sourceID: chord, occurrenceIndex: occurrence.id.occurrenceIndex), occurrence.writtenOnTick)
        }
        self.init(sourceSpans: sourceSpans, invalidEndpoints: invalidEndpoints, performedChordVisits: visits)
    }

    /// Use unfolded written ticks before grace, articulation or attack adjustments.
    public init(sourceSpans: [Span], invalidEndpoints: [Endpoint] = [],
                performedChordVisits: [(chordID: ScoreNoteOccurrenceID, writtenOnTick: Int)]) {
        spans = sourceSpans
        self.invalidEndpoints = invalidEndpoints
        // Multiple chord members at one onset represent one visit.
        var visits: [ScoreSourceNoteID: Set<Visit>] = [:]
        for (chord, tick) in performedChordVisits {
            visits[chord.sourceID, default: []].insert(.init(chordID: chord, tick: tick))
        }
        var result: [Occurrence] = []
        var unpaired = Set<ScoreNoteOccurrenceID>()
        // A jump that omits an endpoint must never join it to another source pair.
        for span in sourceSpans {
            let starts = visits[span.startChordID] ?? []
            let stops = visits[span.stopChordID] ?? []
            let byTick = Dictionary(grouping: stops, by: \.tick)
            let startsByTick = Dictionary(grouping: starts, by: \.tick)
            let deltaResult = span.stopTick.subtractingReportingOverflow(span.startTick)
            guard !deltaResult.overflow else {
                unpaired.formUnion(starts.map(\.chordID))
                unpaired.formUnion(stops.map(\.chordID))
                continue
            }
            let delta = deltaResult.partialValue
            var matched = Set<Visit>()
            for start in starts.sorted(by: { $0.tick < $1.tick }) {
                let expectedStopTick = start.tick.addingReportingOverflow(delta)
                let candidates = expectedStopTick.overflow ? [] : byTick[expectedStopTick.partialValue] ?? []
                guard startsByTick[start.tick]?.count == 1, candidates.count == 1, let stop = candidates.first,
                      matched.insert(stop).inserted else {
                    unpaired.insert(start.chordID)
                    continue
                }
                result.append(.init(span: span, startChordID: start.chordID, stopChordID: stop.chordID,
                    startTick: start.tick, stopTick: stop.tick))
            }
            unpaired.formUnion(stops.subtracting(matched).map(\.chordID))
        }
        occurrences = result.sorted {
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            return $0.startChordID.description < $1.startChordID.description
        }
        unpairedChordOccurrences = unpaired.sorted { $0.description < $1.description }
    }
}
