import Foundation

/// Unique written-source association. Binding these spans to actual note
/// occurrences belongs to a consumer's neutral occurrence model.
public struct MusicXMLCurvePairing: Equatable, Sendable {
    public enum Kind: String, Hashable, Sendable { case tie = "tied", slur }
    public enum SlurAssociation: Sendable {
        case written
        case playback
    }
    private enum MatchingNumber: Hashable {
        case written(Int)
        case playback(String)
    }
    public struct Endpoint: Equatable, Sendable {
        public let kind: Kind
        public let sourceNoteID: MusicXMLNoteID
        public let sourceID: MusicXMLNotationID?
        public let ordinal: Int
        public let tick: Int
        public let isGrace: Bool
        public let role: MusicXMLCurveRole?
        public let numberLevel: MusicXMLNumberLevel
        public let numberToken: String?
        public let appearance: MusicXMLCurveStyle
        public let isVisible: Bool
        public let editorial: MusicXMLEditorial?
        public let isEditorialReference: Bool
        public var playbackSlurMatchingNumber: String? {
            kind == .slur ? MusicXMLSlur.matchingNumber(from: numberToken) : nil
        }
        var number: Int? { numberLevel.effective(default: kind == .slur ? 1 : nil) }
    }
    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let endpoints: [Endpoint]
    }
    private struct Key: Hashable {
        let kind: Kind
        let partID: String
        let pitch: Double?
        let reference: Bool
        let playbackVoice: String?
    }
    public let spans: [Span]
    public let invalidEndpoints: [Endpoint]

    public init(notes: [MusicXMLNoteEvent]) {
        self.init(notes: notes, sources: MusicXMLSourceNotes.canonical(notes))
    }

    /// A missing voice uses the existing piano playback default. Explicit
    /// voice tokens stay distinct across staff changes within the part.
    public static func slurPlaybackVoiceToken(for note: MusicXMLNoteEvent) -> String {
        note.voiceToken ?? String(note.voice ?? 1)
    }

    /// Playback keeps the current sounding slur role and lexical matching
    /// group. The default notation association still uses typed numbers.
    public init(notes: [MusicXMLNoteEvent], slurAssociation: SlurAssociation) {
        self.init(notes: notes, sources: MusicXMLSourceNotes.canonical(notes), slurAssociation: slurAssociation)
    }

    init(notes: [MusicXMLNoteEvent], sources: [MusicXMLCanonicalNote],
         slurAssociation: SlurAssociation = .written) {
        var endpoints: [Endpoint] = []
        var matchingNumbers: [MatchingNumber?] = []
        var groups: [Key: [Int]] = [:]
        var resolved: [[Int]] = []
        var consumed = Set<Int>()

        func pitch(_ written: MusicXMLPitch?) -> Double? {
            guard let written,
                  let step = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][written.step]
            else { return nil }
            let value = Double(written.octave) * 12 + Double(step) + written.alter
            return value.isFinite ? value : nil
        }

        for source in sources {
            let note = notes[source.inputIndex]
            guard let noteID = note.sourceID else { continue }
            func add(_ kind: Kind, _ sourceID: MusicXMLNotationID?, _ ordinal: Int,
                     _ role: MusicXMLCurveRole?, _ numberLevel: MusicXMLNumberLevel, _ numberToken: String?,
                     _ appearance: MusicXMLCurveStyle, _ visible: Bool, playbackLabel: String? = nil) {
                let endpoint = Endpoint(kind: kind, sourceNoteID: noteID,
                    sourceID: sourceID, ordinal: sourceID?.sourceOrdinal ?? ordinal,
                    tick: note.tick, isGrace: note.isGrace, role: role, numberLevel: numberLevel, numberToken: numberToken, appearance: appearance,
                    isVisible: note.isPrintObjectVisible && visible,
                    editorial: sourceID.flatMap { note.appearance.notationEditorial[$0.sourceOrdinal] } ?? note.appearance.editorial,
                    isEditorialReference: note.appearance.isReferenceNotation(sourceID?.sourceOrdinal))
                let index = endpoints.count
                endpoints.append(endpoint)
                matchingNumbers.append(playbackLabel.map(MatchingNumber.playback) ?? endpoint.number.map(MatchingNumber.written))
                guard let role = endpoint.role, sourceID?.sourceNoteID == nil || sourceID?.sourceNoteID == noteID
                else { return }
                let writtenPitch = kind == .tie ? pitch(note.writtenPitch) : nil
                guard kind != .tie || (!note.isRest && writtenPitch != nil) else { return }
                if playbackLabel == nil && numberLevel.isPresent {
                    guard let number = endpoint.number, (1...16).contains(number) else { return }
                }
                if role == .letRing {
                    guard kind == .tie else { return }
                    resolved.append([index])
                    consumed.insert(index)
                } else {
                    let playbackVoice = playbackLabel.map { _ in Self.slurPlaybackVoiceToken(for: note) }
                    let partID = playbackVoice == nil ? noteID.partID : note.partID
                    groups[.init(kind: kind, partID: partID, pitch: writtenPitch,
                                 reference: endpoint.isEditorialReference, playbackVoice: playbackVoice),
                        default: []].append(index)
                }
            }
            for (ordinal, tie) in note.ties.enumerated() where tie.sourceElement == .notation {
                add(.tie, tie.sourceID, ordinal, tie.role, tie.numberLevel, tie.numberToken, tie.appearance, tie.isPrintObjectVisible)
            }
            for (ordinal, slur) in note.slurs.enumerated() {
                switch slurAssociation {
                case .written:
                    add(.slur, slur.sourceID, ordinal, slur.role, slur.numberLevel, slur.numberToken,
                        slur.appearance, slur.isPrintObjectVisible)
                case .playback:
                    add(.slur, slur.sourceID, ordinal,
                        slur.playbackRole.flatMap { MusicXMLCurveRole(rawValue: $0.rawValue) },
                        slur.numberLevel, slur.numberToken, slur.appearance, slur.isPrintObjectVisible,
                        playbackLabel: slur.matchingNumber)
                }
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
            let one = matchingNumbers[start], two = matchingNumbers[stop]
            guard one == nil || two == nil || one == two else { return nil }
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
                    MusicXMLDocumentSpanMatching.forced(ordered: ordered, isContinuation: { _ in false },
                        completeSpan: complete, indices: { $0 }).spans
                pairs.append(contentsOf: matched)
                used.formUnion(matched.flatMap { $0 })
            }
            let numbered = boundaries.filter { matchingNumbers[$0] != nil }
            for group in Dictionary(grouping: numbered, by: { matchingNumbers[$0] }).values {
                pairBoundaries(group)
            }
            if key.kind == .tie {
                // Omitted tie numbers are implied, not defaulted to 1.
                // Resolve independent voices first; accept a voice change or
                // an omitted number only for a unique remaining association.
                let unnumbered = boundaries.filter { matchingNumbers[$0] == nil }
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
                    let number = matchingNumbers[pairs[i][0]] ?? matchingNumbers[pairs[i][1]]
                    let current = matchingNumbers[index]
                    return a.tick < endpoint.tick && endpoint.tick < b.tick &&
                        (number == nil || current == nil || number == current)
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

    }
}
