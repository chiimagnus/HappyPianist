import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import Practice
@testable import HappyPianistAVP

func makeTestScorePerformanceTempoEvents(
    from tempoMap: MusicXMLTempoMap
) -> [ScorePerformanceTempoEvent] {
    tempoMap.performanceEvents().map {
        ScorePerformanceTempoEvent(
            sourceDirectionID: $0.sourceDirectionID,
            performedOccurrenceIndex: $0.performedOccurrenceIndex,
            tick: $0.tick,
            quarterBPM: $0.quarterBPM,
            endTick: $0.endTick,
            endQuarterBPM: $0.endQuarterBPM
        )
    }
}

func makeTestScorePerformanceControllerEvents(
    from pedalTimeline: MusicXMLPedalTimeline
) -> [ScorePerformanceControllerEvent] {
    pedalTimeline.controllerChanges().map {
        ScorePerformanceControllerEvent(
            sourceDirectionID: $0.sourceDirectionID,
            performedOccurrenceIndex: $0.performedOccurrenceIndex,
            tick: $0.tick,
            controllerNumber: $0.controllerNumber,
            value: $0.value,
            outputCapabilityRequirement: .continuousControlChange
        )
    }
}

func makeTestScorePerformancePlan(
    from score: MusicXMLScore,
    expressivity: MusicXMLExpressivityOptions = MusicXMLExpressivityOptions(),
    handAssignments: [ScoreSourceNoteID: ScoreHandAssignment] = [:],
    performanceTimingEnabled: Bool = false
) -> ScorePerformancePlan {
    // ponytail: fixture scores are single logical pianos; multi-instrument tests must pass an explicit plan.
    let memberPartIDs = Set(score.notes.map(\.partID)).sorted()
    let logicalInstrument = MusicXMLLogicalInstrument(
        id: "test-piano",
        memberPartIDs: memberPartIDs,
        classification: .piano,
        evidence: []
    )
    let timingSchedule = ScoreTimingScheduleBuilder().build(
        notes: score.notes,
        performanceTimingEnabled: performanceTimingEnabled,
        graceEnabled: expressivity.graceEnabled,
        logicalInstruments: [logicalInstrument],
        arpeggiateEnabled: expressivity.arpeggiateEnabled
    )
    let velocityResolver = MusicXMLVelocityResolver(
        dynamicEvents: score.dynamicEvents,
        wedgeEvents: score.wedgeEvents,
        wedgeEnabled: expressivity.wedgeEnabled
    )
    let wordsSemantics = expressivity.wordsSemanticsEnabled
        ? MusicXMLWordsSemanticsInterpreter().interpret(
            wordsEvents: score.wordsEvents,
            tempoEvents: score.tempoEvents
        )
        : nil
    let tempoMap = MusicXMLTempoMap(
        tempoEvents: score.tempoEvents + (wordsSemantics?.derivedTempoEvents ?? []),
        tempoRamps: wordsSemantics?.derivedTempoRamps ?? [],
        partID: memberPartIDs.first
    )
    let pedalTimeline = MusicXMLPedalTimeline(
        events: score.pedalEvents + (wordsSemantics?.derivedPedalEvents ?? [])
    )
    let fermataTimeline = expressivity.fermataEnabled
        ? MusicXMLFermataTimeline(fermataEvents: score.fermataEvents, notes: score.notes)
        : nil
    return ScorePerformancePlanBuilder().build(
        sourceIdentity: ScorePerformanceSourceIdentity(
            songID: UUID(),
            scoreRevision: "test",
            logicalInstrumentID: logicalInstrument.id
        ),
        order: MusicXMLOrderSelection(requested: .written, applied: .written),
        logicalInstrument: logicalInstrument,
        notes: score.notes,
        timingSchedule: timingSchedule,
        velocityResolver: velocityResolver,
        expressivity: expressivity,
        handAssignments: handAssignments,
        tempoMap: tempoMap,
        pedalTimeline: pedalTimeline,
        tempoAnnotations: wordsSemantics?.tempoAnnotations ?? [],
        fermataTimeline: fermataTimeline
    )
}

func makeTestMeasureSpans(for plan: ScorePerformancePlan) -> [ScoreMeasureSpan] {
    guard let structuralPartID = plan.noteEvents.first?.sourceNoteID.partID else { return [] }
    let grouped = Dictionary(grouping: plan.noteEvents) { event in
        let source = event.sourceNoteID
        return "\(source.sourceMeasureIndex):\(source.sourceMeasureNumberToken ?? ""):\(event.performedOccurrenceIndex)"
    }
    return grouped.values.compactMap { events in
        guard let first = events.first,
              let startTick = events.map(\.performedOnTick).min(),
              let endTick = events.map(\.performedOffTick).max(),
              startTick < endTick
        else { return nil }
        let source = first.sourceNoteID
        return ScoreMeasureSpan(
            partID: structuralPartID,
            measureNumber: Int(source.sourceMeasureNumberToken ?? "") ?? source.sourceMeasureIndex + 1,
            sourceMeasureIndex: source.sourceMeasureIndex,
            sourceMeasureNumberToken: source.sourceMeasureNumberToken,
            occurrenceIndex: first.performedOccurrenceIndex,
            startTick: startTick,
            endTick: endTick
        )
    }.sorted { lhs, rhs in
        lhs.startTick == rhs.startTick
            ? lhs.sourceMeasureIndex < rhs.sourceMeasureIndex
            : lhs.startTick < rhs.startTick
    }
}

struct TestScorePerformanceNote {
    let midiNote: Int
    let velocity: UInt8
    let onTick: Int
    let offTick: Int
    let staff: Int
    let voice: Int
    let handAssignment: ScoreHandAssignment
    let fingerings: [ScoreFingering]

    init(
        midiNote: Int,
        velocity: UInt8 = 96,
        onTick: Int,
        offTick: Int? = nil,
        staff: Int = 1,
        voice: Int = 1,
        handAssignment: ScoreHandAssignment = .unknown,
        fingerings: [ScoreFingering] = []
    ) {
        self.midiNote = midiNote
        self.velocity = velocity
        self.onTick = onTick
        self.offTick = offTick ?? onTick + ScoreTimebase.ticksPerQuarter
        self.staff = staff
        self.voice = voice
        self.handAssignment = handAssignment
        self.fingerings = fingerings
    }
}

func makeTestScorePerformancePlan(
    identity: PracticeSongIdentity = PracticeSongIdentity(songID: UUID(), scoreRevision: "test"),
    notes: [TestScorePerformanceNote],
    scoreContext: PreparedPracticeScoreContext = makeTestPreparedPracticeScoreContext(),
    tempoEvents: [ScorePerformanceTempoEvent] = [],
    controllerEvents: [ScorePerformanceControllerEvent] = [],
    annotations: [ScorePerformanceAnnotation] = []
) -> ScorePerformancePlan {
    let noteEvents = notes.enumerated().map { ordinal, note in
        let sourceID = ScoreSourceNoteID(
            partID: scoreContext.structuralPartID,
            sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1",
            staff: note.staff,
            voice: note.voice,
            sourceOrdinal: ordinal
        )
        let performedID = ScoreNoteOccurrenceID(sourceID: sourceID, occurrenceIndex: 0)
        return ScorePerformanceNoteEvent(
            id: ScorePerformanceNoteEventID(performedNoteID: performedID, generatedOrdinal: nil),
            sourceNoteID: sourceID,
            performedNoteID: performedID,
            contributingSourceNoteIDs: [sourceID],
            contributingPerformedNoteIDs: [performedID],
            purpose: .source,
            writtenOnTick: note.onTick,
            writtenOffTick: note.offTick,
            performedOnTick: note.onTick,
            performedOffTick: note.offTick,
            writtenPitch: nil,
            midiNote: note.midiNote,
            velocityResolution: ScorePerformanceVelocityResolution(
                baseVelocity: Int(note.velocity),
                curveVelocity: nil,
                articulationDelta: 0,
                unclampedVelocity: Int(note.velocity),
                velocity: note.velocity,
                usesGenericDynamicBaseline: false
            ),
            staff: note.staff,
            voice: note.voice,
            handAssignment: note.handAssignment,
            fingerings: note.fingerings,
            timingProvenance: []
        )
    }
    return ScorePerformancePlan(
        id: ScorePerformancePlanID(rawValue: "test:\(identity.songID.uuidString):\(identity.scoreRevision)"),
        sourceScoreIdentity: ScorePerformanceSourceIdentity(
            songID: identity.songID,
            scoreRevision: identity.scoreRevision,
            logicalInstrumentID: scoreContext.logicalInstrument.id
        ),
        order: ScorePerformanceOrderSelection(musicXMLOrder: scoreContext.orderSelection),
        resolution: ScorePerformanceTickResolution(ticksPerQuarter: ScoreTimebase.ticksPerQuarter),
        noteEvents: noteEvents,
        tempoEvents: tempoEvents,
        controllerEvents: controllerEvents,
        annotations: annotations,
        approximations: []
    )
}
