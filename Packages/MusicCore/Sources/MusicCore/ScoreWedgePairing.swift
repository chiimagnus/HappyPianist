import Foundation

/// Associates written endpoints independently of dynamics interpolation and engraving.
public struct ScoreWedgePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let startIndex: Int
        public let continuationIndices: [Int]
        public let stopIndex: Int
    }

    public struct Issue: Equatable, Sendable {
        public enum Reason: String, Sendable {
            case invalidNumber = "wedge-invalid-number"
            case unsupportedType = "wedge-unsupported-type"
            case replacedStart = "wedge-start-replaced-before-stop"
            case missingStop = "wedge-start-without-stop"
            case missingStart = "wedge-stop-without-start"
            case orphanContinuation = "wedge-continue-without-start"
            case ambiguousEndpoint = "wedge-ambiguous-endpoint"
        }

        public let index: Int
        public let reason: Reason
    }

    public let spans: [Span]
    public let issues: [Issue]

    public init(events: [ScoreWedgeEvent]) {
        func documentOrder(_ lhs: Int, _ rhs: Int) -> Bool {
            let a = events[lhs]
            let b = events[rhs]
            if a.performedOccurrenceIndex != b.performedOccurrenceIndex {
                return a.performedOccurrenceIndex < b.performedOccurrenceIndex
            }
            if (a.sourceID == nil) != (b.sourceID == nil) { return a.sourceID != nil }
            if let x = a.sourceID, let y = b.sourceID {
                if x.partID != y.partID { return x.partID < y.partID }
                if x.sourceMeasureIndex != y.sourceMeasureIndex { return x.sourceMeasureIndex < y.sourceMeasureIndex }
                if x.sourceOrdinal != y.sourceOrdinal { return x.sourceOrdinal < y.sourceOrdinal }
                if a.sourceElementOrdinal != b.sourceElementOrdinal {
                    return a.sourceElementOrdinal < b.sourceElementOrdinal
                }
            }
            return lhs < rhs
        }

        func musicalOrder(_ lhs: Int, _ rhs: Int) -> Bool {
            if events[lhs].writtenTick != events[rhs].writtenTick {
                return events[lhs].writtenTick < events[rhs].writtenTick
            }
            return documentOrder(lhs, rhs)
        }

        func isStart(_ index: Int) -> Bool {
            switch events[index].kind {
            case .crescendoStart, .diminuendoStart: true
            default: false
            }
        }

        func completeSpan(_ indices: [Int]) -> Span? {
            let starts = indices.filter(isStart)
            let stops = indices.filter { events[$0].kind == .stop }
            guard starts.count == 1, stops.count == 1,
                  let start = starts.first, let stop = stops.first,
                  events[start].writtenTick <= events[stop].writtenTick
            else { return nil }
            let keys = indices.map { events[$0].pairKey }
            guard let key = keys.first,
                  keys.allSatisfy({ $0.partID == key.partID && $0.numberToken == key.numberToken }),
                  Set(keys.compactMap(\.voice)).count <= 1
            else { return nil }
            let continuations = indices.filter { events[$0].kind == .continue }.sorted(by: musicalOrder)
            guard continuations.allSatisfy({
                events[$0].writtenTick >= events[start].writtenTick
                    && events[$0].writtenTick <= events[stop].writtenTick
            }) else { return nil }
            return Span(startIndex: start, continuationIndices: continuations, stopIndex: stop)
        }

        // MusicXML number-level reuse is defined by document order, not musical
        // time. An endpoint may even precede its own start in the document.
        // Use this evidence only with distinct, known source identities and
        // complete, unambiguous document-order associations.
        func documentSpans(_ indices: [Int]) -> [Span]? {
            let identities = indices.compactMap { events[$0].endpointID }
            guard identities.count == indices.count, Set(identities).count == indices.count
            else { return nil }
            var pending: [Int] = []
            var boundaryCount = 0
            var result: [Span] = []
            for index in indices.sorted(by: documentOrder) {
                pending.append(index)
                if events[index].kind != .continue { boundaryCount += 1 }
                if boundaryCount == 2 {
                    guard let span = completeSpan(pending) else { return nil }
                    result.append(span)
                    pending.removeAll(keepingCapacity: true)
                    boundaryCount = 0
                }
            }
            return pending.isEmpty ? result : nil
        }

        var spans: [Span] = []
        var issues: [Issue] = []
        let valid = events.indices.filter { index in
            let event = events[index]
            guard let number = Int(event.normalizedNumberToken), (1...16).contains(number) else {
                issues.append(.init(index: index, reason: .invalidNumber))
                return false
            }
            if case .unsupported = event.kind {
                issues.append(.init(index: index, reason: .unsupportedType))
                return false
            }
            return true
        }

        // After expansion, only the source association carried by the actual
        // traversal can pair endpoints. Never match an abandoned start to a
        // different original span just because number and scope coincide.
        let occurrenceGroups = Dictionary(grouping: valid) { events[$0].performedSpanGroup }
        let associated = occurrenceGroups.filter { $0.key != nil }.values
        for group in associated.sorted(by: { $0[0] < $1[0] }) {
            if let span = completeSpan(group) {
                spans.append(span)
            } else {
                let starts = group.filter(isStart)
                let stops = group.filter { events[$0].kind == .stop }
                for index in group {
                    let reason: Issue.Reason
                    if isStart(index) && stops.isEmpty { reason = .missingStop }
                    else if events[index].kind == .stop && starts.isEmpty { reason = .missingStart }
                    else if events[index].kind == .continue && (starts.isEmpty || stops.isEmpty) {
                        reason = .orphanContinuation
                    } else { reason = .ambiguousEndpoint }
                    issues.append(.init(index: index, reason: reason))
                }
            }
        }

        let unresolved = occurrenceGroups[nil] ?? []
        var consumed: Set<Int> = []

        // Number-level is part-wide. A complete document association takes
        // precedence over a coincidental same-staff match. If exporters reuse
        // a number concurrently, only then resolve distinct scopes separately.
        struct PartNumber: Hashable {
            let partID: String
            let number: String
        }
        let partNumbers = Dictionary(grouping: unresolved) {
            PartNumber(partID: events[$0].scope.partID, number: events[$0].normalizedNumberToken)
        }
        for group in partNumbers.values {
            guard let paired = documentSpans(group) else { continue }
            spans.append(contentsOf: paired)
            consumed.formUnion(group)
        }
        let exactScopes = Dictionary(grouping: unresolved.filter { !consumed.contains($0) }) {
            events[$0].pairKey
        }
        for group in exactScopes.values {
            guard let paired = documentSpans(group) else { continue }
            spans.append(contentsOf: paired)
            consumed.formUnion(group)
        }

        // Programmatically created facts may not have document identities.
        // Also diagnose incomplete or ambiguous source groups in musical order.
        struct OpenSpan {
            let start: Int
            var continuations: [Int] = []
        }
        var active: [ScoreWedgePairKey: OpenSpan] = [:]
        for index in unresolved.filter({ !consumed.contains($0) }).sorted(by: musicalOrder) {
            let event = events[index]
            let key = event.pairKey
            switch event.kind {
            case .crescendoStart, .diminuendoStart:
                if let replaced = active.updateValue(.init(start: index), forKey: key) {
                    issues.append(.init(index: replaced.start, reason: .replacedStart))
                    for continuation in replaced.continuations {
                        issues.append(.init(index: continuation, reason: .orphanContinuation))
                    }
                }
            case .stop, .continue:
                let matching: ScoreWedgePairKey
                if active[key] != nil {
                    matching = key
                } else {
                    let candidates = active.keys.filter {
                        $0.partID == key.partID && $0.numberToken == key.numberToken
                            && ($0.voice == key.voice || $0.voice == nil || key.voice == nil)
                    }
                    guard candidates.count == 1, let candidate = candidates.first else {
                        let reason: Issue.Reason = candidates.isEmpty
                            ? (event.kind == .stop ? .missingStart : .orphanContinuation)
                            : .ambiguousEndpoint
                        issues.append(.init(index: index, reason: reason))
                        continue
                    }
                    matching = candidate
                }
                guard var open = active[matching] else { continue }
                if event.kind == .continue {
                    open.continuations.append(index)
                    active[matching] = open
                } else {
                    active.removeValue(forKey: matching)
                    let endpoints = [open.start] + open.continuations + [index]
                    if let span = completeSpan(endpoints) {
                        spans.append(span)
                    } else {
                        issues.append(contentsOf: endpoints.map { .init(index: $0, reason: .ambiguousEndpoint) })
                    }
                }
            case .unsupported:
                break
            }
        }

        for open in active.values.sorted(by: { $0.start < $1.start }) {
            issues.append(.init(index: open.start, reason: .missingStop))
            for continuation in open.continuations {
                issues.append(.init(index: continuation, reason: .orphanContinuation))
            }
        }
        self.spans = spans.sorted { musicalOrder($0.stopIndex, $1.stopIndex) }
        self.issues = issues.sorted { musicalOrder($0.index, $1.index) }
    }
}
