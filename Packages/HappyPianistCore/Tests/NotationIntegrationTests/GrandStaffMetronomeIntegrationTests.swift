import Foundation
import CryptoKit
import ImageIO
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

private enum MetronomeFixture {
    static let tiedRate = "<beat-unit>eighth</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit><beat-unit-dot/></beat-unit-tied><per-minute font-family=\"Menlo\" font-size=\"18\">ca. 80–84</per-minute>"
    static let swing = "<metronome-note><metronome-type>eighth</metronome-type><metronome-beam>begin</metronome-beam></metronome-note><metronome-note><metronome-type>eighth</metronome-type><metronome-beam>end</metronome-beam></metronome-note><metronome-relation>equals</metronome-relation><metronome-note><metronome-type>quarter</metronome-type><metronome-tuplet type=\"start\" bracket=\"yes\" show-number=\"actual\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>eighth</normal-type></metronome-tuplet></metronome-note><metronome-note><metronome-type>eighth</metronome-type><metronome-tuplet type=\"stop\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>eighth</normal-type></metronome-tuplet></metronome-note>"
    static let arrows = "<metronome-arrows/><metronome-note><metronome-type>eighth</metronome-type><metronome-tied type=\"start\"/></metronome-note><metronome-note><metronome-type>eighth</metronome-type><metronome-dot/><metronome-tied type=\"stop\"/></metronome-note><metronome-relation/><metronome-note><metronome-type>quarter</metronome-type></metronome-note>"
    static func xml(_ content: String, timewise: Bool, hidden: Bool = false) -> String {
        let direction = "<direction placement=\"above\"><direction-type><metronome color=\"#FF0000\"\(hidden ? " print-object=\"no\"" : "")>\(content)</metronome></direction-type><staff>1</staff></direction>"
        let body = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>\(direction)<note><pitch><step>C</step><octave>5</octave></pitch><duration>16</duration><voice>1</voice><type>whole</type><staff>1</staff></note><barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let measures = timewise ? "<measure number=\"1\"><part id=\"P1\">\(body)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(body)</measure></part>"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(measures)</\(root)>"
    }
}

@MainActor
private struct MetronomeSnapshot {
    let score: MusicXMLScore
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paper: CGImage
    let scroll: CGImage
    let xml: String
    let scale: CGFloat
    var marks: [GrandStaffNotationMark] { presentation.notationLayout.marks.filter { $0.kind == .tempo } }

    init(_ xml: String, scale: CGFloat = 1) async throws {
        self.xml = xml; self.scale = scale
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "D3188E76-B831-4C53-B2AA-D6F7C9E2AC29")!,
            parsedScore: score, options: .referencePlayback)
        let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        let product = try facts.project(performancePlan: facts.performancePlan)
        plan = product.performancePlan
        projection = product.notationProjection
        let timeline = try #require(product.attributeTimeline)
        let measures = product.measureSpans
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: measures))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: .init(width: 1200, height: 600),
            lineSpacing: 16, prepared: prepared, overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0),
            focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation)
        let layout = presentation.viewportLayout
        let drawing = presentation
        let content = Canvas { context, _ in
            GrandStaffNotationRenderer().draw(presentation: drawing, in: context, displayScale: scale)
        }.frame(width: layout.size.width, height: ceil(layout.requiredHeight))
            .background(Color.white).foregroundStyle(Color.black)
            .environment(\.colorScheme, .light).environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: layout.size.width, height: ceil(layout.requiredHeight))
        var captured: CGImage?
        // Use the existing native probes' explicit SDR format. cgImage's
        // platform-selected backing surface can round identical ink differently.
        renderer.render(rasterizationScale: scale) { renderedSize, render in
            let width = Int(ceil(renderedSize.width * scale)), height = Int(ceil(renderedSize.height * scale))
            let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bitmapInfo) else { return }
            bitmap.scaleBy(x: scale, y: scale)
            bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
            bitmap.fill(CGRect(origin: .zero, size: .init(width: CGFloat(width) / scale, height: CGFloat(height) / scale)))
            render(bitmap)
            captured = bitmap.makeImage()
        }
        scroll = try #require(captured)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: product.writtenNotationProjection,
            measureSpans: product.writtenMeasureSpans, attributeTimeline: timeline, title: "Metric relationships", composer: "",
            size: .init(width: 1200, height: 1400), maximumPages: 1)
        paper = try #require(pages.first)
    }

    func save(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_METRONOME_EVIDENCE"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (suffix, image) in [("paper", paper), ("scroll", scroll)] {
            let destination = try #require(CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + "-" + suffix + ".png") as CFURL,
                "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
        try Data(xml.utf8).write(to: folder.appendingPathComponent(name + ".musicxml"))
        let ink = try MetronomePixels(scroll)
        let paperInk = try MetronomePixels(paper)
        let record: [String: Any] = ["scale": Double(scale), "marks": marks.count, "notes": plan.noteEvents.count,
            "tempo": plan.tempoEvents.count, "controllers": plan.controllerEvents.count,
            "scroll": ink.record, "paper": paperInk.record]
        try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
            .write(to: folder.appendingPathComponent(name + ".json"))
    }
}

@MainActor @Test(arguments: [false, true])
private func complexMetronomesReachNativeScrollAndPaperWithoutSound(timewise: Bool) async throws {
    for (name, content) in [("tied-rate", MetronomeFixture.tiedRate), ("swing", MetronomeFixture.swing), ("arrows-tie", MetronomeFixture.arrows)] {
        let visible = try await MetronomeSnapshot(MetronomeFixture.xml(content, timewise: timewise))
        let hidden = try await MetronomeSnapshot(MetronomeFixture.xml(content, timewise: timewise, hidden: true))
        #expect(visible.score.writtenDirections.count == 1)
        #expect(visible.marks.count == 2 && Set(visible.marks.map(\.id)).count == 2, "\(name)")
        #expect(visible.raster.red > 0 && hidden.raster.red == 0, "\(name)")
        #expect(visible.raster.hash != hidden.raster.hash, "\(name)")
        #expect((visible.paper.dataProvider?.data as Data?) != (hidden.paper.dataProvider?.data as Data?), "\(name)")
        #expect(visible.plan.noteEvents == hidden.plan.noteEvents)
        #expect(visible.plan.tempoEvents == hidden.plan.tempoEvents)
        #expect(visible.plan.controllerEvents == hidden.plan.controllerEvents)
        try visible.save(name + (timewise ? "-timewise" : "-partwise"))
    }
}


private func metronomeNoteXML(_ type: String, _ tail: String = "") -> String {
    "<metronome-note><metronome-type>\(type)</metronome-type>\(tail)</metronome-note>"
}
private func metronomeBeamXML(_ level: Int, _ role: String) -> String {
    "<metronome-beam number=\"\(level)\">\(role)</metronome-beam>"
}
private func metronomeVariantXML(_ content: String, attributes: String = "", staff: Int = 1,
                                  notation: Int? = nil, editorial: Bool = false, omitted: Bool = false) -> String {
    var xml = MetronomeFixture.xml(content, timewise: staff == 2)
        .replacingOccurrences(of: "<barline location=\"left\"><repeat direction=\"forward\"/></barline>", with: "")
        .replacingOccurrences(of: "<barline location=\"right\"><repeat direction=\"backward\"/></barline>", with: "")
        .replacingOccurrences(of: "<metronome color=\"#FF0000\">", with: "<metronome color=\"#FF0000\" \(attributes)>")
        .replacingOccurrences(of: "<staff>1</staff></direction>", with: "<staff>\(staff)</staff></direction>")
        .replacingOccurrences(of: "<staff>1</staff></note>", with: "<staff>\(staff)</staff></note>")
        .replacingOccurrences(of: "<note><pitch>", with: "<note color=\"#0000FF\"><pitch>")
    if staff == 2 { xml = xml.replacingOccurrences(of: "<octave>5</octave>", with: "<octave>3</octave>") }
    if let notation {
        xml = xml.replacingOccurrences(of: "</attributes>", with:
            "<staff-details number=\"\(staff)\"><staff-size scaling=\"\(notation)\">75</staff-size></staff-details></attributes>")
    }
    if editorial {
        xml = xml.replacingOccurrences(of: "</direction-type><staff>", with:
            "</direction-type><level parentheses=\"yes\" bracket=\"yes\">Edition</level><staff>")
    }
    if omitted, let start = xml.range(of: "<direction "), let end = xml.range(of: "</direction>") {
        xml.removeSubrange(start.lowerBound..<end.upperBound)
    }
    return xml
}

@MainActor @Test
private func metronomeNativePixelsResolveEveryTypeAndEightBeamLevels() async throws {
    var hashes = Set<String>()
    for (index, type) in ScoreNoteType.allCases.enumerated() {
        let dots = String(repeating: "<metronome-dot/>", count: index % 3)
        let value = try await MetronomeSnapshot(metronomeVariantXML(metronomeNoteXML(type.rawValue, dots)))
        let ink = try MetronomePixels(value.paper)
        #expect(ink.red > 0 && value.marks.count == 1)
        hashes.insert(ink.hash)
        try value.save("type-" + type.rawValue)
    }
    #expect(hashes.count == ScoreNoteType.allCases.count)
    let deep = metronomeNoteXML("1024th", (1...8).map { metronomeBeamXML($0, "begin") }.joined()) +
        metronomeNoteXML("1024th", (1...8).map { metronomeBeamXML($0, "continue") }.joined()) +
        metronomeNoteXML("1024th", (1...8).map { metronomeBeamXML($0, "end") }.joined())
    let value = try await MetronomeSnapshot(metronomeVariantXML(deep), scale: 2)
    let pixels = try MetronomePixels(value.paper)
    #expect(pixels.horizontalBands(minimumFraction: 0.6) == 8)
    #expect(try MetronomePixels(value.scroll).horizontalBands(minimumFraction: 0.6) == 8)
    try value.save("eight-beams")
    let hooks = metronomeNoteXML("16th", metronomeBeamXML(1, "begin") + metronomeBeamXML(2, "forward hook")) +
        metronomeNoteXML("eighth", metronomeBeamXML(1, "continue")) +
        metronomeNoteXML("16th", metronomeBeamXML(1, "end") + metronomeBeamXML(2, "backward hook"))
    let hooked = try await MetronomeSnapshot(metronomeVariantXML(hooks), scale: 2)
    #expect(try MetronomePixels(hooked.paper).horizontalBands(minimumFraction: 0.6) == 1)
    try hooked.save("hooks")
}

@MainActor @Test
private func metronomeNativeControlsSeparateTiesTupletsArrowsAndTypography() async throws {
    let tied = metronomeNoteXML("eighth", "<metronome-tied type=\"start\"/>") +
        metronomeNoteXML("eighth", "<metronome-tied type=\"stop\"/>")
    let plain = metronomeNoteXML("eighth") + metronomeNoteXML("eighth")
    let a = try await MetronomeSnapshot(metronomeVariantXML(tied))
    let b = try await MetronomeSnapshot(metronomeVariantXML(plain))
    let tieInk = try MetronomePixels(a.paper), plainInk = try MetronomePixels(b.paper)
    #expect(try #require(tieInk.bounds).height > #require(plainInk.bounds).height)
    #expect(tieInk.hash != plainInk.hash)
    try a.save("tie-control-present"); try b.save("tie-control-absent")
    let variants: [(String, String, String, Bool)] = [
        ("swing-bracket", MetronomeFixture.swing, "", false),
        ("swing-no-bracket", MetronomeFixture.swing.replacingOccurrences(of: "bracket=\"yes\"", with: "bracket=\"no\""), "", false),
        ("swing-both-numbers", MetronomeFixture.swing.replacingOccurrences(of: "show-number=\"actual\"", with: "show-number=\"both\""), "", false),
        ("swing-no-number", MetronomeFixture.swing.replacingOccurrences(of: "show-number=\"actual\"", with: "show-number=\"none\""), "", false),
        ("arrows", MetronomeFixture.arrows, "", false),
        ("no-arrows", MetronomeFixture.arrows.replacingOccurrences(of: "<metronome-arrows/>", with: ""), "", false),
        ("parentheses", MetronomeFixture.arrows, "parentheses=\"yes\"", false),
        ("editorial", MetronomeFixture.arrows, "", true),
        ("rate-menlo", MetronomeFixture.tiedRate, "", false),
        ("rate-times", MetronomeFixture.tiedRate.replacingOccurrences(of: "Menlo", with: "Times New Roman"), "", false),
        ("rate-small", MetronomeFixture.tiedRate.replacingOccurrences(of: "font-size=\"18\"", with: "font-size=\"9\""), "", false),
    ]
    var images = Set<String>()
    for (name, content, attributes, editorial) in variants {
        let image = try await MetronomeSnapshot(metronomeVariantXML(content, attributes: attributes, editorial: editorial))
        #expect(try MetronomePixels(image.scroll).red > 0)
        images.insert(try MetronomePixels(image.paper).hash)
        try image.save(name)
    }
    #expect(images.count == variants.count)
    let omitted = try await MetronomeSnapshot(metronomeVariantXML(tied, omitted: true))
    #expect(try MetronomePixels(omitted.scroll).red == 0)
    #expect(a.plan.noteEvents == omitted.plan.noteEvents && a.plan.tempoEvents == omitted.plan.tempoEvents)
    #expect(a.plan.controllerEvents == omitted.plan.controllerEvents)
}


@MainActor @Test
private func metronomeCompoundBranchesAndNestedTupletsReachActualInk() async throws {
    func tuplet(_ role: String, _ actual: Int, _ normal: Int) -> String {
        "<metronome-tuplet type=\"\(role)\" bracket=\"yes\" show-number=\"both\"><actual-notes>\(actual)</actual-notes><normal-notes>\(normal)</normal-notes></metronome-tuplet>"
    }
    let equation = "<beat-unit>quarter</beat-unit><beat-unit-tied><beat-unit>eighth</beat-unit><beat-unit-dot/></beat-unit-tied>" +
        "<beat-unit>half</beat-unit><beat-unit-tied><beat-unit>quarter</beat-unit></beat-unit-tied>"
    let nested = metronomeNoteXML("quarter", tuplet("start", 5, 4)) +
        metronomeNoteXML("eighth", tuplet("start", 3, 2)) +
        metronomeNoteXML("eighth", tuplet("stop", 3, 2)) +
        metronomeNoteXML("quarter", tuplet("stop", 5, 4))
    let single = "<metronome-arrows/>" + metronomeNoteXML("half", "<metronome-dot/>")
    let zero = metronomeNoteXML("quarter", tuplet("start", 0, 0)) +
        metronomeNoteXML("quarter", tuplet("stop", 0, 0))
    for (name, content) in [("tied-both-sides", equation), ("nested-tuplets", nested),
                            ("arrows-single-group", single), ("zero-counts", zero)] {
        let visible = try await MetronomeSnapshot(metronomeVariantXML(content, staff: 2), scale: 2)
        let absent = try await MetronomeSnapshot(metronomeVariantXML(content, staff: 2, omitted: true), scale: 2)
        #expect(visible.marks.count == 1 && visible.raster.red > 0)
        #expect(try MetronomePixels(visible.paper).red > 0)
        #expect(visible.plan.noteEvents == absent.plan.noteEvents)
        #expect(visible.plan.tempoEvents == absent.plan.tempoEvents)
        #expect(visible.plan.controllerEvents == absent.plan.controllerEvents)
        try visible.save(name)
    }
}


@MainActor @Test
private func metronomeMensuralTiesAttachToHeadsInsteadOfStemTips() async throws {
    for type in ["maxima", "long"] {
        let tied = metronomeNoteXML(type, "<metronome-tied type=\"start\"/>") +
            metronomeNoteXML(type, "<metronome-tied type=\"stop\"/>")
        let plain = metronomeNoteXML(type) + metronomeNoteXML(type)
        let attributes = "default-x=\"40\" default-y=\"80\" halign=\"left\" valign=\"baseline\""
        let a = try await MetronomeSnapshot(metronomeVariantXML(tied, attributes: attributes), scale: 2)
        let b = try await MetronomeSnapshot(metronomeVariantXML(plain, attributes: attributes), scale: 2)
        for (surface, actual, control) in [("scroll", a.scroll, b.scroll), ("paper", a.paper, b.paper)] {
            let marked = try MetronomePixels(actual), unmarked = try MetronomePixels(control)
            let mark = try #require(marked.bounds), note = try #require(unmarked.bounds)
            let markedPitch = try #require(marked.blueBounds).midY
            let unmarkedPitch = try #require(unmarked.blueBounds).midY
            // The chosen mensural glyphs have descending stems. Their tie must
            // occupy the open side above the heads, never below the stem tips.
            #expect(mark.minY - markedPitch < note.minY - unmarkedPitch - 1, "\(type)/\(surface)")
            #expect(abs((mark.maxY - markedPitch) - (note.maxY - unmarkedPitch)) <= 1, "\(type)/\(surface)")
        }
        #expect(a.plan.noteEvents == b.plan.noteEvents && a.plan.tempoEvents == b.plan.tempoEvents)
        #expect(a.plan.controllerEvents == b.plan.controllerEvents)
        try a.save("mensural-" + type + "-tied")
        try b.save("mensural-" + type + "-plain")
    }
}


@MainActor @Test
private func metronomeMensuralTupletsReserveUpperTieInk() async throws {
    func group(tied: Bool) -> String {
        func endpoint(_ role: String) -> String {
            (tied ? "<metronome-tied type=\"\(role)\"/>" : "") +
                "<metronome-tuplet type=\"\(role)\" bracket=\"yes\" show-number=\"both\"><actual-notes>3</actual-notes><normal-notes>2</normal-notes></metronome-tuplet>"
        }
        return metronomeNoteXML("maxima", endpoint("start")) + metronomeNoteXML("maxima", endpoint("stop"))
    }
    let attributes = "default-x=\"40\" default-y=\"80\" halign=\"left\" valign=\"baseline\""
    let a = try await MetronomeSnapshot(metronomeVariantXML(group(tied: true), attributes: attributes), scale: 2)
    let b = try await MetronomeSnapshot(metronomeVariantXML(group(tied: false), attributes: attributes), scale: 2)
    for (surface, actual, control) in [("scroll", a.scroll, b.scroll), ("paper", a.paper, b.paper)] {
        let marked = try MetronomePixels(actual), unmarked = try MetronomePixels(control)
        let mark = try #require(marked.bounds), note = try #require(unmarked.bounds)
        let markedPitch = try #require(marked.blueBounds).midY
        let unmarkedPitch = try #require(unmarked.blueBounds).midY
        #expect(mark.minY - markedPitch < note.minY - unmarkedPitch - 1, "\(surface): upper tie must reserve space before tuplet label/bracket")
    }
    #expect(a.plan.noteEvents == b.plan.noteEvents && a.plan.tempoEvents == b.plan.tempoEvents)
    #expect(a.plan.controllerEvents == b.plan.controllerEvents)
    try a.save("mensural-tuplet-tie")
    try b.save("mensural-tuplet-control")
    let mixed = metronomeNoteXML("eighth", "<metronome-tied type=\"start\"/>") +
        metronomeNoteXML("long", "<metronome-tied type=\"stop\"/>")
    let c = try await MetronomeSnapshot(metronomeVariantXML(mixed, attributes: attributes), scale: 2)
    #expect(c.plan.noteEvents == b.plan.noteEvents && c.plan.tempoEvents == b.plan.tempoEvents)
    #expect(c.plan.controllerEvents == b.plan.controllerEvents)
    for (surface, image) in [("scroll", c.scroll), ("paper", c.paper)] {
        // Two complete glyphs and the tie remain three disconnected ink regions.
        // A tie crossing the upward flag merges those regions in the raster.
        #expect(try MetronomePixels(image, countComponents: true).redComponents == 3,
            "\(surface): upper tie must clear the preceding flag")
    }
    try c.save("mixed-flag-descender")
}

@MainActor @Test(arguments: [1, 2])
private func metronomeGlobalCoordinatesStayIndependentOfStaffAndInkSize(staff: Int) async throws {
    for scale in [1.0, 2.0] {
        var widths: [Double] = []
        for notation in [50, 100, 150] {
            let baseStyle = "default-x=\"40\" default-y=\"40\" halign=\"left\" valign=\"baseline\""
            let a = try await MetronomeSnapshot(metronomeVariantXML(MetronomeFixture.arrows, attributes: baseStyle,
                staff: staff, notation: notation), scale: scale)
            let b = try await MetronomeSnapshot(metronomeVariantXML(MetronomeFixture.arrows,
                attributes: baseStyle + " relative-x=\"20\" relative-y=\"-10\"", staff: staff, notation: notation), scale: scale)
            let ap = try MetronomePixels(a.scroll), bp = try MetronomePixels(b.scroll)
            let ar = try #require(ap.bounds), br = try #require(bp.bounds)
            let ab = try #require(ap.blueBounds), bb = try #require(bp.blueBounds)
            let dx = (br.midX - bb.midX) - (ar.midX - ab.midX)
            let dy = (br.midY - bb.midY) - (ar.midY - ab.midY)
            let unit = a.presentation.viewportLayout.globalUnit * scale
            #expect(abs(dx - 2 * unit) <= 1.5)
            #expect(abs(abs(dy) - unit) <= 1.5)
            #expect(abs(ar.width - br.width) <= 1)

            // Derive the paper scale from actual staff-line pixels (75% staff),
            // independently of the paper layout's private spacing constants.
            let app = try MetronomePixels(a.paper), bpp = try MetronomePixels(b.paper)
            let apr = try #require(app.bounds), bpr = try #require(bpp.bounds)
            let apb = try #require(app.blueBounds), bpb = try #require(bpp.blueBounds)
            let lines = app.staffLineCenters
            #expect(lines.count == 10)
            let staffSpacing = try #require(zip(lines, lines.dropFirst()).map { $1 - $0 }.min())
            let paperUnit = staffSpacing / 0.75
            let paperDX = (bpr.midX - bpb.midX) - (apr.midX - apb.midX)
            let paperDY = (bpr.midY - bpb.midY) - (apr.midY - apb.midY)
            #expect(abs(paperDX - 2 * paperUnit) <= 1.5)
            #expect(abs(abs(paperDY) - paperUnit) <= 1.5)
            #expect(abs(apr.width - bpr.width) <= 1)
            widths.append(ar.width / scale)
            try a.save("coordinates-staff\(staff)-notation\(notation)-scale\(Int(scale))-base")
            try b.save("coordinates-staff\(staff)-notation\(notation)-scale\(Int(scale))-shift")
        }
        #expect(abs(widths[0] / widths[1] - 0.5) < 0.06)
        #expect(abs(widths[2] / widths[1] - 1.5) < 0.06)
    }
}
