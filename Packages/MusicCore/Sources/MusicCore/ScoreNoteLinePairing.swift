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
    }

    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let endpoints: [Endpoint]
        public internal(set) var barlineContinuations: [ScoreBarlineLineContinuation] = []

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

    private struct Key: Hashable {
        let partID: String
        let kind: Kind
        let number: Int
        let reference: Bool
    }

    public let spans: [Span]
    public let occurrences: [Occurrence]
    public let invalidEndpoints: [Endpoint]
    public let unpairedVisits: [Visit]
    public let unresolvedBarlineContinuations: [ScoreBarlineLineContinuation]
    public let unpairedBarlineVisits: [ScoreBarlineLineContinuation]

    init(sourceNotes: [ScoreNotationProjection.SourceNote],
         performedOccurrences: [ScoreNotationProjection.PerformedOccurrence],
         sourceBarlineContinuations: [ScoreBarlineLineContinuation],
         performedBarlineContinuations: [ScoreBarlineLineContinuation]) {
        var endpoints: [Endpoint] = []
        var groups: [Key: [Int]] = [:]
        for note in sourceNotes {
            for notation in note.performanceNotations where notation.noteLineKind != nil {
                let endpoint = Endpoint(sourceNoteID: note.id, notation: notation,
                    tick: note.writtenOnTick, isVisible: note.isPrintObjectVisible && notation.isPrintObjectVisible,
                    isEditorialReference: note.appearance.isReferenceNotation(notation.sourceID?.sourceOrdinal))
                let index = endpoints.count
                endpoints.append(endpoint)
                guard let kind = notation.noteLineKind,
                      !note.isRest, note.writtenPitch != nil,
                      notation.sourceID != nil,
                      let number = Int(notation.numberToken ?? "1"), (1...16).contains(number),
                      let type = notation.typeToken,
                      type == "start" || type == "stop" || (kind == .wavyLine && type == "continue")
                else { continue }
                groups[.init(partID: note.id.partID, kind: kind, number: number, reference: endpoint.isEditorialReference), default: []].append(index)
            }
        }
        func documentOrder(_ a: Int, _ b: Int) -> Bool {
            let lhs = endpoints[a], rhs = endpoints[b]
            if lhs.sourceNoteID.sourceMeasureIndex != rhs.sourceNoteID.sourceMeasureIndex {
                return lhs.sourceNoteID.sourceMeasureIndex < rhs.sourceNoteID.sourceMeasureIndex
            }
            if lhs.sourceNoteID.sourceOrdinal != rhs.sourceNoteID.sourceOrdinal {
                return lhs.sourceNoteID.sourceOrdinal < rhs.sourceNoteID.sourceOrdinal
            }
            return (lhs.notation.sourceID?.sourceOrdinal ?? 0) < (rhs.notation.sourceID?.sourceOrdinal ?? 0)
        }
        func complete(_ indices: [Int]) -> [Int]? {
            let starts = indices.filter { endpoints[$0].notation.typeToken == "start" }
            let stops = indices.filter { endpoints[$0].notation.typeToken == "stop" }
            guard starts.count == 1, stops.count == 1, let start = starts.first, let stop = stops.first,
                  endpoints[start].tick < endpoints[stop].tick else { return nil }
            let continuations = indices.filter { endpoints[$0].notation.typeToken == "continue" }.sorted {
                if endpoints[$0].tick != endpoints[$1].tick { return endpoints[$0].tick < endpoints[$1].tick }
                return documentOrder($0, $1)
            }
            let ordered = [start] + continuations + [stop]
            guard zip(ordered, ordered.dropFirst()).allSatisfy({ endpoints[$0].tick < endpoints[$1].tick })
            else { return nil }
            return ordered
        }

        var consumed = Set<Int>()
        var sourceSpans: [Span] = []
        for (key, indices) in groups {
            let identities = indices.compactMap { endpoints[$0].notation.sourceID }
            guard Set(identities).count == indices.count else { continue }
            let ordered = indices.sorted(by: documentOrder)
            // Number-level reuse is based on document order. Only forced
            // adjacent-boundary associations are valid in damaged documents.
            // A complete alternating document sequence takes precedence over
            // alternative associations that could cross its own boundaries.
            var blocks: [[Int]] = []
            var pending: [Int] = []
            var boundaries = 0
            for index in ordered {
                pending.append(index)
                if endpoints[index].notation.typeToken != "continue" { boundaries += 1 }
                if boundaries == 2 { blocks.append(pending); pending = []; boundaries = 0 }
            }
            let completeBlocks = blocks.compactMap(complete)
            let resolved = pending.isEmpty && completeBlocks.count == blocks.count
                ? completeBlocks
                : ScoreDocumentSpanMatching.forced(ordered: ordered,
                    isContinuation: { endpoints[$0].notation.typeToken == "continue" },
                    completeSpan: complete, indices: { $0 }).spans
            for block in resolved {
                consumed.formUnion(block)
                sourceSpans.append(.init(kind: key.kind, endpoints: block.map { endpoints[$0] }))
            }
        }

        func spanOrder(_ a: Span, _ b: Span) -> Bool {
            let lhs = a.endpoints[0], rhs = b.endpoints[0]
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            return (lhs.notation.sourceID?.description ?? "") < (rhs.notation.sourceID?.description ?? "")
        }
        // MusicXML barlines can continue an existing wavy line, but cannot
        // establish its start/stop pairing. Resolve against original spans
        // before matching actual traversal occurrences.
        let byBoundaryID = Dictionary(grouping: sourceBarlineContinuations, by: \.sourceID)
        var unresolved: [ScoreBarlineLineContinuation] = []
        for boundary in sourceBarlineContinuations {
            let candidates = sourceSpans.indices.filter { index in
                let span = sourceSpans[index]
                let start = span.endpoints[0], end = span.endpoints[span.endpoints.count - 1]
                return span.kind == .wavyLine
                    && start.sourceNoteID.partID == boundary.sourceID.measure.partID
                    && Int(start.notation.numberToken ?? "1") == boundary.number
                    && start.isEditorialReference == (boundary.editorial?.isReference == true)
                    && start.tick < boundary.tick && boundary.tick <= end.tick
            }
            guard boundary.isValid, byBoundaryID[boundary.sourceID]?.count == 1,
                  candidates.count == 1, let index = candidates.first else {
                unresolved.append(boundary)
                continue
            }
            sourceSpans[index].barlineContinuations.append(boundary)
        }
        for index in sourceSpans.indices {
            let boundaries = sourceSpans[index].barlineContinuations
            let byTick = Dictionary(grouping: boundaries, by: \.tick)
            unresolved += boundaries.filter { byTick[$0.tick]?.count != 1 }
            sourceSpans[index].barlineContinuations = boundaries
                .filter { byTick[$0.tick]?.count == 1 }.sorted { $0.tick < $1.tick }
        }
        unresolvedBarlineContinuations = unresolved
        let orderedSpans = sourceSpans.sorted(by: spanOrder)
        spans = orderedSpans
        invalidEndpoints = endpoints.indices.filter { !consumed.contains($0) }.map { endpoints[$0] }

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
            let start = span.endpoints[0]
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
                            && $0.attributes == boundary.attributes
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

extension ScorePerformanceNotation {
    public var noteLineKind: ScoreNoteLinePairing.Kind? {
        ScoreNoteLinePairing.Kind(rawValue: rawElementToken)
    }
}
