public struct MusicXMLNonArpeggiatePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let top: MusicXMLNonArpeggiate
        public let bottom: MusicXMLNonArpeggiate
    }

    private struct Key: Hashable {
        let partID: String
        let measure: Int
        let tick: Int
        let number: Int
        let reference: Bool
    }

    public let spans: [Span]
    public let invalidEndpoints: [MusicXMLNonArpeggiate]

    public init(notes: [MusicXMLNoteEvent]) {
        self.init(notes: notes, sources: MusicXMLSourceNotes.canonical(notes))
    }

    init(notes: [MusicXMLNoteEvent], sources: [MusicXMLCanonicalNote]) {
        var groups: [Key: [MusicXMLNonArpeggiate]] = [:]
        var invalid: [MusicXMLNonArpeggiate] = []
        var spans: [Span] = []
        for source in sources {
            let note = notes[source.inputIndex]
            guard let noteID = note.sourceID else { continue }
            for endpoint in note.appearance.nonArpeggiates {
                guard endpoint.end != nil, let number = endpoint.number,
                      !note.isRest, note.writtenPitch != nil else {
                    invalid.append(endpoint)
                    continue
                }
                let key = Key(partID: noteID.partID, measure: noteID.sourceMeasureIndex,
                              tick: note.tick, number: number,
                              reference: note.appearance.isReferenceNotation(endpoint.sourceID.sourceOrdinal))
                groups[key, default: []].append(endpoint)
            }
        }
        func ordered(_ lhs: MusicXMLNonArpeggiate, _ rhs: MusicXMLNonArpeggiate) -> Bool {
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
