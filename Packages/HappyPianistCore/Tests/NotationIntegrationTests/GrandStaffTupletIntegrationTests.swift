import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func tupletDisplayCountsAreIndependentOfPerformedRatio() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/tuplet-notation.musicxml"))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(layout.tuplets.count == 4)
    #expect(layout.tuplets.map(\.displayNumber) == [nil, 5, nil, 5])
    #expect(layout.tuplets.map { $0.display.normal.number } == [nil, 4, nil, 4])
    #expect(layout.tuplets.map { $0.display.actual.noteType } == [nil, .sixteenth, nil, .sixteenth])
    #expect(layout.tuplets.map { $0.display.actual.dotCount } == [0, 1, 0, 1])
    #expect(layout.tuplets.map { $0.display.normal.noteType } == [nil, .eighth, nil, .eighth])
    #expect(Set(layout.tuplets.map(\.id)).count == 4)
    let start = try #require(score.notes[3].tuplets.first)
    #expect(start.showNumberToken == "both")
    #expect(start.showTypeToken == "both")
    #expect(start.actual.map(MusicXMLCoreMapping.tupletPortion) == ScoreTupletPortion(number: 5, noteType: .sixteenth, dotCount: 1))
    #expect(start.actual?.numberToken == "5" && start.actual?.typeToken == "16th")
    #expect(start.normal.map(MusicXMLCoreMapping.tupletPortion) == ScoreTupletPortion(number: 4, noteType: .eighth))
    #expect(start.normal?.numberToken == "4" && start.normal?.typeToken == "eighth")
    #expect(projection.sourceNotes[3].tuplets == score.notes[3].tuplets.map(MusicXMLCoreMapping.tuplet))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(String(contentsOf: testFixtureURL(
        "NotationFidelity/ReferenceScores/tuplet-notation.musicxml"), encoding: .utf8)
        .replacingOccurrences(of: "show-number=\"both\" show-type=\"both\"", with: "show-number=\"actual\" show-type=\"none\"").utf8))
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    #expect(makeTestScorePerformancePlan(from: controlExpanded).noteEvents == plan.noteEvents)
    #expect(score.notes.allSatisfy { $0.writtenRhythm?.timeModification?.actualNotes == 3 })
    #expect(score.notes.allSatisfy { $0.writtenRhythm?.timeModification?.normalNotes == 2 })
    #expect(plan.noteEvents.count == 12)
}
