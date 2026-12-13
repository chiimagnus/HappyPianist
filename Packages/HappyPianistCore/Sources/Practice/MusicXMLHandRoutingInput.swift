import MusicCore
import MusicXML
import ScorePerformance

public extension ScoreHandRoutingInput {
    /// Product eligibility and logical staff roles are selected before the
    /// independent piano algorithm receives these format-neutral facts.
    init(musicXMLScore score: MusicXMLScore, instruments: [MusicXMLLogicalInstrument] = []) {
        var rolesByPartID: [String: Set<MusicXMLGrandStaffPartRole>] = [:]
        for instrument in instruments where instrument.classification == .piano {
            let roles = instrument.grandStaffPartAssignments
            guard instrument.memberPartIDs.count == 2,
                  roles.count == 2,
                  Set(roles.map(\.partID)) == Set(instrument.memberPartIDs),
                  Set(roles.map(\.role)) == [.upper, .lower]
            else { continue }
            for assignment in roles {
                rolesByPartID[assignment.partID, default: []].insert(assignment.role)
            }
        }
        let handsByPartID = rolesByPartID.compactMapValues { roles -> ScoreHand? in
            guard roles.count == 1, let role = roles.first else { return nil }
            return role == .upper ? .right : .left
        }
        self.init(
            notes: score.notes.compactMap { note in
                guard note.isSoundingNote, let midiNote = note.pianoMIDINote else { return nil }
                let explicitHands = Set(note.soundingFingerings.compactMap { fingering -> ScoreHand? in
                    switch fingering.hand {
                    case .left: .left
                    case .right: .right
                    case .unspecified, .unsupported: nil
                    }
                })
                return Note(sourceID: note.sourceID.map(MusicXMLCoreMapping.noteID),
                    partID: note.partID, midiNote: midiNote, staff: note.staff, explicitHands: explicitHands)
            },
            defaultHandsByPartID: handsByPartID
        )
    }
}
