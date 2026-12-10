import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
import Testing

@Test
func printoutControlsSuppressOnlyRequestedComponentsAcrossRepeats() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/printout-notation.musicxml"), encoding: .utf8)
    let controlXML = xml.replacingOccurrences(of: "print-dot=\"no\"", with: "print-dot=\"yes\"")
        .replacingOccurrences(of: "print-leger=\"no\"", with: "print-leger=\"yes\"")
    let parser = MusicXMLParser()
    let source = try parser.parse(data: Data(xml.utf8))
    let control = try parser.parse(data: Data(controlXML.utf8))
    let expander = MusicXMLStructureExpander()
    let expanded = expander.expandRepeatAndEndingIfPossible(score: source)
    let expandedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: expandedControl)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(source.notes.map(\.writtenRhythm) == control.notes.map(\.writtenRhythm))
    #expect(source.notes.map { $0.appearance.noteAttributes["print-dot"] } == ["no", "no", nil, nil, nil])
    #expect(source.notes.map { $0.appearance.noteAttributes["print-leger"] } == ["no", nil, nil, "no", "no"])
    #expect(expanded.notes.map(\.appearance) == source.notes.map(\.appearance) + source.notes.map(\.appearance))
    let projection = ScoreNotationProjection(plan: plan, sourceScore: source, performedScore: expanded)
    let controlProjection = ScoreNotationProjection(plan: controlPlan, sourceScore: control, performedScore: expandedControl)
    #expect(projection.sourceNotes.map(\.appearance) == source.notes.map(\.appearance))
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures,
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    let positive = service.makeLayout(projection: controlProjection, measureSpans: expandedControl.measures,
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    #expect(layout.items.count == 6 && layout.rests.count == 4)
    #expect(layout.items.map(\.id) == positive.items.map(\.id))
    #expect(layout.items.map(\.staffStep) == positive.items.map(\.staffStep))
    #expect(layout.items.map(\.dotCount) == [0, 0, 0, 0, 0, 0])
    #expect(positive.items.map(\.dotCount) == [2, 0, 0, 2, 0, 0])
    #expect(layout.rests.map(\.dotCount) == [0, 0, 0, 0])
    #expect(positive.rests.map(\.dotCount) == [2, 0, 2, 0])
    let singleTicks = Set(layout.items.filter { item in
        layout.items.filter { $0.tick == item.tick }.count == 1
    }.map(\.tick))
    #expect(layout.ledgerLines.allSatisfy { !singleTicks.contains($0.tick) })
    #expect(layout.ledgerLines.count == 4)
    #expect(layout.ledgerLines.allSatisfy { $0.staffStep <= 12 })
    #expect(positive.ledgerLines.count == 10)
    #expect(layout.rests.filter(\.isMeasureRest).allSatisfy { $0.glyphToken == .restWholeLegerLine })
    #expect(layout.rests.map(\.glyphToken) == positive.rests.map(\.glyphToken))
}
