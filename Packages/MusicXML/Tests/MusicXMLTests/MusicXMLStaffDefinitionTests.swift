import Foundation
@testable import MusicXML
import Testing

@Test(arguments: [false, true])
func staffDefinitionDeclarationsRetainOrderedSourceScopeAndVisitIdentity(timewise: Bool) throws {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let note = "<note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>"
    let measures = [
        """
        <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><part-symbol top-staff="1" bottom-staff="2" color="#80FF0000" default-x="-12" relative-y="3">square</part-symbol><instruments>1</instruments>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
        <staff-details number="1" print-object="yes" print-spacing="no"><staff-type>cue</staff-type><staff-lines>3</staff-lines><line-detail line="2" width="1.5" color="#FF0000" line-type="wavy"/><line-detail line="3" print-object="no"/><staff-size scaling="50">75</staff-size></staff-details>
        <staff-details number="2"><staff-lines>5</staff-lines></staff-details></attributes>\(String(repeating: note, count: 4))
        """,
        """
        <barline location="left"><repeat direction="forward"/></barline>\(note)
        <attributes><staff-details number="1" print-object="no" print-spacing="yes"/></attributes>
        \(String(repeating: note, count: 3))<barline location="right"><repeat direction="backward"/></barline>
        """,
        """
        <attributes><part-symbol>brace</part-symbol><staff-details><staff-type>regular</staff-type><staff-lines>5</staff-lines><staff-size scaling="100">100</staff-size></staff-details></attributes>
        \(String(repeating: note, count: 4))
        """
    ]
    let body = measures.enumerated().map { index, content in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let xml = "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    let declarations = score.writtenAttributes
    #expect(declarations.map { $0.sourceElement?.name } == ["staves", "part-symbol", "instruments", "staff-details", "staff-details", "staff-details", "part-symbol", "staff-details"])
    #expect(declarations.map(\.sourceOrdinal) == [0, 1, 2, 3, 4, 0, 0, 1])
    #expect(declarations.map(\.sourceMeasureID.sourceMeasureIndex) == [1, 1, 1, 1, 1, 2, 3, 3])
    #expect(declarations.map(\.offsetTicks) == [0, 0, 0, 0, 0, 3840, 0, 0])
    #expect(declarations.allSatisfy { $0.declaredStaffCount == 2 })
    #expect(declarations[1].sourceElement?.text == "square")
    #expect(declarations[1].sourceElement?.attributes["color"] == "#80FF0000")
    let details = try #require(declarations[3].sourceElement)
    #expect(details.attributes == ["number": "1", "print-object": "yes", "print-spacing": "no"])
    #expect(details.children.map(\.name) == ["staff-type", "staff-lines", "line-detail", "line-detail", "staff-size"])
    #expect(details.children.map(\.text) == ["cue", "3", "", "", "75"])
    #expect(details.children[2].attributes == ["line": "2", "width": "1.5", "color": "#FF0000", "line-type": "wavy"])
    #expect(details.children[4].attributes == ["scaling": "50"])
    #expect(score.notes.count == 12 && score.notes.allSatisfy { $0.voice == 1 && $0.staff == 1 })
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(expanded.approximationReason == nil)
    #expect(expanded.score.writtenAttributes == declarations)
    #expect(expanded.score.notes.count == 16)
    #expect(score.filtering(toPartIDs: ["P2"]).writtenAttributes.isEmpty)
}
