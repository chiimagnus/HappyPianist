import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func ordinaryAccidentalStyleControlsWrittenGeometryAcrossRepeats() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    let metrics = GrandStaffEngravingMetrics()
    for staff in [1, 2] {
        for noteSize in ["full", "cue", "grace-cue", "large"] {
            func snapshot(_ attributes: String, hidden: Bool = false) throws -> (GrandStaffNotationLayout, GrandStaffNotationLayoutService.Prepared, ScorePerformancePlan) {
                let octave = staff == 1 ? 5 : 3
                let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><barline location="left"><repeat direction="forward"/></barline>
                <note\(visibility)><pitch><step>F</step><alter>1</alter><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type size="\(noteSize)">quarter</type><accidental parentheses="yes" bracket="yes" color="#FF0000"\(attributes)>sharp</accidental><staff>\(staff)</staff></note>
                <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
                """
                let score = try parser.parse(data: Data(xml.utf8))
                let performed = expander.expandRepeatAndEndingIfPossible(score: score)
                let plan = makeTestScorePerformancePlan(from: performed)
                let projection = try ScoreNotationProjection(sourceScore: score)
                    .associatingPerformance(plan: plan, sourceScore: score, performedScore: performed)
                let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
                let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 240, scrollTick: 0)
                return (layout, prepared, plan)
            }
            let (plain, _, plan) = try snapshot("")
            #expect(plain.items.count == 2)
            let (large, _, largePlan) = try snapshot(" size=\"large\" font-size=\"18\"")
            let (full, _, fullPlan) = try snapshot(" size=\"full\" font-size=\"18\"")
            let (cue, _, cuePlan) = try snapshot(" size=\"cue\" font-size=\"4.5\"")
            for p in [largePlan, fullPlan, cuePlan] { #expect(p.noteEvents == plan.noteEvents) }
            #expect(large.items != plain.items)
            for (a, b) in zip(large.items, full.items) {
                #expect(a.horizontalInkExtents(metrics: metrics).left > b.horizontalInkExtents(metrics: metrics).left)
                #expect(a.accidentalLayout?.scale == 2.5 && b.accidentalLayout?.scale == 2)
            }
            for (a, b) in zip(full.items, cue.items) {
                #expect(a.horizontalInkExtents(metrics: metrics).left > b.horizontalInkExtents(metrics: metrics).left)
            }
            let (half, _, _) = try snapshot(" font-size=\"4.5\"")
            let (css, _, _) = try snapshot(" font-size=\"x-large\"")
            for (original, (small, enlarged)) in zip(plain.items, zip(half.items, css.items)) {
                let originalScale = try #require(original.accidentalLayout).scale
                #expect(small.accidentalLayout?.scale == originalScale * 0.5)
                #expect(enlarged.accidentalLayout?.scale == originalScale * 1.44)
            }
            let (offset, _, offsetPlan) = try snapshot(" relative-x=\"-30\" relative-y=\"20\"")
            #expect(offsetPlan.noteEvents == plan.noteEvents)
            for (a, b) in zip(plain.items, offset.items) {
                let aa = try #require(a.accidentalLayout)
                let bb = try #require(b.accidentalLayout)
                #expect(abs(aa.xOffsetStaffSpaces - bb.xOffsetStaffSpaces - 3) < 1e-9)
                #expect(a.staffStep == b.staffStep)
                #expect(bb.staffStep - aa.staffStep == 4)
            }
            let (absolute, absolutePrepared, absolutePlan) = try snapshot(" default-x=\"-60\" relative-x=\"-10\" default-y=\"90\" relative-y=\"20\"")
            let (equivalent, _, _) = try snapshot(" default-x=\"-70\" default-y=\"110\"")
            #expect(absolutePlan.noteEvents == plan.noteEvents)
            #expect(absolute.items.map(\.accidentalLayout) == equivalent.items.map(\.accidentalLayout))
            for item in absolute.items {
                let placement = try #require(item.accidentalLayout)
                #expect(placement.staffStep == 30)
                let headLeft = item.noteheadXOffset * metrics.noteheadColumnWidth * metrics.glyphScale(size: item.noteSize)
                    + (try #require(item.noteheadBounds(metrics: metrics))).minX * metrics.glyphScale(size: item.noteSize)
                #expect(abs(placement.xOffsetStaffSpaces - headLeft + 7) < 1e-9)
            }
            #expect(absolute != plain)
            #expect(absolutePrepared.staffExtentSteps.contains { $0.staffNumber == staff && $0.step >= 30 })
            let (zero, _, zeroPlan) = try snapshot(" font-size=\"0\"")
            #expect(zero.items.map(\.id) == plain.items.map(\.id))
            #expect(zeroPlan.noteEvents == plan.noteEvents)
            #expect(zeroPlan.controllerEvents == plan.controllerEvents)
            #expect(zeroPlan.tempoEvents == plan.tempoEvents)
            for item in zero.items {
                let accidental = try #require(item.accidentalLayout)
                #expect(accidental.scale == 0)
                #expect(accidental.bounds.width == 0 && accidental.bounds.height == 0)
            }
            let (invalid, _, invalidPlan) = try snapshot(" size=\"invalid\" font-size=\"invalid\" relative-x=\"nan\" default-y=\"inf\"")
            #expect(invalid == plain && invalidPlan.noteEvents == plan.noteEvents)
            let (hidden, _, hiddenPlan) = try snapshot(" size=\"large\" font-size=\"18\" default-x=\"-100\"", hidden: true)
            let (hiddenPlain, _, _) = try snapshot("", hidden: true)
            #expect(hidden == hiddenPlain && hiddenPlan.noteEvents == plan.noteEvents)
        }
    }
}

@Test
func displacedOrdinaryAccidentalRemainsInViewportWhenOwnerIsOutside() throws {
    let service = GrandStaffNotationLayoutService()
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    for staff in [1, 2] {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>F</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>1</duration><type>quarter</type><accidental relative-x="300" default-y="160">sharp</accidental><staff>\(staff)</staff></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """
        let score = try parser.parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
        let prepared = service.prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
        let view = GrandStaffNotationPresentationViewModel()
        func snapshot(tick: Double) -> GrandStaffNotationPresentation {
            view.makePresentation(size: .init(width: 360, height: 320), lineSpacing: 22,
                prepared: prepared, overlay: .empty, context: nil, focusedHand: nil, scrollTick: tick)
        }
        let first = snapshot(tick: 0)
        let second = snapshot(tick: Double(ScoreTimebase.ticksPerQuarter))
        let item = try #require(second.notationLayout.items.first { $0.tick == 0 })
        let accidental = try #require(item.accidentalLayout)
        let layout = second.viewportLayout
        #expect(item.xPosition < -0.2)
        let x = layout.xPosition(item.xPosition, clamped: false)
        #expect(x + accidental.bounds.maxX * layout.lineSpacing > layout.contentMinX)
        #expect(x + accidental.bounds.minX * layout.lineSpacing < layout.contentMaxX)
        let bottom = layout.yPosition(staffStep: 0, staffNumber: staff) + layout.canvasYOffset
        #expect(bottom - accidental.bounds.maxY * layout.lineSpacing >= 0)
        #expect(bottom - accidental.bounds.minY * layout.lineSpacing <= layout.requiredHeight)
        #expect(first.viewportLayout.requiredHeight == layout.requiredHeight)
    }
}
