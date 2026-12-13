import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func everyStandardMusicXMLNoteTypeFlowsFromParserToNotationLayout() throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(standardRhythmMusicXML.utf8))
    let expectedTypes = ScoreNoteType.allCases

    #expect(expectedTypes.map(\.rawValue) == [
        "1024th", "512th", "256th", "128th", "64th", "32nd", "16th",
        "eighth", "quarter", "half", "whole", "breve", "long", "maxima",
    ])
    #expect(score.notes.filter { $0.isRest == false }.compactMap { MusicXMLCoreMapping.rhythm($0)?.noteType } == expectedTypes)
    #expect(score.notes.filter(\.isRest).compactMap { MusicXMLCoreMapping.rhythm($0)?.noteType } == expectedTypes)
    #expect(score.notes.first?.durationTicks == 15)

    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: projection,
        viewportWidthStaffSpaces: 10_000
    )

    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.map(\.noteType) == expectedTypes)
    #expect(layout.rests.map(\.noteType) == expectedTypes)
    #expect(layout.items.compactMap(\.noteheadGlyphToken) == [
        .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadBlack,
        .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadHalf,
        .noteheadWhole, .noteheadDoubleWhole, .mensuralWhiteLonga, .mensuralWhiteMaxima,
    ])
    #expect(layout.rests.compactMap(\.glyphToken) == [
        .restOneThousandTwentyFourth, .restFiveHundredTwelfth, .restTwoHundredFiftySixth,
        .restOneHundredTwentyEighth, .restSixtyFourth, .restThirtySecond, .restSixteenth,
        .restEighth, .restQuarter, .restHalf, .restWhole, .restDoubleWhole, .restLonga, .restMaxima,
    ])
    #expect(layout.chords.filter { [.maxima, .long, .breve, .whole].contains($0.noteType) }.allSatisfy { $0.stem.isVisible == false })
    #expect(layout.chords.filter { [.half, .quarter, .eighth, .sixteenth, .thirtySecond, .sixtyFourth, .oneHundredTwentyEighth, .twoHundredFiftySixth, .fiveHundredTwelfth, .oneThousandTwentyFourth].contains($0.noteType) }.allSatisfy { $0.stem.isVisible })
}

@Test
func oneThousandTwentyFourthNotesUseAllEightFallbackBeamLevels() throws {
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,notes: [
        makeOneThousandTwentyFourthNote(ordinal: 0, tick: 0),
        makeOneThousandTwentyFourthNote(ordinal: 1, tick: 15),
    ])
    let base = makeTestScorePerformancePlan(from: score)
    // This fixture deliberately keeps written D4 separate from performed MIDI 61.
    let events = base.noteEvents.enumerated().map { index, event in
        ScorePerformanceNoteEvent(
            id: event.id, sourceNoteID: event.sourceNoteID, performedNoteID: event.performedNoteID,
            contributingSourceNoteIDs: event.contributingSourceNoteIDs,
            contributingPerformedNoteIDs: event.contributingPerformedNoteIDs, purpose: event.purpose,
            writtenOnTick: event.writtenOnTick, writtenOffTick: event.writtenOffTick,
            performedOnTick: event.performedOnTick, performedOffTick: event.performedOffTick,
            writtenPitch: event.writtenPitch, midiNote: 60 + index,
            velocityResolution: event.velocityResolution, staff: event.staff, voice: event.voice,
            handAssignment: event.handAssignment, fingerings: event.fingerings,
            timingProvenance: event.timingProvenance
        )
    }
    let plan = ScorePerformancePlan(
        id: base.id, sourceScoreIdentity: base.sourceScoreIdentity, order: base.order, resolution: base.resolution,
        noteEvents: events, tempoEvents: base.tempoEvents, controllerEvents: base.controllerEvents,
        annotations: base.annotations, approximations: base.approximations, physicalKeyPlan: base.physicalKeyPlan
    )
    #expect(score.notes.compactMap { $0.writtenPitch?.step } == ["C", "D"])
    #expect(plan.noteEvents.map(\.midiNote) == [60, 61])
    let layout = GrandStaffNotationLayoutService().makeLayout(
        projection: try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    )

    #expect(Set(layout.beams.flatMap(\.segments).map(\.level)) == Set(1 ... 8))
}

@Test
func omittedNoteTypesRetainSourceOmissionAndRecoverExactRhythm() throws {
    let explicit = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(standardRhythmMusicXML.utf8))
    let omittedXML = standardRhythmMusicXML.replacingOccurrences(of: "<type>[^<]+</type>", with: "", options: .regularExpression)
    let omitted = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(omittedXML.utf8))
    #expect(omitted.notes.count == explicit.notes.count)
    #expect(omitted.notes.allSatisfy { $0.writtenRhythm?.noteType == nil })
    #expect(omitted.notes.map(\.durationTicks) == explicit.notes.map(\.durationTicks))
    let plan = makeTestScorePerformancePlan(from: omitted)
    let projection = try ScoreNotationProjection(sourceScore: omitted)
        .associatingPerformance(plan: plan, sourceScore: omitted, performedScore: omitted)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, viewportWidthStaffSpaces: 10_000)
    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.map(\.noteType) == ScoreNoteType.allCases)
    #expect(layout.rests.map(\.noteType) == ScoreNoteType.allCases)
}

@Test
func omittedTypesPreserveDotsTupletsCuesAndRepeatedOccurrences() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/omitted-type-notation.musicxml"), encoding: .utf8)
    let explicit = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let omitted = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: "<type>[^<]+</type>", with: "", options: .regularExpression).utf8))
    #expect(omitted.notes.map { MusicXMLCoreMapping.rhythm($0)?.resolvedNoteType } == explicit.notes.map { MusicXMLCoreMapping.rhythm($0)?.noteType })
    #expect(omitted.notes.map { $0.writtenRhythm?.dotCount } == explicit.notes.map { $0.writtenRhythm?.dotCount })
    #expect(omitted.notes.map { $0.writtenRhythm?.timeModification } == explicit.notes.map { $0.writtenRhythm?.timeModification })
    #expect(omitted.notes[0].durationTicks == 1097)
    #expect(MusicXMLCoreMapping.rhythm(omitted.notes[0])?.omittedTypeDuration == .init(units: 16, unitsPerQuarter: 56))
    let expander = MusicXMLStructureExpander()
    let control = expander.expandRepeatAndEndingIfPossible(score: explicit)
    let expanded = expander.expandRepeatAndEndingIfPossible(score: omitted)
    #expect(expanded.notes.count == 22)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: control)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: omitted)
        .associatingPerformance(plan: plan, sourceScore: omitted, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: explicit)
        .associatingPerformance(plan: controlPlan, sourceScore: explicit, performedScore: control)
    #expect(projection.fallbacks.isEmpty)
    #expect(projection.sourceNotes.allSatisfy { $0.writtenRhythm?.noteType == nil })
    let service = GrandStaffNotationLayoutService()
    #expect(service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        == service.makeLayout(projection: controlProjection, measureSpans: control.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0))
}

@Test
func ambiguousOmittedTypesRemainExplicitlyUnresolved() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>10000</divisions></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>10001</duration></note>
    <note><grace/><pitch><step>D</step><octave>4</octave></pitch></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>10000</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(score.notes[0].durationTicks == ScoreTimebase.ticksPerQuarter)
    #expect(MusicXMLCoreMapping.rhythm(score.notes[0])?.resolvedNoteType == nil)
    #expect(MusicXMLCoreMapping.rhythm(score.notes[1])?.resolvedNoteType == nil)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    #expect(projection.fallbacks.map(\.reason) == [.unresolvedNoteType, .unresolvedNoteType])
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, viewportWidthStaffSpaces: 10_000)
    #expect(layout.items.count == 1)
}

@Test
func parserRejectsMissingDurationAndUnsupportedWrittenTypes() {
    for (replacement, expected) in [
        ("<type>Quarter</type>", MusicXMLWrittenRhythmFailure.unsupportedType),
        ("<type>quarter</type>", .missingDuration),
    ] {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch>\(replacement == "<type>quarter</type>" ? "" : "<duration>1</duration>")\(replacement)</note>
        </measure></part></score-partwise>
        """

        #expect(throws: MusicXMLParserError.invalidWrittenRhythm(expected)) {
            try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        }
    }
}

private let standardRhythmMusicXML = """
<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>256</divisions></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>1024th</type></note><note><rest/><duration>1</duration><type>1024th</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>512th</type></note><note><rest/><duration>2</duration><type>512th</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>256th</type></note><note><rest/><duration>4</duration><type>256th</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>128th</type></note><note><rest/><duration>8</duration><type>128th</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>16</duration><type>64th</type></note><note><rest/><duration>16</duration><type>64th</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>32</duration><type>32nd</type></note><note><rest/><duration>32</duration><type>32nd</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>64</duration><type>16th</type></note><note><rest/><duration>64</duration><type>16th</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>128</duration><type>eighth</type></note><note><rest/><duration>128</duration><type>eighth</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>256</duration><type>quarter</type></note><note><rest/><duration>256</duration><type>quarter</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>512</duration><type>half</type></note><note><rest/><duration>512</duration><type>half</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1024</duration><type>whole</type></note><note><rest/><duration>1024</duration><type>whole</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>2048</duration><type>breve</type></note><note><rest/><duration>2048</duration><type>breve</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>4096</duration><type>long</type></note><note><rest/><duration>4096</duration><type>long</type></note>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>8192</duration><type>maxima</type></note><note><rest/><duration>8192</duration><type>maxima</type></note>
</measure></part></score-partwise>
"""

private func makeOneThousandTwentyFourthNote(ordinal: Int, tick: Int) -> MusicXMLNoteEvent {
    MusicXMLNoteEvent(
        sourceID: MusicXMLNoteID(
            partID: "P1",
            sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1",
            staff: 1,
            voice: 1,
            sourceOrdinal: ordinal
        ),
        partID: "P1",
        measureNumber: 1,
        tick: tick,
        durationTicks: 15,
        hasExplicitDuration: true,
        writtenPitch: .init(step: ordinal == 0 ? "C" : "D", octave: 4, alter: 0),
        writtenRhythm: .init(noteType: .oneThousandTwentyFourth, dotCount: 0,
            duration: .init(units: nil, divisions: .init(unitsPerQuarter: 1))),
        isRest: false,
        isChord: false,
        staff: 1,
        voice: 1
    )
}
