import ScorePerformance

extension ScorePerformancePlan {
    /// One adapter shared by sound, physical contact and range reconstruction.
    var playbackKeyStrokes: [ScorePhysicalKeyStroke] {
        guard physicalKeyValidationIssues.isEmpty else { return [] }
        if let physicalKeyPlan { return physicalKeyPlan.strokes }
        return noteEvents.map { note in
            ScorePhysicalKeyStroke(id: note.id, midiNote: note.midiNote, velocity: note.velocity,
                onTick: note.performedOnTick, physicalReleaseTick: note.performedOffTick,
                owners: [.init(noteEventID: note.id, startTick: note.performedOnTick, endTick: note.performedOffTick)],
                handAssignment: note.handAssignment, handSourceEventID: note.id, fingerings: note.fingerings,
                rearmForEventID: nil, provenance: note.timingProvenance)
        }
    }
}
