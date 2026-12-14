import Foundation

/// Bind already-associated written ties and slurs to note occurrences.
/// Source-format endpoint association is supplied by the caller.
public struct ScoreCurvePairing: Equatable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case tie = "tied"
        case slur
    }

    public enum Role: String, Sendable {
        case start, stop, continuation = "continue", letRing = "let-ring"
    }

    public struct Endpoint: Equatable, Sendable {
        public let kind: Kind
        public let sourceNoteID: ScoreSourceNoteID
        public let sourceID: ScoreNotationSourceID?
        /// Opaque declaration label retained for notation diagnostics only.
        public let numberToken: String?
        public let ordinal: Int
        public let tick: Int
        public let isGrace: Bool
        public let role: Role?
        public let appearance: ScoreCurveAppearance
        public let isVisible: Bool
        public let editorial: ScoreEditorial?
        public let isEditorialReference: Bool

        public init(kind: Kind, sourceNoteID: ScoreSourceNoteID, sourceID: ScoreNotationSourceID?,
                    ordinal: Int, numberToken: String? = nil, tick: Int, isGrace: Bool = false, role: Role?,
                    appearance: ScoreCurveAppearance = .init(), isVisible: Bool = true,
                    editorial: ScoreEditorial? = nil, isEditorialReference: Bool = false) {
            self.kind = kind
            self.sourceNoteID = sourceNoteID
            self.sourceID = sourceID
            self.numberToken = numberToken
            self.ordinal = ordinal
            self.tick = tick
            self.isGrace = isGrace
            self.role = role
            self.appearance = appearance
            self.isVisible = isVisible
            self.editorial = editorial
            self.isEditorialReference = isEditorialReference
        }
    }

    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let endpoints: [Endpoint]

        public init(kind: Kind, endpoints: [Endpoint]) {
            self.kind = kind
            self.endpoints = endpoints
        }
    }

    public struct Visit: Equatable, Hashable, Sendable {
        public let noteID: ScoreNoteOccurrenceID
        public let tick: Int
    }

    public struct Occurrence: Equatable, Sendable {
        public let span: Span
        public let visits: [Visit]
    }

    public let spans: [Span]
    public let occurrences: [Occurrence]
    public let invalidEndpoints: [Endpoint]
    public let unpairedVisits: [Visit]

    public init(sourceSpans: [Span], invalidEndpoints: [Endpoint] = [],
                performedOccurrences: [ScoreNotationProjection.PerformedOccurrence]) {
        self.spans = sourceSpans
        self.invalidEndpoints = invalidEndpoints
        guard !sourceSpans.isEmpty else {
            occurrences = []
            unpairedVisits = []
            return
        }

        let relevant = Set(sourceSpans.flatMap { $0.endpoints.map(\.sourceNoteID) })
        var bySource: [ScoreSourceNoteID: [Int: Set<Visit>]] = [:]
        for occurrence in performedOccurrences where relevant.contains(occurrence.sourceNoteID) {
            bySource[occurrence.sourceNoteID, default: [:]][occurrence.writtenOnTick, default: []]
                .insert(.init(noteID: occurrence.id, tick: occurrence.writtenOnTick))
        }
        var result: [Occurrence] = []
        var unpaired = Set<Visit>()
        for span in sourceSpans {
            guard let start = span.endpoints.first else { continue }
            var matched = Set<Visit>()
            for tick in bySource[start.sourceNoteID]?.keys.sorted() ?? [] {
                var visits: [Visit] = []
                for endpoint in span.endpoints {
                    let candidates = bySource[endpoint.sourceNoteID]?[tick + endpoint.tick - start.tick] ?? []
                    guard candidates.count == 1, let visit = candidates.first, !matched.contains(visit) else { break }
                    visits.append(visit)
                }
                guard visits.count == span.endpoints.count else { continue }
                matched.formUnion(visits)
                result.append(.init(span: span, visits: visits))
            }
            for endpoint in span.endpoints {
                for visits in (bySource[endpoint.sourceNoteID] ?? [:]).values {
                    unpaired.formUnion(visits.subtracting(matched))
                }
            }
        }
        occurrences = result.sorted {
            if $0.visits[0].tick != $1.visits[0].tick { return $0.visits[0].tick < $1.visits[0].tick }
            let a = $0.span.endpoints[0], b = $1.span.endpoints[0]
            if a.sourceNoteID.description != b.sourceNoteID.description {
                return a.sourceNoteID.description < b.sourceNoteID.description
            }
            if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
            return a.ordinal < b.ordinal
        }
        unpairedVisits = unpaired.sorted {
            $0.tick != $1.tick ? $0.tick < $1.tick : $0.noteID.description < $1.noteID.description
        }
    }
}
