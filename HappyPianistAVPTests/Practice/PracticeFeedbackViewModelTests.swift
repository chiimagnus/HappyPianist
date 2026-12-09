import Foundation
import MusicCore
@testable import MusicXML
import Diagnostics
@testable import Practice
@testable import HappyPianistAVP
import Testing

@Test @MainActor
func feedbackViewModelReplacesAndCancelsCue() {
    let viewModel = PracticeFeedbackViewModel(sleeper: NeverFeedbackSleeper())
    let event = PracticeFeedbackEvent(
        sequence: 1,
        sourceMeasureID: nil,
        kind: .roundSummaryReady
    )
    viewModel.present(event)
    #expect(viewModel.cue == event)
    viewModel.cancel()
    #expect(viewModel.cue == nil)
}

@Test @MainActor
func feedbackViewModelPresentsNeutralHandAndFingeringSources() throws {
    let viewModel = PracticeFeedbackViewModel(sleeper: NeverFeedbackSleeper())
    let event = PracticeFeedbackEvent(
        sequence: 1,
        sourceMeasureID: nil,
        kind: .roundSummaryReady
    )
    let issue = MusicalIssue(
        kind: .pitch,
        scoreRange: 0 ..< 480,
        dimensionResults: [PerformanceAssessmentDimensionResult(
            dimension: .exactPitch,
            outcome: .incorrect,
            evidenceStatus: .observed,
            sampleCount: 1,
            confidence: 0.8,
            evidence: []
        )],
        confidence: 0.8,
        provenance: MusicalIssueProvenance(
            planID: ScorePerformancePlanID(rawValue: "plan"),
            sourceGeneration: 1,
            rubricVersion: .capabilityAware
        )
    )
    let action = CoachingAction(
        kind: .pitchAccuracy,
        scoreRange: issue.scoreRange,
        tempoRatio: 0.7,
        handFocus: ScoreHandAssignment(hand: .right, provenance: .heuristic, confidence: 0.8),
        fingerings: [
            ScoreFingering(text: "1", hand: .right, provenance: .score),
            ScoreFingering(text: "2", hand: .right, provenance: .teacher),
        ],
        voiceFocus: CoachingVoiceFocus(partID: "P1", staff: 1, voice: 2),
        repeatCount: 1,
        referenceUse: .score,
        completionCondition: CoachingCompletionCondition(
            target: .dimensionOutcome(dimension: .exactPitch, outcome: .correct)
        )
    )

    viewModel.present(event, coachingDecision: CoachingDecision(issue: issue, action: action))

    let presentation = try #require(viewModel.coachingPresentation)
    #expect(presentation.actionLabel.localizedStandardContains("确认音高"))
    #expect(presentation.actionLabel.localizedStandardContains("速度不高于 70%"))
    #expect(presentation.actionLabel.localizedStandardContains("重复 1 次"))
    #expect(presentation.fingeringText == "1–2")
    #expect(presentation.sourceLabel?.localizedStandardContains("推测") == true)
    #expect(presentation.sourceLabel?.localizedStandardContains("原谱") == true)
    #expect(presentation.sourceLabel?.localizedStandardContains("教师") == true)
    #expect(presentation.sourceLabel?.localizedStandardContains("声部 2") == true)
    #expect(presentation.sourceLabel?.localizedStandardContains("当前谱面") == true)
    viewModel.cancel()
    #expect(viewModel.coachingPresentation == nil)
}

@Test @MainActor
func coachingDecisionClearsOnGenerationSkipAndSceneInvalidation() {
    let viewModel = ARGuideViewModel(
        appState: AppState(),
        practiceSetupState: PracticeSetupState()
    )
    let event = PracticeFeedbackEvent(
        sequence: 1,
        sourceMeasureID: nil,
        kind: .roundSummaryReady
    )
    let decision = feedbackDecision(
        source: ScoreSourceMeasureID(partID: "P1", sourceMeasureIndex: 0)
    )
    viewModel.practiceSessionViewModel.currentCoachingDecision = decision
    viewModel.practiceSessionViewModel.enqueueSessionRecorderEvent(.resetAnalysis)
    #expect(viewModel.practiceSessionViewModel.currentCoachingDecision == nil)

    viewModel.practiceSessionViewModel.currentCoachingDecision = decision
    viewModel.practiceSessionViewModel.skipCoachingDecisionAndContinue()
    #expect(viewModel.practiceSessionViewModel.currentCoachingDecision == nil)

    viewModel.practiceFeedbackViewModel.present(event)
    viewModel.practiceSessionViewModel.latestFeedbackEvent = event
    viewModel.practiceSessionViewModel.currentCoachingDecision = decision

    viewModel.invalidatePracticeFeedbackPresentation()

    #expect(viewModel.practiceFeedbackViewModel.cue == nil)
    #expect(viewModel.practiceSessionViewModel.latestFeedbackEvent == nil)
    #expect(viewModel.practiceSessionViewModel.currentCoachingDecision == nil)
}

private struct NeverFeedbackSleeper: SleeperProtocol {
    func sleep(for _: Duration) async throws {
        try await Task.sleep(for: .seconds(60))
    }
}
