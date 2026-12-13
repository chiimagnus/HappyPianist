import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func mappedOrnamentSourceIdentityVisibilityAndShapeSurviveImportAndRepeat(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff>
      <notations><ornaments><trill-mark placement="above" default-x="4" color="#123456"/><mordent placement="below"/><inverted-mordent/><turn/><inverted-turn/><turn slash="yes"/><vertical-turn/><inverted-vertical-turn/></ornaments></notations>
      <notations print-object="no"><ornaments><trill-mark/></ornaments></notations>
      <notations><ornaments><mordent long="yes"/><mordent approach="above"/><delayed-turn/><inverted-turn slash="yes"/></ornaments></notations>
    </note>
    <note print-object="no"><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations><ornaments><turn/></ornaments></notations></note>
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
    try #require(score.notes.count == 2)
    let signs = score.notes[0].performanceNotations.map(MusicXMLCoreMapping.performanceNotation)
    try #require(signs.count == 13)
    #expect(signs.prefix(8).compactMap { $0.writtenOrnament?.shape } == [
        .glyph(.trill), .glyph(.mordent), .glyph(.invertedMordent), .glyph(.turn), .glyph(.invertedTurn),
        .glyph(.slashedTurn), .glyph(.verticalTurn), .glyph(.invertedVerticalTurn)
    ])
    #expect(signs[8].writtenOrnament?.shape == .glyph(.trill))
    #expect(signs[8].isPrintObjectVisible == false)
    #expect(signs.prefix(8).allSatisfy { $0.isPrintObjectVisible })
    #expect(signs[9].writtenOrnament?.shape == .glyph(.precompTrillWithMordent))
    #expect(signs[10].writtenOrnament?.shape == .compoundMordent(isInverted: false, isLong: false, approach: .above, departure: nil))
    #expect(signs[11].writtenOrnament == .init(shape: .glyph(.turn), timing: .delayed))
    #expect(signs[12].writtenOrnament?.shape == .invertedSlashedTurn)
    #expect(signs.suffix(3).allSatisfy { $0.isPrintObjectVisible })
    #expect(score.notes[0].performanceNotations[0].sourceAttributes == MusicXMLOpaqueAttributes(["placement": "above", "default-x": "4", "color": "#123456"]))
    #expect(signs[1].lineAppearance.style.placement == .below)
    #expect(signs.compactMap(\.sourceID).count == 13)
    #expect(Set(signs.compactMap(\.sourceID)).count == 13)
    #expect(signs.allSatisfy { $0.sourceID?.sourceNoteID == score.notes[0].sourceID.map(MusicXMLCoreMapping.noteID) })
    #expect(score.notes[1].performanceNotations.first?.isPrintObjectVisible == false)
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations))
    #expect(score.filtering(toPartIDs: []).notes.isEmpty)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(expanded.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations) + score.notes.map(\.performanceNotations))
}
