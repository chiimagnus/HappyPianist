import Foundation
import MusicXML
import Testing
import ZIPFoundation

private let writtenBarlineMeasure = """
<barline location="left" id="left"><bar-style>heavy-light</bar-style><repeat direction="forward" winged="curved"/></barline>
<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><voice>1</voice><type>half</type><staff>1</staff></note>
<barline location="middle" id="middle" segno="target"><bar-style color="#FF0000">dashed</bar-style><segno color="#123456"/><fermata type="upright">angled</fermata><fermata type="inverted">square</fermata></barline>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>8</duration><voice>1</voice><type>half</type><staff>1</staff></note>
<backup><duration>16</duration></backup>
<note><pitch><step>G</step><octave>3</octave></pitch><duration>4</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<barline id="right"><bar-style color="#0000FF">light-light</bar-style><repeat direction="backward" times="2" after-jump="no" winged="double-straight"/></barline>
"""

@Test(arguments: Array(0..<8))
func writtenBarlinesPreserveSourcePositionsTreesAndRepeatVisits(variant: Int) throws {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let document = variant & 1 == 0
        ? "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"a\">\(writtenBarlineMeasure)</measure></part></score-partwise>"
        : "<score-timewise version=\"4.0\">\(header)<measure number=\"a\"><part id=\"P1\">\(writtenBarlineMeasure)</part></measure></score-timewise>"
    let data = try #require(document.data(using: variant & 2 == 0 ? .utf8 : .utf16))
    let score: MusicXMLScore
    if variant & 4 != 0 {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>".utf8)
            .write(to: folder.appending(path: "META-INF/container.xml"))
        try data.write(to: folder.appending(path: "score.xml"))
        let url = folder.appending(path: "source.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: folder, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: folder, compressionMethod: .deflate)
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }

    let q = 3840
    let events = score.writtenBarlines
    let elements = try events.map { try #require($0.sourceElement) }
    try #require(events.count == 3)
    let measure = try #require(score.measures.first)
    #expect(measure.endTick == 4*q)
    #expect(events.map(\.tick) == [0, 2*q, 4*q])
    #expect(events.map(\.sourceOrdinal) == [0, 1, 2])
    #expect(events.map(\.content.location) == [.left, .middle, .right])
    #expect(events.allSatisfy { $0.measureOccurrenceID == measure.occurrenceID })
    #expect(Set(events.map(\.id)).count == 3)
    #expect(elements.map { $0.attributes["id"] } == ["left", "middle", "right"])
    #expect(elements[1].attributes["segno"] == "target")
    #expect(elements[2].attributes["location"] == nil)
    #expect(elements[1].children.map(\.name) == ["bar-style", "segno", "fermata", "fermata"])
    #expect(elements[1].children[0].text == "dashed")
    #expect(elements[1].children[0].attributes["color"] == "#FF0000")
    #expect(elements[1].children[2].text == "angled")
    #expect(elements[1].children[3].attributes["type"] == "inverted")
    #expect(elements[1].children[3].text == "square")
    #expect(elements[2].children.last?.attributes["after-jump"] == "no")
    #expect(elements[2].children.last?.attributes["winged"] == "double-straight")
    #expect(score.repeatDirectives.map(\.direction) == [.forward, .backward])
    #expect(score.repeatDirectives.last?.times == 2)
    #expect(score.filtering(toPartIDs: []).writtenBarlines.isEmpty)
    #expect(score.filtering(toPartIDs: ["P1"]).writtenBarlines == events)

    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    try #require(expanded.measures.count == 2)
    try #require(expanded.writtenBarlines.count == 6)
    #expect(Set(expanded.writtenBarlines.map(\.id)).count == 6)
    for (pass, visit) in expanded.measures.enumerated() {
        let actual = expanded.writtenBarlines.filter { $0.measureOccurrenceID == visit.occurrenceID }
        #expect(actual.map(\.sourceMeasureID) == events.map(\.sourceMeasureID))
        #expect(actual.map(\.sourceOrdinal) == events.map(\.sourceOrdinal))
        #expect(actual.map(\.sourceElement) == events.map(\.sourceElement))
        #expect(actual.map(\.tick) == events.map { $0.tick + pass*4*q })
    }
    #expect(expanded.repeatDirectives.isEmpty)
}

@Test
func writtenEndingVisibilityAndLabelDoNotChangePerformedMeasureSequence() throws {
    let template = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="a"><barline location="left"><repeat direction="forward"/></barline><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note></measure>
    <measure number="b"><barline location="left"><ending number="1" type="start" print-object="VISIBLE" color="#FF0000" text-x="3" text-y="-2" end-length="10">LABEL</ending></barline>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <barline><ending number="1" type="stop" print-object="VISIBLE"/><repeat direction="backward"/></barline></measure>
    <measure number="c"><barline location="left"><ending number="2" type="start" print-object="VISIBLE">Seconda</ending></barline>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <barline><ending number="2" type="discontinue" print-object="VISIBLE"/></barline></measure></part></score-partwise>
    """
    func parse(_ visibility: String, _ label: String) throws -> MusicXMLScore {
        try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(template
            .replacingOccurrences(of: "VISIBLE", with: visibility)
            .replacingOccurrences(of: "LABEL", with: label).utf8))
    }
    let visible = try parse("yes", "Prima")
    let hidden = try parse("no", "First")
    #expect(visible.repeatDirectives == hidden.repeatDirectives)
    #expect(visible.endingDirectives == hidden.endingDirectives)
    let visibleEndings = visible.writtenBarlines.compactMap(\.sourceElement).flatMap { $0.children.filter { $0.name == "ending" } }
    let hiddenEndings = hidden.writtenBarlines.compactMap(\.sourceElement).flatMap { $0.children.filter { $0.name == "ending" } }
    try #require(visibleEndings.count == 4)
    try #require(hiddenEndings.count == 4)
    #expect(visibleEndings[0].text == "Prima")
    #expect(hiddenEndings[0].text == "First")
    #expect(visibleEndings[0].attributes["text-x"] == "3")
    #expect(visibleEndings[0].attributes["end-length"] == "10")
    #expect(hiddenEndings.allSatisfy { $0.attributes["print-object"] == "no" })

    let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: visible)
    let performedHidden = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: hidden)
    #expect(performed.measures.map(\.sourceMeasureNumberToken) == ["a", "b", "a", "c"])
    #expect(performed.measures == performedHidden.measures)
    #expect(performed.notes == performedHidden.notes)
    #expect(performed.writtenBarlines.map(\.id) == performedHidden.writtenBarlines.map(\.id))
    #expect(performed.writtenBarlines.compactMap(\.sourceElement).flatMap { $0.children.filter { $0.name == "ending" } }.count == 4)
}

@Test
func writtenBarlineAndDirectionOccurrencesAreNotDuplicatedByRepeatThenNavigation() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="a"><barline location="left"><repeat direction="forward"/></barline><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <direction><direction-type><words>A</words></direction-type></direction><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note></measure>
    <measure number="b"><direction><direction-type><words>B</words></direction-type></direction><note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note><barline><repeat direction="backward"/></barline></measure>
    <measure number="c"><direction><direction-type><words>D.C.</words></direction-type></direction><note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note><sound dacapo="yes"/><barline><bar-style>light-heavy</bar-style></barline></measure>
    </part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expanded.approximationReason == nil)
    let performed = expanded.score
    #expect(performed.measures.map(\.sourceMeasureNumberToken) == ["a", "b", "a", "b", "c", "a", "b", "a", "b", "c"])
    #expect(performed.writtenBarlines.count == 10)
    #expect(Set(performed.writtenBarlines.map(\.id)).count == 10)
    #expect(performed.writtenDirections.count == 10)
    #expect(Set(performed.writtenDirections.map(\.id)).count == 10)
    for visit in performed.measures {
        let bars = performed.writtenBarlines.filter { $0.measureOccurrenceID == visit.occurrenceID }
        try #require(bars.count == 1)
        let bar = bars[0]
        let expected = try #require(source.writtenBarlines.first { $0.sourceMeasureID == visit.sourceMeasureID })
        #expect(bar.sourceElement == expected.sourceElement)
        #expect(bar.tick == (bar.content.location == .left ? visit.startTick : visit.endTick))
        let local = performed.writtenDirections.filter {
            $0.performedOccurrenceIndex == visit.occurrenceIndex
                && $0.sourceID.partID == visit.partID
                && $0.sourceID.sourceMeasureIndex == visit.sourceMeasureIndex
        }
        try #require(local.count == 1)
        #expect(local[0].tick == visit.startTick)
        #expect(local[0].measureStartTick == visit.startTick)
    }
}
