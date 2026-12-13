import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func noteLinesPreserveEndpointsAndPlaybackAcrossRepeats() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/note-line-notation.musicxml"), encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<notations>", with: "<notations print-object=\"no\">").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let hiddenExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    let lines = source.notes.flatMap(\.performanceNotations).filter { ["glissando", "slide", "wavy-line"].contains($0.rawElementToken) }
    #expect(lines.count == 10)
    #expect(Set(lines.compactMap(\.sourceID)).count == lines.count)
    #expect(expanded.notes.count == 8)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let hiddenPlan = makeTestScorePerformancePlan(from: hiddenExpanded)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    #expect(plan.tempoEvents == hiddenPlan.tempoEvents)
    #expect(plan.controllerEvents == hiddenPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.fallbacks.isEmpty)
    let pairing = projection.noteLinePairing
    #expect(pairing.spans.count == 4)
    #expect(pairing.occurrences.count == 8)
    #expect(pairing.invalidEndpoints.isEmpty && pairing.unpairedVisits.isEmpty)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
    let drawn = prepared.noteLines
    #expect(drawn.count == 12)
    #expect(drawn.filter { $0.kind == .glissando }.count == 4)
    #expect(drawn.filter { $0.kind == .slide }.count == 2)
    #expect(drawn.filter { $0.kind == .wavyLine }.count == 6)
    #expect(drawn.filter { $0.kind == .slide }.allSatisfy {
        $0.appearance.lineType == .dashed && $0.appearance.dashLength == 0.8
            && $0.appearance.spaceLength == 0.4 && $0.start.staffBlend == 0 && $0.end.staffBlend == 1
            && $0.label?.text == "slide"
    })
    #expect(drawn.filter { $0.kind == .glissando && $0.appearance.lineType == .wavy }.allSatisfy {
        $0.wave?.tile == .wiggleGlissando && $0.appearance.argb == 0xFFC03020 && $0.label?.text == "gliss."
    })
    #expect(drawn.filter { $0.kind == .glissando && $0.appearance.lineType == .dotted }.count == 2)
    #expect(drawn.filter { $0.kind == .wavyLine }.allSatisfy { $0.wave?.tile == .wiggleTrill })
    let q = ScoreTimebase.ticksPerQuarter
    #expect(drawn.filter { $0.kind == .wavyLine }.map(\.startTick) == [0, q, 2*q, 4*q, 5*q, 6*q])
    let full = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 1000, scrollTick: Double(4*q))
    #expect(full.noteLines.count == 12)
    for tick in [q/2, q + q/2, 2*q + q/2, 4*q + q/2, 5*q + q/2, 6*q + q/2] {
        let clipped = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 1,
            scrollTick: Double(tick))
        #expect(!clipped.noteLines.isEmpty)
        #expect(clipped.noteLines.allSatisfy {
            $0.start.x >= 0 && $0.end.x <= 1 + 1e-9 && $0.phase >= 0 && $0.sourceWidth >= $0.end.x - $0.start.x
        })
    }
    let hiddenProjection = try ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hiddenExpanded)
    #expect(hiddenProjection.noteLinePairing.spans.count == 4)
    #expect(service.prepare(input: .init(projection: hiddenProjection,
        measureSpans: hiddenExpanded.measures.map(MusicXMLCoreMapping.measure))).noteLines.isEmpty)
}
