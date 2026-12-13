import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenTieAndSlurAppearanceSurvivesSourceProjectionAndRepeat() throws {
    for staff in [1, 2] {
        for kind in ["tied", "slur"] {
            func snapshot(start: String = "", stop: String = "", hideStart: Bool = false,
                          hideStop: Bool = false) throws
                -> (ScoreNotationProjection, ScorePerformancePlan, GrandStaffNotationLayout, MusicXMLScore) {
                let octave = staff == 1 ? 5 : 3
                let a = hideStart ? #" print-object="no""# : ""
                let b = hideStop ? #" print-object="no""# : ""
                let tieStart = kind == "tied" ? #"<tie type="start"/>"# : ""
                let tieStop = kind == "tied" ? #"<tie type="stop"/>"# : ""
                let step = kind == "tied" ? "C" : "E"
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <barline location="left"><repeat direction="forward"/></barline>
                <note><pitch><step>C</step><octave>\(octave)</octave></pitch><duration>1</duration>\(tieStart)<voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations\(a)><\(kind) type="start"\(start)/></notations></note>
                <note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>1</duration>\(tieStop)<voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations\(b)><\(kind) type="stop"\(stop)/></notations></note>
                <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
                """
                let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
                let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: expanded)
                let projection = try ScoreNotationProjection(sourceScore: source)
                    .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
                let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
                    measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
                return (projection, plan, layout, source)
            }
            let plain = try snapshot()
            let styled = try snapshot(start: ##" color="#FF0000" line-type="dashed" dash-length="8" space-length="4" orientation="under" default-x="4" relative-y="-8" bezier-x="15" bezier-y="-20" id="curve-start""##,
                stop: #" default-y="25" bezier-x="-15" bezier-y="20" id="curve-end""#)
            #expect(styled.1.noteEvents == plain.1.noteEvents)
            if kind == "tied" {
                #expect(plain.2.ties.count == 2)
                #expect(styled.2.ties.count == plain.2.ties.count)
                #expect(styled.2.ties.map(\.id) == plain.2.ties.map(\.id))
                #expect(styled.3.notes.flatMap(\.ties) != plain.3.notes.flatMap(\.ties))
                #expect(styled.0.curvePairing.spans != plain.0.curvePairing.spans)
                #expect(styled.2.ties != plain.2.ties)
            } else {
                #expect(plain.2.slurs.count == 2)
                #expect(styled.2.slurs.count == plain.2.slurs.count)
                #expect(styled.2.slurs.map(\.id) == plain.2.slurs.map(\.id))
                #expect(styled.3.notes.flatMap(\.slurs) != plain.3.notes.flatMap(\.slurs))
                #expect(styled.0.curvePairing.spans != plain.0.curvePairing.spans)
                #expect(styled.2.slurs != plain.2.slurs)
            }
            let appearances = kind == "tied" ? styled.2.ties.map(\.appearance) : styled.2.slurs.map(\.appearance)
            for appearance in appearances {
                #expect(appearance.line.lineType == .dashed)
                #expect(appearance.line.dashLength == 0.8 && appearance.line.spaceLength == 0.4)
                #expect(appearance.line.argb == 0xFFFF0000)
                #expect(appearance.isOver == false)
                #expect(!appearance.anchorIsAbove(voice: 1) && !appearance.curveIsAbove(voice: 1))
                #expect(appearance.start.position?.defaultX == 0.4)
                #expect(appearance.start.position?.relativeY == -0.8)
                #expect(appearance.end.position?.defaultY == 2.5)
                #expect(appearance.start.controlX == 1.5 && appearance.start.controlY == -2)
                #expect(appearance.end.controlX == -1.5 && appearance.end.controlY == 2)
            }
            let raw = kind == "tied"
                ? styled.3.notes.flatMap(\.ties).filter { $0.sourceElement == .notation }.map(\.sourceAttributes)
                : styled.3.notes.flatMap(\.slurs).map(\.sourceAttributes)
            #expect(raw.count == 2)
            #expect(Set(raw.compactMap { $0.sourceValue(for: "id") }) == ["curve-start", "curve-end"])
            #expect(raw.first?.sourceValue(for: "bezier-y") == "-20")
            #expect(styled.0.curvePairing.spans == MusicXMLCurvePairing(notes: styled.3.notes).spans.map(MusicXMLCoreMapping.curveSpan))
            for (a, b) in [(true, false), (false, true), (true, true)] {
                let hidden = try snapshot(hideStart: a, hideStop: b)
                #expect(hidden.1.noteEvents == plain.1.noteEvents)
                if kind == "tied" { #expect(hidden.2.ties.isEmpty) }
                else { #expect(hidden.2.slurs.isEmpty) }
            }
        }
    }
}
