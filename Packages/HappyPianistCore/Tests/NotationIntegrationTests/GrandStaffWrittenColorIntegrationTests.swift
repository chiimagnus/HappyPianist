import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func explicitHeadAndAccidentalColorsSurviveRepeatedOccurrences() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
      <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
      <barline location="left"><repeat direction="forward"/></barline>
      <note><pitch><step>C</step><alter>1</alter><octave>5</octave></pitch><duration>1</duration><type>quarter</type>
        <accidental color="#800000FF" parentheses="yes">sharp</accidental><notehead color="#FF0000">diamond</notehead></note>
      <note><pitch><step>D</step><alter>-1</alter><octave>5</octave></pitch><duration>1</duration><type>quarter</type>
        <accidental color="#00FF0000">flat</accidental><notehead color="#4000FF00">normal</notehead></note>
      <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(
        of: " color=\\\"#[0-9A-F]+\\\"", with: "", options: .regularExpression).utf8))
    let expander = MusicXMLStructureExpander()
    let expanded = expander.expandRepeatAndEndingIfPossible(score: source)
    let expandedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: expandedControl)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: controlPlan, sourceScore: control, performedScore: expandedControl)
    #expect(source.notes.map { $0.appearance.notehead.sourceAttributes.sourceValue(for: "color") } == ["#FF0000", "#4000FF00"])
    #expect(source.notes.map { $0.appearance.accidental.style.sourceAttributes.sourceValue(for: "color") } == ["#800000FF", "#00FF0000"])
    #expect(projection.sourceNotes.map(\.appearance) == source.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance) })
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    let controlLayout = service.makeLayout(projection: controlProjection, measureSpans: expandedControl.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(layout.items.count == 4)
    #expect(layout.items != controlLayout.items)
    #expect(layout.items.map(\.noteheadARGB) == [0xFFFF0000, 0x4000FF00, 0xFFFF0000, 0x4000FF00])
    #expect(layout.items.map { $0.displayedAccidental?.argb } == [0x800000FF, 0x00FF0000, 0x800000FF, 0x00FF0000])
    #expect(controlLayout.items.allSatisfy { $0.noteheadARGB == nil && $0.displayedAccidental?.argb == nil })
    #expect(layout.items.map(\.xPosition) == controlLayout.items.map(\.xPosition))
    #expect(layout.items.map(\.staffStep) == controlLayout.items.map(\.staffStep))
    #expect(layout.chords == controlLayout.chords)
    #expect(projection.fallbacks.isEmpty)
}
