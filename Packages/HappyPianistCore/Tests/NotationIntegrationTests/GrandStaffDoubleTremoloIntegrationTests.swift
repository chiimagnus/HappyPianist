import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func doubleTremolosRetainSourcePairsAcrossStavesAndRepeats() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/double-tremolo-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hiddenXML = xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">")
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let hiddenExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    #expect(source.notes.count == 8 && expanded.notes.count == 16)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let hiddenPlan = makeTestScorePerformancePlan(from: hiddenExpanded)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
    #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.sourceNotes.flatMap(\.performanceNotations).filter { $0.kind == .tremolo }.count == 8)
    #expect(projection.fallbacks.filter { $0.sourceKindToken == "tremolo" }.isEmpty)
    let pairing = projection.doubleTremoloPairing
    #expect(pairing.spans.count == 4)
    #expect(pairing.occurrences.count == 8)
    #expect(pairing.invalidEndpoints.isEmpty && pairing.unpairedChordOccurrences.isEmpty)
    #expect(pairing.spans.map(\.strokes) == [2, 3, 2, 1])
    #expect(Set(pairing.spans.flatMap { $0.startEndpoints + $0.stopEndpoints }.compactMap { $0.notation.sourceID }).count == 8)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(layout.doubleTremolos.count == 8)
    #expect(layout.doubleTremolos.map(\.strokes) == [2, 3, 2, 1, 2, 3, 2, 1])
    #expect(layout.doubleTremolos.filter { $0.start.staffAnchor.staffNumbers != $0.end.staffAnchor.staffNumbers }.count == 4)
    #expect(layout.chords.filter { $0.doubleTremoloStrokes > 0 }.count == 16)
    for segment in layout.doubleTremolos {
        let centerTick = Double(segment.occurrence.startTick + segment.occurrence.stopTick) / 2
        let narrow = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 0.5, scrollTick: centerTick)
        let clipped = try #require(narrow.doubleTremolos.first { $0.occurrence == segment.occurrence })
        let range = try #require(clipped.visibleXRange)
        #expect(range.upperBound - range.lowerBound <= 1.000001)
        #expect(clipped.strokes == segment.strokes)
        #expect(clipped.start.y.isFinite && clipped.end.y.isFinite)
        let sourceGeometry = segment.geometry(topY: { anchor in Double(anchor.y { $0.staff == 1 ? 0 : CGFloat(12) }) })
        let clippedGeometry = clipped.geometry(topY: { anchor in Double(anchor.y { $0.staff == 1 ? 0 : CGFloat(12) }) })
        #expect(abs(sourceGeometry.slope) <= 0.35000001)
        #expect(abs(sourceGeometry.slope - clippedGeometry.slope) < 1e-8)
        #expect(abs(sourceGeometry.startStemExtension - clippedGeometry.startStemExtension) < 1e-8)
        #expect(abs(sourceGeometry.endStemExtension - clippedGeometry.endStemExtension) < 1e-8)
    }
    let hiddenProjection = try ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hiddenExpanded)
    #expect(hiddenProjection.doubleTremoloPairing.spans.count == 4)
    #expect(hiddenProjection.doubleTremoloPairing.spans.allSatisfy { !$0.isVisible })
    let hiddenLayout = service.makeLayout(projection: hiddenProjection, measureSpans: hiddenExpanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(hiddenLayout.doubleTremolos.isEmpty)
    #expect(hiddenLayout.chords.allSatisfy { $0.doubleTremoloStrokes == 0 })
    let staticProjection = ScoreNotationProjection(sourceNotes: projection.sourceNotes,
        doubleTremoloSpans: pairing.spans, invalidDoubleTremoloEndpoints: pairing.invalidEndpoints)
    #expect(staticProjection.doubleTremoloPairing.occurrences.count == 4)
    let staticLayout = service.makeLayout(projection: staticProjection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(staticLayout.doubleTremolos.count == 4)
}
