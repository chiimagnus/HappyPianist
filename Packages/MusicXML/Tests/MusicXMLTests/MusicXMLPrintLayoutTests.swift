import Foundation
@testable import MusicXML
import Testing

@Test(arguments: [false, true])
func writtenPrintDeclarationsKeepDefaultsAndMeasureIdentityThroughRepeatedVisits(timewise: Bool) throws {
    let defaults = """
    <defaults><scaling><millimeters>7</millimeters><tenths>40</tenths></scaling>
    <page-layout><page-height>1500</page-height><page-width>950</page-width></page-layout></defaults>
    """
    let header = """
    <part-list><score-part id="P1"><part-name color="#112233">Piano</part-name>
    <part-name-display><display-text xml:space="preserve"> Grand &amp; </display-text><accidental-text>flat</accidental-text></part-name-display>
    <part-abbreviation>Pno.</part-abbreviation><part-abbreviation-display print-object="no"/></score-part></part-list>
    """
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
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    let part = try #require(score.partMetadata.first)
    #expect(part.name == "Piano" && part.abbreviation == "Pno.")
    #expect(part.writtenNames.map(\.name) == ["part-name", "part-name-display", "part-abbreviation", "part-abbreviation-display"])
    #expect(part.writtenNames[0].attributes["color"] == "#112233")
    #expect(part.writtenNames[1].children.map(\.text) == [" Grand & ", "flat"])
    #expect(part.writtenNames[3].attributes["print-object"] == "no")
    let raw = try #require(score.sourceDefaults)
    #expect(raw.children.map(\.name) == ["scaling", "page-layout"])
    #expect(raw.children[0].children.map(\.text) == ["7", "40"])
    #expect(score.sourceMeasureAttributes[score.measures[0].sourceMeasureID]?.sourceValue(for: "implicit") == "yes")
    #expect(score.sourceMeasureAttributes[score.measures[1].sourceMeasureID]?.sourceValue(for: "width") == "400")
    #expect(score.sourceMeasureAttributes[score.measures[1].sourceMeasureID]?.sourceValue(for: "text") == "2a")
    let declaration = try #require(score.writtenAttributes.first { $0.sourceElement?.name == "print" })
    #expect(declaration.sourceMeasureID == score.measures[1].sourceMeasureID && declaration.offsetTicks == 0)
    #expect(declaration.sourceElement?.attributes == ["new-system": "yes", "id": "printed-system"])
    #expect(declaration.sourceElement?.children.first?.children.first?.text == " A & B ")
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(expanded.approximationReason == nil)
    #expect(expanded.score.notes.count == 5)
    #expect(expanded.score.partMetadata == score.partMetadata)
    #expect(score.filtering(toPartIDs: ["P1"]).partMetadata == score.partMetadata)
    #expect(score.filtering(toPartIDs: ["P2"]).partMetadata.isEmpty)
    #expect(expanded.score.sourceDefaults == score.sourceDefaults)
    #expect(expanded.score.sourceMeasureAttributes == score.sourceMeasureAttributes)
    #expect(expanded.score.writtenAttributes == score.writtenAttributes)
    #expect(score.filtering(toPartIDs: ["P2"]).sourceMeasureAttributes.isEmpty)
    #expect(score.filtering(toPartIDs: ["P2"]).sourceDefaults == raw)
}
