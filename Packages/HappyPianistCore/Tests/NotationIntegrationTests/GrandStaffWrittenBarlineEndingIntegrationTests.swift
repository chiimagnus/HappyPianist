import Foundation
import MusicCore
import MusicXML
@testable import Practice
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
    func result(_ middle: String, _ right: String) throws -> (MusicXMLScore, GrandStaffNotationLayout) {
        let xml = template.replacingOccurrences(of: "MIDDLE", with: middle).replacingOccurrences(of: "RIGHT", with: right)
        let score = try MusicXMLParser().parse(data: Data(xml.utf8))
        let projection = ScoreNotationProjection(plan: makeTestScorePerformancePlan(from: score), sourceScore: score)
        return (score, GrandStaffNotationLayoutService().makeLayout(projection: projection,
            measureSpans: score.measures, viewportWidthStaffSpaces: 200, scrollTick: 0))
    }
    let plain = try result("", "")
    let middle = try result("<barline location=\"middle\"><bar-style color=\"#FF0000\">dashed</bar-style></barline>", "")
    let double = try result("", "<barline location=\"right\"><bar-style>light-light</bar-style></barline>")
    let hidden = try result("", "<barline location=\"right\"><bar-style>none</bar-style></barline>")
    #expect(middle.0.notes == plain.0.notes)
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
            let (score, layout) = try result(location == "middle" ? xml : "", location == "right" ? xml : "")
            let tick = location == "middle" ? 2*q : 4*q
            #expect(score.notes == plain.0.notes)
            #expect(score.measures == plain.0.measures)
            let bars = layout.barlines.filter { $0.tick == tick }
            if style == .none {
                #expect(bars.isEmpty)
            } else {
                let bar = try #require(bars.first)
                #expect(bars.count == 1)
                #expect(bar.staffNumber == nil)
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
        let source = try MusicXMLParser().parse(data: Data(template.replacingOccurrences(of: "VISIBLE", with: visibility).utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        return (expanded, ScoreNotationProjection(plan: makeTestScorePerformancePlan(from: expanded),
            sourceScore: source, performedScore: expanded))
    }
    let visible = try result("yes")
    let hidden = try result("no")
    #expect(visible.0.notes == hidden.0.notes)
    #expect(visible.0.measures == hidden.0.measures)
    #expect(visible.1.marks.filter { $0.kind == .endingStart }.compactMap(\.text) == ["Prima", "Seconda"])
    #expect(!hidden.1.marks.contains { $0.kind == .endingStart || $0.kind == .endingStop || $0.kind == .endingDiscontinue })
}
