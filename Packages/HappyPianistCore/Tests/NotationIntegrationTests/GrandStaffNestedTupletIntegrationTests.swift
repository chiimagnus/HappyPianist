import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func nestedTupletHierarchyIsIndependentOfViewportAndSourceNumber() throws {
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/nested-tuplet-notation.musicxml"))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    #expect(source.notes.count == 27)
    #expect(expanded.notes.count == 54)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
    let full = service.makeLayout(prepared: prepared,
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(full.tuplets.count == 16)
    let outer = full.tuplets.filter { $0.numberToken == "7" }
    #expect(outer.count == 4)
    #expect(outer.map(\.nestingLevel) == [1, 0, 1, 0])
    #expect(outer.allSatisfy { $0.display.actual.number == 5 })
    let inner = full.tuplets.filter { $0.numberToken == "2" || $0.numberToken == "4" }
    #expect(inner.count == 12)
    #expect(inner.allSatisfy { $0.nestingLevel == 0 && $0.display.actual.number == 3 })
    #expect(inner.filter { $0.placement == .below }.count == 4)
    let levels = Dictionary(uniqueKeysWithValues: full.tuplets.map { ($0.id, $0.nestingLevel) })
    var clippedOnBothSides = false
    var observed = Set<String>()
    for occurrence in projection.performedOccurrences {
        for width in [2.0, 5.0, 12.0, 24.0] {
            let viewport = service.makeLayout(prepared: prepared,
                viewportWidthStaffSpaces: width, scrollTick: Double(occurrence.writtenOnTick))
            for tuplet in viewport.tuplets {
                #expect(tuplet.nestingLevel == levels[tuplet.id])
                observed.insert(tuplet.id)
                if tuplet.continuesFromPrevious && tuplet.continuesToNext { clippedOnBothSides = true }
            }
        }
    }
    #expect(clippedOnBothSides)
    #expect(observed == Set(levels.keys))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(String(contentsOf: testFixtureURL(
        "NotationFidelity/ReferenceScores/nested-tuplet-notation.musicxml"), encoding: .utf8)
        .replacingOccurrences(of: "<tuplet\\s[^>]*?/>|<tuplet\\s[^>]*>[\\s\\S]*?</tuplet>", with: "", options: .regularExpression).utf8))
    #expect(control.notes.count == source.notes.count)
    #expect(control.measures.count == source.measures.count)
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    #expect(makeTestScorePerformancePlan(from: controlExpanded).noteEvents == plan.noteEvents)
}
