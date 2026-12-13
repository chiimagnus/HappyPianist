import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func measuredAndUnmeasuredSingleTremolosKeepWrittenIdentityWithoutChangingPlayback() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/single-tremolo-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hidden = xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">")
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hidden.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    #expect(source.notes.count == 21 && expanded.notes.count == 42)
    #expect(control.notes.count == source.notes.count)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: controlExpanded)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let marks = projection.sourceNotes.flatMap(\.performanceNotations).filter { $0.kind == .tremolo }
    #expect(marks.count == 21)
    #expect(Set(marks.compactMap(\.sourceID)).count == 21)
    #expect(marks.filter(\.isPrintObjectVisible).count == 20)
    #expect(projection.fallbacks.filter { $0.sourceKindToken == "tremolo" }.isEmpty)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: []))
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 10_000, scrollTick: 0)
    let signs = layout.chords.flatMap(\.singleTremolos)
    #expect(signs.count == 38)
    let ids = signs.flatMap(\.sourceIDs)
    #expect(Set(ids).count == 19)
    #expect(Dictionary(grouping: ids, by: { $0 }).values.allSatisfy { $0.count == 2 })
    for count in 1...8 {
        #expect(signs.contains { $0.symbol == .measured(strokes: count) })
    }
    #expect(layout.chords.filter { !$0.stem.isVisible && !$0.singleTremolos.isEmpty }.count == 2)
    let beamedIDs = Set(layout.beams.flatMap(\.chordIDs))
    #expect(layout.chords.filter { beamedIDs.contains($0.id) && !$0.singleTremolos.isEmpty }.count == 16)
    #expect(prepared.tremoloHeadroomStaffSpaces > 6)
    let controlProjection = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: controlPlan, sourceScore: control, performedScore: controlExpanded)
    let hiddenLayout = service.makeLayout(projection: controlProjection, viewportWidthStaffSpaces: 10_000, scrollTick: 0)
    #expect(hiddenLayout.chords.flatMap(\.singleTremolos).isEmpty)
}
