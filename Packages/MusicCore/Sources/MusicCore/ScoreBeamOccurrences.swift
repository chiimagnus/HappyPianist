/// Associates source beam groups with the actual traversed chord occurrences.
/// A measure visit index belongs to a measure, not to a beam: a beam can cross
/// a barline, and a structural jump can truncate it or revisit its beginning.
public struct ScoreBeamOccurrences: Equatable, Sendable {
    public struct ID: Equatable, Hashable, Sendable, CustomStringConvertible {
        public let sourceGroupID: ScoreNotationProjection.BeamGroupID
        public let firstChord: ScoreNoteOccurrenceID

        public var description: String {
            let prefix = "\(sourceGroupID.description)@\(firstChord.occurrenceIndex)"
            return firstChord.sourceID == sourceGroupID.startSourceNoteID
                ? prefix : "\(prefix)~\(firstChord.sourceID.description)"
        }
    }

    private struct SourceChord: Equatable {
        let id: ScoreSourceNoteID
        let tick: Int
    }

    private struct Visit {
        let chord: ScoreNoteOccurrenceID
        let tick: Int
        let source: SourceChord
    }

    private let idsByChord: [ScoreNoteOccurrenceID: [ScoreNotationProjection.BeamGroupID: ID]]

    public subscript(chord: ScoreNoteOccurrenceID, group: ScoreNotationProjection.BeamGroupID) -> ID? {
        idsByChord[chord]?[group]
    }

    init(sourceNotes: [ScoreNotationProjection.SourceNote],
         performedOccurrences: [ScoreNotationProjection.PerformedOccurrence]) {
        typealias Group = ScoreNotationProjection.BeamGroupID
        let beamNotes = sourceNotes.filter { !$0.beams.isEmpty }
        guard !beamNotes.isEmpty else {
            idsByChord = [:]
            return
        }
        let sourceByID = Dictionary(uniqueKeysWithValues: beamNotes.map { ($0.id, $0) })
        var sourceChords: [Group: [ScoreSourceNoteID: SourceChord]] = [:]
        for note in beamNotes {
            for beam in note.beams {
                sourceChords[beam.groupID, default: [:]][note.chordID] = .init(id: note.chordID, tick: note.writtenOnTick)
            }
        }
        var visits: [Group: [ScoreNoteOccurrenceID: Visit]] = [:]
        for occurrence in performedOccurrences {
            guard let source = sourceByID[occurrence.sourceNoteID] else { continue }
            let chord = ScoreNoteOccurrenceID(sourceID: source.chordID, occurrenceIndex: occurrence.id.occurrenceIndex)
            for beam in source.beams {
                let visit = Visit(chord: chord, tick: occurrence.writtenOnTick,
                                  source: .init(id: source.chordID, tick: source.writtenOnTick))
                visits[beam.groupID, default: [:]][chord] = visit
            }
        }
        var result: [ScoreNoteOccurrenceID: [Group: ID]] = [:]
        for (group, members) in visits {
            let written = (sourceChords[group] ?? [:]).values.sorted {
                if $0.tick != $1.tick { return $0.tick < $1.tick }
                return Self.sourceOrder($0.id, $1.id)
            }
            let rank = Dictionary(uniqueKeysWithValues: written.enumerated().map { ($0.element.id, $0.offset) })
            let ordered = members.values.sorted {
                if $0.tick != $1.tick { return $0.tick < $1.tick }
                if $0.chord.occurrenceIndex != $1.chord.occurrenceIndex {
                    return $0.chord.occurrenceIndex < $1.chord.occurrenceIndex
                }
                return Self.sourceOrder($0.source.id, $1.source.id)
            }
            var previous: Visit?
            var active: ID?
            for visit in ordered {
                let continues: Bool
                if let previous, let priorRank = rank[previous.source.id], let currentRank = rank[visit.source.id] {
                    continues = currentRank == priorRank + 1 &&
                        visit.tick - previous.tick == visit.source.tick - previous.source.tick
                } else {
                    continues = false
                }
                if !continues || active == nil {
                    active = ID(sourceGroupID: group, firstChord: visit.chord)
                }
                if let active { result[visit.chord, default: [:]][group] = active }
                previous = visit
            }
        }
        idsByChord = result
    }

    private static func sourceOrder(_ lhs: ScoreSourceNoteID, _ rhs: ScoreSourceNoteID) -> Bool {
        if lhs.sourceMeasureIndex != rhs.sourceMeasureIndex { return lhs.sourceMeasureIndex < rhs.sourceMeasureIndex }
        if lhs.sourceOrdinal != rhs.sourceOrdinal { return lhs.sourceOrdinal < rhs.sourceOrdinal }
        return lhs.description < rhs.description
    }
}
