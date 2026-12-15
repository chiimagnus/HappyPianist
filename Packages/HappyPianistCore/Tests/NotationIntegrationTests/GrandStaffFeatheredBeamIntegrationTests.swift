import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenBeamFanChangesGeometryWithoutChangingPerformance() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/feathered-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(
        of: " fan=\"[^\"]+\"", with: "", options: .regularExpression).utf8))
    let sourceExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let sourcePlan = makeTestScorePerformancePlan(from: sourceExpanded)
    let controlPlan = makeTestScorePerformancePlan(from: controlExpanded)
    #expect(sourcePlan.noteEvents == controlPlan.noteEvents)
    let sourceProjection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: sourcePlan, sourceScore: source, performedScore: sourceExpanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: controlPlan, sourceScore: control, performedScore: controlExpanded)
    #expect(source.notes.flatMap(\.beams).compactMap(\.fanToken).count == 8)
    let sourceBeams = MusicXMLBeamAssociation(notes: source.notes)
    for note in source.notes {
        let nativeID = try #require(note.sourceID)
        let projected = try #require(sourceProjection.sourceNotes.first { $0.id == MusicXMLCoreMapping.noteID(nativeID) })
        #expect(projected.beams == (sourceBeams.membersByNoteID[nativeID] ?? []).map(MusicXMLCoreMapping.beam))
    }
    #expect(sourceProjection.sourceNotes.flatMap(\.beams).compactMap(\.fan).count == 8)
    let service = GrandStaffNotationLayoutService()
    let sourceLayout = service.makeLayout(projection: sourceProjection, measureSpans: sourceExpanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let controlLayout = service.makeLayout(projection: controlProjection, measureSpans: controlExpanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    #expect(sourceLayout.beams.count == 12)
    #expect(sourceLayout.beams.allSatisfy { $0.chordIDs.count == 8 && $0.segments.count == 3 })
    #expect(sourceLayout.beams != controlLayout.beams)
    #expect(controlLayout.beams.allSatisfy { $0.fanSpacingByChordID.isEmpty })
    let chordsByID = Dictionary(uniqueKeysWithValues: sourceLayout.chords.map { ($0.id, $0) })
    let ordered = sourceLayout.beams.sorted {
        (chordsByID[$0.chordIDs[0]]?.tick ?? 0) < (chordsByID[$1.chordIDs[0]]?.tick ?? 0)
    }
    for (index, beam) in ordered.enumerated() {
        let variant = index % 6
        if variant == 3 {
            #expect(beam.fanSpacingByChordID.isEmpty)
            continue
        }
        let factors = beam.chordIDs.compactMap { beam.fanSpacingByChordID[$0] }
        try #require(factors.count == 8)
        switch variant {
        case 0, 5:
            #expect(factors.first == 0 && factors.last == 1)
            #expect(zip(factors, factors.dropFirst()).allSatisfy { $0.0 < $0.1 })
        case 1:
            #expect(factors.first == 1 && factors.last == 0)
            #expect(zip(factors, factors.dropFirst()).allSatisfy { $0.0 > $0.1 })
        case 2:
            #expect(factors[0] == 0 && factors[4] == 1 && factors[7] == 0)
            #expect(zip(factors[0...3], factors[1...4]).allSatisfy { $0.0 < $0.1 })
            #expect(zip(factors[4...6], factors[5...7]).allSatisfy { $0.0 > $0.1 })
        case 4:
            #expect(factors[0] == 2 && factors[4] == 1 && factors[7] == 1)
            #expect(zip(factors[0...3], factors[1...4]).allSatisfy { $0.0 > $0.1 })
            #expect(factors[4...7].allSatisfy { $0 == 1 })
        default: Issue.record("Unexpected group")
        }
        let centerTick = try #require(chordsByID[beam.chordIDs[4]]?.tick)
        let clipped = service.makeLayout(projection: sourceProjection, measureSpans: sourceExpanded.measures.map(MusicXMLCoreMapping.measure),
            viewportWidthStaffSpaces: 10, scrollTick: Double(centerTick))
        let clippedBeam = try #require(clipped.beams.first { $0.id == beam.id })
        #expect(clippedBeam == beam, "Viewport clipping retains the original beam members, segments and fan profile")
        let sourceIDs = Set(beam.chordIDs)
        let visibleIDs = sourceIDs.intersection(clipped.chords.map(\.id))
        #expect(visibleIDs.count >= 2 && visibleIDs.count < sourceIDs.count)
        let retained = clipped.offscreenChords.filter { sourceIDs.contains($0.id) }
        let retainedIDs = retained.map(\.id)
        #expect(Set(retainedIDs).count == retainedIDs.count && visibleIDs.isDisjoint(with: retainedIDs))
        #expect(visibleIDs.union(retainedIDs) == sourceIDs)
        let items = Set((clipped.items + clipped.offscreenItems).map(\.id))
        #expect(retained.allSatisfy { Set($0.itemIDs).isSubset(of: items) })
        #expect(clippedBeam.fanSpacingByChordID == beam.fanSpacingByChordID)
    }
}

@Test
func explicitBeamGroupsDoNotMixGraceCueAndSoundingTracks() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>4</divisions></attributes>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>16th</type><beam number="1" fan="accel">begin</beam><beam number="2">begin</beam></note>
    <note><grace/><pitch><step>D</step><octave>5</octave></pitch><voice>1</voice><type>16th</type><beam number="1">begin</beam><beam number="2">begin</beam></note>
    <note><grace/><pitch><step>E</step><octave>5</octave></pitch><voice>1</voice><type>16th</type><beam number="1">end</beam><beam number="2">end</beam></note>
    <note><cue/><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>16th</type><beam number="1">begin</beam><beam number="2">begin</beam></note>
    <note><cue/><pitch><step>G</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>16th</type><beam number="1">end</beam><beam number="2">end</beam></note>
    <note><pitch><step>A</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>16th</type><beam number="1">end</beam><beam number="2">end</beam></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let beamAssociation = MusicXMLBeamAssociation(notes: score.notes)
    for note in score.notes {
        let nativeID = try #require(note.sourceID)
        let projected = try #require(projection.sourceNotes.first { $0.id == MusicXMLCoreMapping.noteID(nativeID) })
        #expect(note.beams.map(\.numberToken) == ["1", "2"])
        #expect(projected.beams == (beamAssociation.membersByNoteID[nativeID] ?? []).map(MusicXMLCoreMapping.beam))
    }
    for level in [1, 2] {
        let notes = projection.sourceNotes
        let sounding = Set(notes.filter { !$0.isGrace && !$0.isCue }.flatMap(\.beams).filter { $0.level == level }.map(\.groupID))
        let grace = Set(notes.filter(\.isGrace).flatMap(\.beams).filter { $0.level == level }.map(\.groupID))
        let cue = Set(notes.filter(\.isCue).flatMap(\.beams).filter { $0.level == level }.map(\.groupID))
        #expect(sounding.count == 1 && grace.count == 1 && cue.count == 1)
        #expect(sounding.isDisjoint(with: grace) && sounding.isDisjoint(with: cue) && grace.isDisjoint(with: cue))
    }
}

@Test
func invalidAndConflictingFanDeclarationsAreTraceable() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>4</divisions></attributes>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>16th</type><beam number="1" fan="accel">begin</beam><beam number="2" fan="rit">begin</beam></note>
    <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>16th</type><beam number="1" fan="unknown">continue</beam><beam number="2">continue</beam></note>
    <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>16th</type><beam number="1" fan="accel">end</beam><beam number="2">end</beam></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    #expect(projection.fallbacks.filter { $0.reason == .conflictingBeamFan }.count == 1)
    #expect(projection.fallbacks.filter { $0.reason == .unsupportedBeamFan }.count == 2)
    #expect(score.notes.flatMap(\.beams).compactMap(\.fanToken).count == 4)
    let beamAssociation = MusicXMLBeamAssociation(notes: score.notes)
    for note in score.notes {
        let nativeID = try #require(note.sourceID)
        let projected = try #require(projection.sourceNotes.first { $0.id == MusicXMLCoreMapping.noteID(nativeID) })
        #expect(projected.beams == (beamAssociation.membersByNoteID[nativeID] ?? []).map(MusicXMLCoreMapping.beam))
    }
    #expect(projection.sourceNotes.flatMap(\.beams).compactMap(\.fan) == [.accel, .rit, .accel])
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, viewportWidthStaffSpaces: 100)
    #expect(layout.beams.count == 1)
    #expect(layout.beams.allSatisfy { $0.fanSpacingByChordID.isEmpty })
}
