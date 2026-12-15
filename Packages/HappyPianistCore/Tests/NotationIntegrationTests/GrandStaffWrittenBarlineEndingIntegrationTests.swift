import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
@testable import PianoNotation
import Testing

@Test
func writtenBarlineStylesAndMiddlePositionAreNotDiscarded() throws {
    let q = ScoreTimebase.ticksPerQuarter
    let template = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="a"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>
    MIDDLE
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>1</staff></note>
    RIGHT
    </measure><measure number="b">
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>16</duration><type>whole</type><staff>1</staff></note>
    </measure></part></score-partwise>
    """
    func result(_ middle: String, _ right: String) throws ->
        (MusicXMLScore, GrandStaffNotationLayout, [ScoreNotationProjection.SourceNote], [ScorePerformanceNoteEvent]) {
        let xml = template.replacingOccurrences(of: "MIDDLE", with: middle).replacingOccurrences(of: "RIGHT", with: right)
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let plan = makeTestScorePerformancePlan(from: score)
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
        return (score, GrandStaffNotationLayoutService().makeLayout(projection: projection,
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 200, scrollTick: 0),
            projection.sourceNotes, plan.noteEvents)
    }
    let plain = try result("", "")
    let middle = try result("<barline location=\"middle\"><bar-style color=\"#FF0000\">dashed</bar-style></barline>", "")
    let double = try result("", "<barline location=\"right\"><bar-style>light-light</bar-style></barline>")
    let hidden = try result("", "<barline location=\"right\"><bar-style>none</bar-style></barline>")
    let plainPaths = [[1, 0, 1], [1, 0, 2], [1, 1, 0]]
    let middlePaths = [[1, 0, 1], [1, 0, 3], [1, 1, 0]]
    let plainReferences = plainPaths.map { Optional(MusicXMLSourceReference(originalElementPath: $0, partwiseElementPath: $0)) }
    let middleReferences = middlePaths.map { Optional(MusicXMLSourceReference(originalElementPath: $0, partwiseElementPath: $0)) }
    let plainDurationReferences = plainPaths.map { Optional(MusicXMLSourceReference(originalElementPath: $0 + [1], partwiseElementPath: $0 + [1])) }
    let middleDurationReferences = middlePaths.map { Optional(MusicXMLSourceReference(originalElementPath: $0 + [1], partwiseElementPath: $0 + [1])) }
    let second = try #require(plain.0.notes.dropFirst().first)
    let rhythm = try #require(second.writtenRhythm)
    // The inserted middle barline changes only the second note's XML addresses.
    // Keep every SDK value in the full expected note, including source precision.
    var expectedMiddleNotes = plain.0.notes
    expectedMiddleNotes[1] = MusicXMLNoteEvent(
        sourceID: second.sourceID, performedOccurrenceIndex: second.performedOccurrenceIndex,
        partID: second.partID, measureNumber: second.measureNumber, tick: second.tick,
        durationTicks: second.durationTicks, hasExplicitDuration: second.hasExplicitDuration,
        writtenPitch: second.writtenPitch,
        writtenRhythm: .init(noteType: rhythm.noteType, noteTypeToken: rhythm.noteTypeToken,
            dotCount: rhythm.dotCount, timeModification: rhythm.timeModification,
            duration: .init(units: rhythm.duration.units, divisions: rhythm.duration.divisions,
                lexicalValue: rhythm.duration.lexicalValue, sourceReference: middleDurationReferences[1])),
        noteheadToken: second.noteheadToken, appearance: second.appearance,
        sourceReference: middleReferences[1], performance: second.performance,
        isRest: second.isRest, isMeasureRest: second.isMeasureRest,
        isPrintObjectVisible: second.isPrintObjectVisible, isChord: second.isChord,
        isGrace: second.isGrace, isCue: second.isCue, staffTypeToken: second.staffTypeToken,
        ties: second.ties, slurs: second.slurs, tuplets: second.tuplets, stem: second.stem,
        beams: second.beams, staff: second.staff, voice: second.voice, voiceToken: second.voiceToken,
        articulations: second.articulations, arpeggiates: second.arpeggiates,
        performanceNotations: second.performanceNotations, fingerings: second.fingerings
    )
    let expectedMiddleSourceNotes = try zip(plain.2, middlePaths).map { note, path in
        let source = try #require(note.sourceLocation)
        return ScoreNotationProjection.SourceNote(
            id: note.id, chordID: note.chordID, writtenOnTick: note.writtenOnTick,
            writtenDurationTicks: note.writtenDurationTicks, writtenPitch: note.writtenPitch,
            writtenRhythm: note.writtenRhythm, noteheadToken: note.noteheadToken, appearance: note.appearance,
            isRest: note.isRest, isMeasureRest: note.isMeasureRest, isPrintObjectVisible: note.isPrintObjectVisible,
            staff: note.staff, voice: note.voice, voiceToken: note.voiceToken, isGrace: note.isGrace,
            isCue: note.isCue, graceSlash: note.graceSlash, stem: note.stem, beams: note.beams,
            articulations: note.articulations, tuplets: note.tuplets, arpeggiates: note.arpeggiates,
            performanceNotations: note.performanceNotations, fingerings: note.fingerings,
            keySignature: note.keySignature, meter: note.meter, clef: note.clef, transpose: note.transpose,
            octaveShifts: note.octaveShifts, sourceLocation: .init(measure: source.measure, elementPath: path))
    }
    #expect(plain.2.map { $0.sourceLocation?.elementPath } == plainPaths.map(Optional.some))
    #expect(plain.0.notes.map(\.sourceReference) == plainReferences)
    #expect(plain.0.notes.map { $0.writtenRhythm?.duration.sourceReference } == plainDurationReferences)
    #expect(middle.0.notes == expectedMiddleNotes)
    #expect(middle.0.notes.map(\.sourceReference) == middleReferences)
    #expect(middle.0.notes.map { $0.writtenRhythm?.duration.sourceReference } == middleDurationReferences)
    #expect(middle.2 == expectedMiddleSourceNotes)
    #expect(middle.3 == plain.3)
    #expect(double.0.notes == plain.0.notes)
    #expect(hidden.0.notes == plain.0.notes)
    #expect(middle.0.measures.first?.endTick == 4*q)
    #expect(!plain.1.barlines.contains { $0.tick == 2*q })
    #expect(middle.1.barlines.contains { $0.tick == 2*q })
    #expect(double.1.barlines != plain.1.barlines)
    #expect(hidden.1.barlines != plain.1.barlines)
    #expect(double.1.barlines != hidden.1.barlines)
    #expect(!hidden.1.barlines.contains { $0.tick == 4*q })
    let middleInk = try #require(middle.1.barlines.first { $0.tick == 2*q })
    #expect(middleInk.appearance.layers.first?.argb == 0xFFFF0000)
    #expect(middleInk.appearance.layers.first?.ink.strokes.first?.type == .dashed)
    let doubleInk = try #require(double.1.barlines.first { $0.tick == 4*q })
    #expect(doubleInk.appearance.layers.first?.ink.strokes.count == 2)

    // Exercise each valid bar-style at the actual middle and right locations.
    for style in ScoreWrittenBarline.Style.allCases {
        for location in ["middle", "right"] {
            let xml = "<barline location=\"\(location)\"><bar-style color=\"#80FF0000\">\(style.rawValue)</bar-style></barline>"
            let (score, layout, sourceNotes, events) = try result(location == "middle" ? xml : "", location == "right" ? xml : "")
            let tick = location == "middle" ? 2*q : 4*q
            if location == "middle" {
                #expect(score.notes == expectedMiddleNotes)
                #expect(score.notes.map(\.sourceReference) == middleReferences)
                #expect(score.notes.map { $0.writtenRhythm?.duration.sourceReference } == middleDurationReferences)
            } else {
                #expect(score.notes == plain.0.notes)
                #expect(score.notes.map(\.sourceReference) == plainReferences)
                #expect(score.notes.map { $0.writtenRhythm?.duration.sourceReference } == plainDurationReferences)
            }
            #expect(sourceNotes == (location == "middle" ? expectedMiddleSourceNotes : plain.2))
            #expect(events == plain.3)
            #expect(score.measures == plain.0.measures)
            let bars = layout.barlines.filter { $0.tick == tick }
            if style == .none {
                #expect(bars.isEmpty)
            } else {
                let bar = try #require(bars.first)
                #expect(bars.count == 1)
                #expect(bar.staffNumbers == [1, 2] && bar.connection == .yes)
                #expect(bar.appearance.layers.first?.ink == GrandStaffBarlineInk(style: style))
                #expect(bar.appearance.layers.first?.argb == 0x80FF0000)
            }
        }
    }
}

@Test
func hiddenEndingDoesNotCreateVisibleMarksOrRemovePlaybackFacts() throws {
    let template = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">
    <measure number="a"><barline location="left"><repeat direction="forward"/></barline>
    <attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note></measure>
    <measure number="b"><barline location="left"><ending number="1" type="start" print-object="VISIBLE">Prima</ending></barline>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <barline location="right"><ending number="1" type="stop" print-object="VISIBLE"/><repeat direction="backward"/></barline></measure>
    <measure number="c"><barline location="left"><ending number="2" type="start" print-object="VISIBLE">Seconda</ending></barline>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <barline location="right"><ending number="2" type="discontinue" print-object="VISIBLE"/></barline></measure>
    </part></score-partwise>
    """
    func result(_ visibility: String) throws -> (MusicXMLScore, ScoreNotationProjection) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(template.replacingOccurrences(of: "VISIBLE", with: visibility).utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        return (expanded, try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: expanded), sourceScore: source, performedScore: expanded))
    }
    let visible = try result("yes")
    let hidden = try result("no")
    #expect(visible.0.notes == hidden.0.notes)
    #expect(visible.0.measures == hidden.0.measures)
    #expect(visible.1.marks.filter { $0.kind == .endingStart }.compactMap(\.text) == ["Prima", "Seconda"])
    #expect(!hidden.1.marks.contains { $0.kind == .endingStart || $0.kind == .endingStop || $0.kind == .endingDiscontinue })
}
