import Foundation
@testable import MusicXML
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func noteheadTextPreservesOrderedWrittenRunsAcrossImportAndRepeats(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let text = """
    <notehead-text><display-text font-family="Helvetica" font-size="9" font-weight="bold" color="#112233">D</display-text>
      <accidental-text smufl="accidentalSharp" color="#FF0000">sharp</accidental-text>
      <display-text xml:space="preserve" font-style="italic">  4 </display-text></notehead-text>
    """
    let body = """
    <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>D</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration>
      <type>quarter</type><notehead>normal</notehead>\(text)</note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
      <lyric><text>not a head label</text></lyric></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    func document(_ content: String) -> String {
        timewise
            ? "<score-timewise version=\"4.0\">\(header)<measure number=\"1\"><part id=\"P1\">\(content)</part></measure></score-timewise>"
            : "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"1\">\(content)</measure></part></score-partwise>"
    }
    let data = try #require(document(body).data(using: utf16 ? .utf16 : .utf8))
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
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }
    let control = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(document(body.replacingOccurrences(of: text, with: "")).utf8))
    #expect(score.notes.count == 2)
    #expect(score.notes.first?.appearance != control.notes.first?.appearance)
    let expected: [MusicXMLNoteheadTextRun] = [
        .init(kind: .displayText, text: "D", style: .init(attributes: ["font-family": "Helvetica", "font-size": "9", "font-weight": "bold", "color": "#112233"])),
        .init(kind: .accidentalText, text: "sharp", style: .init(attributes: ["smufl": "accidentalSharp", "color": "#FF0000"]), accidental: .init(token: "sharp", attributes: ["smufl": "accidentalSharp", "color": "#FF0000"])),
        .init(kind: .displayText, text: "  4 ", style: .init(attributes: ["xml:space": "preserve", "font-style": "italic"]))
    ]
    #expect(score.notes.first?.appearance.noteheadTextRuns == expected)
    #expect(control.notes.allSatisfy { $0.appearance.noteheadTextRuns.isEmpty })
    #expect(score.notes.last?.appearance == control.notes.last?.appearance)
    #expect(score.notes.map(\.writtenPitch) == control.notes.map(\.writtenPitch))
    #expect(score.notes.map(\.durationTicks) == control.notes.map(\.durationTicks))
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.notes.map(\.appearance) == score.notes.map(\.appearance))
    let repeated = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(repeated.notes.count == 4)
    #expect(repeated.notes.map(\.appearance) == score.notes.map(\.appearance) + score.notes.map(\.appearance))
}
