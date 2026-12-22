public extension ScorePhysicalKeyPlan {
    /// The same performed MIDI key and onset is one attack, led by the loudest source.
    static func coincidentKeyAttackGroups(in notes: [ScorePerformanceNoteEvent]) -> [[Int]] {
        Dictionary(grouping: notes.indices) {
            CoincidentAttack(midi: notes[$0].midiNote, tick: notes[$0].performedOnTick)
        }.values.sorted { $0[0] < $1[0] }.map { group in
            group.sorted {
                let a = notes[$0], b = notes[$1]
                return a.velocity == b.velocity ? a.id.description < b.id.description : a.velocity > b.velocity
            }
        }
    }
}

private struct CoincidentAttack: Hashable {
    let midi: Int
    let tick: Int
}

public extension ScorePerformancePlan {
    static let r1PianoAuditionID = "r1-piano-audition-v1"

    var isPianoAudition: Bool { id.rawValue.hasSuffix("|" + Self.r1PianoAuditionID) }

    /// One adapter shared by sound, physical contact and range reconstruction.
    var playbackKeyStrokes: [ScorePhysicalKeyStroke] {
        guard physicalKeyValidationIssues.isEmpty else { return [] }
        if let physicalKeyPlan { return physicalKeyPlan.strokes }
        let groups = isPianoAudition
            ? ScorePhysicalKeyPlan.coincidentKeyAttackGroups(in: noteEvents) : noteEvents.indices.map { [$0] }
        return groups.map { group in
            let owners = group.map { noteEvents[$0] }
            let lead = owners[0]
            return ScorePhysicalKeyStroke(id: lead.id, attackEventIDs: owners.map(\.id).sorted { $0.description < $1.description },
                midiNote: lead.midiNote, velocity: lead.velocity, onTick: lead.performedOnTick,
                physicalReleaseTick: owners.map(\.performedOffTick).max()!,
                owners: owners.map { .init(noteEventID: $0.id, startTick: $0.performedOnTick, endTick: $0.performedOffTick) },
                handAssignment: lead.handAssignment, handSourceEventID: lead.id, fingerings: lead.fingerings,
                rearmForEventID: nil, provenance: lead.timingProvenance)
        }
    }
}

extension ScorePerformancePlan {
    var usesPianoKeyPlayback: Bool { physicalKeyPlan != nil || isPianoAudition }
}
