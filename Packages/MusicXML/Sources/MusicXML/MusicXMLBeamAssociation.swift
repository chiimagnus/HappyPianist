public struct MusicXMLBeamAssociation: Equatable, Sendable {
    public struct BeamGroupID: Hashable, Sendable {
        public let partID: String
        public let voice: Int
        public let numberToken: String
        public let startSourceNoteID: MusicXMLNoteID
    }
    public struct Member: Equatable, Sendable {
        public let groupID: BeamGroupID
        public let sourceOrdinal: Int
        public let beam: MusicXMLBeam
    }
    private struct BeamTrackKey: Hashable {
        let partID: String
        let voice: Int
        let numberToken: String
        let isGrace: Bool
        let isCue: Bool
    }
    public let membersByNoteID: [MusicXMLNoteID:[Member]]
    public init(notes: [MusicXMLNoteEvent]) {
        self.init(notes: notes, sources: MusicXMLSourceNotes.canonical(notes))
    }

    init(notes: [MusicXMLNoteEvent], sources: [MusicXMLCanonicalNote]) {
        var result: [MusicXMLNoteID: [Member]] = [:]
        var activeGroups: [BeamTrackKey: BeamGroupID] = [:]
        var startIndex = 0

        while startIndex < sources.count {
            let chordID = sources[startIndex].chordID
            var endIndex = startIndex + 1
            while endIndex < sources.count, sources[endIndex].chordID == chordID {
                endIndex += 1
            }
            let chordSources = sources[startIndex ..< endIndex]
            let factsByTrack = Dictionary(grouping: chordSources.flatMap { source in
                let note = notes[source.inputIndex]
                return note.beams.enumerated().map { beamOrdinal, beam in
                    (source.id, source.inputIndex, beamOrdinal, beam)
                }
            }) { entry in
                let note = notes[entry.1]
                return BeamTrackKey(
                    partID: note.partID,
                    voice: note.voice ?? 1,
                    numberToken: entry.3.numberToken ?? "1",
                    isGrace: note.isGrace,
                    isCue: note.isCue
                )
            }

            for (track, entries) in factsByTrack {
                let values = entries.map(\.3.value)
                let isHook = values.contains(.forwardHook) || values.contains(.backwardHook)
                let groupID: BeamGroupID = if values.contains(.begin) || isHook {
                    BeamGroupID(
                        partID: track.partID,
                        voice: track.voice,
                        numberToken: track.numberToken,
                        startSourceNoteID: chordID
                    )
                } else if let active = activeGroups[track] {
                    active
                } else {
                    // 格式错误的 continue/end 仍保留可追踪分组，并以自身作为根。
                    BeamGroupID(
                        partID: track.partID,
                        voice: track.voice,
                        numberToken: track.numberToken,
                        startSourceNoteID: chordID
                    )
                }

                for (sourceID, _, sourceOrdinal, beam) in entries {
                    result[sourceID, default: []].append(.init(groupID: groupID, sourceOrdinal: sourceOrdinal, beam: beam))
                }

                if values.contains(.end) || isHook {
                    activeGroups[track] = nil
                } else {
                    activeGroups[track] = groupID
                }
            }
            startIndex = endIndex
        }
        for sourceID in result.keys {
            result[sourceID]?.sort { $0.sourceOrdinal < $1.sourceOrdinal }
        }
        membersByNoteID = result
    }
}
