import Foundation

public struct MusicXMLDirectionLineEndpoint: Equatable, Sendable {
    public typealias Family = MusicXMLDirectionLineContent.Family
    public typealias Role = MusicXMLDirectionLineContent.Role
    public struct SourceKey: Hashable, Sendable {
        public let direction: MusicXMLDirectionID
        public let elementOrdinal: Int
        public init(direction: MusicXMLDirectionID, elementOrdinal: Int) {
            self.direction = direction; self.elementOrdinal = elementOrdinal
        }
    }
    public let occurrenceID: MusicXMLDirectionOccurrenceID
    public let elementOrdinal: Int
    public let tick: Int
    public let measureStartTick: Int
    public let scope: MusicXMLScope
    public let voiceToken: String?
    public let content: MusicXMLDirectionLineContent
    public let placement: MusicXMLPlacement?
    public let hasPlacement: Bool
    public let editorial: MusicXMLEditorial?
    public let sourceReference: MusicXMLSourceReference?
    public var family: Family { content.family }
    public var role: Role? { content.role }
    public var number: Int? { content.number }
    public var sourceKey: SourceKey { .init(direction: occurrenceID.sourceID, elementOrdinal: elementOrdinal) }
    public init(occurrenceID: MusicXMLDirectionOccurrenceID, elementOrdinal: Int, tick: Int, measureStartTick: Int,
                scope: MusicXMLScope, voiceToken: String? = nil, content: MusicXMLDirectionLineContent,
                placement: MusicXMLPlacement? = nil, hasPlacement: Bool = false, editorial: MusicXMLEditorial? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.occurrenceID = occurrenceID; self.elementOrdinal = elementOrdinal; self.tick = tick
        self.measureStartTick = measureStartTick; self.scope = scope; self.voiceToken = voiceToken
        self.content = content; self.placement = placement; self.hasPlacement = hasPlacement || placement != nil
        self.editorial = editorial
        self.sourceReference = sourceReference
    }
}


extension MusicXMLScore {
    /// Current direction visits retain their containing measure identity even in the unexpanded view.
    public var directionLineEndpoints: [MusicXMLDirectionLineEndpoint] {
        let measuresBySource = Dictionary(grouping: measures, by: \.sourceMeasureID)
        return writtenDirections.compactMap { written in
            guard let content = written.content.line else { return nil }
            let source = written.sourceID
            let key = MusicXMLMeasureID(partID: source.partID,
                sourceMeasureIndex: source.sourceMeasureIndex,
                sourceNumberToken: source.sourceMeasureNumberToken)
            let sameOrigin = (measuresBySource[key] ?? []).filter { $0.startTick == written.measureStartTick }
            let measure = sameOrigin.first { $0.occurrenceIndex == written.performedOccurrenceIndex }
                ?? (sameOrigin.count == 1 ? sameOrigin.first : nil)
            guard let measure else { return nil }
            return .init(occurrenceID: .init(sourceID: source, occurrenceIndex: measure.occurrenceIndex),
                elementOrdinal: written.sourceElementOrdinal, tick: written.tick,
                measureStartTick: written.measureStartTick, scope: written.scope,
                voiceToken: written.voiceToken, content: content,
                placement: written.content.placement, hasPlacement: written.content.hasPlacement, editorial: written.editorial,
                sourceReference: written.sourceReference)
        }
    }
}

/// Associate source endpoints by MusicXML document identity first, then
/// follow actual measure visits. Never associate unrelated starts/stops on
/// a repeated pass simply because they reuse the same number.
public struct MusicXMLDirectionLinePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let endpoints: [MusicXMLDirectionLineEndpoint]
    }

    public let sourceSpans: [Span]
    public let performedSpans: [Span]
    public let unresolvedSourceEndpoints: [MusicXMLDirectionLineEndpoint]

    private struct NumberKey: Hashable {
        let part: String
        let family: MusicXMLDirectionLineEndpoint.Family
        let number: Int
        let reference: Bool
    }

    private struct ScopeKey: Hashable {
        let staff: Int?
        let voice: String?
    }

    private struct VisitKey: Hashable {
        let part: String
        let index: Int
        let measure: Int
    }

    public init(source: [MusicXMLDirectionLineEndpoint], performed: [MusicXMLDirectionLineEndpoint],
                measures: [MusicXMLMeasure]) {
        typealias Endpoint = MusicXMLDirectionLineEndpoint
        func documentOrder(_ a: Int, _ b: Int) -> Bool {
            let x = source[a].sourceKey, y = source[b].sourceKey
            if x.direction.sourceMeasureIndex != y.direction.sourceMeasureIndex {
                return x.direction.sourceMeasureIndex < y.direction.sourceMeasureIndex
            }
            if x.direction.sourceOrdinal != y.direction.sourceOrdinal {
                return x.direction.sourceOrdinal < y.direction.sourceOrdinal
            }
            if x.elementOrdinal != y.elementOrdinal { return x.elementOrdinal < y.elementOrdinal }
            return a < b
        }
        func musicalOrder(_ a: Int, _ b: Int) -> Bool {
            source[a].tick == source[b].tick ? documentOrder(a, b) : source[a].tick < source[b].tick
        }
        func voice(_ e: Endpoint) -> String? {
            e.scope.voice.map(String.init) ?? e.voiceToken
        }
        let uniqueKeys = Dictionary(grouping: source.indices) { source[$0].sourceKey }
        let valid = source.indices.filter {
            let e = source[$0]
            return e.role != nil && e.number.map { (1...16).contains($0) } == true
                && uniqueKeys[e.sourceKey]?.count == 1
        }
        let groups = Dictionary(grouping: valid) {
            NumberKey(part: source[$0].scope.partID, family: source[$0].family,
                      number: source[$0].number ?? 1, reference: source[$0].editorial?.isReference == true)
        }
        var pairs: [[Int]] = []
        for group in groups.values {
            let boundaries = group.filter { source[$0].role != .continuation }.sorted(by: documentOrder)
            func complete(_ indices: [Int]) -> [Int]? {
                guard indices.count == 2,
                      let a = indices.first(where: { source[$0].role == .start }),
                      let b = indices.first(where: { source[$0].role == .stop }),
                      source[a].tick <= source[b].tick,
                      Set([voice(source[a]), voice(source[b])].compactMap { $0 }).count <= 1
                else { return nil }
                return [a, b]
            }
            func match(_ indices: [Int]) -> [[Int]] {
                MusicXMLDocumentSpanMatching.forced(ordered: indices.sorted(by: documentOrder),
                    isContinuation: { _ in false }, completeSpan: complete, indices: { $0 }).spans
            }
            let doc = match(boundaries)
            let scoped = Dictionary(grouping: boundaries) {
                ScopeKey(staff: source[$0].scope.staff, voice: voice(source[$0]))
            }.values.flatMap(match)
            let used = Set(scoped.flatMap { $0 })
            // A complete document association wins; recover independent
            // concurrent scopes only when it establishes more spans.
            var local = scoped.count > doc.count
                ? scoped + match(boundaries.filter { !used.contains($0) }) : doc
            for i in group.filter({ source[$0].role == .continuation }).sorted(by: musicalOrder) {
                let e = source[i]
                var candidates = local.indices.filter { j in
                    let a = source[local[j][0]], b = source[local[j][1]]
                    return a.tick <= e.tick && e.tick <= b.tick
                        && Set([voice(a), voice(b), voice(e)].compactMap { $0 }).count <= 1
                }
                if candidates.count > 1, let staff = e.scope.staff {
                    let scoped = candidates.filter { j in
                        local[j].prefix(2).contains { source[$0].scope.staff == staff }
                    }
                    if scoped.count == 1 { candidates = scoped }
                }
                guard candidates.count == 1, let j = candidates.first else { continue }
                local[j].append(i)
            }
            pairs.append(contentsOf: local)
        }

        pairs.sort {
            let a = source[$0[0]], b = source[$1[0]]
            if a.tick != b.tick { return a.tick < b.tick }
            if a.scope.partID != b.scope.partID { return a.scope.partID < b.scope.partID }
            return documentOrder($0[0], $1[0])
        }
        let consumed = Set(pairs.flatMap { $0 })
        unresolvedSourceEndpoints = source.indices.filter { !consumed.contains($0) }.map { source[$0] }
        sourceSpans = pairs.map {
            Span(endpoints: [source[$0[0]]] + $0.dropFirst(2).sorted(by: musicalOrder).map { source[$0] }
                + [source[$0[1]]])
        }

        func visit(_ e: Endpoint) -> VisitKey {
            let d = e.occurrenceID.sourceID
            return .init(part: d.partID, index: e.occurrenceID.occurrenceIndex, measure: d.sourceMeasureIndex)
        }
        let performedBySource = Dictionary(grouping: performed, by: \.sourceKey)
        let performedByVisit = Dictionary(grouping: performed, by: visit)
        let measureVisits = Dictionary(grouping: measures, by: \.partID).mapValues {
            $0.sorted {
                if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
                return $0.occurrenceIndex < $1.occurrenceIndex
            }
        }
        var realized: [Span] = []
        for span in sourceSpans {
            guard let first = span.endpoints.first, let last = span.endpoints.last else { continue }
            let a = first.sourceKey, b = last.sourceKey
            let middle = Set(span.endpoints.dropFirst().dropLast().map(\.sourceKey))
            let visits = measureVisits[first.scope.partID] ?? []
            let startsByVisit = Dictionary(grouping: performedBySource[a] ?? [], by: visit)
            for starts in startsByVisit.values {
                guard starts.count == 1, let start = starts.first else { continue }
                let startKey = visit(start)
                guard let startVisit = visits.firstIndex(where: {
                    $0.occurrenceIndex == startKey.index && $0.sourceMeasureIndex == startKey.measure
                }) else { continue }
                var continuations: [Endpoint] = []
                var previousMeasure = startKey.measure
                for i in startVisit..<visits.count {
                    let m = visits[i]
                    let key = VisitKey(part: m.partID, index: m.occurrenceIndex, measure: m.sourceMeasureIndex)
                    let lower = a.direction.sourceMeasureIndex, upper = b.direction.sourceMeasureIndex
                    guard lower <= upper, (lower...upper).contains(m.sourceMeasureIndex) else { break }
                    // Repeats entirely inside a span retain it; a return over
                    // either boundary abandons this occurrence instead.
                    if i > startVisit && m.sourceMeasureIndex <= previousMeasure
                        && !(lower < m.sourceMeasureIndex && previousMeasure < upper) { break }
                    let local = performedByVisit[key] ?? []
                    continuations += local.filter { middle.contains($0.sourceKey) && $0.tick >= start.tick }
                    let stops = local.filter { $0.sourceKey == b && $0.tick >= start.tick }
                    if stops.count == 1, let stop = stops.first {
                        let visibleMiddle = continuations.filter { $0.tick <= stop.tick }.sorted {
                            if $0.tick != $1.tick { return $0.tick < $1.tick }
                            if $0.occurrenceID.occurrenceIndex != $1.occurrenceID.occurrenceIndex {
                                return $0.occurrenceID.occurrenceIndex < $1.occurrenceID.occurrenceIndex
                            }
                            return $0.elementOrdinal < $1.elementOrdinal
                        }
                        realized.append(.init(endpoints: [start] + visibleMiddle + [stop]))
                        break
                    }
                    if !stops.isEmpty { break }
                    previousMeasure = m.sourceMeasureIndex
                }
            }
        }
        performedSpans = realized.sorted {
            guard let a = $0.endpoints.first, let b = $1.endpoints.first else {
                return $0.endpoints.count < $1.endpoints.count
            }
            if a.tick != b.tick { return a.tick < b.tick }
            let x = a.occurrenceID.sourceID, y = b.occurrenceID.sourceID
            if x.partID != y.partID { return x.partID < y.partID }
            if x.sourceMeasureIndex != y.sourceMeasureIndex {
                return x.sourceMeasureIndex < y.sourceMeasureIndex
            }
            if x.sourceOrdinal != y.sourceOrdinal { return x.sourceOrdinal < y.sourceOrdinal }
            if a.elementOrdinal != b.elementOrdinal { return a.elementOrdinal < b.elementOrdinal }
            return a.occurrenceID.occurrenceIndex < b.occurrenceID.occurrenceIndex
        }
    }
}
