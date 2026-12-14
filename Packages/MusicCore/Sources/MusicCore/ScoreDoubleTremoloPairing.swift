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
        let sortedSpans = sourceSpans
        spans = sortedSpans
        self.invalidEndpoints = invalidEndpoints
        guard !sourceSpans.isEmpty else {
            occurrences = []
            unpairedChordOccurrences = []
            return
        }
        // Associate each repeat visit by the same written interval. A jump that
        // omits an endpoint must never attach it to a different source pair.
        let relevantChordIDs = Set(sortedSpans.flatMap { [$0.startChordID, $0.stopChordID] })
        let chordByNoteID = Dictionary(uniqueKeysWithValues: sourceNotes.filter {
            relevantChordIDs.contains($0.chordID)
        }.map { ($0.id, $0.chordID) })
        var visits: [ScoreSourceNoteID: Set<Visit>] = [:]
        for occurrence in performedOccurrences {
            guard let chord = chordByNoteID[occurrence.sourceNoteID] else { continue }
            visits[chord, default: []].insert(.init(chordID: .init(sourceID: chord,
                occurrenceIndex: occurrence.id.occurrenceIndex), tick: occurrence.writtenOnTick))
        }
        var result: [Occurrence] = []
        var unpaired = Set<ScoreNoteOccurrenceID>()
        for span in sortedSpans {
            let starts = visits[span.startChordID] ?? []
            let stops = visits[span.stopChordID] ?? []
            let byTick = Dictionary(grouping: stops, by: \.tick)
            let startsByTick = Dictionary(grouping: starts, by: \.tick)
            let delta = span.stopTick - span.startTick
            var matched = Set<Visit>()
            for start in starts.sorted(by: { $0.tick < $1.tick }) {
                let candidates = byTick[start.tick + delta] ?? []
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
