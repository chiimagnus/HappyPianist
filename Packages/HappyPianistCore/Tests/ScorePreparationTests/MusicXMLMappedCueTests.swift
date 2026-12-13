// Original import fixtures: 2ec7521; final product assertions retained across all eight formats.
import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing
import ZIPFoundation

@Test(arguments: Array(0..<8))
func mappedCueAndExplicitNoteSizesSurviveEveryImportFormatAndRepeat(variant: Int) throws {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = """
    <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><cue/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <note><cue/><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type size="full">quarter</type></note>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type size="cue">quarter</type></note>
    <note><grace/><cue/><pitch><step>F</step><octave>4</octave></pitch><type>eighth</type></note>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type size="large">quarter</type></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let xml = variant & 1 != 0
        ? "<score-timewise version=\"4.0\">\(header)<measure number=\"1\"><part id=\"P1\">\(body)</part></measure></score-timewise>"
        : "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"1\">\(body)</measure></part></score-partwise>"
    let data = try #require(xml.data(using: variant & 2 != 0 ? .utf16 : .utf8))
    let score: MusicXMLScore
    if variant & 4 != 0 {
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
    let expectedCue = [true, true, false, true, false]
    let expectedTokens: [String?] = [nil, "full", "cue", nil, "large"]
    #expect(score.notes.map(\.isCue) == expectedCue)
    #expect(score.notes.map(\.isSoundingNote) == expectedCue.map { !$0 })
    #expect(score.notes.map { $0.appearance.noteTypeSize?.rawValue ?? $0.appearance.unsupportedNoteTypeSizeToken } == expectedTokens)
    #expect(score.notes.map(\.pianoMIDINote) == [60, 62, 64, 65, 67])
    #expect(score.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance).effectiveSize(isGrace: $0.isGrace, isCue: $0.isCue) } ==
        [.cue, .full, .cue, .graceCue, .large])
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.notes == score.notes)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(expanded.notes.count == 10)
    for source in score.notes {
        let occurrences = expanded.notes.filter { $0.sourceID == source.sourceID }
        #expect(occurrences.count == 2)
        #expect(occurrences.allSatisfy {
            $0.isCue == source.isCue && $0.appearance == source.appearance &&
            $0.writtenPitch == source.writtenPitch && $0.durationTicks == source.durationTicks
        })
    }
}

@Test func mappedUnsupportedNoteSizeRetainsContextualFallback() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <note><cue/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type size="unknown">quarter</type></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(score.notes.map(\.isCue) == [true, false])
    #expect(score.notes.map { $0.appearance.noteTypeSize?.rawValue ?? $0.appearance.unsupportedNoteTypeSizeToken } == ["unknown", nil])
    #expect(score.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance).effectiveSize(isGrace: $0.isGrace, isCue: $0.isCue) } == [.cue, .full])
}
