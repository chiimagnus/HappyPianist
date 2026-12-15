import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func layoutAssignsItemsToTrebleAndBassStaves() throws {
    let score = notationProjectionScore()
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    )

    #expect(layout.items.count == 2)
    #expect(Set(layout.items.map(\.staffNumber)) == [1, 2])
}

@Test
func layoutPositionsWrittenPitchUsingTheActiveClef() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <attributes><clef><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection)

    #expect(projection.sourceNotes.map { $0.clef?.signToken } == ["G", "F"])
    #expect(layout.items.map(\.staffStep) == [-2, 10])
    #expect(layout.attributeChanges.first?.clefPlacements.first?.glyph == .fClef)
}

@Test
func layoutOmitsPitchedNotesMarkedPrintObjectNo() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions></attributes>
        <note print-object="no"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection)

    #expect(projection.sourceNotes.map(\.isPrintObjectVisible) == [false, true])
    #expect(layout.items.count == 1)
    #expect(layout.items.first?.occurrenceID == projection.performedOccurrences[1].id.description)
}

@Test
func layoutRendersWholeMeasureRestWithoutTypeAtMeasureCenter() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes>
          <divisions>1</divisions>
          <time><beats>4</beats><beat-type>4</beat-type></time>
          <clef><sign>G</sign><line>2</line></clef>
        </attributes>
        <note><rest measure="yes"/><duration>4</duration><staff>1</staff><voice>1</voice></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 36,
        scrollTick: 0
    )
    let rest = try #require(layout.rests.first)

    #expect(projection.fallbacks.isEmpty)
    #expect(score.notes.first?.writtenRhythm?.noteType == nil)
    #expect(score.notes.first.flatMap { MusicXMLCoreMapping.rhythm($0) } == nil)
    #expect(rest.noteType == .whole)
    #expect(rest.isMeasureRest)
    #expect(rest.glyphToken == .restWhole)
    #expect(rest.xPosition > 0.5)
}

@Test
func layoutSupportsSixtyFourthAndOneHundredTwentyEighthNotesAndRests() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>32</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>64th</type></note>
        <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>128th</type></note>
        <note><rest/><duration>2</duration><type>64th</type></note>
        <note><rest/><duration>1</duration><type>128th</type></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection)

    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.map(\.noteType) == [.sixtyFourth, .oneHundredTwentyEighth])
    #expect(layout.chords.compactMap { chord in
        chord.noteType.grandStaffFlagGlyphToken(stemDirection: chord.stem.direction)
    } == [.flagSixtyFourthDown, .flagOneHundredTwentyEighthDown])
    #expect(layout.rests.map(\.noteType) == [.sixtyFourth, .oneHundredTwentyEighth])
    #expect(layout.rests.compactMap(\.glyphToken) == [.restSixtyFourth, .restOneHundredTwentyEighth])
}

@Test
func layoutEmitsBarlinesForMeasureSpansStartAndEndTicks() {
    let measureSpans = [
        ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 1, sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: 480),
        ScoreMeasureSpan(partID: "P1", measureNumber: 2, sourceMeasureIndex: 2, sourceMeasureNumberToken: "2", occurrenceIndex: 1, startTick: 480, endTick: 960),
    ]

    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: .empty,
        measureSpans: measureSpans
    )

    #expect(layout.barlines.map(\.tick) == [480, 960])
}

@Test
func commonPianoMarksKeepSourcePlacementAndUseCollisionAwareLayout() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1">
        <measure number="1">
          <barline location="left"><ending number="1" type="start"/></barline>
          <attributes>
            <divisions>1</divisions>
            <key><fifths>0</fifths></key>
            <time><beats>4</beats><beat-type>4</beat-type></time>
            <staves>2</staves>
            <clef number="1"><sign>G</sign><line>2</line></clef>
            <clef number="2"><sign>F</sign><line>4</line></clef>
          </attributes>
          <direction placement="below">
            <direction-type><dynamics><ff/></dynamics></direction-type><staff>2</staff>
          </direction>
          <direction placement="above">
            <direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>88</per-minute></metronome></direction-type>
            <staff>1</staff>
          </direction>
          <direction placement="below">
            <direction-type><pedal type="start"/></direction-type><staff>2</staff>
          </direction>
          <note>
            <pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
            <voice>1</voice><staff>1</staff>
            <notations>
              <articulations><accent/></articulations>
              <fermata placement="below"/>
              <technical><fingering placement="above">3</fingering></technical>
              <arpeggiate direction="up"/>
            </notations>
          </note>
          <barline location="right"><repeat direction="backward" times="2"/></barline>
        </measure>
        <measure number="2">
          <barline location="left"><repeat direction="forward"/></barline>
          <attributes>
            <key><fifths>2</fifths></key>
            <time><beats>3</beats><beat-type>4</beat-type></time>
            <clef number="2"><sign>G</sign><line>2</line></clef>
          </attributes>
          <direction placement="above"><direction-type><words>dolce</words></direction-type><staff>1</staff></direction>
          <note>
            <pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
            <voice>1</voice><staff>1</staff>
          </note>
          <barline location="right"><ending number="1" type="stop"/></barline>
        </measure>
      </part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 60,
        scrollTick: 240
    )

    let dynamic = try #require(projection.marks.first { $0.kind == .dynamic })
    let tempo = try #require(projection.marks.first { $0.kind == .tempo })
    let pedal = try #require(projection.marks.first { $0.kind == .pedalStart })
    #expect(dynamic.text == "ff")
    #expect(dynamic.staff == 2)
    #expect(dynamic.placement == .below)
    #expect(tempo.staff == 1)
    #expect(tempo.placement == .above)
    #expect(tempo.text == "♩ = 88")
    #expect(pedal.staff == 2)
    #expect(pedal.placement == .below)

    #expect(projection.attributeChanges.map(\.tick) == [
        ScoreTimebase.ticksPerQuarter,
        ScoreTimebase.ticksPerQuarter,
    ])
    #expect(projection.attributeChanges.first { $0.staff == 1 }?.keySignature?.fifths == 2)
    #expect(projection.attributeChanges.first { $0.staff == 2 }?.clef?.signToken == "G")
    #expect(layout.attributeChanges.count == 2)
    #expect(layout.attributeChanges.allSatisfy { $0.xPosition != layout.items.last?.xPosition })

    #expect(layout.marks.contains { $0.kind == .articulation(.articulationAccentAbove) })
    #expect(layout.marks.contains { $0.kind == .arpeggio(.arpeggiatoUp) })
    #expect(layout.marks.contains { $0.kind == .fingering && $0.text == "3" && $0.placement == .above })
    #expect(layout.marks.contains { $0.kind == .fermata && $0.placement == .below })
    #expect(layout.marks.contains { $0.kind == .repeatBackward })
    #expect(layout.marks.contains { $0.kind == .repeatForward })
    #expect(layout.marks.contains { $0.kind == .endingStart && $0.text == "1" })
    #expect(layout.marks.contains { $0.kind == .endingStop })

    let collidingBelowMarks = layout.marks.filter {
        $0.tick == 0 && $0.staffNumber == 2 && $0.placement == .below
    }
    #expect(Set(collidingBelowMarks.map(\.collisionLevel)).count == collidingBelowMarks.count)

    var performedScore = score
    let sourceFirstMeasure = try #require(score.measures.first)
    performedScore.measures.append(MusicXMLMeasure(
        partID: sourceFirstMeasure.partID,
        measureNumber: 3,
        sourceMeasureIndex: sourceFirstMeasure.sourceMeasureIndex,
        sourceMeasureNumberToken: sourceFirstMeasure.sourceMeasureNumberToken,
        occurrenceIndex: 7,
        startTick: ScoreTimebase.ticksPerQuarter * 2,
        endTick: ScoreTimebase.ticksPerQuarter * 3
    ))
    let visit = try #require(performedScore.measures.last)
    performedScore.writtenBarlines += score.writtenBarlines
        .filter { $0.sourceMeasureID == sourceFirstMeasure.sourceMeasureID }
        .map { source in
            var declaration = source
            declaration.measureOccurrenceID = visit.occurrenceID
            declaration.tick += visit.startTick - sourceFirstMeasure.startTick
            return declaration
        }
    performedScore.repeatDirectives = []
    performedScore.endingDirectives = []
    let repeatedProjection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: performedScore)
    #expect(repeatedProjection.marks.filter { $0.kind == .repeatBackward }.map(\.tick) == [
        ScoreTimebase.ticksPerQuarter,
        ScoreTimebase.ticksPerQuarter * 3,
    ])
    #expect(repeatedProjection.marks.filter { $0.kind == .endingStart }.map(\.tick) == [
        0,
        ScoreTimebase.ticksPerQuarter * 2,
    ])
}

@Test
func projectionDoesNotRenderPlaybackOnlySoundTempoOrDynamics() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions></attributes>
        <direction><sound tempo="72" dynamics="80"/></direction>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)

    #expect(score.tempoEvents.map(\.quarterBPM) == [72])
    #expect(score.dynamicEvents.count == 1)
    #expect(projection.marks.contains { $0.kind == .tempo } == false)
    #expect(projection.marks.contains { $0.kind == .dynamic } == false)
}

@Test
func projectionKeepsMetronomeSpellingWhenSoundOverridesPlaybackTempo() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions></attributes>
        <direction placement="above">
          <direction-type>
            <metronome><beat-unit>eighth</beat-unit><beat-unit-dot/><per-minute>80</per-minute></metronome>
          </direction-type>
          <sound tempo="60"/>
        </direction>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let event = try #require(score.tempoEvents.first)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let mark = try #require(projection.marks.first { $0.kind == .tempo })

    #expect(score.tempoEvents.count == 1)
    #expect(event.quarterBPM == 60)
    #expect(event.notationBeatUnits == [.init(noteType: .eighth, dotCount: 1)])
    #expect(event.notationPerMinute == 80)
    #expect(mark.text == "♪. = 80")
    #expect(mark.placement == .above)
}

@Test
func notationProjectionKeepsSourceFactsAndOccurrenceLinksWhileOverlayStaysTransient() throws {
    let score = notationProjectionScore()
    let plan = makeTestScorePerformancePlan(from: score)
    let activeEvent = try #require(plan.noteEvents.first)

    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let overlay = ScoreNotationProjection.Overlay(
        activeEventIDs: [activeEvent.id],
        activeTickRange: 0 ..< 960
    )

    #expect(projection.sourceNotes.count == 2)
    #expect(projection.sourceNotes.map(\.id) == score.notes.compactMap(\.sourceID).map(MusicXMLCoreMapping.noteID))
    #expect(projection.sourceNotes.map(\.staff) == score.notes.map { $0.staff ?? 1 })
    #expect(projection.sourceNotes.map(\.voice) == score.notes.map { $0.voice ?? 1 })
    #expect(projection.performedOccurrences.count == 2)
    #expect(projection.performedOccurrences[0].sourceNoteID == projection.sourceNotes[0].id)
    #expect(projection.performedOccurrences[0].performanceEventIDs == [activeEvent.id])
    #expect(overlay.activeEventIDs == [activeEvent.id])
    #expect(overlay.activeTickRange == 0 ..< 960)
    #expect(GrandStaffNotationLayoutService().makeLayout(projection: projection, overlay: overlay).items.count == 1)
}

@Test
func projectionLayoutUsesWrittenDurationAndAccidentalInsteadOfPerformanceOrMidi() throws {
    let score = notationProjectionScore()
    let plan = makeTestScorePerformancePlan(from: score)
    let activeEvent = try #require(plan.noteEvents.first)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)

    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        overlay: .init(activeEventIDs: [activeEvent.id], activeTickRange: nil)
    )
    let flat = try #require(layout.items.first { $0.tick == 0 })
    let sharp = try #require(layout.items.first { $0.tick == 960 })

    #expect(activeEvent.performedOffTick - activeEvent.performedOnTick == 480)
    #expect(flat.durationTicks == 960)
    #expect(flat.noteType == .half)
    #expect(flat.displayedAccidental?.written == .standard(.flat))
    #expect(flat.isHighlighted)
    #expect(sharp.displayedAccidental?.written == .standard(.sharp))
    #expect(sharp.isHighlighted == false)
    #expect(flat.staffStep == -1)
    #expect(sharp.staffStep == 10)
}

@Test
func projectionResolvesKeyAndMeasureAccidentalStateWithoutLosingPitchTransforms() throws {
    let score = accidentalStateScore()
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection)

    #expect(layout.items.map { $0.displayedAccidental?.written } == [
        nil,
        .standard(.natural),
        nil,
        .standard(.sharp),
        .standard(.natural),
        .standard(.quarterSharp),
    ])
    #expect(projection.sourceNotes.allSatisfy { $0.keySignature?.fifths == 1 })
    #expect(projection.sourceNotes.first?.transpose == .init(
        diatonic: -1,
        chromatic: -2,
        octaveChange: 0,
        isDouble: false
    ))
    #expect(projection.sourceNotes.first?.octaveShifts == [
        .init(kind: .up, size: 8, numberToken: "1"),
    ])
    #expect(layout.items.last?.displayedAccidental?.sourceToken == "quarter-sharp")
    #expect(layout.items.last?.displayedAccidental?.alter == 0.5)
}

@Test
func projectionLayoutKeepsEveryWrittenTieContributor() throws {
    let score = notationTieScore()
    let plan = makeTestScorePerformancePlan(from: score)
    let event = try #require(plan.noteEvents.first)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)

    #expect(plan.noteEvents.count == 1)
    #expect(projection.performedOccurrences.count == 2)
    #expect(projection.performedOccurrences.allSatisfy { $0.performanceEventIDs == [event.id] })

    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        overlay: .init(activeEventIDs: [event.id], activeTickRange: nil)
    )
    let items = layout.items
    #expect(items.map(\.tick) == [0, 480])
    #expect(items.allSatisfy { $0.isHighlighted })
    let tie = try #require(layout.ties.first)
    #expect(layout.ties.count == 1)
    #expect(tie.startOccurrenceID == items[0].occurrenceID)
    #expect(tie.endOccurrenceID == items[1].occurrenceID)
    #expect(tie.continuesFromPrevious == false)
    #expect(tie.continuesToNext == false)
}

@Test
func layoutKeepsTieContinuationAcrossActiveRangeAndViewportBoundary() throws {
    let score = notationTieScore()
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score),
        overlay: .init(activeEventIDs: [], activeTickRange: 240 ..< 960),
        viewportWidthStaffSpaces: 2,
        scrollTick: 480
    )

    let tie = try #require(layout.ties.first)
    #expect(tie.continuesFromPrevious)
    #expect(tie.continuesToNext == false)
    #expect(tie.startOccurrenceID == nil)
    #expect(tie.endOccurrenceID == layout.items.first?.occurrenceID)

    // A half-open selection ending exactly at the endpoint still excludes it,
    // even when interpolation beyond that endpoint clamps to the same position.
    let endingAtEndpoint = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score),
        overlay: .init(activeEventIDs: [], activeTickRange: 240 ..< 480),
        viewportWidthStaffSpaces: 2, scrollTick: 480)
    let continuing = try #require(endingAtEndpoint.ties.first)
    #expect(continuing.continuesFromPrevious && continuing.continuesToNext)
    #expect(continuing.startOccurrenceID == nil && continuing.endOccurrenceID == nil)
}

@Test
func projectionAndLayoutKeepVisibleRestsSameNumberSlursAndNestedTuplets() throws {
    let score = notationRestAndSpannerScore()
    let base = makeTestScorePerformancePlan(from: score)
    let plan = notationTestPlan(base, events: base.noteEvents.map {
        notationTestEvent($0, midiNote: 60 + ($0.sourceNoteID.sourceOrdinal - 2) * 2)
    })
    #expect(score.notes.compactMap { $0.writtenPitch?.step } == ["C", "D", "E", "F"])
    #expect(plan.noteEvents.map(\.midiNote) == [60, 62, 64, 66])
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection)

    #expect(projection.sourceNotes.filter(\.isRest).map(\.isPrintObjectVisible) == [true, false])
    let rest = try #require(layout.rests.first)
    #expect(layout.rests.count == 1)
    #expect(rest.staffNumber == 2)
    #expect(rest.voice == 2)
    #expect(rest.noteType == .quarter)
    #expect(rest.dotCount == 1)

    #expect(layout.slurs.map(\.numberToken) == ["2", "2"])
    #expect(layout.slurs.map(\.placement) == [.above, .below])
    #expect(layout.slurs.allSatisfy { !$0.continuesFromPrevious && !$0.continuesToNext })
    #expect(layout.tuplets.map(\.numberToken) == ["1", "2"])
    #expect(layout.tuplets.map(\.displayNumber) == [3, 3])
    #expect(layout.tuplets.map(\.bracket) == [true, false])
    #expect(layout.tuplets.map(\.placement) == [.above, .below])
    #expect(layout.tuplets.map(\.nestingLevel) == [0, 0])
    #expect(layout.tuplets.allSatisfy { $0.startOccurrenceID != nil && $0.endOccurrenceID != nil })
}

@Test
func layoutPairsTieSlurAndTupletAcrossGrandStaffStaves() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes>
          <divisions>1</divisions><staves>2</staves>
          <clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef>
        </attributes>
        <note>
          <pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
          <voice>1</voice><staff>1</staff>
          <time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>
          <notations>
            <tied type="start" number="1"/><slur type="start" number="1"/>
            <tuplet type="start" number="1" bracket="yes"/>
          </notations>
        </note>
        <note>
          <pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
          <voice>1</voice><staff>2</staff>
          <time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>
          <notations>
            <tied type="stop" number="1"/><slur type="stop" number="1"/>
            <tuplet type="stop" number="1"/>
          </notations>
        </note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    )

    #expect(layout.items.map(\.staffNumber) == [1, 2])
    #expect(layout.ties.count == 1)
    #expect(layout.slurs.count == 1)
    #expect(layout.tuplets.count == 1)
    #expect(layout.ties[0].startOccurrenceID != nil && layout.ties[0].endOccurrenceID != nil)
    #expect(layout.slurs[0].startOccurrenceID != nil && layout.slurs[0].endOccurrenceID != nil)
    #expect(layout.tuplets[0].startOccurrenceID != nil && layout.tuplets[0].endOccurrenceID != nil)
}

@Test
func layoutUsesOneArpeggioMarkAcrossGrandStaffStaves() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes>
          <divisions>1</divisions><staves>2</staves>
          <clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef>
        </attributes>
        <note>
          <pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type>
          <voice>1</voice><staff>1</staff><notations><arpeggiate number="1" direction="up"/></notations>
        </note>
        <note>
          <chord/><pitch><step>E</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type>
          <voice>1</voice><staff>2</staff><notations><arpeggiate number="1" direction="up"/></notations>
        </note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    )
    let arpeggio = try #require(layout.marks.first { mark in
        if case .arpeggio = mark.kind { return true }
        return false
    })

    #expect(layout.marks.count(where: { mark in
        if case .arpeggio = mark.kind { return true }
        return false
    }) == 1)
    #expect(arpeggio.minimumStaffNumber == 2)
    #expect(arpeggio.maximumStaffNumber == 1)
    #expect(arpeggio.minimumStaffStep != nil)
    #expect(arpeggio.maximumStaffStep != nil)
}

@Test
func sourceBeamValuesProducePrimarySecondaryAndHookSegments() throws {
    let score = mixedSourceBeamScore()
    let base = makeTestScorePerformancePlan(from: score)
    let plan = notationTestPlan(base, events: base.noteEvents.map {
        notationTestEvent($0, midiNote: 60 + $0.sourceNoteID.sourceOrdinal)
    })
    #expect(plan.noteEvents.map(\.midiNote) == [60, 61, 62, 63])
    #expect(score.notes.compactMap { $0.writtenPitch?.step } == ["C", "D", "E", "F"])
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    )

    let beam = try #require(layout.beams.first)
    let firstChordID = try #require(beam.chordIDs.first)
    let lastChordID = try #require(beam.chordIDs.last)
    #expect(layout.beams.count == 1)
    #expect(beam.chordIDs.count == 4)
    #expect(beam.segments.contains {
        $0.level == 1 && $0.startChordID == firstChordID && $0.endChordID == lastChordID && $0.hookDirection == nil
    })
    #expect(beam.segments.contains {
        $0.level == 2 && $0.startChordID == beam.chordIDs[0] && $0.endChordID == beam.chordIDs[0] && $0.hookDirection == .forward
    })
    #expect(beam.segments.contains {
        $0.level == 2 && $0.startChordID == beam.chordIDs[2] && $0.endChordID == beam.chordIDs[3] && $0.hookDirection == nil
    })
}

@Test
func meterFallbackStopsAtBeatAndRestBoundaries() throws {
    let score = fallbackBeamRestScore()
    let base = makeTestScorePerformancePlan(from: score)
    let plan = notationTestPlan(base, events: base.noteEvents.map {
        notationTestEvent($0, midiNote: 60 + $0.sourceNoteID.sourceOrdinal)
    })
    #expect(plan.noteEvents.map(\.midiNote) == [60, 62, 63, 64])
    #expect(score.notes.compactMap { $0.writtenPitch?.step } == ["C", "E", "F", "G"])
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    )

    let beam = try #require(layout.beams.first)
    let chordsByID = Dictionary(uniqueKeysWithValues: layout.chords.map { ($0.id, $0) })
    #expect(layout.beams.count == 1)
    #expect(beam.chordIDs.compactMap { chordsByID[$0]?.tick } == [
        ScoreTimebase.ticksPerQuarter,
        ScoreTimebase.ticksPerQuarter + ScoreTimebase.ticksPerQuarter / 2,
    ])
    #expect(layout.items.filter { $0.tick < ScoreTimebase.ticksPerQuarter }.allSatisfy { $0.beamID == nil })
}

@Test
func supportedMicrotoneAndUnsupportedMarksKeepRhythmsWithoutChangingPerformanceFacts() throws {
    let score = try unsupportedNotationScore()
    #expect(score.notes.map(\.tick) == [0, 240, 480, 720])
    #expect(score.notes.map(\.durationTicks) == [240, 240, 240, 240])
    let base = makeTestScorePerformancePlan(from: score)
    let plain = try #require(base.noteEvents.first)
    let sourceID = MusicXMLCoreMapping.noteID(try #require(score.notes[0].sourceID))
    let performedID = ScoreNoteOccurrenceID(sourceID: sourceID, occurrenceIndex: 0)
    // The frozen fixture has written C + 0.5 and independently performed MIDI 60.
    let microtoneEvent = ScorePerformanceNoteEvent(
        id: .init(performedNoteID: performedID, generatedOrdinal: nil),
        sourceNoteID: sourceID, performedNoteID: performedID,
        contributingSourceNoteIDs: [sourceID], contributingPerformedNoteIDs: [performedID],
        purpose: .source, writtenOnTick: 0, writtenOffTick: 240,
        performedOnTick: 0, performedOffTick: 240,
        writtenPitch: .init(step: "C", octave: 4, alter: 0.5, accidentalToken: "quarter-sharp"),
        midiNote: 60, velocityResolution: plain.velocityResolution,
        staff: 1, voice: 1, handAssignment: .unknown, fingerings: [],
        timingProvenance: [.init(kind: .score, sourceIdentity: nil, detail: nil)]
    )
    let plan = notationTestPlan(base, events: [microtoneEvent] + base.noteEvents)
    #expect(score.notes[0].writtenPitch?.alter == 0.5)
    #expect(plan.noteEvents.map(\.midiNote) == [60, 62, 64, 65])
    let originalEvents = plan.noteEvents
    let activeEvent = try #require(plan.noteEvents.first)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        overlay: .init(activeEventIDs: [activeEvent.id], activeTickRange: nil)
    )

    #expect(projection.fallbacks.count == 3)
    #expect(projection.fallbacks.allSatisfy { $0.sourceID != score.notes[1].sourceID.map(MusicXMLCoreMapping.noteID) })
    #expect(!projection.fallbacks.contains { $0.kind == .accidental })
    #expect(projection.fallbacks.contains { $0.kind == .beam && $0.reason == .unsupportedBeamValue })
    #expect(projection.fallbacks.count(where: { $0.kind == .mark }) == 2)

    let microtonal = try #require(layout.items.first { $0.tick == 0 })
    let breve = try #require(layout.items.first { $0.tick == 240 })
    #expect(microtonal.displayedAccidental?.written == .standard(.quarterSharp))
    #expect(microtonal.displayedAccidental?.ink.glyphName == GrandStaffGlyphToken.accidentalQuarterToneSharpStein.rawValue)
    #expect(breve.noteType == .breve)
    #expect(breve.noteheadGlyphToken == .noteheadDoubleWhole)
    #expect(breve.xPosition.isFinite)
    #expect(layout.beams.isEmpty)
    #expect(layout.marks.allSatisfy {
        if case .articulation = $0.kind { return false }
        if case .arpeggio = $0.kind { return false }
        return true
    })
    #expect(layout.items.filter(\.isHighlighted).map(\.occurrenceID) == [activeEvent.performedNoteID.description])
    #expect(plan.noteEvents == originalEvents)

    let parsedArpeggio = try #require(score.notes.last?.arpeggiates.first)
    #expect(parsedArpeggio.sourceID != nil)
    #expect(parsedArpeggio.directionToken == "sideways" && !parsedArpeggio.hasSupportedDirection)
    // Keep the frozen neutral nil-identity rejection condition independently of parser IDs.
    let nilIdentity = ScoreSourceNoteID(partID: "SECRET-P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 3)
    let nilArpeggio = ScoreArpeggiate(sourceID: nil, groupID: "1", hasSupportedDirection: false)
    let nilProjection = ScoreNotationProjection(sourceNotes: [
        .init(id: nilIdentity, chordID: nilIdentity, writtenOnTick: 720, writtenDurationTicks: 240,
            writtenPitch: .init(step: "F", octave: 4, alter: 0), writtenRhythm: .init(noteType: .eighth),
            arpeggiates: [nilArpeggio])
    ])
    #expect(nilProjection.sourceNotes.first?.arpeggiates.first?.sourceID == nil)
    #expect(nilProjection.sourceNotes.first?.arpeggiates.first?.hasSupportedDirection == false)
    let nilLayout = GrandStaffNotationLayoutService().makeLayout(projection: nilProjection)
    #expect(nilLayout.items.count == 1)
    #expect(nilLayout.marks.allSatisfy { if case .arpeggio = $0.kind { false } else { true } })
}

@Test
func parserAndProjectionPreserveDiamondOrnamentsAndUnsupportedPerformanceNotationIdentity() throws {
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1">
        <attributes><divisions>1</divisions></attributes>
        <note>
          <pitch><step>C</step><octave>4</octave></pitch>
          <duration>1</duration><type>quarter</type><notehead>diamond</notehead>
          <notations>
            <ornaments><trill-mark/><mordent/></ornaments>
            <glissando type="start" number="1">gliss.</glissando>
            <breath-mark/>
          </notations>
        </note>
      </measure></part>
    </score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let sourceNote = try #require(score.notes.first)
    let plan = makeTestScorePerformancePlan(from: score)
    let originalEvents = plan.noteEvents
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let projectedNote = try #require(projection.sourceNotes.first)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection)
    let item = try #require(layout.items.first)

    #expect(sourceNote.noteheadToken == "diamond")
    #expect(projectedNote.appearance == MusicXMLCoreMapping.noteAppearance(sourceNote.appearance))
    #expect(projectedNote.appearance.notehead == .shape(.diamond))
    #expect(projectedNote.performanceNotations.map(\.kind) == [
        .trillMark,
        .mordent,
        .glissando,
        .breathMark,
    ])
    #expect(projection.fallbacks.count == 1)
    #expect(!projection.fallbacks.contains { $0.kind == .notehead })
    let markFallbacks = projection.fallbacks.filter { $0.reason == .invalidNoteLineEndpoint }
    #expect(markFallbacks.count == 1)
    #expect(Set(markFallbacks.compactMap(\.sourceNotationID)) ==
            Set(sourceNote.performanceNotations.filter { $0.kind == .glissando }.compactMap(\.sourceID).map(MusicXMLCoreMapping.notationID)))
    #expect(Set(markFallbacks.compactMap(\.sourceKindToken)) == ["glissando"])
    #expect(Set(layout.marks.compactMap { mark -> GrandStaffGlyphToken? in
        if case let .ornament(ink) = mark.kind { return ink.glyphToken }
        return nil
    }) == [.ornamentTrill, .ornamentMordent])
    #expect(layout.marks.contains { $0.kind == .articulation(.breathMarkComma) })
    #expect(item.noteheadGlyphToken == .noteheadDiamondBlack)
    #expect(item.xPosition.isFinite)
    #expect(plan.noteEvents == originalEvents)

}

@Test
func spannersKeepNestedLevelsAndViewportContinuationSeparateByKind() throws {
    let score = notationRestAndSpannerScore()
    let base = makeTestScorePerformancePlan(from: score)
    let plan = notationTestPlan(base, events: base.noteEvents.map {
        notationTestEvent($0, midiNote: 60 + ($0.sourceNoteID.sourceOrdinal - 2) * 2)
    })
    #expect(score.notes.compactMap { $0.writtenPitch?.step } == ["C", "D", "E", "F"])
    #expect(plan.noteEvents.map(\.midiNote) == [60, 62, 64, 66])
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score),
        viewportWidthStaffSpaces: 2,
        scrollTick: 180
    )

    #expect(layout.ties.isEmpty)
    #expect(layout.slurs.allSatisfy { $0.id.contains("slur") })
    #expect(layout.tuplets.allSatisfy { $0.id.contains("tuplet") })
    #expect(layout.tuplets.contains { $0.continuesFromPrevious || $0.continuesToNext })
}

@Test
func projectionDeduplicatesGeneratedPerformanceEventsForOneWrittenOccurrence() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: [notationProjectionScore().notes[0]])
    let basePlan = makeTestScorePerformancePlan(from: score)
    let sourceEvent = try #require(basePlan.noteEvents.first)
    let generatedEvents = [0, 1].map { ordinal in
        ScorePerformanceNoteEvent(
            id: ScorePerformanceNoteEventID(
                performedNoteID: sourceEvent.performedNoteID,
                generatedOrdinal: ordinal
            ),
            sourceNoteID: sourceEvent.sourceNoteID,
            performedNoteID: sourceEvent.performedNoteID,
            contributingSourceNoteIDs: sourceEvent.contributingSourceNoteIDs,
            contributingPerformedNoteIDs: sourceEvent.contributingPerformedNoteIDs,
            purpose: .ornament,
            writtenOnTick: sourceEvent.writtenOnTick,
            writtenOffTick: sourceEvent.writtenOffTick,
            performedOnTick: ordinal * 120,
            performedOffTick: ordinal * 120 + 120,
            writtenPitch: sourceEvent.writtenPitch,
            midiNote: sourceEvent.midiNote + ordinal,
            velocityResolution: sourceEvent.velocityResolution,
            staff: sourceEvent.staff,
            voice: sourceEvent.voice,
            handAssignment: sourceEvent.handAssignment,
            fingerings: sourceEvent.fingerings,
            timingProvenance: sourceEvent.timingProvenance
        )
    }
    let plan = ScorePerformancePlan(
        id: basePlan.id,
        sourceScoreIdentity: basePlan.sourceScoreIdentity,
        order: basePlan.order,
        resolution: basePlan.resolution,
        noteEvents: generatedEvents,
        tempoEvents: basePlan.tempoEvents,
        controllerEvents: basePlan.controllerEvents,
        annotations: basePlan.annotations,
        approximations: basePlan.approximations
    )

    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let occurrence = try #require(projection.performedOccurrences.first)
    let item = try #require(GrandStaffNotationLayoutService().makeLayout(projection: projection).items.first)

    #expect(projection.performedOccurrences.count == 1)
    #expect(occurrence.performanceEventIDs == generatedEvents.map(\.id))
    #expect(item.staffStep == -1)
}

private func notationProjectionScore() -> MusicXMLScore {
    MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: [
        MusicXMLNoteEvent(
            sourceID: MusicXMLNoteID(
                partID: "P1",
                sourceMeasureIndex: 0,
                sourceMeasureNumberToken: "1",
                staff: 1,
                voice: 1,
                sourceOrdinal: 0
            ),
            partID: "P1",
            measureNumber: 1,
            tick: 0,
            durationTicks: 960,
            hasExplicitDuration: true,
            writtenPitch: MusicXMLPitch(step: "D", octave: 4, alter: -1, accidentalToken: "flat"),
            writtenRhythm: .init(noteType: .half, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: false,
            isChord: false,
            staff: 1,
            voice: 1,
            articulations: [.staccato]
        ),
        MusicXMLNoteEvent(
            sourceID: MusicXMLNoteID(
                partID: "P1",
                sourceMeasureIndex: 0,
                sourceMeasureNumberToken: "1",
                staff: 2,
                voice: 1,
                sourceOrdinal: 1
            ),
            partID: "P1",
            measureNumber: 1,
            tick: 960,
            durationTicks: 480,
            hasExplicitDuration: true,
            writtenPitch: MusicXMLPitch(step: "C", octave: 4, alter: 1, accidentalToken: "sharp"),
            writtenRhythm: .init(noteType: .quarter, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: false,
            isChord: false,
            staff: 2,
            voice: 1
        ),
    ])
}

private func mixedSourceBeamScore() -> MusicXMLScore {
    let fixtures: [(tick: Int, duration: Int, noteType: MusicXMLNoteType, beams: [MusicXMLBeam])] = [
        (0, 120, .sixteenth, [
            .init(numberToken: "1", value: .begin, repeaterToken: nil, fanToken: nil),
            .init(numberToken: "2", value: .forwardHook, repeaterToken: nil, fanToken: nil),
        ]),
        (120, 240, .eighth, [
            .init(numberToken: "1", value: .continue, repeaterToken: nil, fanToken: nil),
        ]),
        (360, 120, .sixteenth, [
            .init(numberToken: "1", value: .continue, repeaterToken: nil, fanToken: nil),
            .init(numberToken: "2", value: .begin, repeaterToken: nil, fanToken: nil),
        ]),
        (480, 120, .sixteenth, [
            .init(numberToken: "1", value: .end, repeaterToken: nil, fanToken: nil),
            .init(numberToken: "2", value: .end, repeaterToken: nil, fanToken: nil),
        ]),
    ]
    return MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: fixtures.enumerated().map { ordinal, fixture in
        notationRhythmEvent(
            ordinal: ordinal,
            tick: fixture.tick,
            duration: fixture.duration,
            noteType: fixture.noteType,
            beams: fixture.beams
        )
    })
}

private func fallbackBeamRestScore() -> MusicXMLScore {
    let notes = [
        notationRhythmEvent(ordinal: 0, tick: 0, duration: ScoreTimebase.ticksPerQuarter / 16, noteType: .sixteenth),
        notationRhythmEvent(ordinal: 1, tick: ScoreTimebase.ticksPerQuarter / 16, duration: ScoreTimebase.ticksPerQuarter / 16, noteType: .sixteenth, isRest: true),
        notationRhythmEvent(ordinal: 2, tick: ScoreTimebase.ticksPerQuarter / 8, duration: ScoreTimebase.ticksPerQuarter / 16, noteType: .sixteenth),
        notationRhythmEvent(ordinal: 3, tick: ScoreTimebase.ticksPerQuarter, duration: ScoreTimebase.ticksPerQuarter / 2, noteType: .eighth),
        notationRhythmEvent(ordinal: 4, tick: ScoreTimebase.ticksPerQuarter + ScoreTimebase.ticksPerQuarter / 2, duration: ScoreTimebase.ticksPerQuarter / 2, noteType: .eighth),
    ]
    return MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,
        notes: notes,
        timeSignatureEvents: [
            MusicXMLTimeSignatureEvent(
                tick: 0,
                meter: .init(components: [.init(beatGroups: [4], beatType: 4)]),
                scope: MusicXMLScope(partID: "P1", staff: nil, voice: nil)
            ),
        ]
    )
}

private func unsupportedNotationScore() throws -> MusicXMLScore {
    // Invalid format declarations enter through the public parser. Their source IDs
    // are real parsed IDs; the original nil arpeggio identity is covered separately below.
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="SECRET-P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="SECRET-P1"><measure number="1"><attributes><divisions>16</divisions></attributes>
    <note><pitch><step>C</step><alter>0.5</alter><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>eighth</type><accidental>quarter-sharp</accidental><staff>1</staff></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>breve</type><staff>1</staff></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>eighth</type><staff>1</staff><beam number="1">feathered</beam></note>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>eighth</type><staff>1</staff><notations><articulations><scoop line-shape="unsupported"/></articulations><arpeggiate number="1" direction="sideways"/></notations></note>
    </measure></part></score-partwise>
    """
    return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
}

private func notationRhythmEvent(
    ordinal: Int,
    tick: Int,
    duration: Int,
    noteType: MusicXMLNoteType,
    beams: [MusicXMLBeam] = [],
    isRest: Bool = false
) -> MusicXMLNoteEvent {
    MusicXMLNoteEvent(
        sourceID: MusicXMLNoteID(
            partID: "P1",
            sourceMeasureIndex: tick / 1920,
            sourceMeasureNumberToken: String(tick / 1920 + 1),
            staff: 1,
            voice: 1,
            sourceOrdinal: ordinal
        ),
        partID: "P1",
        measureNumber: tick / 1920 + 1,
        tick: tick,
        durationTicks: duration,
            hasExplicitDuration: true,
        writtenPitch: isRest ? nil : .init(step: ["C", "D", "E", "F", "G"][ordinal % 5], octave: 4, alter: 0),
        writtenRhythm: .init(noteType: noteType, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
        isRest: isRest,
        isChord: false,
        beams: beams,
        staff: 1,
        voice: 1
    )
}

private func accidentalStateScore() -> MusicXMLScore {
    let pitches: [(measure: Int, tick: Int, pitch: MusicXMLPitch)] = [
        (0, 0, .init(step: "F", octave: 4, alter: 1)),
        (0, 120, .init(step: "F", octave: 4, alter: 0, accidentalToken: "natural")),
        (0, 240, .init(step: "F", octave: 4, alter: 0)),
        (0, 360, .init(step: "F", octave: 4, alter: 1)),
        (1, 480, .init(step: "F", octave: 4, alter: 0)),
        (1, 600, .init(step: "C", octave: 5, alter: 0.5, accidentalToken: "quarter-sharp")),
    ]
    let notes = pitches.enumerated().map { ordinal, fixture in
        MusicXMLNoteEvent(
            sourceID: MusicXMLNoteID(
                partID: "P1",
                sourceMeasureIndex: fixture.measure,
                sourceMeasureNumberToken: String(fixture.measure + 1),
                staff: 1,
                voice: 1,
                sourceOrdinal: ordinal
            ),
            partID: "P1",
            measureNumber: fixture.measure + 1,
            tick: fixture.tick,
            durationTicks: 120,
            hasExplicitDuration: true,
            writtenPitch: fixture.pitch,
            writtenRhythm: .init(noteType: .sixteenth, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: false,
            isChord: false,
            staff: 1,
            voice: 1
        )
    }
    return MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,
        notes: notes,
        keySignatureEvents: [
            MusicXMLKeySignatureEvent(
                tick: 0,
                signature: .init(content: .traditional(fifths: 1, modeToken: "major")),
                scope: .init(partID: "P1", staff: nil, voice: nil)
            ),
        ],
        transposeEvents: [
            MusicXMLTransposeEvent(
                tick: 0,
                diatonic: -1,
                chromatic: -2,
                octaveChange: 0,
                isDouble: false,
                scope: .init(partID: "P1", staff: nil, voice: nil)
            ),
        ],
        octaveShiftEvents: [
            MusicXMLOctaveShiftEvent(
                tick: 0,
                kind: .up,
                size: 8,
                numberToken: "1",
                scope: .init(partID: "P1", staff: 1, voice: nil)
            ),
        ]
    )
}

private func notationTieScore() -> MusicXMLScore {
    MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: [
        MusicXMLNoteEvent(
            sourceID: MusicXMLNoteID(
                partID: "P1",
                sourceMeasureIndex: 0,
                sourceMeasureNumberToken: "1",
                staff: 1,
                voice: 1,
                sourceOrdinal: 0
            ),
            partID: "P1",
            measureNumber: 1,
            tick: 0,
            durationTicks: 480,
            hasExplicitDuration: true,
            writtenPitch: MusicXMLPitch(step: "C", octave: 4, alter: 0),
            writtenRhythm: .init(noteType: .quarter, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: false,
            isChord: false,
            ties: [MusicXMLTie(
                sourceID: nil,
                sourceElement: .notation,
                role: .start, numberLevel: .init(value: 1), appearance: .init(line: .init(style: .init(placement: .above)))
            )],
            staff: 1,
            voice: 1
        ),
        MusicXMLNoteEvent(
            sourceID: MusicXMLNoteID(
                partID: "P1",
                sourceMeasureIndex: 1,
                sourceMeasureNumberToken: "2",
                staff: 1,
                voice: 1,
                sourceOrdinal: 1
            ),
            partID: "P1",
            measureNumber: 2,
            tick: 480,
            durationTicks: 480,
            hasExplicitDuration: true,
            writtenPitch: MusicXMLPitch(step: "C", octave: 4, alter: 0),
            writtenRhythm: .init(noteType: .quarter, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: false,
            isChord: false,
            ties: [MusicXMLTie(
                sourceID: nil,
                sourceElement: .notation,
                role: .stop, numberLevel: .init(value: 1), appearance: .init(line: .init(style: .init(placement: .above)))
            )],
            staff: 1,
            voice: 1
        ),
    ])
}

private func notationRestAndSpannerScore() -> MusicXMLScore {
    let sourceID: (Int, Int, Int) -> MusicXMLNoteID = { ordinal, staff, voice in
        MusicXMLNoteID(
            partID: "P1",
            sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1",
            staff: staff,
            voice: voice,
            sourceOrdinal: ordinal
        )
    }
    let rests = [
        MusicXMLNoteEvent(
            sourceID: sourceID(0, 2, 2),
            partID: "P1",
            measureNumber: 1,
            tick: 0,
            durationTicks: 480,
            hasExplicitDuration: true,
            writtenRhythm: .init(noteType: .quarter, dotCount: 1, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: true,
            isPrintObjectVisible: true,
            isChord: false,
            staff: 2,
            voice: 2
        ),
        MusicXMLNoteEvent(
            sourceID: sourceID(1, 2, 2),
            partID: "P1",
            measureNumber: 1,
            tick: 480,
            durationTicks: 480,
            hasExplicitDuration: true,
            writtenRhythm: .init(noteType: .quarter, dotCount: 0, duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
            isRest: true,
            isPrintObjectVisible: false,
            isChord: false,
            staff: 2,
            voice: 2
        ),
    ]
    let pitches = ["C", "D", "E", "F"]
    let notes = pitches.enumerated().map { index, step in
        let slurs: [MusicXMLSlur] = switch index {
        case 0:
            [.init(sourceID: nil, role: .start, numberLevel: .init(value: 2), appearance: .init(line: .init(style: .init(placement: .above))))]
        case 1:
            [.init(sourceID: nil, role: .stop, numberLevel: .init(value: 2), appearance: .init(line: .init(style: .init(placement: .above))))]
        case 2:
            [.init(sourceID: nil, role: .start, numberLevel: .init(value: 2), appearance: .init(line: .init(style: .init(placement: .below))))]
        default:
            [.init(sourceID: nil, role: .stop, numberLevel: .init(value: 2), appearance: .init(line: .init(style: .init(placement: .below))))]
        }
        let tuplets: [MusicXMLTuplet] = switch index {
        case 0:
            [.init(sourceID: nil, role: .start, numberLevel: .init(value: 1), bracket: true, placement: .above)]
        case 1:
            [.init(sourceID: nil, role: .start, numberLevel: .init(value: 2), bracket: false, placement: .below)]
        case 2:
            [.init(sourceID: nil, role: .stop, numberLevel: .init(value: 2), bracket: false, placement: .below)]
        default:
            [.init(sourceID: nil, role: .stop, numberLevel: .init(value: 1), bracket: true, placement: .above)]
        }
        return MusicXMLNoteEvent(
            sourceID: sourceID(index + 2, 1, 1),
            partID: "P1",
            measureNumber: 1,
            tick: index * 120,
            durationTicks: 120,
            hasExplicitDuration: true,
            writtenPitch: .init(step: step, octave: 4, alter: 0),
            writtenRhythm: .init(
                noteType: .eighth, dotCount: 0,
                timeModification: .init(actualNotes: 3, normalNotes: 2),
                duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))
            ),
            isRest: false,
            isChord: false,
            slurs: slurs,
            tuplets: tuplets,
            staff: 1,
            voice: 1
        )
    }
    return MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: rests + notes)
}
