import Foundation
import MusicXML
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func noteLinesRetainSourceTextStylesAndIdentityAcrossImportAndRepeat(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>1</staff>
      <notations><slide type="start" number="16" line-type="dashed" dash-length="8" space-length="4" font-family="Times New Roman, serif" default-x="12.5" relative-y="-3.25">滑奏</slide></notations>
      <notations print-object="no"><ornaments><trill-mark/><wavy-line type="start" number="1" smufl="wiggleTrillSlower" placement="below"/></ornaments></notations>
      <notations><glissando type="start" color="#123456">gliss.</glissando></notations>
    </note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>2</staff>
      <notations><slide type="stop" number="16"/><ornaments><wavy-line type="stop" number="1" placement="above"/></ornaments><glissando type="stop"/></notations>
    </note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let xml = timewise
        ? "<score-timewise version=\"4.0\">\(header)<measure number=\"1\"><part id=\"P1\">\(body)</part></measure></score-timewise>"
        : "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"1\">\(body)</measure></part></score-partwise>"
    let data = try #require(xml.data(using: utf16 ? .utf16 : .utf8))
    let score: MusicXMLScore
    if compressed {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>".utf8)
            .write(to: directory.appending(path: "META-INF/container.xml"))
        try data.write(to: directory.appending(path: "score.xml"))
        let url = directory.appending(path: "score.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: directory, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: directory, compressionMethod: .deflate)
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }
    try #require(score.notes.count == 2)
    let first = score.notes[0].performanceNotations
    let second = score.notes[1].performanceNotations
    #expect(first.map(\.rawElementToken) == ["slide", "trill-mark", "wavy-line", "glissando"])
    #expect(second.map(\.rawElementToken) == ["slide", "wavy-line", "glissando"])
    #expect(first[0].textToken == "滑奏")
    #expect(first[0].sourceAttributes.sourceValue(for: "line-type") == "dashed")
    #expect(first[0].sourceAttributes.sourceValue(for: "font-family") == "Times New Roman, serif")
    #expect(first[0].sourceAttributes.sourceValue(for: "default-x") == "12.5")
    #expect(first[0].sourceAttributes.sourceValue(for: "relative-y") == "-3.25")
    #expect(first[1].sourceID?.sourceOrdinal == 0)
    #expect(first[2].sourceID?.sourceOrdinal == 1)
    #expect(first[3].sourceID?.sourceOrdinal == 2)
    #expect(first[0].sourceID?.sourceOrdinal == 3)
    #expect(first[2].sourceAttributes.sourceValue(for: "smufl") == "wiggleTrillSlower")
    #expect(first[2].isPrintObjectVisible == false)
    #expect(second[1].isPrintObjectVisible == true)
    #expect(first[3].kind == .glissando && second[2].kind == .glissando)
    #expect(first[3].textToken == "gliss.")
    #expect(Set(first.compactMap(\.sourceID)).count == first.count)
    #expect(Set(second.compactMap(\.sourceID)).count == second.count)
    let filtered = score.filtering(toPartIDs: ["P1"])
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(filtered.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations))
    #expect(expanded.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations) + score.notes.map(\.performanceNotations))
}
