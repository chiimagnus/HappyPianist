import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@MainActor
struct GrandStaffWholeMeasureRestTupletDisplayIntegrationTests {
    @Test
    func p2BoundaryWholeMeasureRestKeepsDottedTupletDefaultsThroughPreparedInk() throws {
        try PianoNotationFont.register()
        // P1 Notes 250–261 keeps this rhythm: only an untyped, undotted,
        // unmodified whole-measure rest has no rhythm. P1 TupletDisplay 44–51
        // consumes the retained 3:2 ratio, inferred quarter, and one written dot.
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>3</divisions></attributes>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>3</duration><type>quarter</type><voice>1</voice><staff>1</staff></note>
        </measure><measure number="2">
        <note><rest measure="yes"/><duration>3</duration><dot/>
        <time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>quarter</normal-type><normal-dot/></time-modification>
        <voice>1</voice><staff>1</staff><notations><tuplet type="start" number="1" show-number="both" show-type="both"/></notations></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>3</duration><type>quarter</type><voice>1</voice><staff>1</staff>
        <notations><tuplet type="stop" number="1"/></notations></note>
        <barline location="right"><repeat direction="backward"/></barline>
        </measure></part></score-partwise>
        """
        func render(_ xml: String) throws -> (MusicXMLScore, ScorePerformancePlan,
                                              GrandStaffNotationLayoutService.Prepared, GrandStaffNotationPresentation) {
            let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
            let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
            #expect(performed.notes.count == 6 && performed.notes.filter(\.isMeasureRest).count == 2)
            let plan = makeTestScorePerformancePlan(from: performed)
            let projection = try ScoreNotationProjection(sourceScore: source)
                .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
            let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
                projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: .init(width: 1200, height: 500), lineSpacing: 14, prepared: prepared, overlay: .empty,
                context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(source), atTick: 0),
                focusedHand: nil, scrollTick: 0)
            return (source, plan, prepared, presentation)
        }
        let (score, plan, prepared, presentation) = try render(xml)
        let native = try #require(score.notes.first { $0.isMeasureRest })
        let rhythm = try #require(native.writtenRhythm)
        #expect(native.isRest && native.durationTicks == ScoreTimebase.ticksPerQuarter)
        #expect(rhythm.noteType == nil && rhythm.dotCount == 1)
        #expect(rhythm.duration.units == 3 && rhythm.duration.divisions.unitsPerQuarter == 3)
        #expect(rhythm.timeModification?.actualNotes == 3 && rhythm.timeModification?.normalNotes == 2)
        #expect(rhythm.timeModification?.normalType == .quarter && rhythm.timeModification?.normalDotCount == 1)
        #expect(rhythm.timeModification?.hasNormalType == true)
        let nativeTuplet = try #require(native.tuplets.first(where: { $0.role == .start }))
        #expect(nativeTuplet.actual == nil && nativeTuplet.normal == nil)

        let source = try #require(prepared.input.projection.sourceNotes.first {
            $0.tuplets.contains { $0.role == .start }
        })
        #expect(source.tuplets == native.tuplets.map(MusicXMLCoreMapping.tuplet))
        let tuplet = try #require(source.tuplets.first { $0.role == .start })
        let expectedRhythm = ScoreWrittenRhythm(noteType: nil, dotCount: 1,
            timeModification: .init(actualNotes: 3, normalNotes: 2, normalType: .quarter, normalDotCount: 1),
            omittedTypeDuration: .init(units: 3, unitsPerQuarter: 3))
        #expect(expectedRhythm.resolvedNoteType == .quarter)
        #expect(source.writtenRhythm == expectedRhythm)
        let actual = GrandStaffTupletDisplay(tuplet: tuplet, rhythm: source.writtenRhythm, metrics: prepared.metrics)
        let expected = GrandStaffTupletDisplay(tuplet: tuplet, rhythm: expectedRhythm, metrics: prepared.metrics)
        #expect(actual.actual == .init(number: 3, noteType: .quarter, dotCount: 1))
        #expect(actual.normal == .init(number: 2, noteType: .quarter, dotCount: 1))
        let label = try #require(expected.label)
        #expect(label.runs.count == 7 && !label.bounds.isNull)
        #expect(label.runs.allSatisfy { !$0.path.isEmpty })
        #expect(actual.label == expected.label)
        #expect(!actual.isEmpty)
        #expect(presentation.notationLayout.tuplets.count == 2)
        #expect(presentation.notationLayout.tuplets.allSatisfy { $0.display == expected })

        let controlXML = xml.replacingOccurrences(of: "<rest measure=\"yes\"/><duration>3</duration>",
            with: "<rest measure=\"yes\"/><duration>3</duration><type>quarter</type>")
        let (_, controlPlan, _, control) = try render(controlXML)
        #expect(plan.noteEvents == controlPlan.noteEvents)
        #expect(presentation.notationLayout.tuplets == control.notationLayout.tuplets)
        #expect(try notationRasterInk(presentation).hash == notationRasterInk(control).hash)
    }
}
