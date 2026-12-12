import Foundation

/// Written ties and slurs are paired before expansion into playback visits.
/// Sound-only ties do not participate in engraving.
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
        public let ordinal: Int
        public let tick: Int
        public let isGrace: Bool
        public let attributes: [String: String]
        public let isVisible: Bool
        public let editorial: ScoreEditorial?
        public let isEditorialReference: Bool

        public var role: Role? {
            attributes["type"].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap(Role.init(rawValue:))
        }

        var number: Int? {
            if let token = attributes["number"] {
                return Int(token.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return kind == .slur ? 1 : nil
        }
    }

    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let endpoints: [Endpoint]
    }

    public struct Visit: Equatable, Hashable, Sendable {
        public let noteID: ScoreNoteOccurrenceID
        public let tick: Int
    }

    public struct Occurrence: Equatable, Sendable {
        public let span: Span
        public let visits: [Visit]
    }

    private struct Key: Hashable {
        let kind: Kind
        let partID: String
        let pitch: Double?
        let reference: Bool
    }

    public let spans: [Span]
    public let occurrences: [Occurrence]
    public let invalidEndpoints: [Endpoint]
    public let unpairedVisits: [Visit]

    init(sourceNotes: [ScoreNotationProjection.SourceNote],
         performedOccurrences: [ScoreNotationProjection.PerformedOccurrence]) {
        var endpoints: [Endpoint] = []
        var groups: [Key: [Int]] = [:]
        var resolved: [[Int]] = []
        var consumed = Set<Int>()

        func pitch(_ written: ScoreWrittenPitch?) -> Double? {
            guard let written,
                  let step = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][written.step]
            else { return nil }
            let value = Double(written.octave) * 12 + Double(step) + written.alter
            return value.isFinite ? value : nil
        }

        for note in sourceNotes {
            func add(_ kind: Kind, _ sourceID: ScoreNotationSourceID?, _ ordinal: Int,
                     _ attributes: [String: String], _ visible: Bool) {
                let endpoint = Endpoint(kind: kind, sourceNoteID: note.id,
                    sourceID: sourceID, ordinal: sourceID?.sourceOrdinal ?? ordinal,
                    tick: note.writtenOnTick, isGrace: note.isGrace, attributes: attributes,
                    isVisible: note.isPrintObjectVisible && visible,
                    editorial: sourceID.flatMap { note.appearance.notationEditorial[$0.sourceOrdinal] } ?? note.appearance.editorial,
                    isEditorialReference: note.appearance.isReferenceNotation(sourceID?.sourceOrdinal))
                let index = endpoints.count
                endpoints.append(endpoint)
                guard let role = endpoint.role, sourceID?.sourceNoteID == nil || sourceID?.sourceNoteID == note.id
                else { return }
                let writtenPitch = kind == .tie ? pitch(note.writtenPitch) : nil
                guard kind != .tie || (!note.isRest && writtenPitch != nil) else { return }
                if attributes["number"] != nil {
                    guard let number = endpoint.number, (1...16).contains(number) else { return }
                }
                if role == .letRing {
                    guard kind == .tie else { return }
                    resolved.append([index])
                    consumed.insert(index)
                } else {
                    groups[.init(kind: kind, partID: note.id.partID, pitch: writtenPitch, reference: endpoint.isEditorialReference),
                        default: []].append(index)
                }
            }
            for (ordinal, tie) in note.ties.enumerated() where tie.sourceElement == .notation {
                add(.tie, tie.sourceID, ordinal, tie.attributes, tie.isPrintObjectVisible)
            }
            for (ordinal, slur) in note.slurs.enumerated() {
                add(.slur, slur.sourceID, ordinal, slur.attributes, slur.isPrintObjectVisible)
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
            if lhs.ordinal != rhs.ordinal { return lhs.ordinal < rhs.ordinal }
            return a < b
        }

        func complete(_ pair: [Int]) -> [Int]? {
            guard pair.count == 2,
                  let start = pair.first(where: { endpoints[$0].role == .start }),
                  let stop = pair.first(where: { endpoints[$0].role == .stop }) else { return nil }
            let a = endpoints[start], b = endpoints[stop]
            guard a.number == nil || b.number == nil || a.number == b.number else { return nil }
            guard a.tick < b.tick ||
                (a.tick == b.tick && documentOrder(start, stop) &&
                    (a.kind == .tie ? a.sourceNoteID == b.sourceNoteID : a.isGrace))
            else { return nil }
            return [start, stop]
        }

        for (key, indices) in groups {
            // A number can be reused on distinct document intervals. A stop
            // can precede its start in the XML of a grand staff.
            let boundaries = indices.filter { endpoints[$0].role != .continuation }
            var pairs: [[Int]] = []
            var used = Set<Int>()
            func pairBoundaries(_ candidates: [Int]) {
                let ordered = candidates.sorted(by: documentOrder)
                let blocks = stride(from: 0, to: ordered.count, by: 2).map {
                    Array(ordered[$0..<min($0 + 2, ordered.count)])
                }
                let completeBlocks = blocks.compactMap(complete)
                let matched = completeBlocks.count == blocks.count ? completeBlocks :
                    ScoreDocumentSpanMatching.forced(ordered: ordered, isContinuation: { _ in false },
                        completeSpan: complete, indices: { $0 }).spans
                pairs.append(contentsOf: matched)
                used.formUnion(matched.flatMap { $0 })
            }
            let numbered = boundaries.filter { endpoints[$0].number != nil }
            for group in Dictionary(grouping: numbered, by: { endpoints[$0].number }).values {
                pairBoundaries(group)
            }
            if key.kind == .tie {
                // Omitted tie numbers are implied, not defaulted to 1.
                // Resolve independent voices first; accept a voice change or
                // an omitted number only for a unique remaining association.
                let unnumbered = boundaries.filter { endpoints[$0].number == nil }
                for group in Dictionary(grouping: unnumbered, by: { endpoints[$0].sourceNoteID.voice }).values {
                    pairBoundaries(group)
                }
                let remaining = boundaries.filter { !used.contains($0) }
                if let pair = complete(remaining) {
                    pairs.append(pair)
                }
            }

            // Continuations can occur elsewhere in document order. Assign one
            // only if its time, number and (when ambiguous) voice identify a
            // unique written interval.
            for index in indices where endpoints[index].role == .continuation {
                let endpoint = endpoints[index]
                var candidates = pairs.indices.filter { i in
                    let a = endpoints[pairs[i][0]], b = endpoints[pairs[i][1]]
                    let number = a.number ?? b.number
                    return a.tick < endpoint.tick && endpoint.tick < b.tick &&
                        (number == nil || endpoint.number == nil || number == endpoint.number)
                }
                if candidates.count > 1 && key.kind == .tie {
                    let sameVoice = candidates.filter {
                        pairs[$0].prefix(2).allSatisfy {
                            endpoints[$0].sourceNoteID.voice == endpoint.sourceNoteID.voice
                        }
                    }
                    if !sameVoice.isEmpty { candidates = sameVoice }
                }
                guard candidates.count == 1, let owner = candidates.first else { continue }
                pairs[owner].append(index)
            }
            for pair in pairs {
                let ordered = pair.sorted {
                    let a = endpoints[$0], b = endpoints[$1]
                    return a.tick != b.tick ? a.tick < b.tick : documentOrder($0, $1)
                }
                let middle = ordered.dropFirst().dropLast()
                // Multiple intermediate declarations at the same rhythmic
                // location have no unique geometric order.
                guard Set(middle.map { endpoints[$0].tick }).count == middle.count else { continue }
                consumed.formUnion(ordered)
                resolved.append(ordered)
            }
        }

        let ordered = resolved.sorted { a, b in
            let lhs = endpoints[a[0]], rhs = endpoints[b[0]]
            return lhs.tick != rhs.tick ? lhs.tick < rhs.tick : documentOrder(a[0], b[0])
        }
        let sourceSpans = ordered.map { indices in
            Span(kind: endpoints[indices[0]].kind, endpoints: indices.map { endpoints[$0] })
        }
        spans = sourceSpans
        invalidEndpoints = endpoints.indices.filter { !consumed.contains($0) }.map { endpoints[$0] }

        let relevant = Set(sourceSpans.flatMap { $0.endpoints.map(\.sourceNoteID) })
        var bySource: [ScoreSourceNoteID: [Int: Set<Visit>]] = [:]
        for occurrence in performedOccurrences where relevant.contains(occurrence.sourceNoteID) {
            bySource[occurrence.sourceNoteID, default: [:]][occurrence.writtenOnTick, default: []]
                .insert(.init(noteID: occurrence.id, tick: occurrence.writtenOnTick))
        }
        var result: [Occurrence] = []
        var unpaired = Set<Visit>()
        for span in sourceSpans {
            let start = span.endpoints[0]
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
