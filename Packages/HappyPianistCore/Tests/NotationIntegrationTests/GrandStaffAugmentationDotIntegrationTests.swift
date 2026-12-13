import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenAugmentationDotsKeepIndependentAppearanceAndGeometryAcrossRepeats() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    let styles: [[String: String]] = [
        ["color": "#FF0000"], ["color": "#800000FF"], ["color": "#000000FF"],
        ["font-size": "18"], ["font-size": "small"], ["font-size": "xx-large"],
        ["default-x": "24"], ["relative-x": "10"], ["default-y": "15"], ["relative-y": "-10"],
        ["default-x": "24", "relative-x": "10", "default-y": "15", "relative-y": "-10"],
        ["font-family": "Bravura", "font-style": "italic", "font-weight": "bold"]
    ]
    for isRest in [false, true] {
        for step in ["B", "C"] {
            func snapshot(dots: [[String: String]], bodyAttributes: String = "") throws
                -> (appearance: MusicXMLNoteAppearance, layout: GrandStaffNotationLayout, plan: ScorePerformancePlan)
            {
                let octave = step == "B" ? 4 : 5
                let content = isRest
                    ? "<rest><display-step>\(step)</display-step><display-octave>\(octave)</display-octave></rest>"
                    : "<pitch><step>\(step)</step><octave>\(octave)</octave></pitch>"
                let dotXML = dots.map { values in
                    "<dot" + values.sorted { $0.key < $1.key }.map { " \($0.key)=\"\($0.value)\"" }.joined() + "/>"
                }.joined()
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1">
                <attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
                <clef><sign>G</sign><line>2</line></clef></attributes>
                <barline location="left"><repeat direction="forward"/></barline>
                <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type></note>
                <note\(bodyAttributes)>\(content)<duration>14</duration><voice>1</voice><type>quarter</type>\(dotXML)</note>
                <note><pitch><step>A</step><octave>4</octave></pitch><duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
                <barline location="right"><repeat direction="backward"/></barline>
                </measure></part></score-partwise>
                """
                let source = try parser.parse(data: Data(xml.utf8))
                let performed = expander.expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: performed)
                let projection = try ScoreNotationProjection(sourceScore: source)
                    .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
                #expect(source.notes[1].writtenRhythm?.dotCount == 2)
                #expect(source.notes[1].appearance.dots.map(\.sourceAttributes) == dots.map(MusicXMLOpaqueAttributes.init))
                #expect(source.notes[0].appearance.dots.isEmpty)
                #expect(source.notes[2].appearance.dots.map(\.sourceAttributes) == [MusicXMLOpaqueAttributes(), MusicXMLOpaqueAttributes()])
                #expect(performed.notes.map(\.appearance) == source.notes.map(\.appearance) + source.notes.map(\.appearance))
                #expect(projection.sourceNotes.map(\.appearance) == source.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance) })
                let layout = service.makeLayout(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure),
                    viewportWidthStaffSpaces: 240, scrollTick: 0)
                return (source.notes[1].appearance, layout, plan)
            }
            let plain = try snapshot(dots: [[:], [:]])
            let hidden = try snapshot(dots: [[:], [:]], bodyAttributes: " print-object=\"no\" print-dot=\"no\"")
            for index in 0 ..< 2 {
                var above = [[String: String](), [:]]
                above[index] = ["placement": "above"]
                var below = [[String: String](), [:]]
                below[index] = ["placement": "below"]
                let a = try snapshot(dots: above)
                let b = try snapshot(dots: below)
                #expect(a.appearance != b.appearance)
                #expect(a.plan.noteEvents == plain.plan.noteEvents && b.plan.noteEvents == plain.plan.noteEvents)
                if step == "B" {
                    #expect(a.layout != b.layout)
                } else {
                    #expect(a.layout == b.layout)
                }
                for style in styles {
                    var values = [[String: String](), [:]]
                    values[index] = style
                    let styled = try snapshot(dots: values)
                    #expect(styled.appearance != plain.appearance)
                    #expect(styled.plan.noteEvents == plain.plan.noteEvents)
                    if style["font-family"] == nil {
                        #expect(styled.layout != plain.layout)
                    }
                    let suppressed = try snapshot(dots: values, bodyAttributes: " print-object=\"no\" print-dot=\"no\"")
                    #expect(suppressed.appearance != hidden.appearance)
                    #expect(suppressed.layout == hidden.layout)
                }
            }
        }
    }
}
