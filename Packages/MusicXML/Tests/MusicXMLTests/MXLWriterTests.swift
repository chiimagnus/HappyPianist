import Foundation
import MusicXML
import Testing
import ZIPFoundation

private let mime = Data("application/vnd.recordare.musicxml".utf8)
private let privatePin = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLttAAAAABJRU5ErkJggg==")!

private func writerXML(timewise: Bool = false, encoding: String = "UTF-8", directions: String = "",
                       header: String = "", padding: String = "", partLink: String = "",
                       divisions: Int = 1, noteType: String = "quarter") -> String {
    let notes = """
    <attributes><divisions>\(divisions)</divisions></attributes>\(padding)\(directions)
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>\(noteType)</type></note>
    """
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise
        ? "<measure number=\"1\"><part id=\"P1\">\(notes)</part></measure>"
        : "<part id=\"P1\"><measure number=\"1\">\(notes)</measure></part>"
    return """
    <?xml version="1.0" encoding="\(encoding)"?>
    <\(root) version="4.0">\(header)<part-list><score-part id="P1">\(partLink)<part-name>Piano</part-name></score-part></part-list>
    \(body)</\(root)>
    """
}

private func writerSource(_ data: Data, resources: [String: Data] = [:]) throws -> MusicXMLSource {
    try #require(MusicXMLParser(ticksPerQuarter: 3840).parse(data: data, imageResources: resources).source)
}

private func writerArchiveURL<Result>(_ data: Data, evidence: String? = nil, _ action: (URL) throws -> Result) throws -> Result {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mxl-writer-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("score.mxl")
    try data.write(to: url, options: .atomic)
    if let evidence, let output = ProcessInfo.processInfo.environment["HAPPYPIANIST_MXL_WRITER_EVIDENCE"] {
        try data.write(to: URL(filePath: output).appendingPathComponent("\(evidence).mxl"))
    }
    return try action(url)
}

private func imageDirection(_ reference: String) -> String {
    "<direction><direction-type><image source=\"\(reference)\" type=\"image/png\"/></direction-type></direction>"
}

@Test(arguments: [false, true], ["UTF-8", "UTF-16"])
private func mxlWriterRetainsExactScoreBytesAndRequiredZipHeader(timewise: Bool, encoding: String) throws {
    let xml = writerXML(timewise: timewise, encoding: encoding)
    let bytes = try #require(xml.data(using: encoding == "UTF-16" ? .utf16 : .utf8))
    let source = try writerSource(bytes)
    let rootfile = "谱 & 雪/曲\"首.musicxml"
    let writer = MXLWriter()
    let archiveBytes = try writer.encode(source, rootfilePath: rootfile)
    #expect(try writer.encode(source, rootfilePath: rootfile) == archiveBytes)
    try #require(archiveBytes.count >= 38 + mime.count)
    #expect(archiveBytes.prefix(4) == Data([0x50, 0x4b, 3, 4]))
    #expect(archiveBytes[6] & 1 == 0 && archiveBytes[7] & 8 == 8)
    #expect(archiveBytes[8..<10] == Data([0, 0]))
    #expect(archiveBytes[26..<30] == Data([8, 0, 0, 0]))
    #expect(archiveBytes[30..<38] == Data("mimetype".utf8))
    #expect(archiveBytes[38..<(38 + mime.count)] == mime)
    let archive = try Archive(data: archiveBytes, accessMode: .read)
    #expect(archive.map(\.path) == ["mimetype", "META-INF/container.xml", rootfile])
    if let rootEntry = archive[rootfile] {
        #expect(rootEntry.uncompressedSize == UInt64(bytes.count))
    } else { Issue.record("Missing score entry") }
    try writerArchiveURL(archiveBytes, evidence: "\(source.root.rawValue)-\(encoding)") { url in
        try validateMusicXMLImportCandidate(at: url)
        let packed = try MXLReader().read(from: url)
        #expect(packed.rootfilePath == rootfile)
        #expect(packed.scoreXMLData == bytes && packed.containerData == archiveBytes)
        let decoded = try #require(MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url).source)
        #expect(decoded.root == source.root && decoded.container == .mxl)
        #expect(decoded.scoreXMLData == source.scoreXMLData && decoded.originalData == archiveBytes)
    }
}

@Test(arguments: [false, true])
private func mxlWriterDoesNotQuantizeShortNotesAtLargeDivisions(timewise: Bool) throws {
    let resolution = 65_536
    let scoreXML = Data(writerXML(timewise: timewise, divisions: resolution, noteType: "1024th").utf8)
    let parser = MusicXMLParser(ticksPerQuarter: resolution)
    let original = try parser.parse(data: scoreXML)
    let packed = try MXLWriter().encode(try #require(original.source))
    #expect(original.notes.map(\.durationTicks) == [1])
    try writerArchiveURL(packed, evidence: "short-note-\(timewise)") { url in
        let reread = try parser.parse(fileURL: url)
        #expect(reread.source?.scoreXMLData == scoreXML)
        #expect(reread.notes == original.notes && reread.measures == original.measures)
    }
}

@Test
private func mxlWriterConservesSuppliedAssetsThroughRelativePathsAndAliases() throws {
    let first = "../%E5%9B%BE/%E7%90%B4%20%E8%B0%B1.png"
    let alias = "../图/./琴 谱.png"
    let xml = writerXML(directions: imageDirection(first) + imageDirection(alias))
    let source = try writerSource(Data(xml.utf8), resources: [first: privatePin, alias: privatePin])
    let archiveBytes = try MXLWriter().encode(source, rootfilePath: "乐谱/score.musicxml")
    let archive = try Archive(data: archiveBytes, accessMode: .read)
    #expect(archive.map(\.path) == ["mimetype", "META-INF/container.xml", "乐谱/score.musicxml", "图/琴 谱.png"])
    try writerArchiveURL(archiveBytes, evidence: "relative-images") { url in
        let decoded = try #require(MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url).source)
        #expect(decoded.scoreXMLData == Data(xml.utf8))
        #expect(decoded.imageResources == [
            first: .available(privatePin, origin: .archiveEntry("图/琴 谱.png")),
            alias: .available(privatePin, origin: .archiveEntry("图/琴 谱.png"))
        ])
    }
}

@Test(arguments: ["", "../curve.musicxml", "/abs.musicxml", "C:/drive.musicxml", "double//name",
                  "./alias", "score.musicxml/", "lots  of spaces.xml", "line\nbreak", "x\\file",
                  "mimetype", "mimetype/score", "META-INF", "META-INF/container.xml", "oversized"])
private func mxlWriterRejectsInvalidArchiveRootPaths(rootfile: String) throws {
    let source = try writerSource(Data(writerXML().utf8))
    let path = rootfile == "oversized" ? String(repeating: "é", count: 40_000) : rootfile
    #expect(throws: MXLWriterError.invalidRootfilePath) {
        try MXLWriter().encode(source, rootfilePath: path)
    }
}

@Test(arguments: ["https://example.invalid/p.png", "../bad.png", "%2e%2e/sneak.png", "/absolute.png",
                  "relative.png?media=image", "relative.png#p", "sub//p.png", "mimetype", "META-INF/container.xml",
                  "score.musicxml", "score.musicxml/child.png", "图/琴%20谱.png", "bad%2Z.png"])
private func mxlWriterRejectsUnpackableResourcePaths(reference: String) throws {
    let source = try writerSource(Data(writerXML(directions: imageDirection(reference)).utf8),
        resources: [reference: privatePin])
    #expect(throws: MXLWriterError.invalidResourcePath(reference)) { try MXLWriter().encode(source) }
}

@Test
private func mxlWriterRejectsMissingAndConflictingResources() throws {
    let missing = "figures/no-image.png"
    let source = try writerSource(Data(writerXML(directions: imageDirection(missing)).utf8))
    #expect(throws: MXLWriterError.missingResource(missing)) { try MXLWriter().encode(source) }
    let alias = "figures/./no-image.png"
    let conflicted = try writerSource(Data(writerXML(directions: imageDirection(missing) + imageDirection(alias)).utf8),
        resources: [missing: privatePin, alias: Data([1])])
    #expect(throws: MXLWriterError.conflictingResources("figures/no-image.png")) { try MXLWriter().encode(conflicted) }
    let shadow = "figures/no-image.png/child.png"
    let shadowed = try writerSource(Data(writerXML(directions: imageDirection(missing) + imageDirection(shadow)).utf8),
        resources: [missing: privatePin, shadow: privatePin])
    #expect(throws: MXLWriterError.invalidResourcePath(shadow)) { try MXLWriter().encode(shadowed) }
}

@Test(arguments: ["malformed", "wrong-root", "wrong-claim", "different-source-bytes", "unattached-image", "empty-score"])
private func mxlWriterDoesNotTrustManuallyConstructedSourceIdentity(scenario: String) throws {
    let bytes = Data(writerXML().utf8)
    let source: MusicXMLSource = switch scenario {
    case "malformed": .init(container: .xml, originalData: Data("<score-partwise>".utf8),
        scoreXMLData: Data("<score-partwise>".utf8), root: .partwise, rootfilePath: nil)
    case "wrong-root": .init(container: .xml, originalData: Data("<opus/>".utf8), scoreXMLData: Data("<opus/>".utf8),
        root: .partwise, rootfilePath: nil)
    case "wrong-claim": .init(container: .xml, originalData: bytes, scoreXMLData: bytes, root: .timewise, rootfilePath: nil)
    case "different-source-bytes": .init(container: .xml, originalData: Data("not score".utf8), scoreXMLData: bytes,
        root: .partwise, rootfilePath: nil)
    case "unattached-image": .init(container: .xml, originalData: bytes, scoreXMLData: bytes, root: .partwise,
        rootfilePath: nil, imageResources: ["not-in-source.png": .available(privatePin, origin: .supplied)])
    default: .init(container: .xml, originalData: Data("<score-partwise/>".utf8),
        scoreXMLData: Data("<score-partwise/>".utf8), root: .partwise, rootfilePath: nil)
    }
    #expect(throws: MXLWriterError.invalidSource) { try MXLWriter().encode(source) }
}

@Test
private func mxlWriterRequiresActualParsingWithoutChangingSourceValueEquality() throws {
    let bytes = Data(writerXML().utf8)
    let checked = try writerSource(bytes)
    let declared = MusicXMLSource(container: .xml, originalData: bytes, scoreXMLData: bytes, root: .partwise)
    #expect(checked == declared)
    #expect(throws: MXLWriterError.invalidSource) { try MXLWriter().encode(declared) }
    let archive = try MXLWriter().encode(checked)
    #expect(!archive.isEmpty)
}

@Test(arguments: ["credit-image", "part-link"])
private func mxlWriterDoesNotSilentlyDropUnsupportedScoreAssets(resource: String) throws {
    let header = switch resource {
    case "credit-image": "<credit page=\"1\"><credit-image source=\"art.png\" type=\"image/png\"/></credit>"
    default: ""
    }
    let linked = resource == "part-link" ? "<part-link xmlns:xlink=\"http://www.w3.org/1999/xlink\" xlink:href=\"part.musicxml\"/>" : ""
    let source = try writerSource(Data(writerXML(header: header, partLink: linked).utf8))
    #expect(throws: MXLWriterError.unsupportedResource(resource)) { try MXLWriter().encode(source) }
}

@Test
private func mxlWriterKeepsExistingMXLSharingSeparate() throws {
    let source = try writerSource(Data(writerXML().utf8))
    try writerArchiveURL(MXLWriter().encode(source)) { url in
        let packaged = try #require(MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url).source)
        #expect(throws: MXLWriterError.sourceIsAlreadyPackaged) { try MXLWriter().encode(packaged) }
        #expect(packaged.originalData == (try Data(contentsOf: url)))
    }
}

@Test
private func mxlWriterEnforcesTheReadersBudgetAndNeverReturnsAnUnreadableCompressionRatio() throws {
    let source = try writerSource(Data(writerXML().utf8))
    let policies: [(MusicXMLImportSafetyPolicy, MusicXMLImportSafetyRejection)] = [
        (.init(maximumArchiveEntryCount: 2), .archiveHasTooManyEntries),
        (.init(maximumEntryUncompressedBytes: 32), .archiveEntryIsTooLarge),
        (.init(maximumTotalUncompressedBytes: Int64(source.scoreXMLData.count)), .archiveTotalIsTooLarge),
        (.init(maximumRawFileBytes: Int64(source.scoreXMLData.count)), .sourceFileTooLarge)
    ]
    for (policy, rejection) in policies {
        #expect(throws: MXLWriterError.rejectedBySafetyPolicy(rejection)) {
            try MXLWriter(safetyPolicy: policy).encode(source)
        }
    }
    let large = try writerSource(Data(writerXML(padding: "<!--" + String(repeating: "a", count: 256 * 1024) + "-->").utf8))
    let data = try MXLWriter().encode(large)
    let archive = try Archive(data: data, accessMode: .read)
    let entry = try #require(archive["score.musicxml"])
    #expect(entry.compressedSize == entry.uncompressedSize)
    try writerArchiveURL(data, evidence: "high-ratio") { url in
        let unpacked = try MXLReader().readScoreXMLData(from: url)
        #expect(unpacked == large.scoreXMLData)
    }
}

@Test
private func mxlWriterHonorsCancellationBeforeAllocatingOutput() async throws {
    let source = try writerSource(Data(writerXML().utf8))
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try MXLWriter().encode(source)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
