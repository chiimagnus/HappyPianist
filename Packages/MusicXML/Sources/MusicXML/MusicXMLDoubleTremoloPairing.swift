/// Two-note tremolo notation associates written chords, not generated playback notes.
/// Staff is deliberately not part of the lane: one voice may cross staves.
public struct MusicXMLDoubleTremoloPairing: Equatable, Sendable {
    public struct Endpoint: Equatable, Sendable {
        public let sourceNoteID: MusicXMLNoteID
        public let notation: MusicXMLPerformanceNotation
        public let isVisible: Bool
        public let isEditorialReference: Bool
    }

    public struct Span: Equatable, Sendable {
        public let startChordID: MusicXMLNoteID
        public let stopChordID: MusicXMLNoteID
        public let startTick: Int
        public let stopTick: Int
        public let strokes: Int
        public let startEndpoints: [Endpoint]
        public let stopEndpoints: [Endpoint]

        public var isVisible: Bool {
            (startEndpoints + stopEndpoints).contains(where: \.isVisible)
        }
    }

    private struct Lane: Hashable {
        let partID: String
        let voice: Int
        let isGrace: Bool
        let isCue: Bool

        init(_ source: MusicXMLCanonicalNote, notes: [MusicXMLNoteEvent]) {
            let note = notes[source.inputIndex]
            partID = source.id.partID
            voice = note.voice ?? 1
            isGrace = note.isGrace
            isCue = note.isCue
        }
    }

    private struct Chord {
        let root: MusicXMLCanonicalNote
        let endpoints: [Endpoint]

        func count(for type: MusicXMLNotationRole, notes: [MusicXMLNoteEvent]) -> Int? {
            let note = notes[root.inputIndex]
            guard !endpoints.isEmpty, !note.isRest, note.writtenPitch != nil,
                  endpoints.allSatisfy({ $0.notation.role == type }),
                  Set(endpoints.map(\.isEditorialReference)).count == 1,
                  let count = endpoints.first?.notation.writtenTremoloStrokeCount,
                  endpoints.allSatisfy({ $0.notation.writtenTremoloStrokeCount == count }) else { return nil }
            return count
        }
    }

    public let spans: [Span]
    public let invalidEndpoints: [Endpoint]

    public init(notes: [MusicXMLNoteEvent]) {
        self.init(notes: notes, sourceNotes: MusicXMLSourceNotes.canonical(notes))
    }

    init(notes: [MusicXMLNoteEvent], sourceNotes: [MusicXMLCanonicalNote]) {
        let relevant = sourceNotes.filter { notes[$0.inputIndex].performanceNotations.contains(where: \.isDoubleTremoloEndpoint) }
        guard !relevant.isEmpty else {
            spans = []; invalidEndpoints = []
            return
        }
        let roots = Dictionary(uniqueKeysWithValues: sourceNotes.filter { $0.id == $0.chordID }.map { ($0.id, $0) })
        var endpointsByChord: [MusicXMLNoteID: [Endpoint]] = [:]
        var invalid: [Endpoint] = []
        var lanes = Set<Lane>()
        for source in relevant {
            let note = notes[source.inputIndex]
            let endpoints = note.performanceNotations.filter(\.isDoubleTremoloEndpoint).map {
                Endpoint(sourceNoteID: source.id, notation: $0,
                    isVisible: note.isPrintObjectVisible && $0.isPrintObjectVisible,
                    isEditorialReference: note.appearance.isReferenceNotation($0.sourceID?.sourceOrdinal))
            }
            guard let root = roots[source.chordID], !note.isRest, note.writtenPitch != nil else {
                invalid += endpoints
                continue
            }
            lanes.insert(Lane(root, notes: notes))
            endpointsByChord[source.chordID, default: []] += endpoints
        }
        let chordLanes = Dictionary(grouping: roots.values.filter { lanes.contains(Lane($0, notes: notes)) },
                                    by: { Lane($0, notes: notes) })
        var sourceSpans: [Span] = []
        for roots in chordLanes.values {
            let chords = roots.sorted { a, b in
                let aTick = notes[a.inputIndex].tick, bTick = notes[b.inputIndex].tick
                if aTick != bTick { return aTick < bTick }
                if a.id.sourceMeasureIndex != b.id.sourceMeasureIndex { return a.id.sourceMeasureIndex < b.id.sourceMeasureIndex }
                return a.id.sourceOrdinal < b.id.sourceOrdinal
            }.map { Chord(root: $0, endpoints: endpointsByChord[$0.id] ?? []) }
            var index = 0
            while index < chords.count {
                let start = chords[index]
                if index + 1 < chords.count, let count = start.count(for: .start, notes: notes) {
                    let stop = chords[index + 1]
                    let startNote = notes[start.root.inputIndex], stopNote = notes[stop.root.inputIndex]
                    let gap = stopNote.tick.subtractingReportingOverflow(startNote.tick)
                    if stop.count(for: .stop, notes: notes) == count,
                       start.endpoints.first?.isEditorialReference == stop.endpoints.first?.isEditorialReference,
                       !gap.overflow, gap.partialValue > 0, gap.partialValue == startNote.durationTicks {
                        sourceSpans.append(.init(startChordID: start.root.id, stopChordID: stop.root.id,
                            startTick: startNote.tick, stopTick: stopNote.tick,
                            strokes: count, startEndpoints: start.endpoints, stopEndpoints: stop.endpoints))
                        index += 2
                        continue
                    }
                }
                invalid += start.endpoints
                index += 1
            }
        }
        let sortedSpans = sourceSpans.sorted {
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            return $0.startChordID.description < $1.startChordID.description
        }
        spans = sortedSpans
        invalidEndpoints = invalid.sorted {
            ($0.notation.sourceID?.description ?? $0.sourceNoteID.description) <
                ($1.notation.sourceID?.description ?? $1.sourceNoteID.description)
        }
    }
}
