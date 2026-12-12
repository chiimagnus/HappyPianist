/// Two-note tremolo notation associates written chords, not generated playback notes.
/// Staff is deliberately not part of the lane: one voice may cross staves.
public struct ScoreDoubleTremoloPairing: Equatable, Sendable {
    public struct Endpoint: Equatable, Sendable {
        public let sourceNoteID: ScoreSourceNoteID
        public let notation: ScorePerformanceNotation
        public let isVisible: Bool
        public let isEditorialReference: Bool
    }

    public struct Span: Equatable, Sendable {
        public let startChordID: ScoreSourceNoteID
        public let stopChordID: ScoreSourceNoteID
        public let startTick: Int
        public let stopTick: Int
        public let strokes: Int
        public let startEndpoints: [Endpoint]
        public let stopEndpoints: [Endpoint]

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

    private struct Lane: Hashable {
        let partID: String
        let voice: Int
        let isGrace: Bool
        let isCue: Bool

        init(_ note: ScoreNotationProjection.SourceNote) {
            partID = note.id.partID
            voice = note.voice
            isGrace = note.isGrace
            isCue = note.isCue
        }
    }

    private struct Chord {
        let root: ScoreNotationProjection.SourceNote
        let endpoints: [Endpoint]

        func count(for type: String) -> Int? {
            guard !endpoints.isEmpty, !root.isRest, root.writtenPitch != nil,
                  endpoints.allSatisfy({ $0.notation.typeToken == type }),
                  Set(endpoints.map(\.isEditorialReference)).count == 1,
                  let count = endpoints.first?.notation.writtenTremoloStrokeCount,
                  endpoints.allSatisfy({ $0.notation.writtenTremoloStrokeCount == count }) else { return nil }
            return count
        }
    }

    private struct Visit: Hashable {
        let chordID: ScoreNoteOccurrenceID
        let tick: Int
    }

    public let spans: [Span]
    public let occurrences: [Occurrence]
    public let invalidEndpoints: [Endpoint]
    public let unpairedChordOccurrences: [ScoreNoteOccurrenceID]

    init(sourceNotes: [ScoreNotationProjection.SourceNote],
         performedOccurrences: [ScoreNotationProjection.PerformedOccurrence]) {
        let relevant = sourceNotes.filter { $0.performanceNotations.contains(where: \.isDoubleTremoloEndpoint) }
        guard !relevant.isEmpty else {
            spans = []; occurrences = []; invalidEndpoints = []; unpairedChordOccurrences = []
            return
        }
        let roots = Dictionary(uniqueKeysWithValues: sourceNotes.filter { $0.id == $0.chordID }.map { ($0.id, $0) })
        var endpointsByChord: [ScoreSourceNoteID: [Endpoint]] = [:]
        var invalid: [Endpoint] = []
        var lanes = Set<Lane>()
        for note in relevant {
            let endpoints = note.performanceNotations.filter(\.isDoubleTremoloEndpoint).map {
                Endpoint(sourceNoteID: note.id, notation: $0,
                    isVisible: note.isPrintObjectVisible && $0.isPrintObjectVisible,
                    isEditorialReference: note.appearance.isReferenceNotation($0.sourceID?.sourceOrdinal))
            }
            guard let root = roots[note.chordID], !note.isRest, note.writtenPitch != nil else {
                invalid += endpoints
                continue
            }
            lanes.insert(Lane(root))
            endpointsByChord[note.chordID, default: []] += endpoints
        }
        let chordLanes = Dictionary(grouping: roots.values.filter { lanes.contains(Lane($0)) }, by: Lane.init)
        var sourceSpans: [Span] = []
        for roots in chordLanes.values {
            let chords = roots.sorted { a, b in
                if a.writtenOnTick != b.writtenOnTick { return a.writtenOnTick < b.writtenOnTick }
                if a.id.sourceMeasureIndex != b.id.sourceMeasureIndex { return a.id.sourceMeasureIndex < b.id.sourceMeasureIndex }
                return a.id.sourceOrdinal < b.id.sourceOrdinal
            }.map { Chord(root: $0, endpoints: endpointsByChord[$0.id] ?? []) }
            var index = 0
            while index < chords.count {
                let start = chords[index]
                if index + 1 < chords.count, let count = start.count(for: "start") {
                    let stop = chords[index + 1]
                    let gap = stop.root.writtenOnTick - start.root.writtenOnTick
                    if stop.count(for: "stop") == count,
                       start.endpoints.first?.isEditorialReference == stop.endpoints.first?.isEditorialReference,
                       gap > 0, gap == start.root.writtenDurationTicks {
                        sourceSpans.append(.init(startChordID: start.root.id, stopChordID: stop.root.id,
                            startTick: start.root.writtenOnTick, stopTick: stop.root.writtenOnTick,
                            strokes: count, startEndpoints: start.endpoints, stopEndpoints: stop.endpoints))
                        index += 2
                        continue
                    }
                }
                invalid += start.endpoints
                index += 1
            }
        }
        let sortedSpans = sourceSpans.sorted {
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            return $0.startChordID.description < $1.startChordID.description
        }
        spans = sortedSpans
        invalidEndpoints = invalid.sorted {
            ($0.notation.sourceID?.description ?? $0.sourceNoteID.description) <
                ($1.notation.sourceID?.description ?? $1.sourceNoteID.description)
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
