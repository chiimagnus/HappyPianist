import Foundation
@testable import MusicXML
import Testing
import ZIPFoundation

struct MusicXMLScoreMetadataTests {
    @Test(arguments: [false, true], [false, true])
    func readsDocumentHeaderAcrossScoreLayoutsAndContainers(timewise: Bool, compressed: Bool) throws {
        let score = try parse(
            header: """
            <work><work-title>  Œuvres &amp; Études  </work-title></work>
            <movement-title>第 1 <![CDATA[乐章 <慢板>]]></movement-title>
            <identification>
              <creator type="composer"> Erik Satie </creator>
              <creator type="lyricist">Not the composer</creator>
              <creator type=" composer ">李 &amp; 王</creator>
              <creator>Unspecified role</creator>
            </identification>
            """,
            timewise: timewise, compressed: compressed,
            partMetadata: "<identification><creator type=\"composer\">Part-only credit</creator></identification>"
        )
        #expect(score.workTitle == "Œuvres & Études")
        #expect(score.movementTitle == "第 1 乐章 <慢板>")
        #expect(score.composers == ["Erik Satie", "李 & 王"])
        #expect(score.notes.count == 1)
        #expect(score.notes.first?.midiNote == 60)
        #expect(score.wordsEvents.first?.text == "dolce & legato")
    }

    @Test(arguments: [false, true])
    func absentAndEmptyMetadataRemainAbsentWithoutChangingMusic(timewise: Bool) throws {
        let plain = try parse(header: "", timewise: timewise)
        let empty = try parse(
            header: """
            <work><work-title> \n </work-title></work>
            <movement-title> \n </movement-title>
            <identification><creator type="composer"> \n </creator><creator type="arranger">A</creator></identification>
            """,
            timewise: timewise
        )
        for score in [plain, empty] {
            #expect(score.workTitle == nil)
            #expect(score.movementTitle == nil)
            #expect(score.composers.isEmpty)
        }
        #expect(empty.notes == plain.notes)
        #expect(empty.wordsEvents == plain.wordsEvents)
        #expect(empty.measures == plain.measures)
    }

    @Test(arguments: [false, true])
    func filteringAndRepeatedPlaybackKeepSourceMetadata(timewise: Bool) throws {
        let score = try parse(
            header: """
            <work><work-title>Suite</work-title></work>
            <movement-title>Prélude</movement-title>
            <identification><creator type="composer">A</creator><creator type="composer">B</creator></identification>
            """,
            timewise: timewise
        )
        let instrument = MusicXMLLogicalInstrument(
            id: "piano", memberPartIDs: ["P1"], classification: .piano, evidence: []
        )
        let filtered = score.filtering(toLogicalInstrument: instrument)
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
        #expect(filtered.notes.count == 1)
        #expect(expanded.notes.count == 2)
        for result in [filtered, expanded] {
            #expect(result.workTitle == score.workTitle)
            #expect(result.movementTitle == score.movementTitle)
            #expect(result.composers == score.composers)
        }
    }

    @Test
    func documentDoesNotUsePartIdentificationAsItsComposer() throws {
        let score = try parse(
            header: "",
            partMetadata: "<identification><creator type=\"composer\">Part composer</creator></identification>"
        )
        #expect(score.workTitle == nil)
        #expect(score.movementTitle == nil)
        #expect(score.composers.isEmpty)
    }

    @Test(arguments: [false, true], [false, true])
    func rootDetectionHandlesLongHeadersAndDeclaredEncoding(timewise: Bool, compressed: Bool) throws {
        for prefix in ["", "x", "xx"] {
            let title = prefix + String(repeating: "练", count: 1000)
            let score = try parse(
                header: "<work><work-title>\(title)</work-title></work>",
                timewise: timewise, compressed: compressed
            )
            #expect(score.workTitle == title)
            #expect(score.notes.first?.midiNote == 60)
        }
        for encoding in [String.Encoding.utf8, .utf16] {
            let score = try parse(
                header: "<work><work-title>前奏曲</work-title></work>",
                timewise: timewise, compressed: compressed,
                prolog: "<!-- <score-partwise/><score-timewise/>" + String(repeating: "x", count: 2100) + "-->",
                encoding: encoding
            )
            #expect(score.workTitle == "前奏曲")
            #expect(score.notes.first?.midiNote == 60)
            #expect(score.wordsEvents.first?.text == "dolce & legato")
        }
    }

    @Test
    func rootDetectionIgnoresCommentNamesAndStillValidatesTheWholeDocument() throws {
        #expect(throws: MusicXMLTimewiseConverterError.unsupportedRootElement) {
            try MusicXMLParser().parse(data: Data("<!-- <score-partwise/> --><unrelated/>".utf8))
        }
        #expect(throws: MusicXMLParserError.self) {
            try MusicXMLParser().parse(data: Data("<score-partwise><broken></score-partwise>".utf8))
        }
        #expect(throws: MusicXMLTimewiseConverterError.invalidXML) {
            try MusicXMLParser().parse(data: Data())
        }
    }

    private func parse(
        header: String,
        timewise: Bool = false,
        compressed: Bool = false,
        partMetadata: String = "",
        prolog: String = "",
        encoding: String.Encoding = .utf8
    ) throws -> MusicXMLScore {
        let contents = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <direction><direction-type><words><![CDATA[dolce & legato]]></words></direction-type></direction>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <barline location="right"><repeat direction="backward" times="2"/></barline>
        """
        let body = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let xml = """
        <?xml version="1.0" encoding="\(encoding == .utf16 ? "UTF-16" : "UTF-8")"?>
        \(prolog)<\(root) version="4.0">\(header)
        <part-list><score-part id="P1">\(partMetadata)<part-name>Piano</part-name></score-part></part-list>
        \(body)</\(root)>
        """
        let data = try #require(xml.data(using: encoding))
        guard compressed else { return try MusicXMLParser().parse(data: data) }
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "MusicXMLScoreMetadataTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = "<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>"
        try Data(container.utf8).write(to: directory.appending(path: "META-INF/container.xml"))
        try data.write(to: directory.appending(path: "score.xml"))
        let url = directory.appending(path: "header.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: directory, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: directory, compressionMethod: .deflate)
        return try MusicXMLParser().parse(fileURL: url)
    }
}
