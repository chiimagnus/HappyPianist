import MusicCore
import MusicXML
import ScorePerformance

extension ScorePreparationInput {
    /// A selected phrase turn changes performance release, never notation or attack.
    func performRepeatTurn(_ turn: PianoPerformancePlanningConfiguration.RepeatTurn,
                           in plan: ScorePerformancePlan, tempo: ScoreTempoMap) throws -> ScorePerformancePlan {
        func invalid(_ reason: String) -> ScorePreparationError {
            .unexpected(stage: "repeatTurn", reason: reason)
        }
        guard plan.order.applied == .performed, let physical = plan.physicalKeyPlan,
              physical.interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id,
              physical.planning == nil,
              let index = physical.strokes.firstIndex(where: { $0.id.description == turn.releasingOccurrenceID }),
              let noteIndex = plan.noteEvents.firstIndex(where: { $0.id == physical.strokes[index].id }) else {
            throw invalid("Expected a selected physical stroke in the expanded piano score")
        }
        let stroke = physical.strokes[index]
        let note = plan.noteEvents[noteIndex]
        let part = note.sourceNoteID.partID
        let visits = preparedScore.measures.filter { $0.partID == part }
        let laterInVoice = plan.noteEvents.filter {
            $0.sourceNoteID.partID == part && $0.staff == note.staff && $0.voice == note.voice &&
            $0.performedOnTick > note.performedOnTick
        }
        guard stroke.attackEventIDs == [note.id], stroke.owners.count == 1,
              stroke.owners.first?.noteEventID == note.id, stroke.rearmForEventID == nil,
              note.purpose == .source, note.contributingPerformedNoteIDs == [note.performedNoteID],
              note.performedOffTick == stroke.physicalReleaseTick,
              let written = preparedScore.notes.first(where: {
                  $0.performedID.map(MusicXMLCoreMapping.noteOccurrence) == note.performedNoteID
              }), !written.isGrace, !written.startsTie, !written.stopsTie, written.releaseTicks == nil,
              written.articulations.isEmpty, written.soundingPerformanceNotations.isEmpty,
              written.soundingSlurs.allSatisfy({ $0.playbackRole == .stop }),
              let visit = visits.first(where: { $0.occurrenceIndex == note.performedOccurrenceIndex }),
              let nextVisit = visits.first(where: { $0.occurrenceIndex == visit.occurrenceIndex + 1 }),
              let beforePass = visit.repeatPass, let afterPass = nextVisit.repeatPass,
              afterPass == beforePass + 1, nextVisit.sourceMeasureIndex <= visit.sourceMeasureIndex,
              visit.endTick == nextVisit.startTick,
              let repeatBar = sourceScore.writtenBarlines.first(where: {
                  $0.sourceMeasureID == visit.sourceMeasureID && $0.content.location == .right &&
                  $0.content.repeatDirection == .backward && $0.editorial?.isReference != true
              }),
              !sourceScore.soundDirectives.contains(where: {
                  $0.partID == part && $0.tick == repeatBar.tick &&
                  ($0.dacapo != nil || $0.dalsegno != nil || $0.tocoda != nil || $0.fineToken != nil)
              }),
              let next = laterInVoice.first, laterInVoice.dropFirst().first?.performedOnTick != next.performedOnTick,
              next.performedOccurrenceIndex == nextVisit.occurrenceIndex,
              next.performedOnTick == note.performedOffTick, next.performedOnTick == nextVisit.startTick,
              next.midiNote != note.midiNote, next.purpose == .source,
              let nextStroke = physical.strokes.first(where: { $0.id == next.id }),
              nextStroke.attackEventIDs == [next.id], nextStroke.owners.count == 1,
              stroke.handAssignment.hand != .unknown,
              stroke.handAssignment.hand == nextStroke.handAssignment.hand else {
            throw invalid("The selected note is not an independent release at a backward repeat")
        }

        let breath = options.interpretationProfile.breathGapTicks
        let gap = min(2 * breath, (note.performedOffTick - note.performedOnTick) / 4)
        let release = note.performedOffTick - gap
        let pad = PianoMechanicalTiming.r1
        guard gap > 0, tempo.durationSeconds(fromTick: release, toTick: next.performedOnTick)
                > pad.attackSeconds + pad.releaseSeconds,
              !plan.annotations.contains(where: {
                  $0.kind == .pause && note.performedOnTick < $0.tick && $0.tick <= next.performedOnTick
              }) else {
            throw invalid("The repeat has no release and preparation space at this tempo")
        }

        var controllers = plan.controllerEvents
        if turn.usesSustain {
            // Use the suite's phrase quantum: catch before the release, lift
            // before the next harmony. Do not take over a scored damper span.
            let down = release - breath
            let up = next.performedOnTick - breath / 4
            let damper = controllers.filter { $0.controllerNumber == 64 }
            let previous = damper.last(where: { $0.tick < down })?.value ?? 0
            guard note.performedOnTick < down, down < release, release < up, up < next.performedOnTick,
                  !PianoPedalSwitch.isDown(previous),
                  !damper.contains(where: { (down...up).contains($0.tick) }),
                  !physical.strokes.contains(where: {
                      $0.id != stroke.id && (down...up).contains($0.physicalReleaseTick)
                  }) else {
                throw invalid("A short pedal would replace a scored pedal or catch another release")
            }
            controllers += [(down, UInt8(127)), (up, previous)].map { tick, value in
                .init(sourceDirectionID: nil, performedOccurrenceIndex: visit.occurrenceIndex, tick: tick,
                      controllerNumber: 64, value: value, outputCapabilityRequirement: .continuousControlChange)
            }
            controllers.sort { ($0.tick, $0.controllerNumber) < ($1.tick, $1.controllerNumber) }
        }

        let provenance = ScorePerformanceProvenance(kind: .interpretationProfile,
            sourceIdentity: next.id.description, detail: "repeat-turn-phrase-release")
        var events = plan.noteEvents
        events[noteIndex] = .init(id: note.id, sourceNoteID: note.sourceNoteID, performedNoteID: note.performedNoteID,
            contributingSourceNoteIDs: note.contributingSourceNoteIDs, contributingPerformedNoteIDs: note.contributingPerformedNoteIDs,
            purpose: note.purpose, writtenOnTick: note.writtenOnTick, writtenOffTick: note.writtenOffTick,
            performedOnTick: note.performedOnTick, performedOffTick: release, writtenPitch: note.writtenPitch,
            midiNote: note.midiNote, velocityResolution: note.velocityResolution, staff: note.staff, voice: note.voice,
            handAssignment: note.handAssignment, fingerings: note.fingerings, timingProvenance: note.timingProvenance + [provenance])
        var strokes = physical.strokes
        strokes[index] = .init(id: stroke.id, attackEventIDs: stroke.attackEventIDs, midiNote: stroke.midiNote,
            velocity: stroke.velocity, onTick: stroke.onTick, physicalReleaseTick: release,
            owners: [.init(noteEventID: note.id, startTick: stroke.onTick, endTick: release)],
            handAssignment: stroke.handAssignment, handSourceEventID: stroke.handSourceEventID, fingerings: stroke.fingerings,
            rearmForEventID: nil, provenance: stroke.provenance + [provenance], sourceHandAssignment: stroke.sourceHandAssignment)
        return .init(id: plan.id, sourceScoreIdentity: plan.sourceScoreIdentity, order: plan.order, resolution: plan.resolution,
            noteEvents: events, tempoEvents: plan.tempoEvents, controllerEvents: controllers, annotations: plan.annotations,
            approximations: plan.approximations, physicalKeyPlan: .init(schemaVersion: physical.schemaVersion,
                interpretationProfileID: physical.interpretationProfileID, strokes: strokes, issues: physical.issues))
    }
}
