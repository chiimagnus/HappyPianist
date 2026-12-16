import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func cueNotesRemainWrittenButSilentAcrossRepeats() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL("NotationFidelity/ReferenceScores/cue-notation.musicxml"))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let silentPitches: Set<Int> = [72, 74, 79, 86]
    let cueSourceIDs = Set(score.notes.filter { $0.writtenPitch.flatMap(MusicXMLPianoValues.midiNote).map(silentPitches.contains) == true }.compactMap(\.sourceID).map(MusicXMLCoreMapping.noteID))
    #expect(cueSourceIDs.count == 4)
    #expect(Set(score.notes.filter(\.isCue).compactMap(\.sourceID).map(MusicXMLCoreMapping.noteID)) == cueSourceIDs)
    #expect(Set(expanded.notes.filter(\.isCue).compactMap(\.sourceID).map(MusicXMLCoreMapping.noteID)) == cueSourceIDs)
    #expect(expanded.notes.filter(\.isCue).count == 8)
    #expect(score.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance).effectiveSize(isGrace: $0.isGrace, isCue: $0.isCue) } ==
        [.cue, .full, .cue, .large, .graceCue, .full, .full, .full, .graceCue, .cue])
    let routing = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: expanded))
    #expect(Set(routing.keys).isDisjoint(with: cueSourceIDs))
    let plan = makeTestScorePerformancePlan(from: expanded, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true, arpeggiateEnabled: true, wordsSemanticsEnabled: true))
    #expect(plan.noteEvents.count == 10)
    #expect(plan.noteEvents.allSatisfy { Set($0.contributingSourceNoteIDs).isDisjoint(with: cueSourceIDs) })
    let cueAnchors = plan.noteEvents.filter { $0.midiNote == 81 }
    #expect(cueAnchors.count == 2)
    #expect(cueAnchors.allSatisfy { $0.performedOnTick == $0.writtenOnTick })
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
    let occurrences = projection.performedOccurrences.filter { cueSourceIDs.contains($0.sourceNoteID) }
    #expect(occurrences.count == 8)
    #expect(occurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let writtenCueIDs = Set(occurrences.map { $0.id.description })
    #expect(layout.items.filter { writtenCueIDs.contains($0.id) }.count == 6)
    #expect(Set(projection.sourceNotes.filter(\.isCue).map(\.id)) == cueSourceIDs)
    let sourcesByID = Dictionary(uniqueKeysWithValues: projection.sourceNotes.map { ($0.id, $0) })
    let itemsByID = Dictionary(uniqueKeysWithValues: layout.items.map { ($0.id, $0) })
    for occurrence in projection.performedOccurrences {
        let source = try #require(sourcesByID[occurrence.sourceNoteID])
        if source.isRest || !source.isPrintObjectVisible { continue }
        let item = try #require(itemsByID[occurrence.id.description])
        #expect(item.noteSize == source.appearance.effectiveSize(isGrace: source.isGrace, isCue: source.isCue))
    }
    #expect(layout.rests.count == 2)
    #expect(layout.rests.allSatisfy { $0.noteSize == .cue })
}

@Test func cueOrnamentsAndFermatasDoNotAlterSoundingNotes() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>4</divisions></attributes>
    <note><grace make-time="1"/><cue/><pitch><step>D</step><octave>4</octave></pitch><type>eighth</type><notations><fermata>normal</fermata></notations></note>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <note><cue/><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type size="unknown">quarter</type><notations><ornaments><tremolo type="single">2</tremolo></ornaments></notations></note>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <note><rest/><duration>4</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let schedule = try ScoreTimingScheduleBuilder().build(notes: score.notes)
    #expect(schedule.generatedNotes.isEmpty)
    #expect(score.fermataEvents.count == 1)
    #expect(MusicXMLFermataTimeline(fermataEvents: score.fermataEvents, notes: score.notes).holds.isEmpty)
    let plan = makeTestScorePerformancePlan(from: score, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true, arpeggiateEnabled: true, wordsSemanticsEnabled: true))
    #expect(plan.noteEvents.map(\.midiNote) == [60, 67])
    #expect(plan.noteEvents.allSatisfy { $0.performedOnTick == $0.writtenOnTick })
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    #expect(projection.fallbacks.filter { $0.reason == .unsupportedNoteSize }.count == 1)
    #expect(projection.sourceNotes.filter(\.isCue).count == 2)
}

@Test func cueOnlyPartIsNotAPlayablePracticeInstrument() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <note><cue/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let instruments = MusicXMLPianoInstrumentClassifier().classify(in: score)
    #expect(instruments.count == 1)
    #expect(MusicXMLScorePartSelector().select(from: score, instruments: instruments) == .unavailable)
    #expect(PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score)).isEmpty)
}
