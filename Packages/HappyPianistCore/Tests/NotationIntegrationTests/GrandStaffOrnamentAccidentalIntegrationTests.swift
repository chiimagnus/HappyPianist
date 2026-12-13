import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenAccidentalMarksKeepOrnamentAndStandaloneSourceFacts() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/ornament-accidental-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let hiddenExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    #expect(source.notes.count == 4 && expanded.notes.count == 8)
    #expect(source.notes.map { $0.performanceNotations.filter { $0.kind == .accidentalMark }.count } == [4, 3, 1, 0])
    let plan = makeTestScorePerformancePlan(from: expanded)
    let hiddenPlan = makeTestScorePerformancePlan(from: hiddenExpanded)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
    #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.fallbacks.filter { $0.sourceKindToken == "accidental-mark" }.isEmpty)
    let note = source.notes[0]
    let declarations = note.performanceNotations.map(MusicXMLCoreMapping.performanceNotation)
    #expect(projection.sourceNotes[0].performanceNotations == declarations)
    let turn = try #require(declarations.first { $0.writtenOrnament?.shape == .glyph(.turn) }?.sourceID)
    let mordent = try #require(declarations.first { $0.writtenOrnament?.shape == .glyph(.mordent) }?.sourceID)
    let marks = declarations.compactMap(\.writtenAccidentalMark)
    #expect(marks.map(\.attachment) == [.ornament(turn), .ornament(turn), .ornament(mordent), .note])
    #expect(marks.map(\.accidental) == [.standard(.sharp), .standard(.flat), .standard(.natural), .standard(.doubleSharp)])
    #expect(marks[1].parenthesized && marks[2].bracketed && marks[3].size == .cue)
    #expect(Set(declarations.compactMap(\.sourceID)).count == declarations.count)
    let second = source.notes[1].performanceNotations.map(MusicXMLCoreMapping.performanceNotation)
    #expect(projection.sourceNotes[1].performanceNotations == second)
    let hiddenTurn = try #require(second.first { $0.writtenOrnament?.shape == .glyph(.turn) }?.sourceID)
    let trill = try #require(second.first { $0.writtenOrnament?.shape == .glyph(.trill) }?.sourceID)
    let secondMarks = second.compactMap(\.writtenAccidentalMark)
    #expect(secondMarks.map(\.attachment) == [.ornament(hiddenTurn), .ornament(hiddenTurn), .ornament(trill)])
    #expect(secondMarks.map(\.isPrintObjectVisible) == [false, false, true])
    let large = try #require(source.notes[2].performanceNotations.first.map(MusicXMLCoreMapping.performanceNotation)?.writtenAccidentalMark)
    #expect(large.attachment == .note && large.accidental == .standard(.quarterSharp) && large.size == .large)
    #expect(large.parenthesized && large.bracketed)
    let strippedXML = xml
        .replacingOccurrences(of: #"<accidental-mark placement="below" size="cue">double-sharp</accidental-mark>"#, with: "")
        .replacingOccurrences(of: #"<accidental-mark placement="above" size="large" parentheses="yes" bracket="yes">quarter-sharp</accidental-mark>"#, with: "")
    let stripped = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(strippedXML.utf8))
    let strippedExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: stripped)
    let strippedPlan = makeTestScorePerformancePlan(from: strippedExpanded)
    #expect(plan.noteEvents == strippedPlan.noteEvents)
    #expect(plan.tempoEvents == strippedPlan.tempoEvents)
    #expect(plan.controllerEvents == strippedPlan.controllerEvents)
    #expect(source.notes[0].performanceNotations.filter { $0.accidentalMarkAttachment != .note } == stripped.notes[0].performanceNotations)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let groups = layout.marks.compactMap(\.ornamentInk).filter { !$0.accidentals.isEmpty }
    let standalone = layout.marks.compactMap { mark -> GrandStaffAccidentalMarkInk? in
        if case let .accidentalMark(ink) = mark.kind { return ink }
        return nil
    }
    #expect(groups.count == 6)
    #expect(groups.flatMap(\.accidentals).count == 8)
    #expect(standalone.count == 4)
    #expect(Set(groups.flatMap(\.accidentals).compactMap { $0.ink.appearance.sourceID }).count == 4)
    #expect(Set(standalone.compactMap { $0.appearance.sourceID }).count == 2)
    #expect(layout.marks.filter { $0.measuredInkBounds != nil }.count == 10)
    let hiddenProjection = try ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hiddenExpanded)
    let hiddenLayout = service.makeLayout(projection: hiddenProjection, measureSpans: hiddenExpanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(hiddenLayout.marks.allSatisfy { $0.measuredInkBounds == nil })
    let staticLayout = service.makeLayout(projection: ScoreNotationProjection(sourceNotes: projection.sourceNotes),
        measureSpans: source.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(staticLayout.marks.compactMap(\.ornamentInk).filter { !$0.accidentals.isEmpty }.count == 3)
}
