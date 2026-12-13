import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func mappedRestDisplayPositionNeverCreatesPianoPitch(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
      <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><rest><display-step>A</display-step><display-octave>5</display-octave></rest><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <note><rest><display-step>C</display-step><display-octave>0</display-octave></rest><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
    <note><rest/><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <note print-object="no"><rest><display-step>B</display-step><display-octave>9</display-octave></rest><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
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
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
    }
    #expect(score.notes.allSatisfy { $0.isRest && $0.writtenPitch == nil && $0.pianoMIDINote == nil })
    let filtered = score.filtering(toPartIDs: ["P1"])
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(expanded.notes.allSatisfy { $0.writtenPitch == nil && $0.pianoMIDINote == nil })
}

@Test
func mappedMalformedRestPositionsKeepRestSemantics() throws {
    let bodies = [
        "<display-step>Q</display-step><display-octave>5</display-octave>",
        "<display-step>A</display-step><display-octave>10</display-octave>",
        "<display-step>B</display-step><display-octave>-1</display-octave>",
        "<display-step>C</display-step><display-octave>99999999999999999999999</display-octave>",
        "<display-step>D</display-step>", "<display-octave>4</display-octave>",
        "<display-step/><display-octave/>",
    ]
    let notes = bodies.map {
        "<note><rest>\($0)</rest><duration>1</duration><type>quarter</type></note>"
    }.joined()
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>\(notes)
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(score.notes.dropLast().allSatisfy { $0.isRest && $0.writtenPitch == nil && $0.pianoMIDINote == nil })
    #expect(score.notes.last?.pianoMIDINote == 60)
}
