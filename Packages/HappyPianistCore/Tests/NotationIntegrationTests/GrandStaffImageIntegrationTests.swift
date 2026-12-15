import Foundation
import ImageIO
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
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

@MainActor
private struct ImageSnapshot {
    let source: MusicXMLScore
    let value: PreparedScorePerformance
    let presentation: GrandStaffNotationPresentation
    let prepared: GrandStaffNotationLayoutService.Prepared
    let raster: NotationRasterInk
    let paperImage: CGImage
    let canvasImage: CGImage
    let paper: Data

    init(xml: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GrandStaffImageTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try ImageFixture.archive(xml: xml, folder: folder)
        let data = try Data(contentsOf: url)
        let parsed = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: url)
        try await self.init(source: parsed, originalData: data)
    }

    init(xml: String, resources: [String: Data], lineSpacing: Double = 16,
         colorScheme: ColorScheme = .light, width: Double = 1600) async throws {
        let data = Data(xml.utf8)
        let parsed = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
            .parse(data: data, imageResources: resources)
        try await self.init(source: parsed, originalData: data, lineSpacing: lineSpacing,
            colorScheme: colorScheme, width: width)
    }

    private init(source: MusicXMLScore, originalData data: Data, lineSpacing: Double = 16,
                 colorScheme: ColorScheme = .light, width: Double = 1600) async throws {
        self.source = source
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "00112233-4455-6677-8899-AABBCCDDEEFF")!,
            parsedScore: source, options: .referencePlayback)
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        value = try facts.project(performancePlan: facts.performancePlan)
        #expect(value.scoreContext.orderSelection.approximationReason == nil)
        #expect(value.scoreContext.sourceScore.source?.originalData == data)
        #expect(value.scoreContext.preparedScore.source?.originalData == data)
        let timeline = try #require(value.attributeTimeline)
        prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: value.notationProjection, measureSpans: value.measureSpans))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: width, height: 800), lineSpacing: lineSpacing, prepared: prepared,
            overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0),
            focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation, colorScheme: colorScheme)
        canvasImage = try imageCanvas(presentation, colorScheme: colorScheme)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: value.notationProjection, measureSpans: value.measureSpans,
            attributeTimeline: timeline, title: "Original keyboard image", composer: "",
            size: .init(width: 1200, height: 1400), maximumPages: 1)
        paperImage = try #require(pages.first)
        paper = try #require(paperImage.dataProvider?.data) as Data
    }

    func comparePerformance(_ other: Self) {
        #expect(value.performancePlan.noteEvents == other.value.performancePlan.noteEvents)
        #expect(value.performancePlan.tempoEvents == other.value.performancePlan.tempoEvents)
        #expect(value.performancePlan.controllerEvents == other.value.performancePlan.controllerEvents)
        #expect(value.scoreContext.handAssignments == other.value.scoreContext.handAssignments)
        #expect(source.notes.map(\.sourceID) == other.source.notes.map(\.sourceID))
        #expect(source.dynamicEvents == other.source.dynamicEvents)
        #expect(source.tempoEvents == other.source.tempoEvents && source.pedalEvents == other.source.pedalEvents)
        #expect(source.measures == other.source.measures)
    }

    func save(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_IMAGE_EVIDENCE"] else { return }
        let output = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        if source.source?.container == .mxl {
            try source.source?.originalData.write(to: output.appendingPathComponent(name + ".mxl"))
        }
        try source.source?.scoreXMLData.write(to: output.appendingPathComponent(name + ".musicxml"))
        for (index, resource) in (source.source?.imageResources ?? [:]).sorted(by: { $0.key < $1.key }).enumerated() {
            if case let .available(data, _) = resource.value {
                try data.write(to: output.appendingPathComponent(name + "-resource-\(index).bin"))
            }
        }
        try saveImagePNG(paperImage, to: output.appendingPathComponent(name + ".png"))
        try saveImagePNG(canvasImage, to: output.appendingPathComponent(name + "-canvas.png"))
        for (index, mark) in presentation.notationLayout.marks.enumerated() {
            if let ink = mark.pointInk?.imageInk {
                try saveImagePNG(ink.bitmap, to: output.appendingPathComponent(name + "-decoded-\(index).png"))
            }
        }
        let declarations = try imageMarks(value.notationProjection).map { mark -> [String: Any] in
            let image = try neutralImage(mark)
            let point = try #require(mark.writtenPoint)
            let sourceID: String
            if case let .direction(owner) = point.owner { sourceID = owner.sourceID.description } else { sourceID = "" }
            let original = source.writtenDirections.first {
                $0.sourceID.description == sourceID && $0.sourceElementOrdinal == point.sourceElementOrdinal
            }
            let resource: String
            switch image.resource {
            case let .available(_, origin): resource = String(reflecting: origin)
            case let .unavailable(reason): resource = String(reflecting: reason)
            }
            return ["markID": mark.id, "owner": String(reflecting: point.owner), "tick": mark.tick,
                "staff": mark.staff as Any? ?? NSNull(), "sourceElementOrdinal": point.sourceElementOrdinal,
                "sourceURI": image.sourceURI as Any? ?? NSNull(), "mediaType": image.mediaType as Any? ?? NSNull(),
                "sourceAttributes": original?.sourceElement?.attributes as Any? ?? NSNull(),
                "resource": resource, "widthTenths": image.widthTenths as Any? ?? NSNull(),
                "heightTenths": image.heightTenths as Any? ?? NSNull(),
                "failure": prepared.imageFailures[mark.id].map { String(reflecting: $0) } as Any? ?? NSNull(),
                "visibleNativeMark": presentation.notationLayout.marks.contains { $0.id == mark.id && $0.pointInk?.imageInk != nil }]
        }
        try JSONSerialization.data(withJSONObject: declarations, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent(name + "-declarations.json"))
    }
}

private func imageMarksContain(_ mark: ScoreNotationProjection.Mark) -> Bool {
    mark.writtenPoint?.runs.contains { if case .image = $0 { return true }; return false } == true
}

private func imageMarks(_ projection: ScoreNotationProjection) -> [ScoreNotationProjection.Mark] {
    projection.marks.filter(imageMarksContain)
}

@MainActor
@Test(arguments: [false, true])
private func imagesReachActualRepeatedProductCanvasAndPaper(timewise: Bool) async throws {
    let visible = try await ImageSnapshot(xml: ImageFixture.document(timewise: timewise, include: true))
    let omitted = try await ImageSnapshot(xml: ImageFixture.document(timewise: timewise, include: false))
    let name = timewise ? "timewise" : "partwise"
    try visible.save("red-original-" + name)
    try omitted.save("red-omitted-" + name)
    visible.comparePerformance(omitted)
    let written = imageMarks(visible.value.writtenNotationProjection)
    let performed = imageMarks(visible.value.notationProjection)
    #expect(written.count == 1)
    #expect(performed.count == 2)
    #expect(Set(performed.map(\.id)).count == 2)
    func afterImageInsertion(_ marks: [ScoreNotationProjection.Mark]) throws -> [ScoreNotationProjection.Mark] {
        try marks.map { mark in
            #expect(mark.kind == .repeatForward || mark.kind == .repeatBackward)
            let owner = try #require(mark.sourceLocation)
            let originalPath = mark.kind == .repeatForward ? [1, 0, 1] : [1, 0, 5]
            let insertedPath = mark.kind == .repeatForward ? [1, 0, 1] : [1, 0, 6]
            #expect(owner.elementPath == originalPath)
            var expected = mark
            expected.sourceLocation = .init(measure: owner.measure, elementPath: insertedPath)
            return expected
        }
    }
    let expectedWrittenMarks = try afterImageInsertion(omitted.value.writtenNotationProjection.marks)
    let expectedPerformedMarks = try afterImageInsertion(omitted.value.notationProjection.marks)
    #expect(visible.value.writtenNotationProjection.marks.filter { !imageMarksContain($0) } == expectedWrittenMarks)
    #expect(visible.value.notationProjection.marks.filter { !imageMarksContain($0) } == expectedPerformedMarks)
    #expect(visible.raster.red > 0 && visible.raster.blue > 0)
    #expect(omitted.raster.red == 0 && omitted.raster.blue > 0)
    #expect(visible.raster.hash != omitted.raster.hash)
    #expect(visible.paper != omitted.paper)
}

@MainActor
private func imageCanvas(_ presentation: GrandStaffNotationPresentation,
                         colorScheme: ColorScheme) throws -> CGImage {
    let layout = presentation.viewportLayout
    let size = CGSize(width: layout.size.width, height: ceil(layout.requiredHeight))
    let dark = colorScheme == .dark
    let content = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(presentation: presentation, in: context, displayScale: 2)
    }.frame(width: size.width, height: size.height)
        .background(dark ? Color.black : Color.white)
        .foregroundStyle(dark ? Color.white : Color.black)
        .environment(\.colorScheme, colorScheme).environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = .init(width: size.width, height: size.height)
    var result: CGImage?
    renderer.render(rasterizationScale: 1) { size, render in
        let width = Int(ceil(size.width)), height = Int(ceil(size.height))
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return }
        render(context)
        result = context.makeImage()
    }
    return try #require(result)
}

private func saveImagePNG(_ image: CGImage, to url: URL) throws {
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}

private struct ImagePixels {
    let red: CGPoint
    let blue: CGPoint
    let clearPixels: Int
    init(_ image: CGImage) throws {
        let width = image.width, height = image.height
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = try #require(context.data)
        let pixels = UnsafeRawBufferPointer(start: data, count: width * height * 4)
        var redX = 0.0, redY = 0.0, redCount = 0.0
        var blueX = 0.0, blueY = 0.0, blueCount = 0.0, clear = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i+1]), b = Int(pixels[i+2]), a = Int(pixels[i+3])
            let x = Double((i / 4) % width) + 0.5, y = Double((i / 4) / width) + 0.5
            if a == 0 { clear += 1 }
            if a > 100 && r > g + 40 && r > b + 40 { redX += x; redY += y; redCount += 1 }
            if a > 100 && b > r + 40 && b > g + 40 { blueX += x; blueY += y; blueCount += 1 }
        }
        try #require(redCount > 0 && blueCount > 0)
        red = CGPoint(x: redX / redCount / Double(width), y: redY / redCount / Double(height))
        blue = CGPoint(x: blueX / blueCount / Double(width), y: blueY / blueCount / Double(height))
        clearPixels = clear
    }
}

private extension ImageFixture {
    static func replacingImage(_ element: String, timewise: Bool = false) -> String {
        let xml = document(timewise: timewise, include: true)
        let start = xml.range(of: "<image ")!.lowerBound
        let end = xml.range(of: "/>", range: start..<xml.endIndex)!.upperBound
        return xml.replacingCharacters(in: start..<end, with: element)
    }

    static func overBudgetPNG() throws -> Data {
        let width = 4097, height = 4096
        let bytes = Data(repeating: 128, count: width * height)
        let provider = try #require(CGDataProvider(data: bytes as CFData))
        let raw = try #require(CGImage(width: width, height: height, bitsPerComponent: 8,
            bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: .init(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, raw, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func encoded(_ uti: String, orientation: Int = 1) throws -> Data {
        if uti == "public.png", orientation == 1 { return png }
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let raw = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, uti as CFString, 1, nil))
        CGImageDestinationAddImage(destination, raw, [
            kCGImagePropertyOrientation: orientation, kCGImagePropertyDPIWidth: 72,
            kCGImagePropertyDPIHeight: 72, kCGImageDestinationLossyCompressionQuality: 1
        ] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func score(_ bodies: [String], timewise: Bool = false, defaults: String = "") -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let measures = bodies.enumerated().map { index, body in
            timewise ? "<measure number=\"\(index + 1)\"><part id=\"P1\">\(body)</part></measure>"
                : "<measure number=\"\(index + 1)\">\(body)</measure>"
        }.joined()
        return """
        <\(root) version="4.0">\(defaults)<part-list><score-part id="P1"><part-name>Piano</part-name>
        <score-instrument id="P1-I1"><instrument-name>Piano</instrument-name></score-instrument>
        <midi-instrument id="P1-I1"><midi-channel>1</midi-channel><midi-program>1</midi-program></midi-instrument></score-part></part-list>
        \(timewise ? measures : "<part id=\"P1\">\(measures)</part>")</\(root)>
        """
    }

    static func attributes(staves: Int = 2, beats: Int = 1, staff: Int = 1, size: Int = 100) -> String {
        "<attributes><divisions>1</divisions><time><beats>\(beats)</beats><beat-type>4</beat-type></time><staves>\(staves)</staves>"
            + (1...staves).map { "<clef number=\"\($0)\"><sign>\($0.isMultiple(of: 2) ? "F" : "G")</sign><line>\($0.isMultiple(of: 2) ? 4 : 2)</line></clef>" }.joined()
            + "<staff-details number=\"\(staff)\"><staff-size>\(size)</staff-size></staff-details></attributes>"
    }

    static func note(staff: Int = 1, step: String = "C") -> String {
        "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>\(staff.isMultiple(of: 2) ? 3 : 5)</octave></pitch><duration>1</duration><voice>\(staff)</voice><type>quarter</type><staff>\(staff)</staff></note>"
    }
}

private func neutralImage(_ mark: ScoreNotationProjection.Mark) throws -> ScoreWrittenImage {
    let point = try #require(mark.writtenPoint)
    return try #require(point.runs.compactMap { if case let .image(value) = $0 { return value }; return nil }.first)
}

@MainActor
@Test(arguments: [false, true])
private func imagesPlainXMLResourcesKeepSourceIdentityThroughRecovery(timewise: Bool) async throws {
    let xml = ImageFixture.replacingImage("<image source=\"hand.png\" type=\"image/png\" width=\"40\" height=\"20\" default-x=\"0\" default-y=\"50\"/>",
        timewise: timewise)
    let missing = try await ImageSnapshot(xml: xml, resources: [:])
    let corrupt = try await ImageSnapshot(xml: xml, resources: ["hand.png": Data([137,80,78,71,13,10,26,10,0,0,0,13])])
    let recovered = try await ImageSnapshot(xml: xml, resources: ["hand.png": ImageFixture.png])
    let omitted = try await ImageSnapshot(xml: ImageFixture.document(timewise: timewise, include: false), resources: [:])
    recovered.comparePerformance(missing); recovered.comparePerformance(corrupt); recovered.comparePerformance(omitted)
    let marks = imageMarks(recovered.value.notationProjection)
    #expect(marks.map(\.id) == imageMarks(missing.value.notationProjection).map(\.id))
    #expect(marks.map(\.id) == imageMarks(corrupt.value.notationProjection).map(\.id))
    #expect(missing.raster.hash == omitted.raster.hash && missing.paper == omitted.paper)
    #expect(corrupt.raster.hash == omitted.raster.hash && corrupt.paper == omitted.paper)
    #expect(recovered.raster.red > 0 && recovered.paper != omitted.paper)
    #expect(try neutralImage(#require(imageMarks(missing.value.notationProjection).first)).resource == .unavailable(.notProvided))
    let owners = marks.compactMap { mark -> ScoreDirectionOccurrenceID? in
        guard case let .direction(owner) = mark.writtenPoint?.owner else { return nil }; return owner
    }
    #expect(owners.map(\.occurrenceIndex) == [0, 1])
    #expect(Set(owners.map(\.sourceID)).count == 1)
    #expect(marks.allSatisfy { $0.writtenPoint?.sourceElementOrdinal == 0 && $0.writtenPoint?.horizontalOrigin == .musicalPosition })
    let suffix = timewise ? "timewise" : "partwise"
    try missing.save("plain-missing-" + suffix)
    try corrupt.save("plain-corrupt-" + suffix)
    try recovered.save("plain-recovered-" + suffix)
}

@MainActor
@Test(arguments: ["png", "jpeg-right", "tiff-left", "tiff-mirror", "gif", "bmp", "heic"])
private func imagesDecodeActualFormatsAndShareOrientedPixelBounds(codec: String) async throws {
    let uti: String, mime: String, orientation: Int
    switch codec {
    case "jpeg-right": uti = "public.jpeg"; mime = "image/jpeg"; orientation = 6
    case "tiff-left": uti = "public.tiff"; mime = "image/tiff"; orientation = 8
    case "tiff-mirror": uti = "public.tiff"; mime = "image/tiff"; orientation = 2
    case "gif": uti = "com.compuserve.gif"; mime = "image/gif"; orientation = 1
    case "bmp": uti = "com.microsoft.bmp"; mime = "image/bmp"; orientation = 1
    case "heic": uti = "public.heic"; mime = "image/heic"; orientation = 1
    default: uti = "public.png"; mime = "image/png"; orientation = 1
    }
    let data = try ImageFixture.encoded(uti, orientation: orientation)
    let xml = ImageFixture.replacingImage("<image source=\"picture\" type=\"\(mime)\" width=\"40\" default-y=\"50\"/>",
        timewise: orientation == 8)
    let snapshot = try await ImageSnapshot(xml: xml, resources: ["picture": data])
    let mark = try #require(snapshot.presentation.notationLayout.marks.first { $0.pointInk?.imageInk != nil })
    let ink = try #require(mark.pointInk?.imageInk)
    #expect(ink.actualType == uti)
    #expect(ink.bitmap.width == (orientation >= 5 ? 64 : 128))
    #expect(ink.bitmap.height == (orientation >= 5 ? 128 : 64))
    #expect(ink.bounds.width == 4)
    #expect(abs(ink.bounds.height - (orientation >= 5 ? 8 : 2)) < 0.0001)
    let colors = try ImagePixels(ink.bitmap)
    switch orientation {
    case 2: #expect(colors.red.x > colors.blue.x && colors.red.y < colors.blue.y)
    case 6: #expect(colors.red.x > colors.blue.x && colors.red.y < colors.blue.y)
    case 8: #expect(colors.red.x < colors.blue.x && colors.red.y > colors.blue.y)
    default: #expect(colors.red.x < colors.blue.x && colors.red.y < colors.blue.y)
    }
    if codec == "png" || codec.hasPrefix("tiff") { #expect(colors.clearPixels > 0) }
    #expect(snapshot.raster.red > 0)
    try snapshot.save("codec-" + codec)
}

@MainActor
@Test(arguments: ["width", "height", "independent", "natural", "zero-staff"])
private func imagesSizesAndAllAlignmentsUseGlobalTenths(caseName: String) async throws {
    let attributes: String
    let expected: GrandStaffGlyphBounds
    switch caseName {
    case "zero-staff": attributes = "width=\"40\" height=\"20\""; expected = .init(minX: 0, minY: 0, maxX: 4, maxY: 2)
    case "width": attributes = "width=\"40\" halign=\"left\" valign=\"top\""
        expected = .init(minX: 0, minY: -2, maxX: 4, maxY: 0)
    case "height": attributes = "height=\"20\" halign=\"center\" valign=\"middle\""
        expected = .init(minX: -2, minY: -1, maxX: 2, maxY: 1)
    case "independent": attributes = "width=\"40\" height=\"40\" halign=\"right\" valign=\"bottom\""
        expected = .init(minX: -4, minY: 0, maxX: 0, maxY: 4)
    default: attributes = ""; expected = .init(minX: 0, minY: 0, maxX: 12.8, maxY: 6.4)
    }
    let direction = "<direction placement=\"above\"><direction-type><image source=\"hand.png\" type=\"image/png\" \(attributes) default-x=\"0\" default-y=\"50\"/></direction-type><staff>3</staff></direction>"
    let size = caseName == "zero-staff" ? 0 : 40
    let xml = ImageFixture.score([ImageFixture.attributes(staves: 4, staff: 3, size: size)
        + direction + ImageFixture.note(staff: 3)], defaults:
        "<defaults><scaling><millimeters>25.4</millimeters><tenths>72</tenths></scaling></defaults>")
    let snapshot = try await ImageSnapshot(xml: xml, resources: ["hand.png": ImageFixture.png])
    try snapshot.save("size-" + caseName)
    let mark = try #require(snapshot.presentation.notationLayout.marks.first { $0.pointInk?.imageInk != nil })
    let bounds = try #require(mark.pointInk?.bounds)
    #expect(mark.staffNumber == 3 && mark.dimensions.inkScale == Double(size) / 100)
    #expect(abs(bounds.minX - expected.minX) < 0.0001 && abs(bounds.maxX - expected.maxX) < 0.0001)
    #expect(abs(bounds.minY - expected.minY) < 0.0001 && abs(bounds.maxY - expected.maxY) < 0.0001)
    #expect(snapshot.raster.red > 0)
    if size == 0 {
        let absent = try await ImageSnapshot(xml: xml.replacingOccurrences(of: direction, with: ""), resources: [:])
        snapshot.comparePerformance(absent)
        #expect(snapshot.value.notationProjection.staffLayout == absent.value.notationProjection.staffLayout)
        #expect(snapshot.presentation.notationLayout.items.map(\.id) == absent.presentation.notationLayout.items.map(\.id))
        #expect(absent.raster.red == 0 && absent.raster.blue == 0)
        #expect(mark.dimensions.height == 0 && snapshot.prepared.imageFailures.isEmpty)
        try absent.save("size-zero-staff-omitted")
    }
}

@MainActor
@Test(arguments: ["missing", "corrupt", "svg", "postscript", "wrong-type", "zero", "negative", "exponent", "alignment", "mime", "pixel-budget", "unrepresentable"])
private func imagesUnavailableOrUnsupportedDeclarationsRetainReasonAndNoFakeInk(caseName: String) async throws {
    var bytes = ImageFixture.png, mime = "image/png", width = "40", valign = "bottom"
    let expected: GrandStaffImageInk.Failure
    switch caseName {
    case "missing": expected = .unavailable(.notProvided)
    case "pixel-budget": bytes = try ImageFixture.overBudgetPNG(); expected = .exceedsPixelBudget
    case "unrepresentable": width = "100000000000000000000000"; expected = .unrepresentableExtent
    case "corrupt": bytes = Data([137,80,78,71,13,10,26,10,0,0,0,13]); expected = .decodingFailed
    case "svg": bytes = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"128\" height=\"64\"><rect width=\"128\" height=\"64\" fill=\"red\"/></svg>".utf8)
        mime = "image/svg+xml"; expected = .unrecognizedEncoding
    case "postscript": bytes = Data("%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 0 0 128 64\n1 0 0 setrgbcolor 0 0 128 64 rectfill\nshowpage\n".utf8)
        mime = "application/postscript"; expected = .unrecognizedEncoding
    case "wrong-type": mime = "image/jpeg"; expected = .mediaTypeMismatch(declared: mime, actual: "public.png")
    case "zero": width = "0"; expected = .nonPositiveExtent
    case "negative": width = "-40"; expected = .nonPositiveExtent
    case "exponent": width = "4e1"; expected = .unsupportedDeclaration([.width])
    case "alignment": valign = "baseline"; expected = .unsupportedDeclaration([.verticalAlignment])
    default: mime = "\u{00a0}image/png\u{00a0}"; expected = .mediaTypeMismatch(declared: mime, actual: "public.png")
    }
    let xml = ImageFixture.replacingImage("<image source=\"hand.png\" type=\"\(mime)\" width=\"\(width)\" height=\"20\" valign=\"\(valign)\"/>")
    let snapshot = try await ImageSnapshot(xml: xml, resources: caseName == "missing" ? [:] : ["hand.png": bytes])
    let omitted = try await ImageSnapshot(xml: ImageFixture.document(timewise: false, include: false), resources: [:])
    let mark = try #require(imageMarks(snapshot.value.notationProjection).first)
    let value = try neutralImage(mark)
    switch GrandStaffImageInk.resolve(value, metrics: .init()) {
    case let .failure(reason): #expect(reason == expected)
    case .success: Issue.record("Unavailable declaration unexpectedly produced image ink: \(caseName)")
    }
    let declarations = imageMarks(snapshot.value.notationProjection)
    #expect(declarations.count == 2)
    #expect(Set(snapshot.prepared.imageFailures.keys) == Set(declarations.map(\.id)))
    #expect(snapshot.prepared.imageFailures.values.allSatisfy { $0 == expected })
    #expect(snapshot.presentation.notationLayout.marks.allSatisfy { $0.pointInk?.imageInk == nil })
    #expect(snapshot.raster.hash == omitted.raster.hash && snapshot.paper == omitted.paper)
    snapshot.comparePerformance(omitted)
    let invalidXML = caseName == "exponent" || caseName == "alignment"
    try snapshot.save((invalidXML ? "invalid-" : "") + "unrenderable-" + caseName)
}

@MainActor
@Test(arguments: [false, true])
private func imagesRecoverWithinOneDirectionAndPreserveEditorialOrdinals(timewise: Bool) async throws {
    let types = """
    <direction-type><words color="#008000" font-size="32" default-y="120">Image</words></direction-type>
    <direction-type><image source="missing" type="image/png" width="40"/></direction-type>
    <direction-type><image source="corrupt" type="image/png" width="40"/></direction-type>
    <direction-type><image id="valid-image" source="valid" type="image/png" width="40" height="20" default-x="0" default-y="50"/></direction-type>
    """
    let xml = ImageFixture.document(timewise: timewise, include: true)
    let start = xml.range(of: "<direction placement=")!.lowerBound
    let end = xml.range(of: "</direction>", range: start..<xml.endIndex)!.upperBound
    let authored = xml.replacingCharacters(in: start..<end, with:
        "<direction placement=\"above\">\(types)<level reference=\"no\">Image source</level><voice>1</voice><staff>1</staff></direction>")
    let snapshot = try await ImageSnapshot(xml: authored, resources: ["corrupt": Data([0,1,2]), "valid": ImageFixture.png])
    let points = imageMarks(snapshot.value.notationProjection)
    #expect(points.count == 6 && Set(points.map(\.id)).count == 6)
    #expect(points.map { $0.writtenPoint?.sourceElementOrdinal } == [1,2,3,1,2,3])
    #expect(points.allSatisfy { $0.writtenPoint?.editorial?.level?.text == "Image source" })
    #expect(points.allSatisfy { $0.writtenPoint?.style.fontSize == nil && $0.writtenPoint?.style.color == nil })
    let native = snapshot.presentation.notationLayout.marks.compactMap(\.pointInk).compactMap(\.imageInk)
    #expect(native.count == 2 && native.allSatisfy { $0.source.sourceURI == "valid" })
    #expect(snapshot.raster.red > 0)
    let sourceID = try #require(snapshot.source.writtenDirections.first?.sourceID)
    #expect(snapshot.source.writtenDirections.allSatisfy { $0.sourceID == sourceID })
    #expect(snapshot.source.writtenDirections.map(\.sourceElementOrdinal) == [0,1,2,3])
    try snapshot.save(timewise ? "same-direction-timewise" : "same-direction-partwise")
}

@MainActor
@Test(arguments: [false, true])
private func imagesRespectPerElementMusicalOriginsAndActualAdditionalStaves(withOffset: Bool) async throws {
    let staff = withOffset ? 4 : 3
    let lineSpacing = withOffset ? 24.0 : 8.0
    func xml(position: String, offset: Bool) -> String {
        let direction = """
        <direction placement="above"><direction-type><image source="hand.png" type="image/png"
        width="40" height="20" default-y="50" \(position)/></direction-type>
        \(offset ? "<offset sound=\"no\">1</offset>" : "")<voice>\(staff)</voice><staff>\(staff)</staff></direction>
        """
        return ImageFixture.score([ImageFixture.attributes(staves: 4, beats: 3, staff: staff, size: 50)
            + ImageFixture.note(staff: staff) + direction + ImageFixture.note(staff: staff, step: "D")
            + ImageFixture.note(staff: staff, step: "E")], timewise: withOffset)
    }
    let absolute = try await ImageSnapshot(xml: xml(position: "default-x=\"0\"", offset: withOffset),
        resources: ["hand.png": ImageFixture.png], lineSpacing: lineSpacing, colorScheme: .dark)
    let relative = try await ImageSnapshot(xml: xml(position: "relative-x=\"0\"", offset: withOffset),
        resources: ["hand.png": ImageFixture.png], lineSpacing: lineSpacing, colorScheme: .dark)
    let reference = withOffset ? try await ImageSnapshot(xml: xml(position: "relative-x=\"0\"", offset: false),
        resources: ["hand.png": ImageFixture.png], lineSpacing: lineSpacing, colorScheme: .dark) : relative
    let moved = try await ImageSnapshot(xml: xml(position: "default-x=\"20\" relative-x=\"10\" relative-y=\"10\"", offset: withOffset),
        resources: ["hand.png": ImageFixture.png], lineSpacing: lineSpacing, colorScheme: .dark)
    absolute.comparePerformance(relative); absolute.comparePerformance(moved)
    let point = try #require(imageMarks(absolute.value.notationProjection).first)
    let other = try #require(imageMarks(relative.value.notationProjection).first)
    #expect(point.staff == staff && point.voice == staff && point.tick == ScoreTimebase.ticksPerQuarter)
    #expect(other.tick == (withOffset ? 2 : 1) * ScoreTimebase.ticksPerQuarter)
    #expect(point.writtenPoint?.horizontalOrigin == .musicalPosition)
    #expect(point.writtenPoint?.horizontalOriginTick == point.tick)
    #expect(absolute.raster.redBounds == reference.raster.redBounds)
    #expect(absolute.paper == reference.paper)
    let a = try #require(absolute.raster.redBounds), b = try #require(moved.raster.redBounds)
    #expect(abs((b.minX - a.minX) - 3 * absolute.presentation.viewportLayout.globalUnit) < 2)
    #expect(abs(b.width - a.width) < 2 && abs(b.height - a.height) < 2)
    let native = try #require(absolute.presentation.notationLayout.marks.first { $0.pointInk?.imageInk != nil })
    #expect(native.staffNumber == staff && native.pointInk?.bounds.width == 4)
    let suffix = withOffset ? "staff4-offset" : "staff3"
    try absolute.save("origin-" + suffix); try relative.save("relative-" + suffix)
    try reference.save("reference-" + suffix); try moved.save("moved-" + suffix)
}

@MainActor
@Test
private func imagesFollowStaffVisibilityAndRestoreAtTheNextDeclaration() async throws {
    func xml(hidden: Bool) -> String {
        let direction = "<direction placement=\"above\"><direction-type><image source=\"hand.png\" type=\"image/png\" width=\"40\" height=\"20\" default-x=\"0\" default-y=\"50\"/></direction-type><staff>3</staff></direction>"
        let change = hidden ? "<attributes><staff-details number=\"3\" print-object=\"no\"/></attributes>" : ""
        let restore = "<attributes><staff-details number=\"3\" print-object=\"yes\"/></attributes>"
        return ImageFixture.score([ImageFixture.attributes(staves: 4) + direction + ImageFixture.note(staff: 3),
            change + direction + ImageFixture.note(staff: 3),
            restore + direction + ImageFixture.note(staff: 3)], timewise: true)
    }
    let hidden = try await ImageSnapshot(xml: xml(hidden: true), resources: ["hand.png": ImageFixture.png])
    let visible = try await ImageSnapshot(xml: xml(hidden: false), resources: ["hand.png": ImageFixture.png])
    hidden.comparePerformance(visible)
    #expect(imageMarks(hidden.value.notationProjection).count == 3)
    let layout = hidden.presentation.viewportLayout
    #expect(layout.prints(atTick: 0, staffNumber: 3))
    #expect(!layout.prints(atTick: ScoreTimebase.ticksPerQuarter, staffNumber: 3))
    #expect(layout.prints(atTick: 2 * ScoreTimebase.ticksPerQuarter, staffNumber: 3))
    #expect(hidden.raster.red > 0 && hidden.raster.red < visible.raster.red)
    #expect(hidden.paper != visible.paper)
    try hidden.save("staff-visibility-restored"); try visible.save("staff-visibility-all")
}

@MainActor
@Test(arguments: ["parentheses", "bracket"])
private func imagesEditorialEnclosuresReachNativeSurfacesWithoutResizingExplicitExtents(enclosure: String) async throws {
    let timewise = enclosure == "bracket"
    let original = ImageFixture.replacingImage(
        "<image source=\"hand.png\" type=\"image/png\" width=\"40\" height=\"20\" default-y=\"50\"/>", timewise: timewise)
    func withLevel(_ xml: String, size: String) -> String {
        xml.replacingOccurrences(of: "</direction-type><staff>1</staff>",
            with: "</direction-type><level \(enclosure)=\"yes\" size=\"\(size)\">image edition</level><staff>1</staff>")
    }
    let baseline = try await ImageSnapshot(xml: original, resources: ["hand.png": ImageFixture.png])
    try baseline.save("editorial-" + enclosure + "-baseline")
    let baselineInk = try #require(baseline.presentation.notationLayout.marks.compactMap(\.pointInk).first { $0.imageInk != nil })
    #expect(baselineInk.path.isEmpty)
    for size in ["full", "cue"] {
        let snapshot = try await ImageSnapshot(xml: withLevel(original, size: size), resources: ["hand.png": ImageFixture.png])
        try snapshot.save("editorial-" + enclosure + "-" + size)
        snapshot.comparePerformance(baseline)
        #expect(imageMarks(snapshot.value.notationProjection).map(\.id) == imageMarks(baseline.value.notationProjection).map(\.id))
        let ink = try #require(snapshot.presentation.notationLayout.marks.compactMap(\.pointInk).first { $0.imageInk != nil })
        let image = try #require(ink.imageInk)
        let display = try #require(ink.source.editorial?.display)
        #expect(enclosure == "parentheses" ? display.parenthesized == true : display.bracketed == true)
        #expect(ink.source.editorial?.level?.text == "image edition")
        #expect(image.bounds == baselineInk.imageInk?.bounds)
        #expect(image.bounds.width == 4 && image.bounds.height == 2)
        #expect(!ink.path.isEmpty)
        #expect(ink.bounds.minX < image.bounds.minX && ink.bounds.maxX > image.bounds.maxX)
        #expect(snapshot.raster.hash != baseline.raster.hash && snapshot.paper != baseline.paper)
        #expect(snapshot.raster.red > 0 && snapshot.prepared.imageFailures.isEmpty)
    }
    if enclosure == "parentheses" {
        let intrinsic = original.replacingOccurrences(of: " width=\"40\" height=\"20\"", with: "")
        let full = try await ImageSnapshot(xml: withLevel(intrinsic, size: "full"), resources: ["hand.png": ImageFixture.png])
        let cue = try await ImageSnapshot(xml: withLevel(intrinsic, size: "cue"), resources: ["hand.png": ImageFixture.png])
        try full.save("editorial-intrinsic-full")
        try cue.save("editorial-intrinsic-cue")
        cue.comparePerformance(full)
        let fullImage = try #require(full.presentation.notationLayout.marks.compactMap(\.pointInk?.imageInk).first)
        let cueImage = try #require(cue.presentation.notationLayout.marks.compactMap(\.pointInk?.imageInk).first)
        #expect(cueImage.bounds.width > 0 && cueImage.bounds.width < fullImage.bounds.width)
        #expect(cueImage.bounds.height > 0 && cueImage.bounds.height < fullImage.bounds.height)
        #expect(abs(cueImage.bounds.width / cueImage.bounds.height - fullImage.bounds.width / fullImage.bounds.height) < 0.0001)
        #expect(cueImage.bitmap.width == fullImage.bitmap.width && cueImage.bitmap.height == fullImage.bitmap.height)
        #expect(cue.raster.hash != full.raster.hash && cue.paper != full.paper)
    }
}
