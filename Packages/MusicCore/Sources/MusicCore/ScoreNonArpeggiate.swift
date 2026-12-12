import Foundation

/// A purely written bracket endpoint; never changes the performed onset.
public struct ScoreNonArpeggiate: Equatable, Sendable {
    public enum End: String, Sendable { case top, bottom }

    public let sourceID: ScoreNotationSourceID
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool

    public var end: End? { attributes["type"].flatMap(End.init(rawValue:)) }
    public var number: Int? {
        guard let token = attributes["number"] else { return 1 }
        guard let value = Int(token.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...16).contains(value) else { return nil }
        return value
    }

    public init(sourceID: ScoreNotationSourceID, attributes: [String: String],
                isPrintObjectVisible: Bool) {
        self.sourceID = sourceID
        self.attributes = attributes
        self.isPrintObjectVisible = isPrintObjectVisible
    }
}

/// Pair by source part, measure, onset and number, before performance expansion.
/// Document order distinguishes successive brackets reusing the same number.
public struct ScoreNonArpeggiatePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let top: ScoreNonArpeggiate
        public let bottom: ScoreNonArpeggiate
    }

    private struct Key: Hashable {
        let partID: String
        let measure: Int
        let tick: Int
        let number: Int
        let reference: Bool
    }

    public let spans: [Span]
    public let invalidEndpoints: [ScoreNonArpeggiate]

    public init(sourceNotes: [ScoreNotationProjection.SourceNote]) {
        var groups: [Key: [ScoreNonArpeggiate]] = [:]
        var invalid: [ScoreNonArpeggiate] = []
        var spans: [Span] = []
        for note in sourceNotes {
            for endpoint in note.appearance.nonArpeggiates {
                guard endpoint.end != nil, let number = endpoint.number,
                      !note.isRest, note.writtenPitch != nil else {
                    invalid.append(endpoint)
                    continue
                }
                let key = Key(partID: note.id.partID, measure: note.id.sourceMeasureIndex,
                              tick: note.writtenOnTick, number: number,
                              reference: note.appearance.isReferenceNotation(endpoint.sourceID.sourceOrdinal))
                groups[key, default: []].append(endpoint)
            }
        }
        func ordered(_ lhs: ScoreNonArpeggiate, _ rhs: ScoreNonArpeggiate) -> Bool {
            let a = lhs.sourceID
            let b = rhs.sourceID
            if a.sourceNoteID.sourceOrdinal != b.sourceNoteID.sourceOrdinal {
                return a.sourceNoteID.sourceOrdinal < b.sourceNoteID.sourceOrdinal
            }
            return a.sourceOrdinal < b.sourceOrdinal
        }
        for group in groups.values {
            let endpoints = group.sorted(by: ordered)
            for index in stride(from: 0, to: endpoints.count, by: 2) {
                let first = endpoints[index]
                guard index + 1 < endpoints.count else {
                    invalid.append(first)
                    continue
                }
                let second = endpoints[index + 1]
                guard first.end != second.end else {
                    invalid.append(contentsOf: [first, second])
                    continue
                }
                spans.append(Span(top: first.end == .top ? first : second,
                                  bottom: first.end == .bottom ? first : second))
            }
        }
        self.spans = spans.sorted { $0.top.sourceID.description < $1.top.sourceID.description }
        self.invalidEndpoints = invalid.sorted { $0.sourceID.description < $1.sourceID.description }
    }
}
