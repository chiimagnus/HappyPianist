import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
import Testing

@Test
func fingeringSubstitutionAlternatesAndHiddenMarksRetainOccurrenceIdentity() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/fingering-notation.musicxml")
    let score = try MusicXMLParser().parse(fileURL: url)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = ScoreNotationProjection(plan: plan, sourceScore: score, performedScore: expanded)
    #expect(projection.sourceNotes.flatMap(\.fingerings).count == 7)
    #expect(projection.sourceNotes.flatMap { $0.appearance.fingeringAppearances.values }.filter { !$0.isPrintObjectVisible }.count == 1)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures,
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let marks = layout.marks.filter { $0.kind == .fingering }
    #expect(marks.count == 10)
    #expect(Set(marks.map(\.id)).count == 10)
    for text in ["1–2", "(3)", "4", "–5", "1"] {
        #expect(marks.filter { $0.text == text }.count == 2)
    }
    #expect(marks.filter { $0.text == "–5" }.allSatisfy { $0.placement == .below })
    #expect(marks.filter { $0.text == "4" }.allSatisfy { $0.placement == .above })
    let controlXML = try String(contentsOf: url, encoding: .utf8)
        .replacingOccurrences(of: " print-object=\"no\"", with: "")
    let control = try MusicXMLParser().parse(data: Data(controlXML.utf8))
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    #expect(makeTestScorePerformancePlan(from: controlExpanded).noteEvents == plan.noteEvents)
}
