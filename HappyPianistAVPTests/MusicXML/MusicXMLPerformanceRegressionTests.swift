import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import Practice
@testable import HappyPianistAVP
import Testing

@Test
@MainActor
func realScorePerformanceTimelineKeepsNoteOnAndGuideSynchronized() throws {
    let model = try makeAutoplayRegressionModel()
    let firstTrigger = try #require(model.guides.first { $0.kind == .trigger })
    let firstTriggeredNote = try #require(firstTrigger.triggeredNotes.first)

    let firstNoteOn = try #require(model.timeline.events.first { event in
        if case let .noteOn(midi, _) = event.kind {
            return midi == firstTriggeredNote.midiNote
        }
        return false
    })
    let firstGuideAdvance = try #require(model.timeline.events.first { event in
        if case let .advanceGuide(_, guideID) = event.kind {
            return guideID == firstTrigger.id
        }
        return false
    })

    #expect(firstNoteOn.tick == firstTriggeredNote.onTick)
    #expect(firstNoteOn.tick == firstTrigger.tick)
    #expect(firstGuideAdvance.tick == firstNoteOn.tick)
    #expect(model.score.wordsEvents.contains { $0.text == "rit." })
    #expect(model.score.notes.contains { $0.attackTicks != nil && $0.releaseTicks != nil })
    #expect(model.score.notes.contains { $0.articulations.contains(.staccato) })
    #expect(model.score.fermataEvents.isEmpty == false)
}

private struct AutoplayRegressionModel {
    let score: MusicXMLScore
    let plan: ScorePerformancePlan
    let guides: [PianoHighlightGuide]
    let timeline: AutoplayPerformanceTimeline
}

@MainActor
private func makeAutoplayRegressionModel() throws -> AutoplayRegressionModel {
    let fixture = try PianoPerformanceFixtureLoader().fixture(id: "musicxml-autoplay-regression")

    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: fixture.url)
    let expressivity = MusicXMLRealisticPlaybackDefaults.expressivityOptions
    let plan = makeTestScorePerformancePlan(from: score, expressivity: expressivity)
    let buildResult = PracticeStepBuilder().buildSteps(from: plan)
    let wordsSemantics = MusicXMLWordsSemanticsInterpreter().interpret(
        wordsEvents: score.wordsEvents,
        tempoEvents: score.tempoEvents
    )
    let tempoMap = MusicXMLTempoMap(
        tempoEvents: score.tempoEvents + wordsSemantics.derivedTempoEvents,
        tempoRamps: wordsSemantics.derivedTempoRamps,
        partID: "P1"
    )
    let guides = PianoHighlightGuideBuilderService().buildGuides(plan: plan)
    let timeline = AutoplayPerformanceTimeline.build(
        plan: plan,
        guideProjection: guides,
        stepProjection: buildResult.steps,
        tempoMap: tempoMap,
        practiceHandMode: .both
    )

    return AutoplayRegressionModel(
        score: score,
        plan: plan,
        guides: guides,
        timeline: timeline
    )
}
