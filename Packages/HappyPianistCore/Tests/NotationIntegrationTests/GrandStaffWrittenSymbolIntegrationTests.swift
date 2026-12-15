import CoreGraphics
import CryptoKit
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

private struct WrittenSymbolEntry {
    let name: String
    let element: String
    var noteAttached = false
    var noteContainer = "technical"
}

private enum WrittenSymbolProduct {
    static let entries: [WrittenSymbolEntry] = [
        .init(name: "eyeglasses", element: "<eyeglasses color=\"#FF0000\"/>"),
        .init(name: "hauptstimme", element: "<principal-voice type=\"start\" symbol=\"Hauptstimme\" color=\"#FF0000\">analysis is not printed</principal-voice>"),
        .init(name: "nebenstimme", element: "<principal-voice type=\"start\" symbol=\"Nebenstimme\" color=\"#FF0000\"/>"),
        .init(name: "voice-start", element: "<principal-voice type=\"start\" symbol=\"plain\" color=\"#FF0000\"/>"),
        .init(name: "voice-stop", element: "<principal-voice type=\"stop\" symbol=\"plain\" color=\"#FF0000\"/>"),
        .init(name: "staff-down", element: "<staff-divide type=\"down\" color=\"#FF0000\"/>"),
        .init(name: "staff-up", element: "<staff-divide type=\"up\" color=\"#FF0000\"/>"),
        .init(name: "staff-up-down", element: "<staff-divide type=\"up-down\" color=\"#FF0000\"/>"),
        .init(name: "harmonic-natural", element: "<harmonic placement=\"above\" color=\"#FF0000\"><natural/><sounding-pitch/></harmonic>", noteAttached: true),
        .init(name: "harmonic-artificial", element: "<harmonic placement=\"below\" color=\"#FF0000\"><artificial/><touching-pitch/></harmonic>", noteAttached: true),
        .init(name: "canonical-accent", element: "<symbol color=\"#FF0000\">articAccentAbove</symbol>"),
        .init(name: "canonical-optional", element: "<symbol color=\"#FF0000\">4stringTabClefSerif</symbol>"),
        .init(name: "canonical-caesura", element: "<symbol color=\"#FF0000\">caesuraSingleStroke</symbol>"),
        .init(name: "circular-clockwise", element: "<arrow placement=\"above\" color=\"#FF0000\"><circular-arrow>clockwise</circular-arrow></arrow>", noteAttached: true),
        .init(name: "circular-anticlockwise", element: "<arrow placement=\"above\" color=\"#FF0000\"><circular-arrow>anticlockwise</circular-arrow></arrow>", noteAttached: true)
    ]

    static func xml(_ entry: WrittenSymbolEntry?, timewise: Bool = false, hidden: Bool = false,
                    repeated: Bool = false, staffSize: Int = 100) -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let noteContent = entry.map { $0.noteContainer.isEmpty ? $0.element : "<\($0.noteContainer)>\($0.element)</\($0.noteContainer)>" } ?? ""
        let notation = entry?.noteAttached == true
            ? "<notations\(hidden ? " print-object=\"no\"" : "")>\(noteContent)</notations>" : ""
        let directionElement = hidden ? entry?.element.replacingOccurrences(of: "#FF0000", with: "#00FF0000") : entry?.element
        let direction = entry != nil && !entry!.noteAttached
            ? "<direction placement=\"above\"><direction-type>\(directionElement!)</direction-type><staff>1</staff></direction>" : ""
        let body = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
        <staff-details number="1"><staff-size>\(staffSize)</staff-size></staff-details></attributes>
        \(repeated ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
        <direction><direction-type><words>Allegro</words></direction-type><sound tempo="80" dynamics="72"/></direction>
        \(direction)<note color="#0000FF"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration>
        <voice>1</voice><type>quarter</type><staff>1</staff>\(notation)</note>
        <backup><duration>1</duration></backup>
        <note color="#0000FF"><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
        \(repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
        """
        let part = timewise ? "<measure number=\"1\"><part id=\"P1\">\(body)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(body)</measure></part>"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(part)</\(root)>"
    }

    static func directory() throws -> URL? {
        guard let path = ProcessInfo.processInfo.environment["HAPPYPIANIST_SYMBOL_EVIDENCE"] else { return nil }
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private enum WrittenSymbolScopeOriginals {
    // Exact bytes of the five accepted scope-audit Red inputs.
    static let values: [String: (xml: String, sha256: String)] = [
        "eyeglasses": (##"<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><direction><direction-type><eyeglasses color="#FF0000"/></direction-type><staff>1</staff></direction><note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff></note></measure></part></score-partwise>"##, "3f4d4f481bf03e72285b70af6d986346c5ac370e640cfa3c9f2ee59d3f615f84"),
        "harmonic": (##"<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff><notations><technical><harmonic color="#FF0000"><natural/></harmonic></technical></notations></note></measure></part></score-partwise>"##, "0a11076657dc62c691a7f9f8e9290b452e679ead6c21fefb18cdc62f3d1e2552"),
        "arrow": (##"<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff><notations><technical><arrow color="#FF0000"><arrow-direction>up</arrow-direction><arrow-style>filled</arrow-style></arrow></technical></notations></note></measure></part></score-partwise>"##, "12043a88acfa3fd3668db7aaa9faeb0deb432e6c6cae121bf41fdac74ccef57e"),
        "other-technical": (##"<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff><notations><technical><other-technical smufl="keyboardPedalPed" color="#FF0000"/></technical></notations></note></measure></part></score-partwise>"##, "ebf94723cd77f85c70f36570a454f1aced3b5b6d558b5a27b68bb9f5c5286399"),
        "other-direction": (##"<score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><direction><direction-type><other-direction smufl="keyboardPedalPed" color="#FF0000"/></direction-type><staff>1</staff></direction><note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff></note></measure></part></score-partwise>"##, "dc1221c18b4688ea9e1443b5626b664219cd04643cfa249b2b57bc0f7bb34cdb"),
    ]
}

@MainActor
private struct WrittenSymbolSnapshot {
    let source: MusicXMLScore
    let value: PreparedScorePerformance
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paperRed: Int
    let paperBlue: Int
    let paperHash: String

    init(_ xml: String, name: String, notationScale: Double = 1) async throws {
        let data = Data(xml.utf8)
        source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "FF112233-4455-6677-8899-AABBCCDDEE00")!,
            parsedScore: source, options: .referencePlayback)
        let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        value = try facts.project(performancePlan: facts.performancePlan)
        #expect(value.scoreContext.sourceScore.source?.originalData == data)
        #expect(value.scoreContext.preparedScore.source?.originalData == data)
        let timeline = try #require(value.attributeTimeline)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: value.notationProjection, measureSpans: value.measureSpans))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 800), lineSpacing: 16 * notationScale, prepared: prepared,
            overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0),
            focusedHand: nil, scrollTick: 0)
        let directory = try WrittenSymbolProduct.directory()
        raster = try notationRasterInk(presentation, exportURL: directory?.appendingPathComponent(name + "-scroll.png"))
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: value.writtenNotationProjection, measureSpans: value.writtenMeasureSpans,
            attributeTimeline: timeline, title: "Written symbols", composer: "",
            size: .init(width: 1200, height: 1400), maximumPages: 1)
        let paper = try #require(pages.first)
        let pixelData = try Self.rgba(paper)
        paperRed = stride(from: 0, to: pixelData.count, by: 4).filter {
            Int(pixelData[$0]) > Int(pixelData[$0 + 1]) + 20 && Int(pixelData[$0]) > Int(pixelData[$0 + 2]) + 20
        }.count
        paperBlue = stride(from: 0, to: pixelData.count, by: 4).filter {
            Int(pixelData[$0 + 2]) > Int(pixelData[$0]) + 20 && Int(pixelData[$0 + 2]) > Int(pixelData[$0 + 1]) + 20
        }.count
        paperHash = SHA256.hash(data: pixelData).map { String(format: "%02x", $0) }.joined()
        if let directory {
            try data.write(to: directory.appendingPathComponent(name + ".musicxml"))
            let destination = try #require(CGImageDestinationCreateWithURL(
                directory.appendingPathComponent(name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, paper, nil)
            #expect(CGImageDestinationFinalize(destination))
            let record: [String: Any] = [
                "scrollRawSHA256": raster.hash, "paperRawSHA256": paperHash,
                "scrollRedPixels": raster.red, "paperRedPixels": paperRed, "paperBluePixels": paperBlue,
                "notes": value.performancePlan.noteEvents.count, "tempo": value.performancePlan.tempoEvents.count,
                "controllers": value.performancePlan.controllerEvents.count,
                "pointOwners": value.notationProjection.marks.compactMap { $0.writtenPoint }.map { String(describing: $0.owner) }
            ]
            try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
                .write(to: directory.appendingPathComponent(name + ".json"))
        }
    }

    func compareSound(_ other: Self) {
        #expect(value.performancePlan.noteEvents == other.value.performancePlan.noteEvents)
        #expect(value.performancePlan.tempoEvents == other.value.performancePlan.tempoEvents)
        #expect(value.performancePlan.controllerEvents == other.value.performancePlan.controllerEvents)
        #expect(value.scoreContext.handAssignments == other.value.scoreContext.handAssignments)
        #expect(source.notes.map(\.sourceID) == other.source.notes.map(\.sourceID))
        #expect(source.tempoEvents == other.source.tempoEvents && source.dynamicEvents == other.source.dynamicEvents)
    }

    private static func rgba(_ image: CGImage) throws -> Data {
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let bitmap = try #require(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: try #require(bitmap.data), count: image.width * image.height * 4)
    }
}

@MainActor @Test(arguments: [false, true])
private func writtenSymbolsReachBothNativeSurfacesWithoutChangingSound(timewise: Bool) async throws {
    let baseline = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(nil, timewise: timewise), name: "baseline-\(timewise)")
    #expect(baseline.raster.red == 0 && baseline.paperRed == 0)
    for entry in WrittenSymbolProduct.entries {
        let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry, timewise: timewise), name: entry.name + "-\(timewise)")
        result.compareSound(baseline)
        #expect(result.raster.red > 0 && result.paperRed > 0)
        #expect(result.raster.hash != baseline.raster.hash && result.paperHash != baseline.paperHash)
        let mark = try #require(result.value.notationProjection.marks.first { $0.writtenPoint?.style.color == 0xFFFF0000 })
        let point = try #require(mark.writtenPoint)
        #expect(point.runs.count == 1)
        if entry.noteAttached {
            guard case .note = point.owner else { Issue.record("A technical mark must keep its note owner"); continue }
            #expect(point.horizontalOrigin == .musicalPosition && mark.attachedNoteID != nil)
        } else if entry.name.hasPrefix("canonical-") {
            #expect(point.horizontalOrigin == .musicalPosition)
        } else {
            #expect(point.horizontalOrigin == .measureBoundary)
        }
    }
}

@MainActor @Test(arguments: [0, 1, 2, 3], [false, true])
private func canonicalOtherElementsReachBothNativeSurfaces(index: Int, timewise: Bool) async throws {
    let entries: [WrittenSymbolEntry] = [
        .init(name: "other-direction", element: "<other-direction smufl=\"keyboardPedalPed\" color=\"#FF0000\"/>"),
        .init(name: "other-technical", element: "<other-technical smufl=\"guitarStrumUp\" color=\"#FF0000\"/>", noteAttached: true),
        .init(name: "other-notation", element: "<other-notation type=\"single\" smufl=\"miscEyeglasses\" color=\"#FF0000\"/>",
              noteAttached: true, noteContainer: ""),
        .init(name: "other-articulation", element: "<other-articulation smufl=\"articAccentAbove\" color=\"#FF0000\"/>",
              noteAttached: true, noteContainer: "articulations")
    ]
    let entry = entries[index]
    let baseline = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(nil, timewise: timewise),
                                                   name: "canonical-other-baseline-\(index)-\(timewise)")
    let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry, timewise: timewise),
                                                 name: "canonical-\(entry.name)-\(timewise)")
    result.compareSound(baseline)
    #expect(result.raster.red > 0 && result.paperRed > 0)
    #expect(result.raster.hash != baseline.raster.hash && result.paperHash != baseline.paperHash)
    let point = try #require(result.value.notationProjection.marks.compactMap(\.writtenPoint).first {
        $0.style.color == 0xFFFF0000
    })
    #expect(point.horizontalOrigin == (entry.noteAttached ? .musicalPosition : .measureBoundary))
}

@MainActor @Test
private func canonicalOtherArticulationDoesNotReportRenderedInkAsOmitted() async throws {
    let entry = WrittenSymbolEntry(name: "other-articulation-diagnostic",
        element: "<other-articulation smufl=\"articAccentAbove\" color=\"#FF0000\"/>",
        noteAttached: true, noteContainer: "articulations")
    let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry), name: entry.name)
    #expect(result.raster.red > 0 && result.paperRed > 0)
    #expect(!result.value.notationProjection.fallbacks.contains { $0.reason == .unsupportedArticulation })
}

@MainActor @Test
private func canonicalOtherUnknownNamesAndExplicitVisibilityKeepSourceWithoutInk() async throws {
    let baseline = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(nil), name: "canonical-unknown-baseline")
    let contexts = [("other-direction", ""), ("other-technical", "technical"),
                    ("other-notation", ""), ("other-articulation", "articulations")]
    for (element, container) in contexts {
        let role = element == "other-notation" ? " type=\"single\"" : ""
        let entry = WrittenSymbolEntry(name: "unknown-" + element,
            element: "<\(element)\(role) smufl=\"VendorUnsupported\" color=\"#FF0000\">  source text  </\(element)>",
            noteAttached: element != "other-direction", noteContainer: container)
        let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry), name: entry.name)
        result.compareSound(baseline)
        #expect(result.raster.red == 0 && result.paperRed == 0)
        #expect(result.raster.hash == baseline.raster.hash && result.paperHash == baseline.paperHash)
        let point = try #require(result.value.notationProjection.marks.compactMap(\.writtenPoint).first {
            $0.runs == [.symbol("VendorUnsupported")]
        })
        #expect(point.style.color == 0xFFFF0000)
    }
    for element in ["other-direction", "other-notation"] {
        let role = element == "other-notation" ? " type=\"single\"" : ""
        let entry = WrittenSymbolEntry(name: "hidden-" + element,
            element: "<\(element)\(role) smufl=\"keyboardPedalPed\" print-object=\"no\" color=\"#FF0000\"/>",
            noteAttached: element == "other-notation", noteContainer: "")
        let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry), name: entry.name)
        result.compareSound(baseline)
        #expect(result.raster.hash == baseline.raster.hash && result.paperHash == baseline.paperHash)
        #expect(result.value.notationProjection.marks.compactMap(\.writtenPoint).allSatisfy { $0.style.color != 0xFFFF0000 })
    }
}

@MainActor @Test(arguments: ["eyeglasses", "harmonic", "arrow", "other-technical", "other-direction"])
private func writtenSymbolScopeAuditOriginalsReachTheProduct(name: String) async throws {
    let original = try #require(WrittenSymbolScopeOriginals.values[name])
    let digest = SHA256.hash(data: Data(original.xml.utf8)).map { String(format: "%02x", $0) }.joined()
    #expect(digest == original.sha256)
    let result = try await WrittenSymbolSnapshot(original.xml, name: "scope-original-" + name)
    let pattern = "<" + name + "\\b[^>]*(?:/>|>.*?</" + name + ">)"
    let baselineXML = original.xml
        .replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        .replacingOccurrences(
            of: "<direction><direction-type></direction-type><staff>1</staff></direction>", with: "")
    #expect(baselineXML != original.xml)
    let baseline = try await WrittenSymbolSnapshot(baselineXML, name: "scope-original-baseline-" + name)
    result.compareSound(baseline)
    #expect(result.raster.red > 0 && result.paperRed > 0)
    #expect(!result.value.notationProjection.fallbacks.contains { $0.sourceKindToken == name })
}

@MainActor @Test(arguments: ["up", "down", "northwest", "northeast", "southwest", "southeast"], [false, true])
private func technicalArrowVerticalDiagonalAndHeadsReachBothNativeSurfaces(direction: String, headOnly: Bool) async throws {
    let original = try #require(WrittenSymbolScopeOriginals.values["arrow"])
    let xml = original.xml.replacingOccurrences(of: "<arrow-direction>up</arrow-direction>",
        with: "<arrow-direction>\(direction)</arrow-direction>")
        .replacingOccurrences(of: "</arrow>", with: headOnly ? "<arrowhead/></arrow>" : "</arrow>")
    let result = try await WrittenSymbolSnapshot(xml, name: "scope-arrow-\(direction)-\(headOnly)")
    #expect(result.raster.red > 0 && result.paperRed > 0)
    let point = try #require(result.value.notationProjection.marks.compactMap(\.writtenPoint).first {
        $0.style.color == 0xFFFF0000
    })
    guard case let .technicalArrow(arrow)? = point.runs.first,
          case let .linear(declaredDirection, style, declaredHead) = arrow.shape else {
        Issue.record("The actual native ink must retain its declared arrow direction"); return
    }
    let expected: [String: ScoreTechnicalArrow.Direction] = [
        "up": .up, "down": .down, "northwest": .northwest, "northeast": .northeast,
        "southwest": .southwest, "southeast": .southeast
    ]
    #expect(declaredDirection == expected[direction] && style == .filled && declaredHead == headOnly)
}

@MainActor @Test
private func writtenSymbolsShareTheParserAndRendererWithHarmonyAndNoteDynamics() async throws {
    let original = try #require(WrittenSymbolScopeOriginals.values["arrow"])
    let xml = original.xml.replacingOccurrences(of: "<note>",
        with: "<harmony color=\"#0000FF\"><root><root-step>C</root-step></root><kind>major</kind></harmony><note>")
        .replacingOccurrences(of: "<notations><technical>",
        with: "<notations><dynamics color=\"#00AA00\"><mf/></dynamics><technical>")
    let result = try await WrittenSymbolSnapshot(xml, name: "joint-harmony-arrow-dynamics")
    let baselineXML = original.xml.replacingOccurrences(
        of: "<arrow\\b[^>]*>.*?</arrow>", with: "", options: .regularExpression)
    let baseline = try await WrittenSymbolSnapshot(baselineXML, name: "joint-harmony-arrow-dynamics-baseline")
    result.compareSound(baseline)
    let runs = result.value.notationProjection.marks.compactMap(\.writtenPoint).flatMap(\.runs)
    #expect(runs.contains { if case .harmony = $0 { true } else { false } })
    #expect(runs.contains { if case .technicalArrow = $0 { true } else { false } })
    #expect(runs.contains(.dynamic("mf")))
    #expect(result.raster.red > 0 && result.paperRed > 0)
    #expect(result.raster.blue > 0 && result.paperBlue > 0)
}

@MainActor @Test
private func technicalArrowStylesReachTheProductRenderer() async throws {
    let baseline = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(nil), name: "arrow-baseline")
    var hashes: Set<String> = []
    for style in ["single", "double", "filled", "hollow", "paired", "combined"] {
        for headOnly in [false, true] {
            let content = "<arrow-direction>left right</arrow-direction><arrow-style>\(style)</arrow-style>" + (headOnly ? "<arrowhead/>" : "")
            let entry = WrittenSymbolEntry(name: "arrow-\(style)-\(headOnly)",
                element: "<arrow color=\"#FF0000\" placement=\"above\">\(content)</arrow>", noteAttached: true)
            let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry), name: entry.name)
            result.compareSound(baseline)
            #expect(result.raster.red > 0 && result.paperRed > 0)
            hashes.insert(result.raster.hash)
        }
    }
    #expect(hashes.count >= 10)
}

@MainActor @Test
private func writtenSymbolsRespectVisibilityAnalysisAndUnknownNames() async throws {
    let baseline = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(nil), name: "omission-baseline")
    let none = WrittenSymbolEntry(name: "principal-none",
        element: "<principal-voice type=\"start\" symbol=\"none\" color=\"#FF0000\">Never print this analysis</principal-voice>")
    let invalid = WrittenSymbolEntry(name: "unknown-canonical", element: "<symbol color=\"#FF0000\">articulationAccentAbove</symbol>")
    for (entry, hidden) in [(none, false), (invalid, false),
                            (WrittenSymbolProduct.entries[0], true), (WrittenSymbolProduct.entries[8], true)] {
        let result = try await WrittenSymbolSnapshot(WrittenSymbolProduct.xml(entry, hidden: hidden), name: "omitted-" + entry.name)
        result.compareSound(baseline)
        #expect(result.raster.red == 0 && result.paperRed == 0)
        if !hidden || entry.noteAttached {
            #expect(result.raster.hash == baseline.raster.hash && result.paperHash == baseline.paperHash)
        }
    }
}

@MainActor @Test(arguments: [0.5, 1.0, 1.5])
private func writtenSymbolsKeepTypedFactsAcrossRepeatsAndIndependentScales(scale: Double) async throws {
    let entry = WrittenSymbolEntry(name: "styled-harmonic",
        element: "<harmonic placement=\"above\" font-size=\"18\" color=\"#FF0000\" default-x=\"7\" default-y=\"25\" relative-x=\"-2\" relative-y=\"3\"><artificial/><touching-pitch/></harmonic>",
        noteAttached: true)
    let result = try await WrittenSymbolSnapshot(
        WrittenSymbolProduct.xml(entry, timewise: true, repeated: true, staffSize: 75),
        name: "scaled-repeat-\(Int(scale * 100))", notationScale: scale)
    let baseline = try await WrittenSymbolSnapshot(
        WrittenSymbolProduct.xml(nil, timewise: true, repeated: true, staffSize: 75),
        name: "scaled-baseline-\(Int(scale * 100))", notationScale: scale)
    result.compareSound(baseline)
    #expect(result.raster.red > 0 && result.paperRed > 0)
    let points = result.value.notationProjection.marks.compactMap(\.writtenPoint).filter { $0.style.color == 0xFFFF0000 }
    #expect(points.count == 2 && points[0].owner != points[1].owner)
    #expect(points.allSatisfy { $0.runs == [.harmonic(.init(kind: .artificial, pitch: .touching))] })
    #expect(points.allSatisfy { $0.style.position == .init(defaultX: 7, defaultY: 25, relativeX: -2, relativeY: 3) })
    #expect(points.allSatisfy { $0.sourceElementOrdinal == 0 && $0.horizontalOrigin == .musicalPosition })
}
