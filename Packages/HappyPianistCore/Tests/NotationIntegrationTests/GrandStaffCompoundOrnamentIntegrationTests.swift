import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func compoundOrnamentsKeepWrittenModifiersAndDelayedAnchorsAcrossRepeats() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/compound-ornament-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let hiddenExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    let signs = source.notes.compactMap { $0.performanceNotations.first }
    #expect(signs.count == 44)
    #expect(signs.allSatisfy { MusicXMLCoreMapping.performanceNotation($0).writtenOrnament != nil })
    #expect(Set(signs.compactMap(\.sourceID)).count == signs.count)
    #expect(expanded.notes.count == 176)
    #expect(expanded.notes.map(\.performanceNotations) == source.notes.map(\.performanceNotations) + source.notes.map(\.performanceNotations))
    let plan = makeTestScorePerformancePlan(from: expanded)
    let hiddenPlan = makeTestScorePerformancePlan(from: hiddenExpanded)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
    #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.fallbacks.allSatisfy { $0.reason != .unsupportedPerformanceNotation })
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 20_000, scrollTick: 0)
    let marks = layout.marks.filter { if case .ornament = $0.kind { true } else { false } }
    #expect(marks.count == 88)
    #expect(Set(marks.map(\.id)).count == marks.count)
    #expect(marks.compactMap(\.ornamentInk).filter { $0.glyphs.count > 1 }.count == 64)
    #expect(marks.compactMap(\.ornamentInk).filter { $0.glyphs.contains { $0.reflectedHorizontally } }.count == 4)
    let combinedAccidentals = marks.compactMap(\.ornamentInk).flatMap(\.accidentals)
    #expect(combinedAccidentals.count == 2)
    #expect(combinedAccidentals.allSatisfy { $0.ink.appearance.accidental == .standard(.sharp) })
    let items = Dictionary(uniqueKeysWithValues: layout.items.map { ($0.id, $0) })
    let delayed = marks.filter { mark in
        guard let owner = mark.attachedItemID.flatMap({ items[$0] }) else { return false }
        return mark.tick > owner.tick
    }
    #expect(delayed.count == 8)
    for mark in delayed {
        let owner = try #require(mark.attachedItemID.flatMap { items[$0] })
        #expect(mark.tick == owner.tick + owner.durationTicks / 2)
        #expect(mark.xPosition > owner.xPosition)
    }
    let hiddenProjection = try ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hiddenExpanded)
    let hiddenLayout = service.makeLayout(projection: hiddenProjection, measureSpans: hiddenExpanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 20_000, scrollTick: 0)
    #expect(hiddenLayout.marks.allSatisfy { if case .ornament = $0.kind { false } else { true } })
}
