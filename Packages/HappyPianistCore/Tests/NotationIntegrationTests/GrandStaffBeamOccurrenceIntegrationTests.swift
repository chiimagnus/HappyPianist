import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func explicitBeamsSurviveMeasureVisitsAndHiddenFanDeclarations() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/cross-measure-beam-notation.musicxml")
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(contentsOf: url))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    #expect(source.notes.count == 8)
    #expect(expanded.notes.count == 16)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: expanded), sourceScore: source, performedScore: expanded)
    #expect(projection.sourceNotes.filter { !$0.isPrintObjectVisible }.count == 1)
    #expect(Set(projection.sourceNotes.flatMap(\.beams).map(\.groupID)).count == 2)
    #expect(Set(projection.performedOccurrences.map(\.id.occurrenceIndex)).count == 4)
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(layout.items.count == 14)
    #expect(layout.beams.count == 2)
    for beam in layout.beams {
        #expect(beam.chordIDs.count == 7)
        #expect(beam.segments.map(\.level) == [1, 2])
        let members = layout.items.filter { item in
            item.chordID.map { beam.chordIDs.contains($0) } ?? false
        }
        #expect(Set(members.map(\.staffNumber)) == [1, 2])
        let indices = Set(members.compactMap { item in
            projection.performedOccurrences.first { $0.id.description == item.occurrenceID }?.id.occurrenceIndex
        })
        #expect(indices == [0, 1] || indices == [2, 3])
        let factors = beam.chordIDs.compactMap { beam.fanSpacingByChordID[$0] }
        #expect(factors.count == 7)
        #expect(factors.last == 1)
        #expect(zip(factors, factors.dropFirst()).allSatisfy { $0.0 < $0.1 })
    }
    let staticProjection = ScoreNotationProjection(sourceNotes: projection.sourceNotes)
    let staticLayout = service.makeLayout(projection: staticProjection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(staticLayout.beams.count == 1)
    #expect(staticLayout.beams.first?.chordIDs.count == 7)
    #expect(staticLayout.beams.first?.fanSpacingByChordID.isEmpty == false)
}
