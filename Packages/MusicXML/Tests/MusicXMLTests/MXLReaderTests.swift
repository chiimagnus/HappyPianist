import Foundation
@testable import MusicXML
import Testing
import ZIPFoundation

struct MXLReaderTests {
    @Test(arguments: ["unqualified", "default", "prefixed"], [false, true])
    func readsScoreDataViaContainerRootfile(namespace: String, utf16: Bool) throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appending(path: "MXLReaderTests")
            .appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseURL) }

        let encoding: String.Encoding = utf16 ? .utf16 : .utf8
        let encodingName = utf16 ? "UTF-16" : "UTF-8"
        let prefix = namespace == "prefixed" ? "ocf:" : ""
        let declaration = namespace == "unqualified" ? "" :
            " xmlns\(namespace == "prefixed" ? ":ocf" : "")=\"urn:oasis:names:tc:opendocument:xmlns:container\""
        let containerXML = """
        <?xml version="1.0" encoding="\(encodingName)"?>
        <\(prefix)container version="1.0"\(declaration)>
          <\(prefix)rootfiles>
            <\(prefix)rootfile full-path="score.xml" media-type="application/vnd.recordare.musicxml+xml"/>
          </\(prefix)rootfiles>
        </\(prefix)container>
        """

        let scoreXML = """
        <?xml version="1.0" encoding="\(encodingName)"?>
        <score-partwise version="4.0">
          <work><work-title><![CDATA[Étude <1> & 第1曲]]></work-title></work>
          <identification><creator type="composer">李 &amp; 王</creator></identification>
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
        try #require(containerXML.data(using: encoding)).write(to: metaInfURL.appending(path: "container.xml"))
        let sourceData = try #require(scoreXML.data(using: encoding))
        try sourceData.write(to: baseURL.appending(path: "score.xml"))

        let mxlURL = baseURL.appending(path: "fixture.mxl")
        let archive = try Archive(url: mxlURL, accessMode: .create)

        try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: baseURL, compressionMethod: .deflate)

        let reader = MXLReader()
        let data = try reader.readScoreXMLData(from: mxlURL)

        #expect(data == sourceData)
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: mxlURL)
        #expect(score.notes.count == 1)
        #expect(score.workTitle == "Étude <1> & 第1曲")
        #expect(score.composers == ["李 & 王"])
    }

    @Test
    func throwsWhenContainerIsMissing() throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appending(path: "MXLReaderTests")
            .appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseURL) }

        let scoreXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0"></score-partwise>
        """
        try scoreXML.data(using: .utf8)?.write(to: baseURL.appending(path: "score.xml"))

        let mxlURL = baseURL.appending(path: "fixture.mxl")
        let archive = try Archive(url: mxlURL, accessMode: .create)
        try archive.addEntry(with: "score.xml", relativeTo: baseURL, compressionMethod: .deflate)

        let reader = MXLReader()
        #expect(throws: MXLReaderError.missingContainerXML) {
            _ = try reader.readScoreXMLData(from: mxlURL)
        }
    }

    @Test
    func throwsWhenRootfileIsMissing() throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appending(path: "MXLReaderTests")
            .appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseURL) }

        let containerXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles></rootfiles>
        </container>
        """

        let metaInfURL = baseURL.appending(path: "META-INF")
        try FileManager.default.createDirectory(at: metaInfURL, withIntermediateDirectories: true)
        try containerXML.data(using: .utf8)?.write(to: metaInfURL.appending(path: "container.xml"))

        let mxlURL = baseURL.appending(path: "fixture.mxl")
        let archive = try Archive(url: mxlURL, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)

        let reader = MXLReader()
        #expect(throws: MXLReaderError.missingRootfileFullPath) {
            _ = try reader.readScoreXMLData(from: mxlURL)
        }
    }

    @Test
    func throwsWhenScoreXMLIsMissing() throws {
        let baseURL = FileManager.default.temporaryDirectory
            .appending(path: "MXLReaderTests")
            .appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: baseURL) }

        let containerXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="missing.xml" media-type="application/vnd.recordare.musicxml+xml"/>
          </rootfiles>
        </container>
        """

        let metaInfURL = baseURL.appending(path: "META-INF")
        try FileManager.default.createDirectory(at: metaInfURL, withIntermediateDirectories: true)
        try containerXML.data(using: .utf8)?.write(to: metaInfURL.appending(path: "container.xml"))

        let mxlURL = baseURL.appending(path: "fixture.mxl")
        let archive = try Archive(url: mxlURL, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)

        let reader = MXLReader()
        #expect(throws: MXLReaderError.missingScoreXML(path: "missing.xml")) {
            _ = try reader.readScoreXMLData(from: mxlURL)
        }
    }
}

@Test
func readerReturnsScoreBytesWithoutAssigningOrRewritingMusicIdentity() throws {
    let baseURL = FileManager.default.temporaryDirectory
        .appending(path: "MXLReaderIdentityTests")
        .appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: baseURL) }
    let metaInfURL = baseURL.appending(path: "META-INF")
    try FileManager.default.createDirectory(at: metaInfURL, withIntermediateDirectories: true)
    let container = "<container><rootfiles><rootfile full-path=\"scores/score.xml\"/></rootfiles></container>"
    try Data(container.utf8).write(to: metaInfURL.appending(path: "container.xml"))
    let scoreDirectory = baseURL.appending(path: "scores")
    try FileManager.default.createDirectory(at: scoreDirectory, withIntermediateDirectories: true)
    let scoreData = Data("<score-partwise version=\"4.0\"></score-partwise>".utf8)
    try scoreData.write(to: scoreDirectory.appending(path: "score.xml"))
    let mxlURL = baseURL.appending(path: "identity.mxl")
    let archive = try Archive(url: mxlURL, accessMode: .create)
    try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)
    try archive.addEntry(with: "scores/score.xml", relativeTo: baseURL, compressionMethod: .deflate)

    #expect(try MXLReader().readScoreXMLData(from: mxlURL) == scoreData)
}

@Test
func readerRejectsUnsafeRootfilePathBeforeExtraction() throws {
    let baseURL = FileManager.default.temporaryDirectory
        .appending(path: "MXLReaderSafetyTests")
        .appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: baseURL) }
    let metaInfURL = baseURL.appending(path: "META-INF")
    try FileManager.default.createDirectory(at: metaInfURL, withIntermediateDirectories: true)
    try Data("<container><rootfiles><rootfile full-path=\"../score.xml\"/></rootfiles></container>".utf8)
        .write(to: metaInfURL.appending(path: "container.xml"))
    try Data("<score-partwise/>".utf8).write(to: baseURL.appending(path: "score.xml"))
    let mxlURL = baseURL.appending(path: "unsafe.mxl")
    let archive = try Archive(url: mxlURL, accessMode: .create)
    try archive.addEntry(with: "META-INF/container.xml", relativeTo: baseURL, compressionMethod: .deflate)
    try archive.addEntry(with: "score.xml", relativeTo: baseURL, compressionMethod: .deflate)

    #expect(throws: MXLReaderError.rejectedBySafetyPolicy(.archiveEntryNameIsUnsafe)) {
        _ = try MXLReader().readScoreXMLData(from: mxlURL)
    }
}

@Test
func readerRejectsFileBeforeOpeningAnOversizedArchive() throws {
    let fileURL = FileManager.default.temporaryDirectory.appending(path: "MXLReaderOversized-\(UUID().uuidString).mxl")
    defer { try? FileManager.default.removeItem(at: fileURL) }
    try Data([0, 1]).write(to: fileURL)

    #expect(throws: MXLReaderError.rejectedBySafetyPolicy(.sourceFileTooLarge)) {
        _ = try MXLReader(safetyPolicy: .init(maximumRawFileBytes: 1)).readScoreXMLData(from: fileURL)
    }
}

@Test
func importCandidateValidationUsesTheSameArchiveSafetyPolicyBeforeParsing() throws {
    let baseURL = FileManager.default.temporaryDirectory
        .appending(path: "MXLImportCandidateSafetyTests")
        .appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: baseURL) }

    let unsafeEntryURL = baseURL.deletingLastPathComponent().appending(path: "outside.xml")
    try Data("<score-partwise/>".utf8).write(to: unsafeEntryURL)
    defer { try? FileManager.default.removeItem(at: unsafeEntryURL) }
    let mxlURL = baseURL.appending(path: "unsafe.mxl")
    let archive = try Archive(url: mxlURL, accessMode: .create)
    try archive.addEntry(with: "../outside.xml", relativeTo: baseURL, compressionMethod: .deflate)

    #expect(throws: MXLReaderError.rejectedBySafetyPolicy(.archiveEntryNameIsUnsafe)) {
        try validateMusicXMLImportCandidate(at: mxlURL)
    }
}
