import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func nonArpeggiatePairsRetainWrittenIdentityAcrossStavesAndRepeats() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/non-arpeggiate-notation.musicxml")
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: url)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
    let endpoints = projection.sourceNotes.flatMap(\.appearance.nonArpeggiates)
    #expect(endpoints.count == 9)
    #expect(Set(endpoints.map(\.sourceID)).count == 9)
    #expect(endpoints.filter { !$0.isPrintObjectVisible }.count == 1)
    #expect(projection.nonArpeggiatePairing.spans.count == 4)
    #expect(projection.nonArpeggiatePairing.invalidEndpoints.count == 1)
    #expect(projection.fallbacks.filter { $0.reason == .invalidNonArpeggiateEndpoint }.count == 1)

    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let marks = layout.marks.filter { $0.kind == .nonArpeggiate }
    #expect(marks.count == 6)
    #expect(Set(marks.map(\.id)).count == 6)
    #expect(marks.filter { $0.minimumStaffNumber == 2 && $0.maximumStaffNumber == 1 }.count == 2)
    #expect(marks.filter { $0.minimumStaffNumber == 1 && $0.maximumStaffNumber == 1 }.count == 2)
    #expect(marks.filter { $0.minimumStaffNumber == 2 && $0.maximumStaffNumber == 2 }.count == 2)
    #expect(marks.allSatisfy { ($0.verticalMarkHorizontalBounds?.lowerBound ?? 0) < -0.8 })
    let controlXML = try String(contentsOf: url, encoding: .utf8)
        .replacingOccurrences(of: "<non-arpeggiate[^>]*/>", with: "", options: .regularExpression)
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(controlXML.utf8))
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    #expect(makeTestScorePerformancePlan(from: controlExpanded).noteEvents == plan.noteEvents)
}
