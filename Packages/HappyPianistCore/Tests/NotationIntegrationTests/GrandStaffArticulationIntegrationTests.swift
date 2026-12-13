import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenArticulationsAndPausesSurviveRepeatsPlacementAndHiddenControl() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/articulation-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hiddenXML = xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">")
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let hiddenExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    #expect(source.notes.count == 48 && expanded.notes.count == 96)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let hiddenPlan = makeTestScorePerformancePlan(from: hiddenExpanded)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
    #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let hiddenProjection = try ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hiddenExpanded)
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 10_000, scrollTick: 0)
    let hiddenLayout = service.makeLayout(projection: hiddenProjection, measureSpans: hiddenExpanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 10_000, scrollTick: 0)
    func signs(_ layout: GrandStaffNotationLayout) -> [GrandStaffNotationMark] {
        layout.marks.filter { if case .articulation = $0.kind { true } else { false } }
    }
    #expect(signs(layout).count == 88)
    #expect(signs(hiddenLayout).isEmpty)
    #expect(signs(layout).filter { $0.placement == .above }.count == 44)
    #expect(signs(layout).filter { $0.placement == .below }.count == 44)
    #expect(Set(signs(layout).map(\.id)).count == 88)
}
