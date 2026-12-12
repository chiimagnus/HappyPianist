import Foundation
import MusicXML
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func writtenNoteAppearanceSurvivesImportFilteringAndRepeats(variant: Int) throws {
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
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }
    let first = try #require(score.notes.first)
    #expect(first.noteheadToken == "diamond")
    #expect(first.writtenPitch?.accidentalToken == "quarter-sharp")
    #expect(first.writtenPitch?.alter == 0.5)
    #expect(first.writtenPitch == .init(step: "C", octave: 4, alter: 0.5, alterToken: "0.5", accidentalToken: "quarter-sharp"))
    #expect(first.appearance.notehead.sourceAttributes == .init(["filled": "no", "parentheses": "yes", "smufl": "noteheadDiamondWhiteWide",
                             "color": "#112233", "font-family": "Bravura", "font-size": "12"]))
    #expect(first.appearance.accidental.style.sourceAttributes == .init(["cautionary": "yes", "editorial": "yes", "parentheses": "yes", "bracket": "yes"]))
    #expect(first.appearance.noteheadShape == .diamond && first.appearance.accidental.kind == .quarterSharp)
    #expect(first.appearance.accidental.cautionary == true && first.appearance.accidental.editorial == true)
    #expect(first.appearance.accidental.parentheses && first.appearance.accidental.bracket)
    #expect(first.appearance.notehead.smuflName == "noteheadDiamondWhiteWide")
    #expect(first.appearance.filled == false && first.appearance.noteheadParenthesized)
    #expect(score.notes.last?.appearance == .init())
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.notes.map(\.appearance) == score.notes.map(\.appearance))
    let repeated = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(repeated.notes.count == 4)
    #expect(repeated.notes.map(\.appearance) == score.notes.map(\.appearance) + score.notes.map(\.appearance))
    #expect(repeated.notes.filter { $0.noteheadToken == "diamond" }.allSatisfy { $0.writtenPitch?.alter == 0.5 })
}
