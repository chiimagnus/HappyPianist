import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
import Testing

@Test(arguments: ["4", "4-extended-label"])
func writtenNoteheadTextChangesOnlyMeasuredNotation(suffix: String) throws {
    let label = """
    <notehead-text><display-text font-weight="bold">C</display-text><accidental-text>sharp</accidental-text><display-text>\(suffix)</display-text></notehead-text>
    """
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration><type>quarter</type><dot/><accidental>sharp</accidental><stem>up</stem><notehead parentheses="yes">normal</notehead>\(label)</note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let control = try MusicXMLParser().parse(data: Data(xml.replacingOccurrences(of: label, with: "").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: controlExpanded)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    let projection = ScoreNotationProjection(plan: plan, sourceScore: source, performedScore: expanded)
    let controlProjection = ScoreNotationProjection(plan: controlPlan, sourceScore: control, performedScore: controlExpanded)
    #expect(projection.fallbacks.isEmpty)
    #expect(projection.sourceNotes.first?.appearance.noteheadTextRuns.map(\.text) == ["C", "sharp", suffix])
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures, viewportWidthStaffSpaces: 1000)
    let plain = GrandStaffNotationLayoutService().makeLayout(projection: controlProjection, measureSpans: controlExpanded.measures, viewportWidthStaffSpaces: 1000)
    #expect(layout.items.count == 4)
    #expect(layout.items.map(\.occurrenceID) == plain.items.map(\.occurrenceID))
    let metrics = GrandStaffEngravingMetrics()
    for (index, item) in layout.items.enumerated() {
        let controlItem = plain.items[index]
        if index.isMultiple(of: 2) {
            guard case let .text(ink) = item.noteheadInk else {
                Issue.record("Written text did not reach the measured notehead")
                continue
            }
            let bounds = try #require(item.noteheadBounds(metrics: metrics))
            let controlBounds = try #require(controlItem.noteheadBounds(metrics: metrics))
            #expect(ink.runs.count == 3)
            #expect(ink.runs.allSatisfy { !$0.path.isEmpty })
            print("NOTATION_TEXT_HEAD_WIDTH|\(suffix)|\(bounds.width)|\(controlBounds.width)")
            // Short labels can fit without widening; extended labels must
            // reserve their actual ink width instead of overlapping neighbours.
            if suffix != "4" {
                #expect(bounds.width > controlBounds.width)
            }
            #expect(bounds.width >= ink.bounds.width)
            #expect(bounds.height >= ink.bounds.height)
        } else {
            #expect(item.noteheadInk == controlItem.noteheadInk)
        }
    }
}

@Test(arguments: ["rectangle", "square", "oval", "circle", "bracket", "inverted-bracket", "triangle", "diamond",
    "pentagon", "hexagon", "heptagon", "octagon", "nonagon", "decagon"])
func writtenTextFormattingReachesBothOccurrencesWithoutChangingMusic(enclosure: String) throws {
    let attributes = "justify=\"right\" halign=\"right\" valign=\"baseline\" rotation=\"45\" line-height=\"180\""
    let text = "WW\nI"
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>normal</notehead>
    <notehead-text><display-text \(attributes) enclosure="\(enclosure)">\(text)</display-text><accidental-text>sharp</accidental-text></notehead-text></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    func prepared(_ xml: String) throws -> (ScorePerformancePlan, ScoreNotationProjection, GrandStaffNotationLayout) {
        let source = try MusicXMLParser().parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = ScoreNotationProjection(plan: plan, sourceScore: source, performedScore: expanded)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures, viewportWidthStaffSpaces: 1000)
        return (plan, projection, layout)
    }
    let (plan, projection, layout) = try prepared(xml)
    let (controlPlan, _, controlLayout) = try prepared(xml.replacingOccurrences(of: "enclosure=\"\(enclosure)\"", with: "enclosure=\"none\""))
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(projection.fallbacks.isEmpty)
    let sourceRun = try #require(projection.sourceNotes.first?.appearance.noteheadTextRuns.first)
    #expect(sourceRun.text == text)
    #expect(sourceRun.attributes == ["justify": "right", "halign": "right", "valign": "baseline", "rotation": "45", "line-height": "180", "enclosure": enclosure])
    #expect(layout.items.count == 2 && controlLayout.items.count == 2)
    #expect(layout.items.map(\.occurrenceID) == controlLayout.items.map(\.occurrenceID))
    for (item, control) in zip(layout.items, controlLayout.items) {
        guard case let .text(ink) = item.noteheadInk, case let .text(plain) = control.noteheadInk else {
            Issue.record("Formatted runs did not reach the native measured notehead")
            continue
        }
        #expect(ink.runs.count == 2 && plain.runs.count == 2)
        #expect(ink.runs[0].path != plain.runs[0].path)
        #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
        #expect(ink.runs.allSatisfy { !$0.path.isEmpty })
    }
}
