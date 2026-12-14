import Foundation

/// Written note-to-note lines. No generated playback note participates in pairing.
public struct ScoreNoteLinePairing: Equatable, Sendable {
    public enum Kind: String, Equatable, Hashable, Sendable {
        case glissando, slide
        case wavyLine = "wavy-line"
    }

    public struct Endpoint: Equatable, Sendable {
        public let sourceNoteID: ScoreSourceNoteID
        public let notation: ScorePerformanceNotation
        public let tick: Int
        public let isVisible: Bool
        public let isEditorialReference: Bool

        public init(sourceNoteID: ScoreSourceNoteID, notation: ScorePerformanceNotation,
                    tick: Int, isVisible: Bool = true, isEditorialReference: Bool = false) {
            self.sourceNoteID = sourceNoteID
            self.notation = notation
            self.tick = tick
            self.isVisible = isVisible
            self.isEditorialReference = isEditorialReference
        }
    }

    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let endpoints: [Endpoint]
        public let barlineContinuations: [ScoreBarlineLineContinuation]

        public init(kind: Kind, endpoints: [Endpoint],
                    barlineContinuations: [ScoreBarlineLineContinuation] = []) {
            self.kind = kind
            self.endpoints = endpoints
            self.barlineContinuations = barlineContinuations
        }

        public var isVisible: Bool { endpoints.contains(where: \.isVisible) }
    }

    public struct Visit: Equatable, Hashable, Sendable {
        public let noteID: ScoreNoteOccurrenceID
        public let tick: Int
    }

    public struct Occurrence: Equatable, Sendable {
        public let span: Span
        public let visits: [Visit]
        public let barlineVisits: [ScoreBarlineLineContinuation]
    }

    public let spans: [Span]
    public let occurrences: [Occurrence]
    public let invalidEndpoints: [Endpoint]
    public let unpairedVisits: [Visit]
    public let unresolvedBarlineContinuations: [ScoreBarlineLineContinuation]
    public let unpairedBarlineVisits: [ScoreBarlineLineContinuation]

    public init(sourceSpans: [Span], invalidEndpoints: [Endpoint] = [],
                unresolvedBarlineContinuations: [ScoreBarlineLineContinuation] = [],
                performedOccurrences: [ScoreNotationProjection.PerformedOccurrence],
                performedBarlineContinuations: [ScoreBarlineLineContinuation]) {
        spans = sourceSpans
        self.invalidEndpoints = invalidEndpoints
        self.unresolvedBarlineContinuations = unresolvedBarlineContinuations
        guard !sourceSpans.isEmpty else {
            occurrences = []
            unpairedVisits = []
            unpairedBarlineVisits = performedBarlineContinuations
            return
        }
        let orderedSpans = sourceSpans
        func spanOrder(_ a: Span, _ b: Span) -> Bool {
            let lhs = a.endpoints[0], rhs = b.endpoints[0]
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            return (lhs.notation.sourceID?.description ?? "") < (rhs.notation.sourceID?.description ?? "")
        }

        // A repeat/jump visit can only instantiate its own complete written
        // span. Matching its original tick intervals avoids crossing abandoned
        // starts and stops at a reused number.
        let relevant = Set(orderedSpans.flatMap { $0.endpoints.map(\.sourceNoteID) })
        var bySource: [ScoreSourceNoteID: [Int: Set<Visit>]] = [:]
        for occurrence in performedOccurrences where relevant.contains(occurrence.sourceNoteID) {
            bySource[occurrence.sourceNoteID, default: [:]][occurrence.writtenOnTick, default: []]
                .insert(.init(noteID: occurrence.id, tick: occurrence.writtenOnTick))
        }
        let boundaryVisitsBySource = Dictionary(grouping: performedBarlineContinuations, by: \.sourceID)
        var matchedBoundaries = Set<ScoreBarlineLineContinuation.OccurrenceID>()
        var result: [Occurrence] = []
        var unpaired = Set<Visit>()
        for span in orderedSpans {
            guard let start = span.endpoints.first else { continue }
            var matched = Set<Visit>()
            for tick in (bySource[start.sourceNoteID]?.keys.sorted() ?? []) {
                var visits: [Visit] = []
                for endpoint in span.endpoints {
                    let candidates = bySource[endpoint.sourceNoteID]?[tick + endpoint.tick - start.tick] ?? []
                    guard candidates.count == 1, let visit = candidates.first, !matched.contains(visit) else { break }
                    visits.append(visit)
                }
                guard visits.count == span.endpoints.count else { continue }
                var boundaryVisits: [ScoreBarlineLineContinuation] = []
                for boundary in span.barlineContinuations {
                    let candidates = (boundaryVisitsBySource[boundary.sourceID] ?? []).filter {
                        $0.tick == tick + boundary.tick - start.tick
                            && $0.appearance == boundary.appearance
                            && !matchedBoundaries.contains($0.occurrenceID)
                    }
                    guard candidates.count == 1, let visit = candidates.first else { break }
                    boundaryVisits.append(visit)
                }
                guard boundaryVisits.count == span.barlineContinuations.count else { continue }
                matched.formUnion(visits)
                matchedBoundaries.formUnion(boundaryVisits.map(\.occurrenceID))
                result.append(.init(span: span, visits: visits, barlineVisits: boundaryVisits))
            }
            for endpoint in span.endpoints {
                for visits in (bySource[endpoint.sourceNoteID] ?? [:]).values {
                    unpaired.formUnion(visits.subtracting(matched))
                }
            }
        }
        unpairedBarlineVisits = performedBarlineContinuations.filter { !matchedBoundaries.contains($0.occurrenceID) }
        occurrences = result.sorted {
            if $0.visits[0].tick != $1.visits[0].tick { return $0.visits[0].tick < $1.visits[0].tick }
            return spanOrder($0.span, $1.span)
        }
        unpairedVisits = unpaired.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            return $0.noteID.description < $1.noteID.description
        }
    }
}
