import Foundation
@testable import MusicXML
import Testing
import ZIPFoundation

private enum ImageFixture {
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAIAAAABACAYAAADS1n9/AAAAAXNSR0IArs4c6QAAAHhlWElmTU0AKgAAAAgABAEaAAUAAAABAAAAPgEbAAUAAAABAAAARgEoAAMAAAABAAIAAIdpAAQAAAABAAAATgAAAAAAAABIAAAAAQAAAEgAAAABAAOgAQADAAAAAQABAACgAgAEAAAAAQAAAICgAwAEAAAAAQAAAEAAAAAAkhTYmwAAAAlwSFlzAAALEwAACxMBAJqcGAAABL9JREFUeAHtXUloFEEUfT1GiVEQEZcIXqJHT6LngBA9CHqLXvSkiKAe3EBQwYgLGD2oF9GzRAU9KZgQ94u4RL2pMQbBJBjELYkLZtr6NcykJ8zyq6ZrujP9P4zTM13/Vf1Xr6uq/1RHQEwYEAaEAWEgoQx4wbg/jwz7wc9yXJsMLJg9P9fvqWCI6gToFZYJXmVMhs1fodbUFfrS6LvBQXh3OuE9ewq87wO+fs24z52L60sW4tHoL0CVQWOjEawUrg4D9gIYGoJ37jy8ri54foGZY3gYq2fN1C9//Qb4LS3wd+8CFi2qTmRSC4uBvCmA5UGFHjxAqnUjUp3qyi/U+ZOAqAyVJR/yFYsPA8YC8Do6kNq3H97YmHEU5KN9FYZYPBgwE4C6er0zZ1lXfbHwaDQgDBkJijFU3e/5AlBzfurwkYo6PxuanhIUFhSmWLQMsAWgF3wWw36x8Gg6IEyxaBngCYBu9dRqP2zTmHSLKBYZAywB6Pt8xmrfNAq9HlA5BLHoGOAJgJI8jkwnkBxhC2x5BlgC0Bm+8lh2JSh7KBYZAzwBZNO7LprpEttFe2sMkyeAGgtawplggCcA9cOOM3OJ7azRtQPME8DSJncRu8R21+qaQWYJwF+5ylnALrGdNbqGgHkCWLsGvpfbRBJa+ITpK2yx6BhgCYA2c9Dv+WGbxpSNImHTaoTHE4CCpM0cfkODEXipwoSlN4iUKiTnnDPAFgDt5EkfawtlKqChn7Bkd5Dz/i1bAV8ABNXcDH/vnopEoOd9hUFYYtEzYCYA1V5/0yak209bTQc07GtfhSEWDwaMBaCbra7e9LWrSK/h3R3oIV+VJR+58uPR8dlW2O8KVmsC/8Rx+Lt2Ft0Wfq//o94WfujJY9kWnmU8Zu+Tb+71/m71hFAozcw+ZCJ4dnSGzV+2FQo31+92U0AWSd6nPAMigCnfhZUFIAKojL/IvWmn3qkrQN+AXVPsF4F29YlXiAz8GwcOXgJuqjX2vDlA02JzcBkBzDmLhcevP8B29XwNdT7ZvZ7Mu+m/IgBTxmJQ/tsIsOWkerjq1URjnr8Fvo9OfOYeiQC4TMWk3MAXYGMb0NOb36DxdL4g8s8W/yQCKM5N7M70flKdf1T9GYYiC77uF+ZNlkWgOWeRePS8A7a2lx7mH74GaGFYN43fRBkB+FxFVvL+S2CzmvPLzfE/1RP7z96YNVMEYMZX1UtPX9KqV/u///Kqvmt4NyAC4PEaSakZy3agfsUF0AKPayIALlMxLpfN7tUvb4NnuBm3X/3JhQ8GD1zLCBAzIdAi7sBF4PJt+4Z1G0wDIgB7nkP3nJzds63grsHtoAjAluWQ/Qpl92yrMMkKigBsWQ7Rr1h2z7YKWjQ+DKSJS+GIAEqxU4Vz5bJ7tk3grgMkE2jLcAh+nOyebTU0AnCygjIC2DJcoR83u2dbzQ9mVlAEYMtwBX43HmV+y+dm92yr4uwREAHYsmvpd+lW5j7fJLtnWRU46wBZA9iya+m3bR1AL4652hYerFtGgCAbCTwWASSw04MhiwCCbCTwWASQwE4PhiwCCLKRwGMRQAI7PRiyCCDIRgKPc48JU+zyH0cmQwHBx8OTEbFEKQwIA8KAMFCAgf8RBkz3DHMbOAAAAABJRU5ErkJggg==")!
    static func document(timewise: Bool, include: Bool) -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let picture = include ? """
        <direction placement="above"><direction-type><image id="keyboard-image" source="../pictures/hand%20diagram.png"
        type="image/png" width="40" height="20" default-x="0" default-y="50" halign="left" valign="bottom"/></direction-type><staff>1</staff></direction>
        """ : ""
        let content = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        \(picture)<note color="#0000FF"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <backup><duration>1</duration></backup><note color="#0000FF"><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
        <barline location="right"><repeat direction="backward"/></barline>
        """
        let body = timewise ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
        return """
        <\(root) version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name>
        <score-instrument id="P1-I1"><instrument-name>Piano</instrument-name></score-instrument>
        <midi-instrument id="P1-I1"><midi-channel>1</midi-channel><midi-program>1</midi-program></midi-instrument></score-part></part-list>
        \(body)</\(root)>
        """
    }

    static func archive(xml: String, folder: URL) throws -> URL {
        let output = folder.appendingPathComponent("fixture.mxl")
        let archive = try Archive(url: output, accessMode: .create)
        let container = """
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="scores/score.musicxml" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>
        """
        for (path, data) in [("META-INF/container.xml", Data(container.utf8)),
                             ("scores/score.musicxml", Data(xml.utf8)), ("pictures/hand diagram.png", png)] {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 315532800), .posixPermissions: 0o644], ofItemAtPath: url.path)
            try archive.addEntry(with: path, relativeTo: folder, compressionMethod: .none)
        }
        return output
    }
}

@Test(arguments: [false, true])
private func imageSDKRetainsBundledOriginalPictureAsTypedPoint(timewise: Bool) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "MusicXMLImageTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let xml = ImageFixture.document(timewise: timewise, include: true)
    let url = try ImageFixture.archive(xml: xml, folder: folder)
    let sourceData = try Data(contentsOf: url)
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    #expect(source.source?.originalData == sourceData)
    #expect(source.source?.scoreXMLData == Data(xml.utf8))
    #expect(source.source?.rootfilePath == "scores/score.musicxml")
    #expect(source.writtenDirections.count == 1)
    let declaration = try #require(source.writtenDirections.first)
    #expect(declaration.sourceElement?.name == "image")
    #expect(declaration.sourceElement?.attributes["source"] == "../pictures/hand%20diagram.png")
    #expect(declaration.sourceReference != nil)
    #expect(declaration.content.resolvedPoint() != nil)
    #expect(declaration.content.resolvedPoint()?.horizontalOrigin == .musicalPosition)
    if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_IMAGE_SDK_EVIDENCE"] {
        let output = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let name = timewise ? "original-timewise" : "original-partwise"
        try sourceData.write(to: output.appendingPathComponent(name + ".mxl"))
        try Data(xml.utf8).write(to: output.appendingPathComponent(name + ".musicxml"))
        try ImageFixture.png.write(to: output.appendingPathComponent(name + "-resource.png"))
    }
}

private extension ImageFixture {
    static func replacingImage(_ element: String, timewise: Bool = false) -> String {
        let xml = document(timewise: timewise, include: true)
        let start = xml.range(of: "<image ")!.lowerBound
        let end = xml.range(of: "/>", range: start..<xml.endIndex)!.upperBound
        return xml.replacingCharacters(in: start..<end, with: element)
    }

    static func image(_ source: MusicXMLScore) throws -> MusicXMLImage {
        let points = source.resolvedPointDirections(linePairing: .init(
            source: [], performed: [], measures: source.measures))
        return try #require(points.flatMap(\.point.runs).compactMap {
            if case let .image(value) = $0 { return value }; return nil
        }.first)
    }

    static func archive(xml: String, rootfile: String, resources: [(String, Data)], folder: URL) throws -> URL {
        let output = folder.appendingPathComponent("fixture.mxl")
        let archive = try Archive(url: output, accessMode: .create)
        let container = """
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="\(rootfile)" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>
        """
        for (path, data) in [("META-INF/container.xml", Data(container.utf8)), (rootfile, Data(xml.utf8))] + resources {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 315532800),
                .posixPermissions: 0o644], ofItemAtPath: url.path)
            try archive.addEntry(with: path, relativeTo: folder, compressionMethod: .none)
        }
        return output
    }

    static func save(_ xml: String, name: String, archive: URL? = nil) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_IMAGE_SDK_EVIDENCE"] else { return }
        let output = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try Data(xml.utf8).write(to: output.appendingPathComponent(name + ".musicxml"))
        if let archive { try Data(contentsOf: archive).write(to: output.appendingPathComponent(name + ".mxl")) }
    }
}

@Test(arguments: [false, true])
private func imageSDKPlainXMLRequiresExplicitAuthorizedBytes(timewise: Bool) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "MusicXMLImagePlain-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let xml = ImageFixture.replacingImage(
        "<image source=\"hand.png\" type=\"image/png\" width=\"40\"/>", timewise: timewise)
    let file = folder.appendingPathComponent("score.musicxml")
    try Data(xml.utf8).write(to: file)
    try ImageFixture.png.write(to: folder.appendingPathComponent("hand.png"))
    let parser = MusicXMLParser(ticksPerQuarter: 3840)
    let missing = try parser.parse(fileURL: file)
    #expect(try ImageFixture.image(missing).resource == .unavailable(.notProvided))
    let source = timewise
        ? try parser.parse(fileURL: file, imageResources: ["hand.png": ImageFixture.png])
        : try parser.parse(data: Data(xml.utf8), imageResources: ["hand.png": ImageFixture.png])
    #expect(source.source?.container == .xml)
    #expect(source.source?.originalData == Data(xml.utf8))
    #expect(source.source?.rootfilePath == nil)
    #expect(try ImageFixture.image(source).resource == .available(ImageFixture.png, origin: .supplied))
    #expect(source.notes == missing.notes && source.measures == missing.measures)
    #expect(source.tempoEvents == missing.tempoEvents && source.dynamicEvents == missing.dynamicEvents)
    try ImageFixture.save(xml, name: "plain-authorized-\(timewise)")
}

@Test(arguments: ["percent", "unicode", "encoded-unicode", "dot-segments", "whitespace", "nbsp"])
private func imageSDKRelativeURIsKeepArchiveAndRawIdentity(caseName: String) throws {
    let entry: String
    let raw: String
    let uri: String
    switch caseName {
    case "percent": entry = "pictures/hand #1.png"; raw = "../pictures/hand%20%231.png"; uri = raw
    case "unicode": entry = "pictures/图示.png"; raw = "../pictures/图示.png"; uri = raw
    case "encoded-unicode": entry = "pictures/图示.png"; raw = "../pictures/%E5%9B%BE%E7%A4%BA.png"; uri = raw
    case "dot-segments": entry = "pictures/hand.png"; raw = "./../pictures/./hand.png"; uri = raw
    case "whitespace": entry = "pictures/hand.png"; raw = "&#9;../pictures/hand.png&#13;&#10; "; uri = "../pictures/hand.png"
    default: entry = "pictures/hand\u{00a0}.png"; raw = "../pictures/hand\u{00a0}.png"; uri = raw
    }
    let folder = FileManager.default.temporaryDirectory.appending(path: "MusicXMLImageURI-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let xml = ImageFixture.replacingImage("<image id=\"unicode-image\" source=\"\(raw)\" type=\"&#9;image/png&#13;\"/>",
        timewise: caseName == "encoded-unicode")
    let file = try ImageFixture.archive(xml: xml, rootfile: "乐谱/score.musicxml",
        resources: [(entry, ImageFixture.png)], folder: folder)
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: file)
    let image = try ImageFixture.image(source)
    #expect(image.sourceURI == uri && image.mediaType == "image/png")
    #expect(image.sourceAttributes["type"] == "\timage/png\r")
    #expect(image.sourceAttributes["source"] == (caseName == "whitespace" ? "\t../pictures/hand.png\r\n " : raw))
    #expect(image.resource == .available(ImageFixture.png, origin: .archiveEntry(entry)))
    #expect(source.source?.rootfilePath == "乐谱/score.musicxml")
    #expect(source.source?.originalData == (try Data(contentsOf: file)))
    #expect(source.writtenDirections.first?.sourceElement?.attributes["id"] == "unicode-image")
    try ImageFixture.save(xml, name: "uri-" + caseName, archive: file)
}

@Test(arguments: ["https", "file", "network-path", "escape", "missing", "fragment", "absolute"])
private func imageSDKUnavailableReferencesNeverReadOutsideAuthorizedInput(caseName: String) throws {
    let uri: String
    let reason: MusicXMLImageResource.UnavailableReason
    switch caseName {
    case "https": uri = "https://example.invalid/keyboard.png"; reason = .externalReference
    case "file": uri = "file:///tmp/keyboard.png"; reason = .externalReference
    case "network-path": uri = "//example.invalid/keyboard.png"; reason = .externalReference
    case "escape": uri = "../../keyboard.png"; reason = .invalidReference
    case "missing": uri = "../pictures/missing.png"; reason = .missingArchiveEntry
    case "fragment": uri = "../pictures/hand.png#view"; reason = .invalidReference
    default: uri = "/pictures/hand.png"; reason = .invalidReference
    }
    let folder = FileManager.default.temporaryDirectory.appending(path: "MusicXMLImageUnavailable-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let xml = ImageFixture.replacingImage("<image source=\"\(uri)\" type=\"image/png\"/>")
    let file = try ImageFixture.archive(xml: xml, rootfile: "scores/score.musicxml",
        resources: [("pictures/hand.png", ImageFixture.png)], folder: folder)
    let parser = MusicXMLParser(ticksPerQuarter: 3840)
    let missing = try parser.parse(fileURL: file)
    #expect(try ImageFixture.image(missing).resource == .unavailable(reason))
    let supplied = try parser.parse(fileURL: file, imageResources: [uri: ImageFixture.png])
    #expect(try ImageFixture.image(supplied).resource == .available(ImageFixture.png, origin: .supplied))
    #expect(missing.notes == supplied.notes && missing.source?.originalData == supplied.source?.originalData)
    try ImageFixture.save(xml, name: "unavailable-" + caseName, archive: file)
}

@Test(arguments: ["normalized", "zero", "negative", "exponent", "nbsp", "bad-align"])
private func imageSDKDimensionsKeepPresenceAndStrictDeclaredTypes(caseName: String) throws {
    let attributes: String
    let expectedWidth: Double?
    let unsupported: Set<MusicXMLImage.Field>
    switch caseName {
    case "normalized": attributes = "width=\"&#9;+40.0&#13;\" halign=\" center \" valign=\" top \""; expectedWidth = 40; unsupported = []
    case "zero": attributes = "width=\"0\""; expectedWidth = 0; unsupported = []
    case "negative": attributes = "width=\"-20\""; expectedWidth = -20; unsupported = []
    case "exponent": attributes = "width=\"4e1\""; expectedWidth = nil; unsupported = [.width]
    case "nbsp": attributes = "width=\"40\u{00a0}\""; expectedWidth = nil; unsupported = [.width]
    default: attributes = "width=\"40\" valign=\"baseline\""; expectedWidth = 40; unsupported = [.verticalAlignment]
    }
    let xml = ImageFixture.replacingImage("<image source=\"hand.png\" type=\"image/png\" \(attributes)/>")
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8),
        imageResources: ["hand.png": ImageFixture.png])
    let image = try ImageFixture.image(source)
    #expect(image.width == expectedWidth && image.height == nil)
    #expect(image.declaredFields.contains(.width) && !image.declaredFields.contains(.height))
    #expect(image.unsupportedFields == unsupported)
    #expect(image.sourceAttributes["width"] != nil)
    #expect(image.resource == .available(ImageFixture.png, origin: .supplied))
    try ImageFixture.save(xml, name: (unsupported.isEmpty ? "" : "invalid-") + "extent-" + caseName)
}

@Test
private func imageSDKResourceBudgetRejectsBytesWithoutDiscardingDeclaration() throws {
    let xml = ImageFixture.replacingImage("<image source=\"hand.png\" type=\"image/png\"/>")
    let policy = MusicXMLImportSafetyPolicy(maximumEntryUncompressedBytes: Int64(ImageFixture.png.count - 1))
    let source = try MusicXMLParser(ticksPerQuarter: 3840, safetyPolicy: policy).parse(data: Data(xml.utf8),
        imageResources: ["hand.png": ImageFixture.png])
    let image = try ImageFixture.image(source)
    #expect(image.sourceURI == "hand.png")
    #expect(image.resource == .unavailable(.rejectedByImportPolicy))
    #expect(source.writtenDirections.first?.sourceReference != nil)
    try ImageFixture.save(xml, name: "resource-policy")
}

@Test(arguments: ["missing-source", "empty-source", "missing-type", "empty-type"])
private func imageSDKRequiredFieldsDistinguishAbsentAndEmpty(caseName: String) throws {
    let source = caseName == "missing-source" ? "" : "source=\"\(caseName == "empty-source" ? "" : "hand.png")\""
    let type = caseName == "missing-type" ? "" : "type=\"\(caseName == "empty-type" ? "" : "image/png")\""
    let xml = ImageFixture.replacingImage("<image \(source) \(type)/>")
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8),
        imageResources: ["hand.png": ImageFixture.png])
    let value = try ImageFixture.image(score)
    #expect(value.unsupportedFields == [caseName.hasSuffix("source") ? .source : .mediaType])
    #expect(value.declaredFields.contains(.source) == (caseName != "missing-source"))
    #expect(value.declaredFields.contains(.mediaType) == (caseName != "missing-type"))
    if caseName == "missing-source" { #expect(value.sourceURI == nil) }
    if caseName == "empty-source" { #expect(value.sourceURI == "") }
    if caseName == "missing-type" { #expect(value.mediaType == nil) }
    if caseName == "empty-type" { #expect(value.mediaType == "") }
    try ImageFixture.save(xml, name: (caseName.hasPrefix("missing") ? "invalid-" : "") + "required-" + caseName)
}

@Test
private func imageSDKArchiveSymlinkNeverAuthorizesFollowingItsTarget() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "MusicXMLImageLink-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let uri = "../pictures/link.png"
    let xml = ImageFixture.replacingImage("<image source=\"\(uri)\" type=\"image/png\"/>")
    let file = try ImageFixture.archive(xml: xml, rootfile: "scores/score.musicxml", resources: [], folder: folder)
    let target = folder.appendingPathComponent("private.png")
    try ImageFixture.png.write(to: target)
    let archive = try Archive(url: file, accessMode: .update)
    let link = Data("../private.png".utf8)
    try archive.addEntry(with: "pictures/link.png", type: .symlink, uncompressedSize: Int64(link.count),
        modificationDate: Date(timeIntervalSince1970: 315532800), compressionMethod: .none) { _, _ in link }
    #expect(archive["pictures/link.png"]?.type == .symlink)
    let parser = MusicXMLParser(ticksPerQuarter: 3840)
    let score = try parser.parse(fileURL: file)
    #expect(try ImageFixture.image(score).resource == .unavailable(.nonFileEntry))
    let supplied = try parser.parse(fileURL: file, imageResources: [uri: ImageFixture.png])
    #expect(try ImageFixture.image(supplied).resource == .available(ImageFixture.png, origin: .supplied))
    #expect(score.source?.originalData == supplied.source?.originalData)
    try ImageFixture.save(xml, name: "archive-non-file", archive: file)
}
