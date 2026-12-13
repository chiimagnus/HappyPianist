import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func graceSlashRetainsSourceAndOnlyAttachesToVisibleGraceStemsAcrossRepeats() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/grace-notation.musicxml"))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
    #expect(projection.sourceNotes.map(\.graceSlash) == score.notes.map(\.graceSlash))
    let sourceByID = Dictionary(uniqueKeysWithValues: try score.notes.map { note in
        (try #require(note.sourceID), note)
    })
    #expect(expanded.notes.count == score.notes.count * 2)
    let expandedBySource = Dictionary(grouping: expanded.notes, by: \.sourceID)
    for (sourceID, original) in sourceByID {
        let visits = try #require(expandedBySource[sourceID])
        #expect(visits.count == 2)
        #expect(Set(visits.compactMap(\.performedID)).count == 2)
        #expect(visits.allSatisfy { $0.graceSlash == original.graceSlash })
    }
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let sourceByOccurrence = Dictionary(uniqueKeysWithValues: expanded.notes.compactMap { note in
        note.performedID.map { ($0.description, note) }
    })
    let slashes = layout.chords.filter { $0.graceSlashGlyphToken != nil }
    #expect(slashes.count == 8)
    #expect(slashes.filter { $0.graceSlashGlyphToken == .graceNoteSlashStemUp }.count == 4)
    #expect(slashes.filter { $0.graceSlashGlyphToken == .graceNoteSlashStemDown }.count == 4)
    for chord in layout.chords {
        let notes = chord.itemIDs.compactMap { sourceByOccurrence[$0] }
        #expect(notes.count == chord.itemIDs.count)
        let expected = notes.allSatisfy(\.isGrace) && notes.contains(where: \.graceSlash) && chord.stem.isVisible
        #expect((chord.graceSlashGlyphToken != nil) == expected)
        if expected {
            #expect(chord.graceSlashGlyphToken == (chord.stem.direction == .up ? .graceNoteSlashStemUp : .graceNoteSlashStemDown))
        }
    }
    let beamChordIDs = Set(layout.beams.flatMap(\.chordIDs))
    #expect(slashes.filter { beamChordIDs.contains($0.id) }.count == 4)
    #expect(slashes.filter { !beamChordIDs.contains($0.id) }.count == 4)
}
