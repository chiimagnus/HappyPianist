import Foundation
@testable import MusicXML
import MusicCore
import PianoPerformance
import ScorePerformance
@testable import ScorePreparation

@concurrent
func prepareTestScorePerformance(
    songID: UUID,
    from scoreURL: URL,
    options: ScorePreparationOptions = .written,
    planning: PianoPerformancePlanningRequest? = nil,
    preparation: any ScorePreparationServiceProtocol = ScorePreparationService()
) async throws -> PreparedScorePerformance {
    let input = try await preparation.preparePerformanceSource(songID: songID, from: scoreURL, options: options)
    let assignments = PianoHandRouter().assignments(for: input.handRoutingInput)
    let facts = try input.preparePerformance(handAssignments: assignments)
    var plan = facts.performancePlan
    if let planning {
        guard options.interpretationProfile.id == ScorePhysicalKeyPlan.r1PhysicalOwnershipID else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        plan = try PianoPerformancePlanPreparation.prepare(plan, request: planning, writtenVoices: facts.writtenPlanningVoices)
    }
    return try facts.project(performancePlan: plan)
}

func makeTestPreparedScoreContext(
    sourceScore: MusicXMLScore? = nil,
    preparedScore: MusicXMLScore? = nil,
    handAssignments: [ScoreSourceNoteID: ScoreHandAssignment] = [:]
) -> PreparedScoreContext {
    let instrument = MusicXMLLogicalInstrument(
        id: "piano:P1",
        memberPartIDs: ["P1"],
        classification: .piano,
        evidence: [
            MusicXMLLogicalInstrumentEvidence(
                kind: .explicitPianoMetadata,
                partIDs: ["P1"]
            ),
        ]
    )
    let fallbackScore = MusicXMLScore(
        ticksPerQuarter: ScoreTimebase.ticksPerQuarter,
        partMetadata: [MusicXMLPartMetadata(partID: "P1", name: "Piano")],
        notes: []
    )
    let sourceScore = sourceScore ?? fallbackScore
    return PreparedScoreContext(
        sourceScore: sourceScore,
        preparedScore: preparedScore ?? sourceScore,
        logicalInstrument: instrument,
        structuralPartID: "P1",
        orderSelection: MusicXMLOrderSelection(requested: .written, applied: .written),
        handAssignments: handAssignments
    )
}
