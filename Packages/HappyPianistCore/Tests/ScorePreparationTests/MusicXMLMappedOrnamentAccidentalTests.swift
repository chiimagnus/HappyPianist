import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func mappedOrnamentAccidentalsRetainExactOwnerAcrossImportAndRepeat(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff>
      <notations><accidental-mark placement="below">flat</accidental-mark><ornaments><trill-mark/><accidental-mark placement="above" color="#123456">sharp</accidental-mark><turn/><accidental-mark placement="below" parentheses="yes" bracket="yes" size="large">natural</accidental-mark><accidental-mark>quarter-sharp</accidental-mark></ornaments><accidental-mark>double-sharp</accidental-mark></notations>
      <notations print-object="no"><ornaments><mordent/><accidental-mark>flat</accidental-mark></ornaments></notations>
      <notations><articulations><accent/></articulations></notations>
    </note>
    <note print-object="no"><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><type>quarter</type><staff>2</staff><notations><accidental-mark>flat</accidental-mark></notations></note>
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
    let trill = try #require(signs.first { $0.writtenOrnament?.shape == .glyph(.trill) }?.sourceID)
    let turn = try #require(signs.first { $0.writtenOrnament?.shape == .glyph(.turn) }?.sourceID)
    let mordent = try #require(signs.first { $0.writtenOrnament?.shape == .glyph(.mordent) }?.sourceID)
    let marks = signs.compactMap(\.writtenAccidentalMark)
    #expect(marks.map(\.attachment) == [.note, .ornament(trill), .ornament(turn), .ornament(turn), .note, .ornament(mordent)])
    #expect(marks.map(\.accidental) == [.standard(.flat), .standard(.sharp), .standard(.natural), .standard(.quarterSharp), .standard(.doubleSharp), .standard(.flat)])
    #expect(marks.map(\.isPrintObjectVisible) == [true, true, true, true, true, false])
    #expect(marks[2].parenthesized && marks[2].bracketed && marks[2].size == .large)
    #expect(score.notes[0].performanceNotations.first { $0.sourceID.map(MusicXMLCoreMapping.notationID) == marks[1].sourceID }?.sourceAttributes.sourceValue(for: "color") == "#123456")
    #expect(trill.sourceOrdinal == 0 && turn.sourceOrdinal == 2 && mordent.sourceOrdinal == 5)
    let ids = signs.compactMap(\.sourceID) + score.notes[0].appearance.articulationAppearances.compactMap { $0.sourceID.map(MusicXMLCoreMapping.notationID) }
    #expect(Set(ids).count == signs.count + 1)
    #expect(ids.allSatisfy { $0.sourceNoteID == score.notes[0].sourceID.map(MusicXMLCoreMapping.noteID) })
    #expect(score.notes[1].performanceNotations.map(MusicXMLCoreMapping.performanceNotation).first?.writtenAccidentalMark?.isPrintObjectVisible == false)
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(expanded.notes.map(\.performanceNotations) == score.notes.map(\.performanceNotations) + score.notes.map(\.performanceNotations))
}

@Test func mappedMalformedAccidentalInsideAnotherOrnamentGroupDoesNotBorrowEarlierOwner() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1">
      <attributes><divisions>1</divisions></attributes>
      <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><ornaments><turn/><accidental-mark>sharp</accidental-mark></ornaments><ornaments><accidental-mark>flat</accidental-mark></ornaments></notations></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let marks = score.notes[0].performanceNotations.map(MusicXMLCoreMapping.performanceNotation).compactMap(\.writtenAccidentalMark)
    try #require(marks.count == 2)
    #expect(marks[1].attachment == .ornament(nil))
    #expect(!marks[1].hasSupportedAttachment(ornamentIDs: Set(score.notes[0].performanceNotations.compactMap { $0.sourceID.map(MusicXMLCoreMapping.notationID) })))
}
