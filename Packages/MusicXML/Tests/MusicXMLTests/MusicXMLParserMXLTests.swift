import Foundation
@testable import MusicXML
import Testing
import ZIPFoundation

struct MusicXMLParserMXLTests {
    @Test
    func parseFileURLReadsMXLAndParsesScore() throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appending(path: "MusicXMLParserMXLTests")
            .appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseURL) }

        let containerXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="score.xml" media-type="application/vnd.recordare.musicxml+xml"/>
          </rootfiles>
        </container>
        """

        let scoreXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list>
            <score-part id="P1"><part-name>Piano</part-name></score-part>
          </part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions></attributes>
              <note>
                <pitch><step>C</step><octave>4</octave></pitch>
                <duration>1</duration>
                <type>quarter</type>
              </note>
            </measure>
          </part>
        </score-partwise>
        """

        let metaInfURL = baseURL.appending(path: "META-INF")
        try FileManager.default.createDirectory(at: metaInfURL, withIntermediateDirectories: true)
        try containerXML.data(using: .utf8)?.write(to: metaInfURL.appending(path: "container.xml"))
        try scoreXML.data(using: .utf8)?.write(to: baseURL.appending(path: "score.xml"))

        let mxlURL = baseURL.appending(path: "fixture.mxl")
        let archive = try Archive(url: mxlURL, accessMode: .create)

        try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: baseURL, compressionMethod: .deflate)

        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: mxlURL)

        #expect(score.notes.count == 1)
        #expect(score.notes.first?.writtenPitch == .init(step: "C", octave: 4, alter: 0))
        #expect(score.notes.first?.durationTicks == 3840)
    }
}

@Test
func repeatedMXLParsingKeepsSourceIdentityWrittenPitchAndExplicitTimingStable() throws {
    let baseURL = FileManager.default.temporaryDirectory
        .appending(path: "MusicXMLParserMXLIdentityTests")
        .appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: baseURL) }
    let metaInfURL = baseURL.appending(path: "META-INF")
    try FileManager.default.createDirectory(at: metaInfURL, withIntermediateDirectories: true)
    try Data("<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>".utf8)
        .write(to: metaInfURL.appending(path: "container.xml"))
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <note attack="0" release="0"><pitch><step>C</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <note attack="invalid" release="NaN"><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    try Data(xml.utf8).write(to: baseURL.appending(path: "score.xml"))
    let mxlURL = baseURL.appending(path: "identity.mxl")
    let archive = try Archive(url: mxlURL, accessMode: .create)
    try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)
    try archive.addEntry(with: "score.xml", relativeTo: baseURL, compressionMethod: .deflate)

    let first = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: mxlURL)
    let second = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: mxlURL)
    #expect(first.notes.map(\.sourceID) == second.notes.map(\.sourceID))
    #expect(first.notes.map(\.writtenPitch) == second.notes.map(\.writtenPitch))
    #expect(first.notes.map(\.attackTicks) == [0, nil, nil])
    #expect(first.notes.map(\.releaseTicks) == [0, nil, nil])
    #expect(first.notes.map(\.attackTicks) == second.notes.map(\.attackTicks))
    #expect(first.notes.map(\.releaseTicks) == second.notes.map(\.releaseTicks))
}
