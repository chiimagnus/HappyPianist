import Foundation

/// Pair written endpoints once, independently of dynamics interpolation and engraving.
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
        struct OpenSpan {
            let start: Int
            var continuations: [Int] = []
        }

        // Offset may move written placement without moving playback. At the same
        // tick, retain occurrence and numeric document order, not kind order.
        let ordered = events.indices.sorted { lhs, rhs in
            let a = events[lhs]
            let b = events[rhs]
            if a.writtenTick != b.writtenTick { return a.writtenTick < b.writtenTick }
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
        var active: [ScoreWedgePairKey: OpenSpan] = [:]
        var spans: [Span] = []
        var issues: [Issue] = []

        for index in ordered {
            let event = events[index]
            let key = event.pairKey
            guard let number = Int(key.numberToken), (1...16).contains(number) else {
                issues.append(.init(index: index, reason: .invalidNumber))
                continue
            }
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
                    // Cross-staff wedges are legal. Never choose between several
                    // open candidates, nor pair explicitly distinct voices.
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
                    spans.append(.init(
                        startIndex: open.start,
                        continuationIndices: open.continuations,
                        stopIndex: index
                    ))
                }
            case .unsupported:
                issues.append(.init(index: index, reason: .unsupportedType))
            }
        }

        for open in active.values.sorted(by: { $0.start < $1.start }) {
            issues.append(.init(index: open.start, reason: .missingStop))
            for continuation in open.continuations {
                issues.append(.init(index: continuation, reason: .orphanContinuation))
            }
        }
        self.spans = spans
        self.issues = issues
    }
}
