import Foundation
import MusicCore
@testable import MusicXML
import Testing

@Test(arguments: [false, true])
func writtenPrintDeclarationsKeepDefaultsAndMeasureIdentityThroughRepeatedVisits(timewise: Bool) throws {
    let defaults = """
    <defaults><scaling><millimeters>7</millimeters><tenths>40</tenths></scaling>
    <page-layout><page-height>1500</page-height><page-width>950</page-width></page-layout></defaults>
    """
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let note = "<note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>whole</type></note>"
    let measures = [
        "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>" + note,
        "<print new-system=\"yes\" id=\"printed-system\"><part-name-display><display-text xml:space=\"preserve\"> A &amp; B </display-text></part-name-display></print><barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
        note + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    ]
    let body = measures.enumerated().map { index, content in
        let style = index == 1 ? " width=\"400\" text=\"2a\"" : index == 0 ? " implicit=\"yes\"" : ""
        return "<measure number=\"\(index + 1)\"\(style)>" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let xml = "<\(root) version=\"4.0\">\(defaults)\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    let score = try MusicXMLParser().parse(data: Data(xml.utf8))
    let raw = try #require(score.writtenDefaults)
    #expect(raw.children.map(\.name) == ["scaling", "page-layout"])
    #expect(raw.children[0].children.map(\.text) == ["7", "40"])
    #expect(score.writtenMeasureAttributes[score.measures[0].sourceMeasureID]?["implicit"] == "yes")
    #expect(score.writtenMeasureAttributes[score.measures[1].sourceMeasureID]?["width"] == "400")
    #expect(score.writtenMeasureAttributes[score.measures[1].sourceMeasureID]?["text"] == "2a")
    let declaration = try #require(score.writtenAttributes.first { $0.element.name == "print" })
    #expect(declaration.sourceMeasureID == score.measures[1].sourceMeasureID && declaration.offsetTicks == 0)
    #expect(declaration.element.attributes == ["new-system": "yes", "id": "printed-system"])
    #expect(declaration.element.children.first?.children.first?.text == " A & B ")
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(expanded.approximationReason == nil)
    #expect(expanded.score.notes.count == 5)
    #expect(expanded.score.writtenDefaults == score.writtenDefaults)
    #expect(expanded.score.writtenMeasureAttributes == score.writtenMeasureAttributes)
    #expect(expanded.score.writtenAttributes == score.writtenAttributes)
    #expect(score.filtering(toPartIDs: ["P2"]).writtenMeasureAttributes.isEmpty)
    #expect(score.filtering(toPartIDs: ["P2"]).writtenDefaults == raw)
}
