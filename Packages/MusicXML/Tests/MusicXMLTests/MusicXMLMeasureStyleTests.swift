import Foundation
@testable import MusicXML
import Testing

@Test(arguments: [false, true])
func measureStyleDeclarationsRemainSourceFactsAcrossFormatsAndRepeats(timewise: Bool) throws {
    let header = """
    <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    """
    let quarter = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>"
    let fullRest = "<note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice><staff>1</staff></note>"
    let measures = [
        """
        <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <measure-style number="1" id="rests" color="#FF0000" font-size="14"><multiple-rest use-symbols="yes">2</multiple-rest></measure-style></attributes>
        \(fullRest)
        """,
        fullRest,
        """
        <barline location="left"><repeat direction="forward"/></barline>
        <attributes><measure-style number="1"><measure-repeat type="start" slashes="2">1</measure-repeat></measure-style></attributes>
        \(quarter)\(quarter)
        <attributes><measure-style number="2"><beat-repeat type="start" slashes="2" use-dots="yes"><slash-type>eighth</slash-type><slash-dot/><except-voice>2</except-voice></beat-repeat></measure-style></attributes>
        \(quarter)\(quarter)
        <barline location="right"><repeat direction="backward"/></barline>
        """,
        """
        <attributes><measure-style number="1"><measure-repeat type="stop"/></measure-style><measure-style number="2"><beat-repeat type="stop"/></measure-style>
        <measure-style><slash type="start" use-stems="yes"><slash-type>quarter</slash-type><except-voice>3</except-voice></slash></measure-style></attributes>
        \(quarter)\(quarter)
        <attributes><measure-style><slash type="stop"/></measure-style></attributes>
        \(quarter)\(quarter)
        """
    ]
    let body = measures.enumerated().map { i, body in
        "<measure number=\"\(i+1)\">" + (timewise ? "<part id=\"P1\">\(body)</part>" : body) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let xml = "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    let styles = score.writtenAttributes.filter { $0.sourceElement?.name == "measure-style" }
    #expect(styles.count == 7)
    #expect(styles.map(\.sourceMeasureID.sourceMeasureIndex) == [1, 3, 3, 4, 4, 4, 4])
    #expect(styles.map(\.sourceOrdinal) == [1, 0, 1, 0, 1, 2, 3])
    let q = 3840
    #expect(styles.map(\.offsetTicks) == [0, 0, 2*q, 0, 0, 0, 2*q])
    let rest = try #require(styles.first)
    #expect(rest.sourceElement?.attributes == ["number": "1", "id": "rests", "color": "#FF0000", "font-size": "14"])
    #expect(rest.sourceElement?.children.first?.name == "multiple-rest")
    #expect(rest.sourceElement?.children.first?.text == "2")
    #expect(rest.sourceElement?.children.first?.attributes == ["use-symbols": "yes"])
    let beat = try #require(styles.first { $0.sourceElement?.children.first?.name == "beat-repeat" })
    #expect(beat.sourceElement?.children.first?.children.map(\.name) == ["slash-type", "slash-dot", "except-voice"])
    #expect(beat.sourceElement?.children.first?.children.map(\.text) == ["eighth", "", "2"])
    let performed = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(performed.approximationReason == nil)
    #expect(performed.score.writtenAttributes == score.writtenAttributes)
    #expect(performed.score.notes.count == 14)
    #expect(score.filtering(toPartIDs: ["P2"]).writtenAttributes.isEmpty)
}
