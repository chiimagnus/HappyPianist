import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func extendedPointOrnamentsKeepExplicitGlyphAndSourceIdentity() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/extended-point-ornament-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expected: [UInt32] = [0xE5BD, 0xE56E, 0xE56E, 0xE56F, 0xE587, 0xE566, 0xE567, 0xE568, 0xE569, 0xE56A, 0xE56B, 0xE56C, 0xE56D, 0xE56E, 0xE56F, 0xE582, 0xE584, 0xE587, 0xE588, 0xE589, 0xE5B0, 0xE5B1, 0xE5B2, 0xE5B3, 0xE5B4, 0xE5B5, 0xE5B6, 0xE5B7, 0xE5B8, 0xE5B9, 0xE5BA, 0xE5BB, 0xE5BC, 0xE5BD, 0xE5BE, 0xE5BF, 0xE5C0, 0xE5C1, 0xE5C2, 0xE5C3, 0xE5C4, 0xE5C5, 0xE5C6, 0xE5C7, 0xE5C8]
    #expect(source.notes.count == expected.count + 1)
    let signs = source.notes.compactMap { $0.performanceNotations.first }
    #expect(signs.count == source.notes.count)
    #expect(Set(signs.compactMap(\.sourceID)).count == signs.count)
    #expect(signs.dropLast().allSatisfy { MusicXMLCoreMapping.performanceNotation($0).writtenOrnament != nil })
    #expect(signs.last.map(MusicXMLCoreMapping.performanceNotation)?.writtenOrnament == nil)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let hiddenExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    #expect(expanded.notes.count == 2 * source.notes.count)
    #expect(expanded.notes.map(\.performanceNotations) == source.notes.map(\.performanceNotations) + source.notes.map(\.performanceNotations))
    let plan = makeTestScorePerformancePlan(from: expanded)
    let hiddenPlan = makeTestScorePerformancePlan(from: hiddenExpanded)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
    #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let unsupported = projection.fallbacks.filter { $0.reason == .unsupportedPerformanceNotation }
    #expect(Set(unsupported.compactMap(\.sourceNotationID)) == Set(signs.suffix(1).compactMap(\.sourceID).map(MusicXMLCoreMapping.notationID)))
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 20_000, scrollTick: 0)
    let marks = layout.marks.filter { if case .ornament = $0.kind { true } else { false } }
    #expect(marks.compactMap { $0.glyphToken?.smuflCodePoint } == expected + expected)
    #expect(Set(marks.map(\.id)).count == marks.count)
    #expect(marks.prefix(expected.count).map(\.placement) == expected.indices.map { $0.isMultiple(of: 2) ? .above : .below })
    let hiddenProjection = try ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hiddenExpanded)
    let hiddenLayout = service.makeLayout(projection: hiddenProjection, measureSpans: hiddenExpanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 20_000, scrollTick: 0)
    #expect(hiddenLayout.marks.allSatisfy { if case .ornament = $0.kind { false } else { true } })
}
