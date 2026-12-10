import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
import Testing

@Test
func tupletDisplayCountsAreIndependentOfPerformedRatio() throws {
    let score = try MusicXMLParser().parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/tuplet-notation.musicxml"))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = ScoreNotationProjection(plan: plan, sourceScore: score, performedScore: expanded)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures, viewportWidthStaffSpaces: 2_000, scrollTick: 0)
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
    #expect(start.actual == ScoreTupletPortion(numberToken: "5", typeToken: "16th", dotCount: 1))
    #expect(start.normal == ScoreTupletPortion(numberToken: "4", typeToken: "eighth"))
    #expect(projection.sourceNotes[3].tuplets == score.notes[3].tuplets)
    let control = try MusicXMLParser().parse(data: Data(String(contentsOf: testFixtureURL(
        "NotationFidelity/ReferenceScores/tuplet-notation.musicxml"), encoding: .utf8)
        .replacingOccurrences(of: "show-number=\"both\" show-type=\"both\"", with: "show-number=\"actual\" show-type=\"none\"").utf8))
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    #expect(makeTestScorePerformancePlan(from: controlExpanded).noteEvents == plan.noteEvents)
    #expect(score.notes.allSatisfy { $0.writtenRhythm?.timeModification?.actualNotes == 3 })
    #expect(score.notes.allSatisfy { $0.writtenRhythm?.timeModification?.normalNotes == 2 })
    #expect(plan.noteEvents.count == 12)
}
