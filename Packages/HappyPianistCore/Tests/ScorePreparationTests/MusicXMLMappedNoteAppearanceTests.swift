// Original import fixtures: 2ec7521; final product assertions retained across all eight formats.
import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func mappedMicrotonalAppearanceNeverInventsPianoPitch(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><alter>0.5</alter><octave>4</octave></pitch><duration>1</duration>
      <type>quarter</type><accidental cautionary="yes" editorial="yes" parentheses="yes" bracket="yes">quarter-sharp</accidental>
      <notehead filled="no" parentheses="yes" smufl="noteheadDiamondWhiteWide" color="#112233" font-family="Bravura" font-size="12">diamond</notehead></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let xml = timewise
        ? "<score-timewise version=\"4.0\">\(header)<measure number=\"1\"><part id=\"P1\">\(body)</part></measure></score-timewise>"
        : "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"1\">\(body)</measure></part></score-partwise>"
    let data = try #require(xml.data(using: utf16 ? .utf16 : .utf8))
    let score: MusicXMLScore
    if compressed {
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
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
    }
    let first = try #require(score.notes.first)
    #expect(first.pianoMIDINote == nil)
    let filtered = score.filtering(toPartIDs: ["P1"])
    let repeated = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(repeated.notes.count == 4)
    #expect(repeated.notes.filter { $0.noteheadToken == "diamond" }.allSatisfy { $0.pianoMIDINote == nil })
}
