import Foundation

public struct MusicXMLNoteLinePairing: Equatable, Sendable {
    public typealias Kind = MusicXMLNoteLineKind
    public struct Endpoint: Equatable, Sendable {
        public let sourceNoteID: MusicXMLNoteID
        public let notation: MusicXMLPerformanceNotation
        public let tick: Int
        public let isVisible: Bool
        public let isEditorialReference: Bool
    }
    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let endpoints: [Endpoint]
        public internal(set) var barlineContinuations: [MusicXMLBarlineLineContinuation] = []
        public var isVisible: Bool { endpoints.contains(where: \.isVisible) }
    }
    private struct Key: Hashable {
        let partID: String
        let kind: Kind
        let number: Int
        let reference: Bool
    }
    public let spans: [Span]
    public let invalidEndpoints: [Endpoint]
    public let unresolvedBarlineContinuations: [MusicXMLBarlineLineContinuation]

    public init(notes: [MusicXMLNoteEvent], sourceBarlineContinuations: [MusicXMLBarlineLineContinuation] = []) {
        self.init(notes: notes, sourceBarlineContinuations: sourceBarlineContinuations,
            sources: MusicXMLSourceNotes.canonical(notes))
    }

    init(notes: [MusicXMLNoteEvent], sourceBarlineContinuations: [MusicXMLBarlineLineContinuation],
         sources: [MusicXMLCanonicalNote]) {
        var endpoints: [Endpoint] = []
        var groups: [Key: [Int]] = [:]
        for source in sources {
            let note = notes[source.inputIndex]
            guard let noteID = note.sourceID else { continue }
            for notation in note.performanceNotations where notation.noteLineKind != nil {
                let endpoint = Endpoint(sourceNoteID: noteID, notation: notation,
                    tick: note.tick, isVisible: note.isPrintObjectVisible && notation.isPrintObjectVisible,
                    isEditorialReference: note.appearance.isReferenceNotation(notation.sourceID?.sourceOrdinal))
                let index = endpoints.count
                endpoints.append(endpoint)
                guard let kind = notation.noteLineKind,
                      !note.isRest, note.writtenPitch != nil,
                      notation.sourceID != nil,
                      let number = notation.numberLevel.effective(default: 1), (1...16).contains(number),
                      let type = notation.role,
                      type == .start || type == .stop || (kind == .wavyLine && type == .continuation)
                else { continue }
                groups[.init(partID: noteID.partID, kind: kind, number: number, reference: endpoint.isEditorialReference), default: []].append(index)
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
            let starts = indices.filter { endpoints[$0].notation.role == .start }
            let stops = indices.filter { endpoints[$0].notation.role == .stop }
            guard starts.count == 1, stops.count == 1, let start = starts.first, let stop = stops.first,
                  endpoints[start].tick < endpoints[stop].tick else { return nil }
            let continuations = indices.filter { endpoints[$0].notation.role == .continuation }.sorted {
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
                if endpoints[index].notation.role != .continuation { boundaries += 1 }
                if boundaries == 2 { blocks.append(pending); pending = []; boundaries = 0 }
            }
            let completeBlocks = blocks.compactMap(complete)
            let resolved = pending.isEmpty && completeBlocks.count == blocks.count
                ? completeBlocks
                : MusicXMLDocumentSpanMatching.forced(ordered: ordered,
                    isContinuation: { endpoints[$0].notation.role == .continuation },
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
        var unresolved: [MusicXMLBarlineLineContinuation] = []
        for boundary in sourceBarlineContinuations {
            let candidates = sourceSpans.indices.filter { index in
                let span = sourceSpans[index]
                let start = span.endpoints[0], end = span.endpoints[span.endpoints.count - 1]
                return span.kind == .wavyLine
                    && start.sourceNoteID.partID == boundary.sourceID.measure.partID
                    && start.notation.numberLevel.effective(default: 1) == boundary.number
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

    }
}
