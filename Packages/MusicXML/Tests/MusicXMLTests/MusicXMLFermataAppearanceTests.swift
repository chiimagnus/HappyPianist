import Foundation
import MusicCore
import MusicXML
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func fermataAppearanceRetainsEveryWrittenSignAcrossFormatAndRepeat(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type>
      <notations><fermata id="f1" type="inverted" color="#112233" default-y="-30">square</fermata>
      <fermata id="f2" type="upright">angled</fermata></notations>
      <notations print-object="no"><fermata id="f3">double-dot</fermata></notations></note>
    <note print-object="no"><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><notations><fermata>half-curve</fermata></notations></note>
    <note><rest/><duration>1</duration><voice>2</voice><type>quarter</type><notations><fermata/></notations></note>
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
        score = try MusicXMLParser().parse(fileURL: url)
    } else {
        score = try MusicXMLParser().parse(data: data)
    }
    let signs = score.fermataEvents
    try #require(signs.count == 5)
    #expect(signs.map { $0.appearance?.shapeToken } == ["square", "angled", "double-dot", "half-curve", ""])
    #expect(signs.map { $0.appearance?.orientation } == [.inverted, .upright, .upright, .upright, .upright])
    #expect(signs.map { $0.appearance?.isPrintObjectVisible } == [true, true, false, false, true])
    #expect(signs.map(\.sourceElementOrdinal) == [0, 1, 2, 0, 0])
    #expect(signs.map(\.sourceNoteID) == [score.notes[0].sourceID, score.notes[0].sourceID, score.notes[0].sourceID, score.notes[1].sourceID, score.notes[2].sourceID])
    #expect(signs[0].appearance?.attributes == ["type": "inverted", "color": "#112233", "default-y": "-30", "id": "f1"])
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.fermataEvents == signs)
    #expect(score.filtering(toPartIDs: []).fermataEvents.isEmpty)
    let repeated = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    let q = ScoreTimebase.ticksPerQuarter
    #expect(repeated.fermataEvents.map(\.appearance) == signs.map(\.appearance) + signs.map(\.appearance))
    #expect(repeated.fermataEvents.map(\.sourceNoteID) == signs.map(\.sourceNoteID) + signs.map(\.sourceNoteID))
    #expect(repeated.fermataEvents.map(\.tick) == [0, 0, 0, q, 2*q, 3*q, 3*q, 3*q, 4*q, 5*q])
    #expect(repeated.fermataEvents.map(\.performedOccurrenceIndex) == Array(repeating: 0, count: 5) + Array(repeating: 1, count: 5))
}

@Test
func legacyDirectionFermataPreservesAppearanceThroughScopeAndOffset() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>2</divisions></attributes>
    <direction placement="below"><direction-type><fermata type="inverted">square</fermata></direction-type>
    <direction-type><fermata type="upright">double-square</fermata></direction-type><offset sound="yes">1</offset><staff>2</staff></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type><staff>2</staff></note>
    </measure></part></score-partwise>
    """
    let signs = try MusicXMLParser().parse(data: Data(xml.utf8)).fermataEvents
    try #require(signs.count == 2)
    #expect(signs.map(\.source) == [.directionType, .directionType])
    #expect(signs.map(\.sourceElementOrdinal) == [0, 1])
    #expect(signs.map(\.tick) == [ScoreTimebase.ticksPerQuarter / 2, ScoreTimebase.ticksPerQuarter / 2])
    #expect(signs.map(\.scope.staff) == [2, 2])
    #expect(signs.map { $0.appearance?.shape } == [.square, .doubleSquare])
    #expect(signs.map { $0.appearance?.orientation } == [.inverted, .upright])
}
