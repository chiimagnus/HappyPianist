import MusicCore
import MusicXML
import ScorePerformance

public extension ScorePreparationInput {
    /// Audition uses the selected musical interpretation without requiring a physical key owner.
    func prepareAudition(handAssignments: [ScoreSourceNoteID: ScoreHandAssignment])
        throws -> (prepared: PreparedScorePerformance, options: ScorePreparationOptions) {
        // An explicitly different instrument keeps its generic note timing.
        let audition = logicalInstrument.classification == .other
            ? ScorePreparationOptions(scoreOrder: options.scoreOrder)
            : options
        let facts = try preparePerformance(handAssignments: handAssignments, repeatTurn: nil,
            profile: audition.interpretationProfile, includePhysicalKeyOwnership: false)
        return (try facts.project(performancePlan: facts.performancePlan), audition)
    }

    /// Applies product interpretation to the neutral hand decisions chosen by the caller.
    func preparePerformance(handAssignments: [ScoreSourceNoteID: ScoreHandAssignment],
                            repeatTurn: PianoPerformancePlanningConfiguration.RepeatTurn? = nil) throws -> ScorePerformancePreparation {
        try preparePerformance(handAssignments: handAssignments, repeatTurn: repeatTurn,
            profile: options.interpretationProfile, includePhysicalKeyOwnership: true)
    }

    private func preparePerformance(handAssignments: [ScoreSourceNoteID: ScoreHandAssignment],
                                    repeatTurn: PianoPerformancePlanningConfiguration.RepeatTurn?,
                                    profile: MusicXMLInterpretationProfile,
                                    includePhysicalKeyOwnership: Bool) throws -> ScorePerformancePreparation {
        try Task.checkCancellation()
        let expressivityOptions = MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true,
            fermataEnabled: true, arpeggiateEnabled: true, wordsSemanticsEnabled: true)
        let wordsSemantics = MusicXMLWordsSemanticsInterpreter().interpret(
            wordsEvents: preparedScore.wordsEvents, tempoEvents: preparedScore.tempoEvents)
        let tempoMap = MusicXMLTempoAdapter.makeMap(
            tempoEvents: preparedScore.tempoEvents + wordsSemantics.derivedTempoEvents,
            tempoRamps: wordsSemantics.derivedTempoRamps, partID: structuralPartID)
        let pedalTimeline = MusicXMLPedalTimeline(events: preparedScore.pedalEvents + wordsSemantics.derivedPedalEvents)
        let fermataTimeline = MusicXMLFermataTimeline(fermataEvents: preparedScore.fermataEvents,
            notes: preparedScore.notes, interpretationProfile: profile)
        let attributeTimeline = try MusicXMLCoreMapping.attributeTimeline(preparedScore, displayStaffScopes: displayStaves.scopes)
        let timingSchedule = try ScoreTimingScheduleBuilder().build(
            sourceNotes: sourceScore.notes,
            notes: preparedScore.notes, performanceTimingEnabled: true, graceEnabled: expressivityOptions.graceEnabled,
            logicalInstruments: [logicalInstrument], arpeggiateEnabled: expressivityOptions.arpeggiateEnabled,
            interpretationProfile: profile)
        let velocityResolver = MusicXMLVelocityResolver(dynamicEvents: preparedScore.dynamicEvents,
            wedgeEvents: preparedScore.wedgeEvents, wedgeEnabled: expressivityOptions.wedgeEnabled)
        let sourcePlan = ScorePerformancePlanBuilder().build(
            sourceIdentity: ScorePerformanceSourceIdentity(songID: identity.songID,
                scoreRevision: identity.scoreRevision, logicalInstrumentID: logicalInstrument.id),
            order: orderSelection, logicalInstrument: logicalInstrument, notes: preparedScore.notes,
            timingSchedule: timingSchedule, velocityResolver: velocityResolver, expressivity: expressivityOptions,
            handAssignments: handAssignments, tempoMap: tempoMap, pedalTimeline: pedalTimeline,
            tempoAnnotations: wordsSemantics.tempoAnnotations, fermataTimeline: fermataTimeline,
            interpretationProfile: profile, sourceNotes: sourceScore.notes,
            includePhysicalKeyOwnership: includePhysicalKeyOwnership)
        let performancePlan = try repeatTurn.map {
            try performRepeatTurn($0, in: sourcePlan, tempo: tempoMap)
        } ?? sourcePlan
        let physicalIssues = performancePlan.physicalKeyValidationIssues
        guard physicalIssues.isEmpty else {
            throw ScorePreparationError.unexpected(stage: "physicalKeyPlan",
                reason: physicalIssues.map { "\($0.reason):\($0.eventIdentity ?? "plan")" }.joined(separator: "; "))
        }
        let unsupportedNoteCount = performancePlan.noteEvents.filter { !(21...108).contains($0.midiNote) }.count
        return ScorePerformancePreparation(performancePlan: performancePlan,
            repeatTurnBasis: repeatTurn == nil ? nil : sourcePlan, identity: identity,
            attributeTimeline: attributeTimeline, unsupportedNoteCount: unsupportedNoteCount,
            scoreContext: PreparedScoreContext(sourceScore: sourceScore, preparedScore: preparedScore,
                logicalInstrument: logicalInstrument, structuralPartID: structuralPartID,
                orderSelection: orderSelection, handAssignments: handAssignments), displayStaves: displayStaves)
    }
}

public extension ScorePerformancePreparation {
    /// Call after optional professional planning so projection and tail failures retain their original priority.
    func project(performancePlan: ScorePerformancePlan) throws -> PreparedScorePerformance {
        // Professional planning may change the plan identity and physical result,
        // but must not replace the musical facts associated with this source.
        let source = self.performancePlan
        guard performancePlan.sourceScoreIdentity == source.sourceScoreIdentity,
              performancePlan.order == source.order,
              performancePlan.resolution == source.resolution,
              performancePlan.noteEvents == source.noteEvents,
              performancePlan.tempoEvents == source.tempoEvents,
              performancePlan.controllerEvents == source.controllerEvents,
              performancePlan.annotations == source.annotations,
              performancePlan.approximations == source.approximations else {
            throw ScorePreparationError.unexpected(stage: "notationProjection", reason: "Performance plan changes prepared musical facts")
        }
        let written: ScoreNotationProjection
        let performed: ScoreNotationProjection
        do {
            written = try ScoreNotationProjection(sourceScore: scoreContext.sourceScore,
                staves: displayStaves)
            performed = try written.associatingPerformance(plan: performancePlan,
                sourceScore: scoreContext.sourceScore, performedScore: scoreContext.preparedScore,
                staves: displayStaves)
        } catch let error as MusicXMLPositionError {
            throw ScorePreparationError.unexpected(stage: "notationProjection",
                reason: ScorePreparationErrorDetails.safeErrorSummary(error))
        }
        let measureSpans = scoreContext.preparedScore.measures.filter { $0.partID == scoreContext.structuralPartID }
            .map(MusicXMLCoreMapping.measure)
        try Task.checkCancellation()
        guard self.performancePlan.noteEvents.count > unsupportedNoteCount else {
            throw ScorePreparationError.noPlayableNotes
        }
        guard !measureSpans.isEmpty else { throw ScorePreparationError.missingMeasureStructure }
        return PreparedScorePerformance(identity: identity, performancePlan: performancePlan,
            notationProjection: performed, writtenNotationProjection: written, attributeTimeline: attributeTimeline,
            measureSpans: measureSpans, unsupportedNoteCount: unsupportedNoteCount, scoreContext: scoreContext)
    }
}

public extension ScorePerformancePreparation {
    /// 给离散换手规划的书写线索，不写入演奏事件或归档。
    var writtenPlanningVoices: [ScoreSourceNoteID: String] { scoreContext.writtenPlanningVoices }
}

public extension PreparedScoreContext {
    var writtenPlanningVoices: [ScoreSourceNoteID: String] {
        sourceScore.notes.reduce(into: [:]) { result, note in
            guard let source = note.sourceID, let voice = note.voiceToken, !voice.isEmpty else { return }
            result[MusicXMLCoreMapping.noteID(source)] = voice
        }
    }
}
