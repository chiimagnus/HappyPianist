import Foundation
import MusicCore
import ScorePerformance
import HappyPianistTestFixtures
@testable import MusicXML
@testable import ScorePreparation

func makeTestScorePerformancePlan(
    from score: MusicXMLScore,
    expressivity: MusicXMLExpressivityOptions = MusicXMLExpressivityOptions(),
    handAssignments: [ScoreSourceNoteID: ScoreHandAssignment] = [:],
    performanceTimingEnabled: Bool = false
) -> ScorePerformancePlan {
    // ponytail: fixtures are single logical pianos; multi-instrument cases must provide an explicit plan.
    let memberPartIDs = Set(score.notes.map(\.partID)).sorted()
    let logicalInstrument = MusicXMLLogicalInstrument(
        id: "test-piano",
        memberPartIDs: memberPartIDs,
        classification: .piano,
        evidence: []
    )
    let timingSchedule: ScoreTimingSchedule
    do {
        timingSchedule = try ScoreTimingScheduleBuilder().build(
            notes: score.notes,
            performanceTimingEnabled: performanceTimingEnabled,
            graceEnabled: expressivity.graceEnabled,
            logicalInstruments: [logicalInstrument],
            arpeggiateEnabled: expressivity.arpeggiateEnabled
        )
    } catch {
        preconditionFailure("Invalid performance fixture timing: \(error)")
    }
    let wordsSemantics = expressivity.wordsSemanticsEnabled
        ? MusicXMLWordsSemanticsInterpreter().interpret(
            wordsEvents: score.wordsEvents,
            tempoEvents: score.tempoEvents
        )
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
        velocityResolver: MusicXMLVelocityResolver(
            dynamicEvents: score.dynamicEvents,
            wedgeEvents: score.wedgeEvents,
            wedgeEnabled: expressivity.wedgeEnabled
        ),
        expressivity: expressivity,
        handAssignments: handAssignments,
        tempoMap: MusicXMLTempoAdapter.makeMap(
            tempoEvents: score.tempoEvents + (wordsSemantics?.derivedTempoEvents ?? []),
            tempoRamps: wordsSemantics?.derivedTempoRamps ?? [],
            partID: memberPartIDs.first
        ),
        pedalTimeline: MusicXMLPedalTimeline(
            events: score.pedalEvents + (wordsSemantics?.derivedPedalEvents ?? [])
        ),
        tempoAnnotations: wordsSemantics?.tempoAnnotations ?? [],
        fermataTimeline: expressivity.fermataEnabled
            ? MusicXMLFermataTimeline(fermataEvents: score.fermataEvents, notes: score.notes)
            : nil
    )
}

// These helpers only copy immutable Core values. The individual fixture declares
// its independent performed MIDI values; they do not change or reinterpret the SDK source.
func notationTestEvent(_ event: ScorePerformanceNoteEvent, midiNote: Int) -> ScorePerformanceNoteEvent {
    ScorePerformanceNoteEvent(
        id: event.id, sourceNoteID: event.sourceNoteID, performedNoteID: event.performedNoteID,
        contributingSourceNoteIDs: event.contributingSourceNoteIDs,
        contributingPerformedNoteIDs: event.contributingPerformedNoteIDs, purpose: event.purpose,
        writtenOnTick: event.writtenOnTick, writtenOffTick: event.writtenOffTick,
        performedOnTick: event.performedOnTick, performedOffTick: event.performedOffTick,
        writtenPitch: event.writtenPitch, midiNote: midiNote,
        velocityResolution: event.velocityResolution, staff: event.staff, voice: event.voice,
        handAssignment: event.handAssignment, fingerings: event.fingerings,
        timingProvenance: event.timingProvenance
    )
}

func notationTestPlan(_ plan: ScorePerformancePlan, events: [ScorePerformanceNoteEvent]) -> ScorePerformancePlan {
    ScorePerformancePlan(
        id: plan.id, sourceScoreIdentity: plan.sourceScoreIdentity, order: plan.order, resolution: plan.resolution,
        noteEvents: events, tempoEvents: plan.tempoEvents, controllerEvents: plan.controllerEvents,
        annotations: plan.annotations, approximations: plan.approximations, physicalKeyPlan: plan.physicalKeyPlan
    )
}

func testFixtureURL(_ name: String) -> URL {
    HappyPianistTestFixtures.url(named: name)
}

// SwiftPM child processes on macOS may resolve Foundation's temporary
// directory independently of TMPDIR. The shard runner owns this directory.
let notationTestTemporaryDirectory = ProcessInfo.processInfo.environment["NOTATION_TEST_TEMP_DIRECTORY"]
    .map { URL(filePath: $0, directoryHint: .isDirectory) }
    ?? FileManager.default.temporaryDirectory
