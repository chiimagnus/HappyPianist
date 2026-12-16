import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
import Testing

@Test(arguments: [false, true])
func typedFingeringAppearanceKeepsOrderedInkWithoutChangingPerformanceWire(hasSourceID: Bool) throws {
    let noteID = MusicXMLNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let fingeringID = hasSourceID ? MusicXMLFingeringID(sourceNoteID: noteID, sourceOrdinal: 0) : nil
    let red = MusicXMLFingering(sourceID: fingeringID, text: "1", hand: .right,
        appearance: .init(style: .init(color: 0xffff0000, placement: .above)))
    let blue = MusicXMLFingering(sourceID: fingeringID, text: "1", hand: .right,
        appearance: .init(style: .init(color: 0xff0000ff, placement: .above), isPrintObjectVisible: false))
    #expect(red != blue)
    #expect(Set([red, blue]).count == 2)
    #expect(MusicXMLCoreMapping.fingering(red) == MusicXMLCoreMapping.fingering(blue))
    #expect(Set([red, blue].map(MusicXMLCoreMapping.fingering)).count == 1)

    func source(_ fingerings: [MusicXMLFingering]) -> MusicXMLScore {
        .init(ticksPerQuarter: ScoreTimebase.ticksPerQuarter, notes: [
            .init(sourceID: noteID, partID: "P1", measureNumber: 1, tick: 0,
                durationTicks: ScoreTimebase.ticksPerQuarter,
                writtenPitch: .init(step: "C", octave: 4, alter: 0),
                isRest: false, isChord: false, staff: 1, voice: 1, fingerings: fingerings)
        ])
    }
    let original = source([red, red])
    let styled = source([red, blue])
    let originalPlan = typedMappingPlan(original)
    let styledPlan = typedMappingPlan(styled)
    #expect(originalPlan.noteEvents.count == 1)
    #expect(styledPlan.noteEvents.first?.fingerings.count == 2)
    #expect(styledPlan == originalPlan)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let originalWire = try encoder.encode(originalPlan)
    let styledWire = try encoder.encode(styledPlan)
    #expect(styledWire == originalWire)
    #expect(try JSONDecoder().decode(ScorePerformancePlan.self, from: styledWire) == originalPlan)

    let projection = try ScoreNotationProjection(sourceScore: styled)
        .associatingPerformance(plan: styledPlan, sourceScore: styled, performedScore: styled)
    let written = try #require(projection.sourceNotes.first?.fingerings)
    #expect(written.count == 2)
    #expect(written.map(\.fingering) == [red, blue].map(MusicXMLCoreMapping.fingering))
    #expect(written.map { $0.fingering.sourceID != nil } == [hasSourceID, hasSourceID])
    #expect(written.map(\.appearance.style.color) == [0xffff0000, 0xff0000ff])
    #expect(written.map(\.appearance.style.placement) == [.above, .above])
    #expect(written.map(\.appearance.isPrintObjectVisible) == [true, false])
}

@Test(arguments: ["9", "-1", String(Int.max), String(Int.min), " 9 ", " -1 "], [false, true])
func invalidStartingTremoloCannotBorrowTheStopStrokeCount(token: String, tolerantRole: Bool) throws {
    let start = tolerantRole ? " START " : "start"
    let stop = tolerantRole ? " STOP " : "stop"
    let xml = """
    <score-partwise version="4.0">
      <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
      <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><ornaments><tremolo type="\(start)">\(token)</tremolo></ornaments></notations></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><ornaments><tremolo type="\(stop)">1</tremolo></ornaments></notations></note>
      </measure></part>
    </score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let timing = try ScoreTimingScheduleBuilder().build(notes: source.notes)
    #expect(timing.generatedNotes.isEmpty)
    #expect(timing.notationResolutions.count == 2)
    #expect(timing.notationResolutions.allSatisfy {
        $0.status == .unsupported(reason: "two-note-tremolo-marks-missing-or-invalid")
    })
    #expect(timing.notationResolutions.allSatisfy { $0.sourceNotationID != nil })
    let plan = typedMappingPlan(source)
    #expect(plan.noteEvents.map(\.midiNote) == [60, 62])
    #expect(plan.noteEvents.allSatisfy { $0.purpose == .source })
    #expect(plan.noteEvents.map(\.performedOnTick) == [0, ScoreTimebase.ticksPerQuarter])
    #expect(plan.noteEvents.map(\.performedOffTick) == [ScoreTimebase.ticksPerQuarter, 2 * ScoreTimebase.ticksPerQuarter])
}

func typedMappingPlan(_ score: MusicXMLScore) -> ScorePerformancePlan {
    let timing: ScoreTimingSchedule
    do {
        timing = try ScoreTimingScheduleBuilder().build(notes: score.notes)
    } catch {
        preconditionFailure("Invalid mapping fixture timing: \(error)")
    }
    let instrument = MusicXMLLogicalInstrument(id: "typed-mapping-piano", memberPartIDs: ["P1"],
        classification: .piano, evidence: [])
    return ScorePerformancePlanBuilder().build(
        sourceIdentity: .init(songID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            scoreRevision: "typed-mapping", logicalInstrumentID: instrument.id),
        order: .init(requested: .written, applied: .written), logicalInstrument: instrument,
        notes: score.notes, timingSchedule: timing,
        velocityResolver: .init(dynamicEvents: score.dynamicEvents), expressivity: .init(),
        handAssignments: [:])
}

@Test func typedStyleMappingKeepsEmptyAndOpaqueOnlyValuesEmpty() {
    var cleared = MusicXMLStyle(color: 1)
    cleared.color = nil
    cleared.declaredFields = []
    let opaque = MusicXMLStyle(sourceAttributes: .init(["vendor-only": " raw "]))
    for source in [MusicXMLStyle(), cleared, opaque] {
        #expect(MusicXMLCoreMapping.style(source) == ScoreWrittenStyle())
    }
    #expect(opaque.sourceAttributes.sourceValue(for: "vendor-only") == " raw ")
}

@Test func typedStyleMappingPreservesResetsAndPresentEmptyValues() {
    let reset = MusicXMLCoreMapping.style(.init(declaredFields: [.color, .fontFamilies]))
    #expect(reset == ScoreWrittenStyle(declaredFields: [.color, .fontFamilies]))
    let inherited = ScoreWrittenStyle(position: .init(defaultY: 12), color: 7,
        placement: .below, fontFamilies: ["Inherited"])
    #expect(inherited.merging(reset) == ScoreWrittenStyle(position: .init(defaultY: 12),
        placement: .below, declaredFields: [.color, .fontFamilies]))

    let source = MusicXMLStyle(position: .init(defaultX: 0), color: 0,
        fontFamilies: [], fontSize: .points(0), underline: 0,
        preservesWhitespace: false, language: "", smuflName: "")
    let expected = ScoreWrittenStyle(position: .init(defaultX: 0), color: 0,
        fontFamilies: [], fontSize: .points(0), underline: 0,
        preservesWhitespace: false, language: "", smuflName: "")
    #expect(MusicXMLCoreMapping.style(source) == expected)
}

@Test func typedStyleMappingPreservesFloatingPointBits() {
    let nan = Double(bitPattern: 0x7ff8000000000042)
    let negativeZero = Double(bitPattern: 0x8000000000000000)
    let source = MusicXMLStyle(
        position: .init(defaultX: nan, defaultY: negativeZero,
            relativeX: .infinity, relativeY: -.infinity),
        fontSize: .points(negativeZero), letterSpacing: nan,
        lineHeight: negativeZero, rotation: .leastNonzeroMagnitude)
    let mapped = MusicXMLCoreMapping.style(source)
    let actual = [mapped.position.defaultX, mapped.position.defaultY,
        mapped.position.relativeX, mapped.position.relativeY,
        mapped.letterSpacing, mapped.lineHeight, mapped.rotation].map { $0?.bitPattern }
    let expected: [UInt64?] = [nan.bitPattern, negativeZero.bitPattern,
        Double.infinity.bitPattern, (-Double.infinity).bitPattern,
        nan.bitPattern, negativeZero.bitPattern, Double.leastNonzeroMagnitude.bitPattern]
    #expect(actual == expected)
    if case let .points(size)? = mapped.fontSize {
        #expect(size.bitPattern == negativeZero.bitPattern)
    } else {
        Issue.record("Typed points must retain their original Double")
    }
}

@Test func typedAppearanceMappingKeepsDefaultsAndStyleRolesDistinct() throws {
    #expect(MusicXMLCoreMapping.noteAppearance(.init())
        == ScoreNoteAppearance(noteheadParenthesized: false))
    let source = MusicXMLNoteAppearance(
        note: .init(color: 1), dots: [.init(color: 2)], stem: .init(color: 3),
        notehead: .init(color: 4, smuflName: "noteheadDiamondWhite"), noteheadShape: .diamond,
        accidental: .init(kind: .flat, smuflName: "accidentalFlat", style: .init(color: 5),
            parentheses: true, bracket: true),
        noteheadParenthesized: true)
    let flat = try #require(ScoreNamedAccidentalGlyph(name: "accidentalFlat"))
    let expected = ScoreNoteAppearance(
        notehead: .named(.noteheadDiamondWhite),
        noteheadStyle: .init(color: 4, smuflName: "noteheadDiamondWhite"),
        accidental: .symbol(.named(flat)),
        accidentalStyle: .init(color: 5, smuflName: "accidentalFlat"),
        noteStyle: .init(color: 1), dotStyles: [.init(color: 2)], stemStyle: .init(color: 3),
        noteheadParenthesized: true, accidentalParenthesized: true, accidentalBracketed: true)
    #expect(MusicXMLCoreMapping.noteAppearance(source) == expected)
}
