import Foundation

public struct MusicXMLEndingEndpoint: Equatable, Sendable {
    public struct SourceKey: Hashable, Sendable {
        public let measure: MusicXMLMeasureID
        public let barlineOrdinal: Int
        public let elementOrdinal: Int
    }
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID
    public let barlineOrdinal: Int
    public let elementOrdinal: Int
    public let tick: Int
    public let content: MusicXMLEndingContent
    public let editorial: MusicXMLEditorial?
    public init(measureOccurrenceID: MusicXMLMeasureOccurrenceID, barlineOrdinal: Int,
                elementOrdinal: Int, tick: Int, content: MusicXMLEndingContent, editorial: MusicXMLEditorial? = nil) {
        self.measureOccurrenceID = measureOccurrenceID; self.barlineOrdinal = barlineOrdinal
        self.elementOrdinal = elementOrdinal; self.tick = tick; self.content = content; self.editorial = editorial
    }
    public var sourceKey: SourceKey {
        .init(measure: measureOccurrenceID.sourceMeasureID, barlineOrdinal: barlineOrdinal, elementOrdinal: elementOrdinal)
    }
    public var role: MusicXMLEndingContent.Role? { content.role }
    public var numbers: [String]? { content.numbers }
}

public struct MusicXMLEndingPairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let start: MusicXMLEndingEndpoint
        public let end: MusicXMLEndingEndpoint
    }

    public let sourceSpans: [Span]
    public let performedSpans: [Span]
    public let unresolvedSourceEndpoints: [MusicXMLEndingEndpoint]

    private struct NumberKey: Hashable {
        let part: String
        let numbers: [String]
        let reference: Bool
    }

    public init(source: [MusicXMLEndingEndpoint] = [],
                performed: [MusicXMLEndingEndpoint] = [],
                measures: [MusicXMLMeasure] = []) {
        func documentOrder(_ a: MusicXMLEndingEndpoint, _ b: MusicXMLEndingEndpoint) -> Bool {
            let x = a.sourceKey, y = b.sourceKey
            if x.measure.partID != y.measure.partID { return x.measure.partID < y.measure.partID }
            if x.measure.sourceMeasureIndex != y.measure.sourceMeasureIndex {
                return x.measure.sourceMeasureIndex < y.measure.sourceMeasureIndex
            }
            if x.barlineOrdinal != y.barlineOrdinal { return x.barlineOrdinal < y.barlineOrdinal }
            if x.elementOrdinal != y.elementOrdinal { return x.elementOrdinal < y.elementOrdinal }
            return a.measureOccurrenceID.occurrenceIndex < b.measureOccurrenceID.occurrenceIndex
        }

        let keys = Dictionary(grouping: source.indices) { source[$0].sourceKey }
        let valid = source.indices.filter {
            source[$0].role != nil && source[$0].numbers != nil && keys[source[$0].sourceKey]?.count == 1
        }
        let groups = Dictionary(grouping: valid) {
            NumberKey(part: source[$0].sourceKey.measure.partID, numbers: source[$0].numbers ?? [],
                      reference: source[$0].editorial?.isReference == true)
        }
        var pairs: [[Int]] = []
        for group in groups.values {
            let ordered = group.sorted { documentOrder(source[$0], source[$1]) }
            let matched = MusicXMLDocumentSpanMatching.forced(
                ordered: ordered, isContinuation: { _ in false },
                completeSpan: { indices -> [Int]? in
                    guard indices.count == 2,
                          source[indices[0]].role == .start,
                          source[indices[1]].role == .stop || source[indices[1]].role == .discontinue,
                          source[indices[0]].tick <= source[indices[1]].tick else { return nil }
                    return indices
                }, indices: { $0 })
            pairs += matched.spans
        }
        pairs.sort { documentOrder(source[$0[0]], source[$1[0]]) }
        sourceSpans = pairs.map { .init(start: source[$0[0]], end: source[$0[1]]) }
        let consumed = Set(pairs.flatMap { $0 })
        unresolvedSourceEndpoints = source.indices.filter { !consumed.contains($0) }.map { source[$0] }

        let bySource = Dictionary(grouping: performed, by: \.sourceKey)
        let byVisit = Dictionary(grouping: performed, by: \.measureOccurrenceID)
        let visitsByPart = Dictionary(grouping: measures, by: \.partID).mapValues {
            $0.sorted {
                if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
                return $0.occurrenceIndex < $1.occurrenceIndex
            }
        }
        var realized: [Span] = []
        for span in sourceSpans {
            let lower = span.start.sourceKey.measure.sourceMeasureIndex
            let upper = span.end.sourceKey.measure.sourceMeasureIndex
            guard lower <= upper else { continue }
            let visits = visitsByPart[span.start.sourceKey.measure.partID] ?? []
            let startsByVisit = Dictionary(grouping: bySource[span.start.sourceKey] ?? [], by: \.measureOccurrenceID)
            for starts in startsByVisit.values {
                guard starts.count == 1, let start = starts.first,
                      let first = visits.firstIndex(where: { $0.occurrenceID == start.measureOccurrenceID })
                else { continue }
                var previous = lower
                for i in first..<visits.count {
                    let visit = visits[i]
                    let measure = visit.sourceMeasureIndex
                    guard (lower...upper).contains(measure) else { break }
                    if i > first && measure <= previous && !(lower < measure && previous < upper) { break }
                    let stops = (byVisit[visit.occurrenceID] ?? []).filter {
                        $0.sourceKey == span.end.sourceKey && $0.tick >= start.tick
                    }
                    if stops.count == 1, let end = stops.first {
                        realized.append(.init(start: start, end: end))
                        break
                    }
                    if !stops.isEmpty { break }
                    previous = measure
                }
            }
        }
        performedSpans = realized.sorted {
            $0.start.tick == $1.start.tick ? documentOrder($0.start, $1.start) : $0.start.tick < $1.start.tick
        }
    }
}
