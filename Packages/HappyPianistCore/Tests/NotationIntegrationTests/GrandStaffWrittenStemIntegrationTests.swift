import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenStemStylesPreserveSourceAndGeometryAcrossRepeats() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    let attributes: [[String: String]] = [
        ["color": "#FF0000"], ["color": "#800000FF"], ["color": "#000000FF"],
        ["relative-y": "15"], ["relative-y": "-15"], ["relative-y": "-1000"],
        ["default-y": "30"], ["default-y": "-70"], ["default-y": "30", "relative-y": "10"],
        ["default-x": "5"], ["relative-x": "4"], ["default-x": "5", "relative-x": "4"]
    ]
    for direction in ["up", "down"] {
        for staff in [1, 2] {
            for beamed in [false, true] {
                func snapshot(style: [String: String], hidden: Bool = false) throws
                    -> (appearance: ScoreNoteAppearance, layout: GrandStaffNotationLayout, plan: ScorePerformancePlan)
                {
                    let pitch = "<pitch><step>C</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
                    let attrs = style.sorted { $0.key < $1.key }.map { " \($0.key)=\"\($0.value)\"" }.joined()
                    let body = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                    let beam = beamed ? "<beam number=\"1\">begin</beam>" : ""
                    let following = beamed ? "<note>\(pitch)<duration>2</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff><beam number=\"1\">end</beam></note>" : ""
                    let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1">
                    <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <barline location="left"><repeat direction="forward"/></barline>
                    <note\(body)>\(pitch)<duration>\(beamed ? 2 : 4)</duration><voice>1</voice><type>\(beamed ? "eighth" : "quarter")</type><stem\(attrs)>\(direction)</stem><staff>\(staff)</staff>\(beam)</note>\(following)
                    <note><rest/><duration>12</duration><voice>1</voice><type>half</type><dot/><staff>\(staff)</staff></note>
                    <barline location="right"><repeat direction="backward"/></barline>
                    </measure></part></score-partwise>
                    """
                    let source = try parser.parse(data: Data(xml.utf8))
                    let performed = expander.expandRepeatAndEndingIfPossible(score: source)
                    let plan = makeTestScorePerformancePlan(from: performed)
                    let projection = try ScoreNotationProjection(sourceScore: source)
                        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
                    #expect(performed.notes.map(\.appearance) == source.notes.map(\.appearance) + source.notes.map(\.appearance))
                    #expect(projection.sourceNotes.map(\.appearance) == source.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance) })
                    #expect(source.notes[0].appearance.stem.sourceAttributes == MusicXMLOpaqueAttributes(style))
                    #expect(source.notes.dropFirst().allSatisfy { $0.appearance.stem.sourceAttributes == MusicXMLOpaqueAttributes() })
                    return (projection.sourceNotes[0].appearance,
                        service.makeLayout(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure),
                                           viewportWidthStaffSpaces: 240, scrollTick: 0), plan)
                }
                let plain = try snapshot(style: [:])
                let hidden = try snapshot(style: [:], hidden: true)
                for style in attributes {
                    let styled = try snapshot(style: style)
                    #expect(styled.appearance != plain.appearance)
                    #expect(styled.plan.noteEvents == plain.plan.noteEvents)
                    if style["relative-y"] != "-1000", style["default-y"] == nil {
                        #expect(styled.layout != plain.layout)
                    }
                    let suppressed = try snapshot(style: style, hidden: true)
                    #expect(suppressed.appearance != hidden.appearance)
                    #expect(suppressed.plan.noteEvents == hidden.plan.noteEvents)
                    #expect(suppressed.layout == hidden.layout)
                }
            }
        }
    }
}
