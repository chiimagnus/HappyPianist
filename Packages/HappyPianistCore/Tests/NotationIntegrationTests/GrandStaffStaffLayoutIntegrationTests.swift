import CoreGraphics
import CoreText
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

private func staffEvidenceDirectory() throws -> URL {
    let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_STAFF_LAYOUT_EVIDENCE"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
        ?? FileManager.default.temporaryDirectory.appending(path: "HappyPianistStaffLayout-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

@concurrent
private func prepareStaffProduct(_ xml: String, name: String, handOverride: ScoreHand? = nil,
                                 handOverrides: [Int: ScoreHand] = [:],
                                 options: ScorePreparationOptions = .written) async throws -> PreparedScorePerformance {
    let url = try staffEvidenceDirectory().appending(path: name + ".musicxml")
    try Data(xml.utf8).write(to: url)
    return try await prepareStaffProduct(url: url, name: name, handOverride: handOverride, handOverrides: handOverrides, options: options)
}

@concurrent
private func prepareStaffProduct(url: URL, name: String, handOverride: ScoreHand? = nil,
                                 handOverrides: [Int: ScoreHand] = [:],
                                 options: ScorePreparationOptions = .written) async throws -> PreparedScorePerformance {
    let input = try await ScorePreparationService().preparePerformanceSource(
        songID: UUID(uuidString: "03030303-0404-4545-8989-010101010101")!, from: url, options: options)
    let routed = PianoHandRouter().assignments(for: input.handRoutingInput)
    var hands = routed
    for note in input.handRoutingInput.notes {
        guard let id = note.sourceID, let hand = handOverrides[id.sourceOrdinal] ?? handOverride else { continue }
        hands[id] = ScoreHandAssignment(hand: hand, provenance: .user)
    }
    let facts = try input.preparePerformance(handAssignments: hands)
    let prepared = try facts.project(performancePlan: facts.performancePlan)
    let record: [String: Any] = [
        "parts": prepared.scoreContext.logicalInstrument.memberPartIDs,
        "sourceIDs": prepared.notationProjection.sourceNotes.map { $0.id.description }.sorted(),
        "occurrenceIDs": prepared.notationProjection.performedOccurrences.map { $0.id.description }.sorted(),
        "performanceEventIDs": prepared.performancePlan.noteEvents.map { String(describing: $0.id) }.sorted(),
        "handAssignments": hands.map { "\($0.key.description):\($0.value)" }.sorted(),
    ]
    try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        .write(to: staffEvidenceDirectory().appending(path: name + "-product.json"))
    try JSONEncoder().encode(prepared.performancePlan.noteEvents)
        .write(to: staffEvidenceDirectory().appending(path: name + "-events.json"))
    return prepared
}

@MainActor
private func staffPresentation(_ prepared: PreparedScorePerformance, tick: Int = 0,
                               width: Double = 1200, overlay: ScoreNotationProjection.Overlay = .empty) -> GrandStaffNotationPresentation {
    GrandStaffNotationPresentationViewModel().makePresentation(size: .init(width: width, height: 600),
        lineSpacing: 14, projection: prepared.notationProjection, overlay: overlay,
        measureSpans: prepared.measureSpans,
        context: prepared.attributeTimeline.map { .init(attributeTimeline: $0, atTick: tick) },
        focusedHand: nil, scrollTick: Double(tick))
}

private struct StaffRaster {
    let width: Int
    let height: Int
    let bytes: [UInt8]
    let translation: CGPoint
    // Every non-red fixture color has R == G, including blue noteheads. R-G
    // therefore isolates red coverage even where red overlaps its blue owner.
    var redPixels: [(Int, Int)] { pixels { r, g, _ in r - g > 20 } }
    var bluePixels: [(Int, Int)] { pixels { r, g, b in b - max(r, g) > 20 } }
    var yellowPixels: [(Int, Int)] { pixels { r, g, b in min(r, g) - b > 20 } }
    var cyanPixels: [(Int, Int)] { pixels { r, g, b in min(g, b) - r > 20 } }
    private func pixels(_ predicate: (Int, Int, Int) -> Bool) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        for y in 0..<height { for x in 0..<width {
            let i = (y * width + x) * 4
            if predicate(Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])) { result.append((x, y)) }
        } }
        return result
    }
    func redLineCenters(at x: Int) -> [Double] {
        let rows = (0..<height).filter { y in
            let i = (y * width + x) * 4
            return Int(bytes[i]) - max(Int(bytes[i + 1]), Int(bytes[i + 2])) > 20
        }
        var groups: [[Int]] = []
        for y in rows {
            if let previous = groups.last?.last, y == previous + 1 { groups[groups.count - 1].append(y) }
            else { groups.append([y]) }
        }
        return groups.map { Double($0.reduce(0, +)) / Double($0.count) }
    }
}

@MainActor
private func captureStaffProduct(_ presentation: GrandStaffNotationPresentation, name: String,
                                 fixedHeight: Double? = nil, displayScale: CGFloat = 1) throws -> StaffRaster {
    let layout = presentation.viewportLayout
    let size = CGSize(width: layout.size.width, height: fixedHeight ?? ceil(layout.requiredHeight))
    #expect(size.width > 0 && size.height > 0 && size.width.isFinite && size.height.isFinite)
    var translation = CGPoint.zero
    let canvas = Canvas { context, _ in
        translation = GrandStaffNotationRenderer().draw(presentation: presentation, in: context, displayScale: displayScale) ?? .zero
    }.frame(width: size.width, height: size.height)
        .background(Color.white).foregroundStyle(Color.black)
        .environment(\.colorScheme, .light).environment(\.displayScale, displayScale)
    let renderer = ImageRenderer(content: canvas)
    renderer.proposedSize = ProposedViewSize(size)
    var raster: StaffRaster?
    renderer.render(rasterizationScale: displayScale) { rendered, render in
        let width = Int(ceil(rendered.width * displayScale)), height = Int(ceil(rendered.height * displayScale))
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1)); bitmap.fill(.init(x: 0, y: 0, width: width, height: height))
        bitmap.scaleBy(x: displayScale, y: displayScale)
        render(bitmap)
        guard let image = bitmap.makeImage(), let bytes = bitmap.data,
              let output = try? staffEvidenceDirectory(),
              let destination = CGImageDestinationCreateWithURL(output.appending(path: name + ".png") as CFURL,
                  "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return }
        let data = Data(bytes: bytes, count: width * height * 4)
        raster = StaffRaster(width: width, height: height, bytes: Array(data), translation: translation)
        print("STAFF_RASTER|\(name)|\(width)x\(height)|\(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())")
    }
    return try #require(raster)
}

@MainActor
private func expectedVerticalSignSupport(_ mark: GrandStaffNotationMark, presentation: GrandStaffNotationPresentation,
                                         raster: StaffRaster, upper: Double, lower: Double,
                                         notationScale: Double, token: GrandStaffGlyphToken = .arpeggiato) throws -> Set<Int> {
    let layout = presentation.viewportLayout, unit = layout.globalUnit
    let frame = layout.staffGeometry.frame(atTick: mark.tick)
    let top = Double(frame.staff(3).bottom / unit) - upper
    let bottom = Double(frame.staff(4).bottom / unit) - lower
    let context = try #require(CGContext(data: nil, width: raster.width, height: raster.height,
        bitsPerComponent: 8, bytesPerRow: raster.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(.init(x: 0, y: 0, width: raster.width, height: raster.height))
    let red = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [1, 0, 0, 0.65])!
    context.setFillColor(red); context.setStrokeColor(red)
    let originX = layout.xPosition(mark.xPosition, clamped: false) + raster.translation.x
    let offsetY = raster.translation.y
    if let ink = mark.arpeggioInk {
        let actual = try #require(ink.geometry(staffBottom: { Double(frame.staff($0).bottom / unit) }))
        let height = max(2.2 * notationScale, bottom - top)
        let finalBottom = (top + bottom + height) / 2
        let scale = height / ink.glyphBounds.height
        let baseline = finalBottom + ink.glyphBounds.minY * scale
        let font = CTFontCreateWithName(layout.engravingMetrics.musicFontResolution.postScriptName as CFString,
            layout.smuflFontSize * scale, nil)
        let text = token.glyph
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        context.translateBy(x: originX + actual.x * unit,
            y: CGFloat(raster.height) - baseline * unit - offsetY)
        context.scaleBy(x: notationScale / scale, y: 1)
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), points = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, .init(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, .init(location: 0, length: count), &points)
            CTFontDrawGlyphs(font, &glyphs, &points, count, context)
        }
    } else {
        let ink = try #require(mark.nonArpeggiateInk)
        let x1 = originX + ink.upper.resolvedX(collisionLevel: mark.collisionLevel) * unit
        let x2 = originX + ink.lower.resolvedX(collisionLevel: mark.collisionLevel) * unit
        let y1 = CGFloat(raster.height) - top * unit - offsetY
        let y2 = CGFloat(raster.height) - bottom * unit - offsetY
        let hook = 0.45 * notationScale * unit
        context.setLineWidth(0.10 * notationScale * unit)
        context.move(to: .init(x: x1 + hook, y: y1))
        context.addLine(to: .init(x: x1, y: y1)); context.addLine(to: .init(x: x2, y: y2))
        context.addLine(to: .init(x: x2 + hook, y: y2)); context.strokePath()
    }
    let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    return Set((0..<(raster.width * raster.height)).filter { Int(bytes[$0 * 4]) - Int(bytes[$0 * 4 + 1]) > 20 })
}

private func staffDocument(_ measures: [String], timewise: Bool) -> String {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = measures.enumerated().map { index, content in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    return "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
}

private func staffNotes(_ count: Int, colored: Bool = true) -> String {
    (1...max(1, count)).map { staff in
        let prefix = staff > 1 ? "<backup><duration>4</duration></backup>" : ""
        let color = colored && staff == 3 ? " color=\"#FF0000\"" : colored && staff == 4 ? " color=\"#0000FF\"" : ""
        let step = ["C", "E", "G", "B"][staff - 1]
        return prefix + "<note\(color)><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><voice>\(staff)</voice><type>whole</type><staff>\(staff)</staff></note>"
    }.joined()
}

@MainActor
@Test(arguments: [false, true])
func staffLayoutAutomaticLyricExtensionUsesItsEndStaffFrameAfterAttributeChange(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    func note(lyric: Bool) -> String {
        "<note color=\"#0000FF\"><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>3</staff>" +
            (lyric ? "<lyric number=\"1\" color=\"#FF0000\" default-y=\"-60\"><text>hold</text><extend/></lyric>" : "") + "</note>"
    }
    let measures = [
        "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)</attributes>" + note(lyric: true),
        "<attributes><staff-details number=\"1\"><staff-size scaling=\"100\">900</staff-size></staff-details></attributes>" + note(lyric: false),
        "<attributes><staff-details number=\"1\"><staff-size scaling=\"100\">100</staff-size></staff-details></attributes><note><rest/><duration>4</duration><type>whole</type><staff>3</staff></note>"
    ]
    let name = "lyric-automatic-frame-\(timewise)"
    let prepared = try await prepareStaffProduct(staffDocument(measures, timewise: timewise), name: name)
    let endpointTick = prepared.measureSpans[1].startTick
    let natural = GrandStaffNotationLayoutService().prepare(input: .init(projection: prepared.notationProjection,
        measureSpans: prepared.measureSpans))
    let connector = try #require(natural.lyrics.connectors.first)
    #expect(connector.ticks.upperBound == endpointTick)
    #expect(connector.body.end.staffAnchor == .init(3, atTick: endpointTick))
    #expect(abs(connector.body.end.y - 6.12) < 0.0000001)
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 2000, height: 600), lineSpacing: 14, prepared: natural, overlay: .empty,
        context: prepared.attributeTimeline.map { .init(attributeTimeline: $0, atTick: 0) },
        focusedHand: nil, scrollTick: 0)
    let visible = try #require(presentation.notationLayout.lyrics.connectors.first)
    guard case let .extend(width) = visible.kind else { Issue.record("Expected an automatic extension"); return }
    let raster = try captureStaffProduct(presentation, name: name)
    let layout = presentation.viewportLayout
    let endpointFrame = layout.staffGeometry.frame(atTick: endpointTick)
    let x = Double(layout.contentMinX) + visible.body.end.x * Double(layout.globalUnit) + Double(raster.translation.x)
    // default-y=-60 is six global spaces below the staff top. The extension
    // sits another 0.12 below the baseline: 2.12 below this five-line staff.
    let y = Double(endpointFrame.staff(3).bottom + raster.translation.y) + 2.12 * Double(layout.globalUnit)
    let distance = try #require(raster.redPixels.map { pixel in
        hypot(max(0, abs(Double(pixel.0) + 0.5 - x) - 0.5),
              max(0, abs(Double(pixel.1) + 0.5 - y) - 0.5))
    }.min())
    #expect(distance <= width * Double(layout.globalUnit) / 2,
        "The extension's actual red pixel cells must meet the source endpoint stroke")
    print("STAFF_LYRIC_AUTOMATIC|\(name)|endpointTick=\(endpointTick)|expectedPixel=\(x),\(y)|redCellDistance=\(distance)")
}

@MainActor
@Test(arguments: [false, true])
func staffLayoutLyricHyphenBoundsUseTheLeadingFontAtBothSourceEndpoints(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    func note(_ role: String, font: Int, y: Int, x: Int, color: String) -> String {
        "<note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>3</staff>" +
        "<lyric number=\"1\" default-y=\"\(y)\" relative-x=\"\(x)\"><syllabic>\(role)</syllabic><text font-size=\"\(font)\" color=\"\(color)\">a</text></lyric></note>"
    }
    let name = "lyric-leading-hyphen-\(timewise)"
    let source = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)" +
        "<staff-details number=\"3\"><staff-lines>3</staff-lines><staff-size scaling=\"100\">75</staff-size></staff-details></attributes>" +
        note("begin", font: 120, y: -120, x: 0, color: "#FF0000") +
        note("end", font: 8, y: 40, x: 600, color: "#0000FF")
    let prepared = try await prepareStaffProduct(staffDocument([source], timewise: timewise), name: name)
    let natural = GrandStaffNotationLayoutService().prepare(input: .init(projection: prepared.notationProjection,
        measureSpans: prepared.measureSpans))
    let connector = try #require(natural.lyrics.connectors.first)
    guard case let .hyphens(path, _, _) = connector.kind else { Issue.record("Expected the source syllabic connector"); return }
    let expectedTop = 1.5 + 4 + path.boundingRect.maxY
    let reservedStep = try #require(natural.contentExtentSteps.filter { $0.staffNumber == 3 }.map(\.step).max())
    let reservedTop = Double(reservedStep) * 0.75 / 2
    #expect(reservedTop >= expectedTop,
        "The trailing source endpoint must reserve the leading 120pt hyphen, not only its own 8pt text")
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 3200, height: 600), lineSpacing: 14, prepared: natural, overlay: .empty,
        context: prepared.attributeTimeline.map { .init(attributeTimeline: $0, atTick: 0) },
        focusedHand: nil, scrollTick: 0)
    let raster = try captureStaffProduct(presentation, name: name)
    let redTop = try #require(raster.redPixels.map(\.1).min())
    let frame = presentation.viewportLayout.staffGeometry.frame(atTick: 0)
    let reservedY = Double(frame.staff(3).bottom + raster.translation.y) - reservedTop * 14
    #expect(Double(redTop + 1) >= reservedY,
        "A whole red pixel cell must not lie above the prepared staff envelope")
    print("STAFF_LYRIC_HYPHEN|\(name)|reservedTop=\(reservedTop)|endpointTop=\(expectedTop)|redTop=\(redTop)|reservedPixelY=\(reservedY)")
}

@MainActor
@Test(arguments: ["cluster", "stemmed-slash"], [false, true])
func staffLayoutSharedHeadsUseOnlyTheHandsOfActiveContributingEvents(family: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let style = family == "stemmed-slash" ? "<measure-style number=\"3\"><slash type=\"start\" use-stems=\"yes\"/></measure-style>" : ""
    func note(_ step: String, chord: Bool) -> String {
        "<note>\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>whole</type>" +
        (family == "cluster" ? "<notehead>cluster</notehead>" : "") + "<staff>3</staff></note>"
    }
    let xml = staffDocument([
        "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>4</staves>\(clefs)\(style)</attributes>" +
        note("C", chord: false) + note("E", chord: true)
    ], timewise: timewise)
    let name = "shared-head-\(family)-\(timewise)"
    let target = try await prepareStaffProduct(xml, name: name + "-mixed", handOverrides: [0: .left, 1: .right])
    #expect(target.performancePlan.noteEvents.map { $0.handAssignment.hand } == [.left, .right])
    for selection in ["first", "second", "both"] {
        let expectedHand: ScoreHand = selection == "first" ? .left : selection == "second" ? .right : .unknown
        let control = try await prepareStaffProduct(xml, name: name + "-" + selection + "-control", handOverride: expectedHand)
        let active = Set(target.performancePlan.noteEvents.filter { event in
            selection == "both" || event.contributingSourceNoteIDs.contains { $0.sourceOrdinal == (selection == "first" ? 0 : 1) }
        }.map(\.id))
        #expect(!active.isEmpty)
        #expect(Set(target.performancePlan.noteEvents.map(\.id)) == Set(control.performancePlan.noteEvents.map(\.id)))
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: active, activeTickRange: nil)
        let actual = staffPresentation(target, overlay: overlay)
        if family == "cluster" {
            let owners = Set(actual.notationLayout.items.compactMap { $0.noteheadInk?.clusterSpan?.ownerID })
            #expect(owners.count == 1 && actual.notationLayout.items.count == 2)
        } else {
            #expect(actual.notationLayout.items.count == 1 && actual.notationLayout.items[0].isHighlighted)
            #expect(actual.notationLayout.items[0].hand == .left, "The source owner keeps its own hand fact")
        }
        let expected = staffPresentation(control, overlay: overlay)
        let a = try captureStaffProduct(actual, name: name + "-" + selection + "-actual")
        let b = try captureStaffProduct(expected, name: name + "-" + selection + "-control")
        #expect(a.width == b.width && a.height == b.height)
        let samePixels = a.bytes == b.bytes
        #expect(samePixels, "Shared ink must follow only the active contributing hands; multiple hands use neutral emphasis")
        print("STAFF_SHARED_HAND|\(name)|active=\(selection)|expected=\(expectedHand)|samePixels=\(samePixels)")
    }
}

@MainActor
@Test(arguments: ["right", "left"], [false, true])
func staffLayoutActiveNotesUsePerformedHandsAcrossAllWrittenStaves(handName: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let hand: ScoreHand = handName == "right" ? .right : .left
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    var referencePlan: ScorePerformancePlan?
    for family in ["note", "cluster", "stemmed-slash", "slash", "measure-repeat"] {
        let styles = (1...4).map { staff in
            let style: String = switch family {
            case "stemmed-slash": "<slash type=\"start\" use-stems=\"yes\"/>"
            case "slash": "<slash type=\"start\" use-stems=\"no\"><slash-type>whole</slash-type></slash>"
            case "measure-repeat": "<measure-repeat type=\"start\">1</measure-repeat>"
            default: ""
            }
            return style.isEmpty ? "" : "<measure-style number=\"\(staff)\">\(style)</measure-style>"
        }.joined()
        let notes = (1...4).map { staff in
            (staff > 1 ? "<backup><duration>4</duration></backup>" : "") +
                "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>\(staff)</voice><type>whole</type>" +
                (family == "cluster" ? "<notehead>cluster</notehead>" : "") + "<staff>\(staff)</staff></note>"
        }.joined()
        let name = "highlight-hand-\(handName)-\(timewise)-\(family)"
        let prepared = try await prepareStaffProduct(staffDocument([
            "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>4</staves>\(clefs)\(styles)</attributes>" + notes
        ], timewise: timewise), name: name, handOverride: hand)
        if let referencePlan { #expect(prepared.performancePlan.noteEvents == referencePlan.noteEvents) }
        else { referencePlan = prepared.performancePlan }
        let eventIDs = Set(prepared.performancePlan.noteEvents.map(\.id))
        #expect(prepared.performancePlan.noteEvents.count == 4)
        #expect(prepared.performancePlan.noteEvents.allSatisfy { $0.handAssignment.hand == hand })
        let presentation = staffPresentation(prepared, overlay: .init(activeEventIDs: eventIDs, activeTickRange: nil))
        let usesSymbol = family == "slash" || family == "measure-repeat"
        #expect(usesSymbol ? presentation.notationLayout.measureStyles.count == 4 : presentation.notationLayout.items.count == 4)
        #expect(presentation.notationLayout.items.allSatisfy { $0.hand == hand && $0.isHighlighted })
        #expect(presentation.notationLayout.measureStyles.allSatisfy { $0.isHighlighted })
        let raster = try captureStaffProduct(presentation, name: name)
        let layout = presentation.viewportLayout
        let targets: [(staff: Int, tick: Int, x: Double)] = usesSymbol
            ? presentation.notationLayout.measureStyles.map { ($0.symbol.staffNumber, $0.symbol.anchorTick, $0.xPosition) }
            : presentation.notationLayout.items.map { ($0.staffNumber, $0.tick, $0.xPosition) }
        for target in targets {
            let frame = layout.staffGeometry.frame(atTick: target.tick)
            let x = Double(layout.xPosition(target.x, clamped: false) + raster.translation.x)
            // C4 is one physical space below the staff; abbreviated symbols use its middle line.
            let offset = family == "note" || family == "cluster" ? layout.globalUnit : -2 * layout.globalUnit
            let y = Double(frame.staff(target.staff).bottom + offset + raster.translation.y)
            func near(_ point: (Int, Int)) -> Bool { abs(Double(point.0) - x) < 20 && abs(Double(point.1) - y) < 16 }
            let yellow = raster.yellowPixels.filter(near).count, cyan = raster.cyanPixels.filter(near).count
            #expect(hand == .right ? yellow > 0 && cyan == 0 : cyan > 0 && yellow == 0,
                "Performed hand \(handName), source staff \(target.staff), yellow \(yellow), cyan \(cyan)")
            print("STAFF_HIGHLIGHT|\(name)|staff=\(target.staff)|hand=\(hand)|yellow=\(yellow)|cyan=\(cyan)")
        }
    }
}

@MainActor
@Test(arguments: ["absent", "0", "1", "2", "3", "4", "ossia"], [false, true])
func staffLayoutProductPreservesDeclaredStaffState(kind: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let count = kind == "ossia" ? 3 : Int(kind) ?? 1
    let declaration = kind == "absent" ? "" : "<staves>\(count)</staves>"
    let clefs = (1...max(1, count)).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let details = kind == "ossia" ? "<staff-details number=\"3\"><staff-type>ossia</staff-type></staff-details>" : ""
    let first = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>\(declaration)\(clefs)\(details)</attributes>" + staffNotes(count)
    let restored = "<attributes><staves>2</staves></attributes>" + staffNotes(2, colored: false)
    let name = "product-staves-\(kind)-\(timewise ? "timewise" : "partwise")"
    let prepared = try await prepareStaffProduct(staffDocument([first, restored], timewise: timewise), name: name)
    let score = prepared.scoreContext.sourceScore
    let firstMeasure = try #require(score.measures.first)
    let lastMeasure = try #require(score.measures.last)
    let timeline = try MusicXMLStaffLayoutTimeline(measures: score.measures, attributes: score.writtenAttributes,
        notes: score.notes)
    #expect(timeline.spans[firstMeasure.sourceMeasureID]?.first?.staffCount == count)
    for staff in 1...max(2, count) {
        let mapped = prepared.notationProjection.staffLayout.definition(staffNumber: staff, atTick: 0)
        #expect(mapped?.isPresent == (staff <= count), "Explicit XML staff presence must survive product projection")
        #expect(prepared.notationProjection.staffLayout.definition(staffNumber: staff, atTick: lastMeasure.startTick)?.isPresent == (staff <= 2))
    }
    let value = staffPresentation(prepared)
    let raster = try captureStaffProduct(value, name: name)
    let items = value.notationLayout.items.filter { $0.tick < firstMeasure.endTick }
    let expected = count == 0 ? Set<Int>() : Set(1...count)
    #expect(Set(items.map(\.staffNumber)) == expected, "Written staff numbers must not collapse into the lower hand")
    if count > 2 {
        let geometry = value.viewportLayout.staffGeometry
        #expect(geometry.header.staff(count).top > geometry.header.staff(count - 1).bottom)
        #expect(raster.redPixels.count > 0)
        if count == 4 {
            try #require(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
            let red = raster.redPixels.map { Double($0.1) }.reduce(0, +) / Double(raster.redPixels.count)
            let blue = raster.bluePixels.map { Double($0.1) }.reduce(0, +) / Double(raster.bluePixels.count)
            #expect(blue > red + 28, "Fourth staff's actual blue note must be below the third staff's red note")
        }
    }
    #expect(prepared.attributeTimeline?.displayStaffScopes.keys.max() == max(2, count))
    print("STAFF_PRODUCT|\(name)|source=\(score.notes.count)|events=\(prepared.performancePlan.noteEvents.count)|display=\(Set(items.map(\.staffNumber)).sorted())")
}

@MainActor
@Test(arguments: ["staff900", "notation900", "lines65", "notation0", "staff0", "lines0"], [false, true])
func staffLayoutProductPreservesFiniteDimensions(kind: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let staffSize = kind == "staff900" ? 900 : kind == "staff0" ? 0 : 100
    let notationSize = kind == "notation900" ? 900 : kind == "notation0" ? 0 : 100
    let lines = kind == "lines65" ? 65 : kind == "lines0" ? 0 : 5
    let lineDetails = lines > 0 ? (1...lines).map { "<line-detail line=\"\($0)\" color=\"#FF0000\"/>" }.joined() : ""
    let body = "<attributes><divisions>1</divisions><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef><staff-details number=\"1\"><staff-lines>\(lines)</staff-lines>\(lineDetails)<staff-size scaling=\"\(notationSize)\">\(staffSize)</staff-size></staff-details></attributes><note color=\"#0000FF\"><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note><backup><duration>4</duration></backup><note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>whole</type><staff>2</staff></note>"
    let name = "product-dimensions-\(kind)-\(timewise ? "timewise" : "partwise")"
    let prepared = try await prepareStaffProduct(staffDocument([body], timewise: timewise), name: name)
    let value = staffPresentation(prepared, width: 1800)
    let geometry = value.viewportLayout.staffGeometry
    let staff = geometry.header.staff(1)
    #expect(staff.dimensions.lineCount == lines)
    #expect(staff.dimensions.staffScale == Double(staffSize) / 100)
    #expect(staff.dimensions.inkScale == Double(notationSize) / 100)
    let raster = try captureStaffProduct(value, name: name)
    let centers = raster.redLineCenters(at: 1700)
    #expect(centers.count == (staffSize == 0 ? min(1, lines) : lines), "Every finite source staff line must reach actual ink")
    if lines > 1 && staffSize > 0, let first = centers.first, let last = centers.last {
        #expect(abs((last - first) / Double(lines - 1) - 14 * Double(staffSize) / 100) < 0.01)
    }
    #expect(raster.bluePixels.isEmpty == (notationSize == 0))
    print("STAFF_DIMENSION|\(name)|lines=\(centers.count)|staff=\(staff.dimensions.staffScale)|notation=\(staff.dimensions.inkScale)")
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_RACH_STAFF_SOURCE"] != nil))
func staffLayoutProfessionalFourStaffProduct() async throws {
    try PianoNotationFont.register()
    let url = URL(filePath: try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_RACH_STAFF_SOURCE"]))
    let prepared = try await prepareStaffProduct(url: url, name: "rachmaninoff-full-product")
    let score = prepared.scoreContext.sourceScore
    #expect(score.measures.count == 62)
    let measure = try #require(score.measures.first { $0.sourceMeasureID.sourceNumberToken == "45" })
    let value = staffPresentation(prepared, tick: measure.startTick, width: 1400)
    let items = value.notationLayout.items.filter { $0.tick >= measure.startTick && $0.tick < measure.endTick }
    #expect(Set(items.map(\.staffNumber)) == Set(1...4))
    _ = try captureStaffProduct(value, name: "rachmaninoff-measure45-product")
    let geometry = value.viewportLayout.staffGeometry
    #expect(geometry.frame(atTick: measure.startTick).staff(4).top > geometry.frame(atTick: measure.startTick).staff(3).bottom)
    print("STAFF_RACH_PRODUCT|measures=\(score.measures.count)|sourceNotes=\(prepared.notationProjection.sourceNotes.count)|events=\(prepared.performancePlan.noteEvents.count)|display=\(Set(items.map(\.staffNumber)).sorted())")
}


@MainActor
@Test(arguments: ["breve", "whole", "half"], [false, true])
func staffLayoutLineCountControlsClefPitchKeyAndRestInk(restType: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    var reference: PreparedScorePerformance?
    var referenceRest: Set<String>?
    for lines in [5, 65] {
        let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>\($0 == 3 ? lines : 2)</line></clef>" }.joined()
        let duration = restType == "breve" ? 8 : restType == "whole" ? 4 : 2
        let xml = staffDocument(["<attributes><divisions>1</divisions><staves>4</staves>" +
            "<key number=\"3\" color=\"#00AA00\"><fifths>1</fifths><key-octave number=\"1\">4</key-octave></key>" +
            clefs + "<staff-details number=\"3\"><staff-lines>\(lines)</staff-lines></staff-details></attributes>" +
            "<note color=\"#0000FF\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>3</staff></note>" +
            "<note color=\"#FF0000\"><rest><display-step>G</display-step><display-octave>4</display-octave></rest><duration>\(duration)</duration><type>\(restType)</type><staff>3</staff></note>"
        ], timewise: timewise)
        let name = "line-count-\(restType)-\(timewise)-\(lines)"
        let prepared = try await prepareStaffProduct(xml, name: name)
        if let reference { #expect(prepared.performancePlan.noteEvents == reference.performancePlan.noteEvents) }
        else { reference = prepared }
        let presentation = staffPresentation(prepared, width: 1400)
        let layout = presentation.viewportLayout
        let note = try #require(presentation.notationLayout.items.first)
        let rest = try #require(presentation.notationLayout.rests.first)
        let clef = try #require(layout.header.clefs[3])
        let key = try #require(layout.header.keys[3])
        let topStep = 2 * (lines - 1)
        #expect(note.staffStep == topStep && rest.staffStep == topStep && clef.staffStep == topStep)
        #expect(key.staffSteps == [topStep - 1], "Explicit F4 sharp stays one diatonic step below the G4 clef reference")
        #expect(rest.anchorGlyphToken == rest.noteType.grandStaffRestGlyphToken,
            "A rest on an actual source staff line must not acquire an extra ledger-line glyph")
        #expect(abs(layout.yPosition(staffStep: note.staffStep, staffNumber: 3) - layout.staffTopLineY(3)) < 1e-9)
        let raster = try captureStaffProduct(presentation, name: name)
        let pixels = raster.redPixels
        let minX = try #require(pixels.map(\.0).min()), minY = try #require(pixels.map(\.1).min())
        let support = Set(pixels.map { "\($0.0 - minX),\($0.1 - minY)" })
        if let referenceRest {
            let sameSupport = support == referenceRest
            #expect(sameSupport, "Native rest support on line 65 must equal the same rest on line 5 after translation")
        } else { referenceRest = support }
        #expect(!raster.bluePixels.isEmpty)
        print("STAFF_LINE_COUNT|\(name)|topStep=\(topStep)|rest=\(String(describing: rest.anchorGlyphToken))|red=\(pixels.count)|origin=\(minX),\(minY)")
    }
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_RACH_STAFF_SOURCE"] != nil))
func staffLayoutProfessionalFourStaffPaperPassage() async throws {
    let url = URL(filePath: try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_RACH_STAFF_SOURCE"]))
    let prepared = try await prepareStaffProduct(url: url, name: "rachmaninoff-full-paper-product")
    let measures = prepared.measureSpans.filter { span in
        span.sourceMeasureID.sourceNumberToken == "45"
    }
    #expect(measures.count == 1)
    let timeline = try #require(prepared.attributeTimeline)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(
        projection: prepared.notationProjection, measureSpans: measures, attributeTimeline: timeline,
        title: "Prelude Op. 3 No. 2 — measure 45", composer: "Sergei Rachmaninoff",
        size: .init(width: 1200, height: 1600), maximumPages: 1)
    #expect(pages.count == 1)
    let image = try #require(pages.first)
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: "rachmaninoff-measure45-paper.png") as CFURL,
        "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    #expect(image.bitsPerComponent == 8 && image.bitsPerPixel == 32)
    let data = try #require(image.dataProvider?.data) as Data
    let pixels = Array(data)
    let left = image.width / 10, right = image.width * 9 / 10
    var bands: [ClosedRange<Int>] = []
    for y in 0..<image.height {
        let dark = (left..<right).reduce(0) { total, x in
            let i = y * image.bytesPerRow + x * 4
            return total + (max(pixels[i], pixels[i + 1], pixels[i + 2]) < 240 ? 1 : 0)
        }
        if dark > (right - left) * 3 / 4 {
            if let last = bands.last, last.upperBound == y - 1 {
                bands[bands.count - 1] = last.lowerBound...y
            } else { bands.append(y...y) }
        }
    }
    #expect(bands.count >= 20, "Actual paper must contain at least the 20 long staff lines of one four-staff system")
    print("STAFF_RACH_PAPER|measures=\(measures.map { $0.sourceMeasureID.sourceNumberToken ?? "" })|pixels=\(image.width)x\(image.height)|lineBands=\(bands.count)|rawSHA=\(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())")
}

private func splitStaffDocument(symbol: String, timewise: Bool, reversed: Bool) -> String {
    let ids = reversed ? ["L", "R"] : ["R", "L"]
    let names = ["R": "Piano Right", "L": "Piano Left"]
    let groupStart = symbol == "absent" ? "" : "<part-group type=\"start\" number=\"1\"><group-symbol>\(symbol)</group-symbol></part-group>"
    let groupStop = symbol == "absent" ? "" : "<part-group type=\"stop\" number=\"1\"/>"
    let list = "<part-list>" + groupStart
        + ids.map { "<score-part id=\"\($0)\"><part-name>\(names[$0]!)</part-name></score-part>" }.joined()
        + groupStop + "</part-list>"
    func body(_ id: String) -> String {
        let isUpper = id == "R"
        return "<attributes><divisions>1</divisions><key><fifths>\(isUpper ? 1 : -2)</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>\(isUpper ? "G" : "F")</sign><line>\(isUpper ? 2 : 4)</line></clef></attributes><note color=\"\(isUpper ? "#FF0000" : "#0000FF")\"><pitch><step>C</step><octave>\(isUpper ? 4 : 3)</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note>"
    }
    if timewise {
        return "<score-timewise version=\"4.0\">" + list + "<measure number=\"1\">"
            + ids.map { "<part id=\"\($0)\">\(body($0))</part>" }.joined() + "</measure></score-timewise>"
    }
    return "<score-partwise version=\"4.0\">" + list
        + ids.map { "<part id=\"\($0)\"><measure number=\"1\">\(body($0))</measure></part>" }.joined()
        + "</score-partwise>"
}

@MainActor
@Test(arguments: ["brace", "bracket", "none", "absent"].flatMap { [$0 + "-source", $0 + "-reversed"] }, [false, true])
func staffLayoutProductKeepsSplitPartScopes(kind: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let symbol = String(kind.split(separator: "-")[0])
    let reversed = kind.hasSuffix("-reversed")
    let name = "product-split-\(symbol)-\(timewise ? "timewise" : "partwise")-\(reversed ? "reversed" : "source")"
    let prepared = try await prepareStaffProduct(splitStaffDocument(symbol: symbol, timewise: timewise, reversed: reversed), name: name)
    #expect(Set(prepared.scoreContext.logicalInstrument.memberPartIDs) == Set(["R", "L"]))
    #expect(Set(prepared.scoreContext.sourceScore.notes.map { $0.staff ?? 1 }) == [1])
    let scopes = try #require(prepared.attributeTimeline?.displayStaffScopes)
    #expect(scopes[1]?.partID == "R" && scopes[1]?.staff == 1)
    #expect(scopes[2]?.partID == "L" && scopes[2]?.staff == 1)
    #expect(prepared.notationProjection.staffLayout.definition(staffNumber: 1, atTick: 0)?.isPresent == true)
    #expect(prepared.notationProjection.staffLayout.definition(staffNumber: 2, atTick: 0)?.isPresent == true)
    let state = GrandStaffStaffGeometry.State(prepared.notationProjection.staffLayout, at: 0)
    #expect(state.symbols.map { $0.kind.rawValue } == (symbol == "absent" ? [] : [symbol]))
    let presentation = staffPresentation(prepared)
    #expect(Set(presentation.notationLayout.items.map(\.staffNumber)) == [1, 2])
    #expect(Set(presentation.viewportLayout.header.clefs.keys) == [1, 2])
    #expect(Set(presentation.viewportLayout.header.keys.keys) == [1, 2])
    #expect(Set(presentation.viewportLayout.header.meters.keys) == [1, 2])
    let raster = try captureStaffProduct(presentation, name: name)
    let red = try #require(raster.redPixels.map(\.1).min())
    let blue = try #require(raster.bluePixels.map(\.1).min())
    #expect(blue > red + 28)
}

@MainActor
@Test(arguments: [false, true], [false, true])
func staffLayoutProductRestoresPerStaffVisibility(reservesSpace: Bool, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let first = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)<staff-details><staff-size scaling=\"100\">75</staff-size></staff-details></attributes>" + staffNotes(4)
    let hidden = "<attributes><staff-details number=\"3\" print-object=\"no\" print-spacing=\"\(reservesSpace ? "yes" : "no")\"/></attributes>" + staffNotes(4)
    let restored = "<attributes><staff-details number=\"3\" print-object=\"yes\"/></attributes>" + staffNotes(4)
    let name = "product-visibility-\(reservesSpace ? "reserved" : "collapsed")-\(timewise ? "timewise" : "partwise")"
    let prepared = try await prepareStaffProduct(staffDocument([first, hidden, restored], timewise: timewise), name: name)
    let measures = prepared.scoreContext.sourceScore.measures
    let layout = prepared.notationProjection.staffLayout
    for staff in 1...4 {
        #expect(layout.definition(staffNumber: staff, atTick: 0)?.staffSizePercent == (staff == 1 ? 75 : nil),
            "An unnumbered staff-details declaration applies to source staff one only")
    }
    #expect(layout.definition(staffNumber: 3, atTick: measures[1].startTick)?.isVisible == false)
    #expect(layout.definition(staffNumber: 3, atTick: measures[1].startTick)?.reservesSpace == reservesSpace)
    #expect(layout.definition(staffNumber: 3, atTick: measures[2].startTick)?.isVisible == true)
    for (index, measure) in measures.enumerated() {
        let value = staffPresentation(prepared, tick: measure.startTick, width: 1600)
        _ = try captureStaffProduct(value, name: name + "-m\(index + 1)")
        let items = value.notationLayout.items.filter { $0.tick >= measure.startTick && $0.tick < measure.endTick }
        #expect(Set(items.map(\.staffNumber)) == (index == 1 ? [1, 2, 4] : [1, 2, 3, 4]))
        let frame = value.viewportLayout.staffGeometry.frame(atTick: measure.startTick)
        #expect(frame.staff(1).dimensions.staffScale == 0.75)
        #expect(frame.staff(2).dimensions.staffScale == 1 && frame.staff(4).dimensions.staffScale == 1)
        if index == 1 && !reservesSpace {
            #expect(frame.staff(4).top == frame.staff(3).top)
        } else {
            #expect(frame.staff(4).top > frame.staff(3).bottom)
        }
    }
}


@MainActor
@Test(arguments: ["yes", "no", "Mensurstrich"], [false, true])
func staffLayoutProductGroupBarlinesHaveTheirWrittenRange(kind: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    var xml = splitStaffDocument(symbol: "bracket", timewise: timewise, reversed: false)
    xml = xml.replacingOccurrences(of: "<group-symbol>bracket</group-symbol>",
        with: "<group-symbol>bracket</group-symbol><group-barline>\(kind)</group-barline>")
    xml = xml.replacingOccurrences(of: " color=\"#FF0000\"", with: "")
    xml = xml.replacingOccurrences(of: "</note>",
        with: "</note><barline location=\"right\"><bar-style color=\"#FF0000\">regular</bar-style></barline>")
    let name = "product-group-barline-\(kind)-\(timewise)"
    let prepared = try await prepareStaffProduct(xml, name: name)
    let presentation = staffPresentation(prepared)
    let raster = try captureStaffProduct(presentation, name: name)
    let end = try #require(presentation.notationLayout.barlines.max { $0.tick < $1.tick })
    let layout = presentation.viewportLayout
    let x = layout.xPosition(end.xPosition, clamped: false)
    let frame = layout.staffGeometry.frame(atTick: end.tick)
    let offset = layout.canvasYOffset
    func red(at y: CGFloat) -> Bool {
        raster.redPixels.contains { abs(CGFloat($0.0) + 0.5 - x) <= 2 && abs(CGFloat($0.1) + 0.5 - y - offset) <= 2 }
    }
    #expect(red(at: (frame.staff(1).bottom + frame.staff(2).top) / 2) == (kind != "no"))
    #expect(red(at: (frame.staff(1).top + frame.staff(1).bottom) / 2) == (kind != "Mensurstrich"))
    #expect(red(at: (frame.staff(2).top + frame.staff(2).bottom) / 2) == (kind != "Mensurstrich"))
}

@Test(arguments: [false, true])
func staffLayoutAdmissionRejectsBeforeDerivedAllocation(timewise: Bool) async throws {
    let prefix = "<attributes><divisions>1</divisions><staves>"
    let suffix = "</staves></attributes>" + staffNotes(1, colored: false)
    let xml = staffDocument([prefix + String(Int.max) + suffix], timewise: timewise)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let counts = source.writtenAttributes.compactMap { attribute -> Int? in
        if case let .staves(count) = attribute.content { return count }; return nil
    }
    #expect(counts == [Int.max])
    #expect(throws: ScoreStaffLayoutPreparationError.storageSizeNotRepresentable) {
        _ = try MusicXMLDisplayStaves(score: source)
    }
    await #expect(throws: ScoreStaffLayoutPreparationError.storageSizeNotRepresentable) {
        _ = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "03030303-0404-4545-8989-010101010101")!, parsedScore: source, options: .written)
    }
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
        .parse(data: Data(staffDocument([prefix + "4" + suffix], timewise: timewise).utf8))
    do {
        _ = try MusicXMLDisplayStaves(score: control, storageCeiling: 0)
        Issue.record("Derived staff payload must be rejected before allocation when no native memory is available")
    } catch let error as ScoreStaffLayoutPreparationError {
        guard case let .insufficientNativeMemory(minimum, ceiling) = error else { throw error }
        #expect(minimum > 0 && ceiling == 0)
    }
    let mapping = try MusicXMLDisplayStaves(score: control)
    #expect(mapping.sourceStaffNumbers["P1"] == [1, 2, 3, 4])
    #expect(throws: ScoreStaffLayoutPreparationError.unmappedScope(partID: "P1", staff: 5)) {
        _ = try mapping.display("P1", 5)
    }
    #expect(throws: ScoreStaffLayoutPreparationError.unmappedScope(partID: "Other", staff: 1)) {
        _ = try mapping.display("Other", 1)
    }
    #expect(throws: ScoreStaffLayoutPreparationError.storageSizeNotRepresentable) {
        try MusicXMLDisplayStaves.admitStorage(staffCount: Int.max, ceiling: UInt64.max)
    }
    print("STAFF_ADMISSION|timewise=\(timewise)|nativeCeiling=\(MusicXMLDisplayStaves.nativeStorageCeiling())|sourceCount=\(counts)")
}

@MainActor
@Test(arguments: ["left-2", "left-4", "right-2", "right-4", "both-2", "both-4"], [false, true])
func staffLayoutChangingGroupUsesEachBarlinesDeclaredSide(kind: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let before = kind.hasSuffix("2") ? 2 : 4
    let after = before == 2 ? 4 : 2
    let hasLeft = kind.hasPrefix("left") || kind.hasPrefix("both")
    let hasRight = kind.hasPrefix("right") || kind.hasPrefix("both")
    func attributes(_ count: Int) -> String {
        "<attributes><divisions>1</divisions><staves>\(count)</staves>" +
            (1...count).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined() + "</attributes>"
    }
    let right = hasRight ? "<barline location=\"right\"><bar-style color=\"#FF0000\">light-heavy</bar-style><repeat direction=\"backward\"/></barline>" : ""
    let left = hasLeft ? "<barline location=\"left\"><bar-style color=\"#FF0000\">heavy-light</bar-style><repeat direction=\"forward\"/></barline>" : ""
    let xml = staffDocument([attributes(before) + staffNotes(before, colored: false) + right,
        attributes(after) + left + staffNotes(after, colored: false)], timewise: timewise)
    let name = "barline-side-\(kind)-\(timewise)"
    let prepared = try await prepareStaffProduct(xml, name: name)
    let tick = try #require(prepared.scoreContext.sourceScore.measures.last?.startTick)
    let presentation = staffPresentation(prepared, tick: tick, width: 1600)
    let values = presentation.notationLayout.barlines.filter { $0.tick == tick && $0.appearance.layers.contains { $0.argb == 0xFFFF0000 } }
    if hasLeft {
        #expect(values.contains { $0.appearance.forward && $0.staffNumbers == Array(1...after) && $0.connection == .yes })
    }
    if hasRight {
        #expect(values.contains { $0.appearance.backward && $0.staffNumbers == Array(1...before) && $0.connection == .yes })
    }
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(!raster.redPixels.isEmpty)
    if hasLeft && after == 4 {
        let frame = presentation.viewportLayout.staffGeometry.frame(atTick: tick)
        let gap = (frame.staff(2).bottom + frame.staff(3).top) / 2 + presentation.viewportLayout.canvasYOffset
        let bar = try #require(values.first)
        let x = presentation.viewportLayout.xPosition(bar.xPosition, clamped: false)
        #expect(raster.redPixels.contains { abs(CGFloat($0.0) + 0.5 - x) < 12 && abs(CGFloat($0.1) + 0.5 - gap) < 2 },
            "The actual left repeat must connect the newly declared third and fourth staves")
    }
}

@Test(arguments: [false, true])
func staffLayoutSparseReferencesDoNotDeclareMissingStaffNumbers(timewise: Bool) async throws {
    let body = "<attributes><divisions>1</divisions><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"6\"><sign>F</sign><line>4</line></clef></attributes>" +
        "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note>" +
        "<backup><duration>4</duration></backup><note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>whole</type><staff>6</staff></note>"
    let prepared = try await prepareStaffProduct(staffDocument([body], timewise: timewise), name: "sparse-staff-\(timewise)")
    let source = prepared.scoreContext.sourceScore
    let mapping = try MusicXMLDisplayStaves(score: source)
    #expect(mapping.sourceStaffNumbers["P1"] == [1, 2, 6])
    #expect(mapping.scopes.count == 3)
    #expect(mapping.scopes[3]?.staff == 6)
    let layout = prepared.notationProjection.staffLayout
    #expect(layout.staves.count == 3)
    #expect(layout.definition(staffNumber: 3, atTick: 0)?.isPresent == false)
    #expect(source.notes.map { $0.staff } == [1, 6])
    #expect(prepared.notationProjection.sourceNotes.count == 2)
    #expect(prepared.performancePlan.noteEvents.count == 2)
}

@Test(arguments: [false, true])
func staffLayoutEmptyMeasureDeclarationsReachTheNextMeasure(timewise: Bool) async throws {
    let first = "<attributes><divisions>1</divisions><staves>4</staves><staff-details number=\"3\"><staff-size>75</staff-size></staff-details></attributes>"
    let prepared = try await prepareStaffProduct(staffDocument([first, staffNotes(4)], timewise: timewise), name: "empty-measure-\(timewise)")
    let source = prepared.scoreContext.sourceScore
    let timeline = try MusicXMLStaffLayoutTimeline(measures: source.measures, attributes: source.writtenAttributes, notes: source.notes)
    let second = try #require(source.measures.last)
    #expect(source.measures.first?.startTick == source.measures.first?.endTick)
    #expect(timeline.spans[second.sourceMeasureID]?.first?.staffCount == 4)
    #expect(timeline.definition(measure: second.sourceMeasureID, offset: 0, staff: 3).staffSizePercent == 75)
    #expect(prepared.notationProjection.staffLayout.definition(staffNumber: 4, atTick: second.startTick)?.isPresent == true)
}

private func groupLexicalValue(_ label: String, canonical: String) -> String {
    switch label {
    case "normal": canonical
    case "space": " " + canonical + " "
    case "tab": "\t" + canonical + "\t"
    case "newline": "\n" + canonical + "\n"
    case "case": canonical.uppercased()
    case "nbsp": "\u{00A0}" + canonical + "\u{00A0}"
    default: ""
    }
}

@Test(arguments: ["normal", "space", "tab", "newline", "case", "nbsp", "empty"],
      ["symbol-partwise", "symbol-timewise", "barline-partwise", "barline-timewise"])
func staffLayoutGroupValuesFollowXSDStringLexicalSpace(label: String, mode: String) async throws {
    let symbol = mode.hasPrefix("symbol")
    let element = symbol ? "group-symbol" : "group-barline"
    let canonical = symbol ? "brace" : "yes"
    let raw = groupLexicalValue(label, canonical: canonical)
    let child = "<\(element)>\(raw)</\(element)>"
    let xml = splitStaffDocument(symbol: "brace", timewise: mode.hasSuffix("timewise"), reversed: false)
        .replacingOccurrences(of: "<group-symbol>brace</group-symbol>",
            with: symbol ? child : "<group-symbol>brace</group-symbol>" + child)
    let prepared = try await prepareStaffProduct(xml, name: "group-lexical-\(mode)-\(label)")
    let source = prepared.scoreContext.sourceScore
    let group = try #require(source.partGroups.first)
    #expect(group.start.element.children.first { $0.name == element }?.text == raw)
    let valid = label == "normal"
    if symbol {
        #expect(group.start.symbol?.kind.rawValue == (valid ? canonical : nil))
    } else {
        #expect(group.start.barline?.rawValue == (valid ? canonical : nil))
    }
    let mapped = prepared.notationProjection.staffLayout.groups(atTick: 0)
    #expect(mapped.count == 1, "Invalid symbol and barline declarations keep their independent group identity and members")
    #expect(mapped.first?.memberPartIDs == ["R", "L"])
    #expect(mapped.first?.barline?.rawValue == (symbol || valid ? "yes" : nil))
    #expect(prepared.notationProjection.staffLayout.symbols(atTick: 0).map { $0.kind.rawValue }
        == (symbol && !valid ? [] : ["brace"]))
}

@Test(arguments: ["absent", "empty", "space", "tab", "normal", "nbsp"], [false, true])
func staffLayoutGroupNumberPreservesDeclaredEmptyTokens(label: String, timewise: Bool) async throws {
    let token = label == "normal" ? "7" : label == "nbsp" ? "\u{00A0}" : label == "tab" ? "\t" : label == "space" ? "  " : ""
    let attribute = label == "absent" ? "" : " number=\"\(token)\""
    let xml = splitStaffDocument(symbol: "brace", timewise: timewise, reversed: false)
        .replacingOccurrences(of: "<part-group type=\"start\" number=\"1\">", with: "<part-group type=\"start\"\(attribute)>")
        .replacingOccurrences(of: "<part-group type=\"stop\" number=\"1\"/>", with: "<part-group type=\"stop\"\(attribute)/>")
    let prepared = try await prepareStaffProduct(xml, name: "group-number-\(label)-\(timewise)")
    let expected = label == "absent" ? "1" : label == "normal" || label == "nbsp" ? token : ""
    let declarations = prepared.scoreContext.sourceScore.partGroupDeclarations
    #expect(declarations.count == 2)
    #expect(declarations.allSatisfy { $0.number == expected })
    #expect(prepared.scoreContext.sourceScore.partGroups.first?.start.number == expected)
}

@MainActor
@Test(arguments: [false, true])
func staffLayoutDoubleTremoloScaleFollowsTheActualCrossStaffStemEndpoint(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let attributes = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)" +
        "<staff-details number=\"3\"><staff-size scaling=\"50\">75</staff-size></staff-details>" +
        "<staff-details number=\"4\"><staff-size scaling=\"150\">100</staff-size></staff-details></attributes>"
    func chord(_ role: String) -> String {
        "<note color=\"#0000FF\"><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><stem>down</stem><staff>4</staff><notations><ornaments><tremolo type=\"\(role)\" color=\"#FF0000\">2</tremolo></ornaments></notations></note>" +
        "<note color=\"#0000FF\"><chord/><pitch><step>G</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><stem>down</stem><staff>3</staff></note>"
    }
    let name = "tremolo-cross-staff-chord-\(timewise)"
    let prepared = try await prepareStaffProduct(staffDocument([attributes + chord("start") + chord("stop")], timewise: timewise), name: name)
    let presentation = staffPresentation(prepared, width: 1600)
    let span = try #require(presentation.notationLayout.doubleTremolos.first)
    #expect(span.start.staffAnchor.staffNumbers == [4] && span.end.staffAnchor.staffNumbers == [4])
    #expect(span.scale == 1.5)
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
    #expect(prepared.notationProjection.sourceNotes.map { $0.staff } == [4, 3, 4, 3])
    #expect(prepared.performancePlan.noteEvents.count == 18, "The written two-stroke tremolo keeps its actual expanded playing events")
}

@MainActor
@Test(arguments: [false, true])
func staffLayoutInvertedNonArpeggiateEndpointsReserveBothPhysicalGapExtremes(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let attributes = "<print><staff-layout number=\"4\"><staff-distance>240</staff-distance></staff-layout></print>" +
        "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)" +
        "<staff-details number=\"3\"><staff-lines>3</staff-lines><staff-size scaling=\"100\">75</staff-size></staff-details></attributes>"
    func note(_ staff: Int, _ step: String, _ role: String, _ y: Int, _ relative: Int) -> String {
        "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>\(staff)</staff><notations><level parentheses=\"yes\" bracket=\"yes\">Edition</level><non-arpeggiate type=\"\(role)\" number=\"1\" color=\"#FF0000\" default-y=\"\(y)\" relative-y=\"\(relative)\"/></notations></note>"
    }
    let name = "non-arpeggiate-inverted-\(timewise)"
    let prepared = try await prepareStaffProduct(staffDocument([attributes + note(3, "G", "top", -600, -10) +
        "<backup><duration>4</duration></backup>" + note(4, "C", "bottom", 0, 10)], timewise: timewise), name: name)
    let presentation = staffPresentation(prepared, width: 1800)
    let mark = try #require(presentation.notationLayout.marks.first { $0.nonArpeggiateInk != nil })
    let ink = try #require(mark.nonArpeggiateInk)
    let layout = presentation.viewportLayout, frame = layout.staffGeometry.frame(atTick: mark.tick)
    let geometry = try #require(ink.geometry(staffBottom: { Double(frame.staff($0).bottom / layout.globalUnit) },
        collisionLevel: mark.collisionLevel))
    #expect(geometry.upperY > geometry.lowerY)
    let reserved = try #require(mark.verticalMarkHorizontalBounds)
    #expect(reserved.lowerBound <= geometry.bounds.minX && reserved.upperBound >= geometry.bounds.maxX)
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(!raster.redPixels.isEmpty)
    print("STAFF_INVERTED_BRACKET|\(name)|actual=\(geometry.bounds.minX)...\(geometry.bounds.maxX)|reserved=\(reserved)")
}

@MainActor
@Test(arguments: ["arpeggio", "non-arpeggiate"], ["parentheses", "bracket", "both"])
func staffLayoutEditorialVerticalSignsReserveTheirActualFrame(family: String, enclosure: String) async throws {
    try PianoNotationFont.register()
    for timewise in [false, true] {
        let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
        let attributes = "<print><staff-layout number=\"4\"><staff-distance>240</staff-distance></staff-layout></print>" +
            "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)" +
            "<staff-details number=\"3\"><staff-lines>3</staff-lines><staff-size scaling=\"100\">75</staff-size></staff-details>" +
            "<staff-details number=\"4\"><staff-size scaling=\"100\">900</staff-size></staff-details></attributes>"
        let level = "<level \(enclosure == "both" ? "parentheses=\"yes\" bracket=\"yes\"" : "\(enclosure)=\"yes\"")>Editorial</level>"
        func note(_ staff: Int, _ step: String, _ role: String) -> String {
            let sign = family == "arpeggio" ? "<arpeggiate number=\"1\" color=\"#FF0000\"/>" :
                "<non-arpeggiate type=\"\(role)\" number=\"1\" color=\"#FF0000\"/>"
            let lyric = staff == 3 ? "<lyric number=\"1\"><text>first lyric row</text></lyric><lyric number=\"2\"><text>second lyric row</text></lyric>" : ""
            return "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>\(staff)</staff><notations>\(level)\(sign)</notations>\(lyric)</note>"
        }
        let name = "editorial-vertical-\(family)-\(enclosure)-\(timewise)"
        let prepared = try await prepareStaffProduct(staffDocument([attributes + note(3, "G", "top") +
            "<backup><duration>4</duration></backup>" + note(4, "C", "bottom")], timewise: timewise), name: name)
        let projection = prepared.writtenNotationProjection
        let distances = try #require(projection.printLayout.measures.values.first).system.staffDistances
        #expect(distances == [4: 24])
        let natural = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection,
            measureSpans: prepared.writtenMeasureSpans, usesWrittenPrintLayout: true))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1800, height: 600), lineSpacing: 14, prepared: natural, overlay: .empty,
            context: prepared.attributeTimeline.map { .init(attributeTimeline: $0, atTick: 0) },
            focusedHand: nil, scrollTick: 0, writtenStaffDistances: distances)
        let mark = try #require(presentation.notationLayout.marks.first { $0.arpeggioInk != nil || $0.nonArpeggiateInk != nil })
        let layout = presentation.viewportLayout, frame = layout.staffGeometry.frame(atTick: mark.tick)
        let actual = try #require(mark.verticalMarkBounds(staffBottom: { Double(frame.staff($0).bottom / layout.globalUnit) }))
        let reserved = try #require(mark.verticalMarkHorizontalBounds)
        #expect(reserved.lowerBound <= actual.minX && reserved.upperBound >= actual.maxX,
            "Written staff distance, actual 900% staff height, and editorial outlines must fit the measured horizontal reservation")
        let raster = try captureStaffProduct(presentation, name: name)
        #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
        print("STAFF_VERTICAL_ENCLOSURE|\(name)|actual=\(actual.minX)...\(actual.maxX)|reserved=\(reserved)|height=\(actual.height)")
    }
}

private func arpeggioTransverseDocument(staffSize: Int, timewise: Bool, direction: String,
                                        upperSize: Int, lowerSize: Int) -> String {
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let attributes = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)" +
        "<staff-details number=\"3\"><staff-lines>3</staff-lines><staff-size scaling=\"\(upperSize)\">75</staff-size></staff-details>" +
        "<staff-details number=\"4\"><staff-size scaling=\"\(lowerSize)\">\(staffSize)</staff-size></staff-details></attributes>"
    let writtenDirection = direction == "none" ? "" : " direction=\"\(direction)\""
    func note(_ staff: Int, _ step: String) -> String {
        "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>\(staff)</staff><notations><arpeggiate number=\"1\" color=\"#FF0000\"\(writtenDirection)/></notations></note>"
    }
    return staffDocument([attributes + note(3, "G") + "<backup><duration>4</duration></backup>" + note(4, "C")],
                         timewise: timewise)
}

@MainActor
@Test(arguments: [false, true])
func staffLayoutArpeggioSizesPreserveEverySourceOccurrenceAndPerformanceEvent(timewise: Bool) async throws {
    var directionEventIDs: Set<ScorePerformanceNoteEventID>?
    for direction in ["none", "up", "down"] {
        var reference: PreparedScorePerformance?
        for staffSize in [100, 900] {
            for (upperSize, lowerSize) in [(50, 150), (100, 100), (150, 50)] {
                let name = "arpeggio-transverse-\(staffSize)-\(timewise)-\(direction)-\(upperSize)-\(lowerSize)"
                let xml = arpeggioTransverseDocument(staffSize: staffSize, timewise: timewise,
                    direction: direction, upperSize: upperSize, lowerSize: lowerSize)
                let prepared = try await prepareStaffProduct(xml, name: name)
                let sourceByID = Dictionary(uniqueKeysWithValues: prepared.notationProjection.sourceNotes.map { ($0.id, $0) })
                let occurrenceByID = Dictionary(uniqueKeysWithValues: prepared.notationProjection.performedOccurrences.map { ($0.id, $0) })
                let eventByID = Dictionary(uniqueKeysWithValues: prepared.performancePlan.noteEvents.map { ($0.id, $0) })
                if let reference {
                    #expect(sourceByID == Dictionary(uniqueKeysWithValues: reference.notationProjection.sourceNotes.map { ($0.id, $0) }))
                    #expect(occurrenceByID == Dictionary(uniqueKeysWithValues: reference.notationProjection.performedOccurrences.map { ($0.id, $0) }))
                    #expect(eventByID == Dictionary(uniqueKeysWithValues: reference.performancePlan.noteEvents.map { ($0.id, $0) }))
                } else { reference = prepared }
                let ids = Set(eventByID.keys)
                if let directionEventIDs { #expect(ids == directionEventIDs) }
                else { directionEventIDs = ids }
                print("STAFF_ARPEGGIO_FACTS|\(name)|sources=\(sourceByID.count)|occurrences=\(occurrenceByID.count)|events=\(eventByID.count)")
            }
        }
    }
}

@MainActor
@Test(arguments: [100, 900], [false, true])
func staffLayoutArpeggioTransverseSizeDoesNotGrowWithThePhysicalStaffSpan(staffSize: Int, timewise: Bool) async throws {
    try PianoNotationFont.register()
    var sourceIDs: [ScoreSourceNoteID]?
    var eventIDs: Set<ScorePerformanceNoteEventID>?
    for direction in ["none", "up", "down"] {
        var referencePlan: ScorePerformancePlan?
        let token: GrandStaffGlyphToken = direction == "up" ? .arpeggiatoUp : direction == "down" ? .arpeggiatoDown : .arpeggiato
        for (upperSize, lowerSize) in [(50, 150), (100, 100), (150, 50)] {
            let upperScale = Double(upperSize) / 100, lowerScale = Double(lowerSize) / 100
            let name = "arpeggio-transverse-\(staffSize)-\(timewise)-\(direction)-\(upperSize)-\(lowerSize)"
            let prepared = try await prepareStaffProduct(arpeggioTransverseDocument(staffSize: staffSize,
                timewise: timewise, direction: direction, upperSize: upperSize, lowerSize: lowerSize), name: name)
            if let referencePlan { #expect(prepared.performancePlan.noteEvents == referencePlan.noteEvents) }
            else { referencePlan = prepared.performancePlan }
            let source = prepared.notationProjection.sourceNotes.map(\.id)
            let events = Set(prepared.performancePlan.noteEvents.map(\.id))
            if let sourceIDs, let eventIDs { #expect(source == sourceIDs && events == eventIDs) }
            else { sourceIDs = source; eventIDs = events }
            let presentation = staffPresentation(prepared, width: 1600)
            let mark = try #require(presentation.notationLayout.marks.first { $0.arpeggioInk != nil })
            #expect(mark.kind == .arpeggio(token))
            let ink = try #require(mark.arpeggioInk)
            let layout = presentation.viewportLayout, frame = layout.staffGeometry.frame(atTick: mark.tick)
            let geometry = try #require(ink.geometry(staffBottom: { Double(frame.staff($0).bottom / layout.globalUnit) }))
            let sourceWidth = try #require(layout.engravingMetrics.bounds(for: token)).width * upperScale
            #expect(abs(geometry.bounds.width - sourceWidth) < 0.0000001,
                "Physical span changes the sign length; its owning written notation size controls transverse ink")
            let raster = try captureStaffProduct(presentation, name: name)
            let expected = try expectedVerticalSignSupport(mark, presentation: presentation, raster: raster,
                upper: 0.75 + 0.5 * upperScale, lower: -Double(staffSize) / 100 - 0.5 * lowerScale,
                notationScale: upperScale, token: token)
            let actual = Set(raster.redPixels.map { $0.1 * raster.width + $0.0 })
            #expect(actual.symmetricDifference(expected).isEmpty, "Independent native support missing=\(expected.subtracting(actual).count), extra=\(actual.subtracting(expected).count)")
            print("STAFF_ARPEGGIO_TRANSVERSE|\(name)|physicalWidth=\(geometry.bounds.width)|sourceWidth=\(sourceWidth)")
        }
    }
}

@MainActor
@Test(arguments: ["arpeggio", "non-arpeggiate"], [50, 100, 150])
func staffLayoutProductVerticalSignsUsePhysicalStaffAndGlobalOffsets(family: String, notation: Int) async throws {
    try PianoNotationFont.register()
    let ratio = Double(notation) / 100
    for timewise in [false, true] {
        var centers: [String: Double] = [:]
        for control in ["automatic", "default", "relative"] {
            let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
            let attributes = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)" +
                "<staff-details number=\"3\"><staff-lines>3</staff-lines><staff-size scaling=\"\(notation)\">75</staff-size></staff-details>" +
                "<staff-details number=\"4\"><staff-lines>5</staff-lines><staff-size scaling=\"\(notation)\">125</staff-size></staff-details></attributes>"
            let written = control == "automatic" ? "" : " default-y=\"0\" relative-y=\"\(control == "relative" ? 10 : 0)\""
            func note(staff: Int, step: String, role: String) -> String {
                let sign = family == "arpeggio" ? "<arpeggiate number=\"1\" color=\"#FF0000\"\(written)/>"
                    : "<non-arpeggiate type=\"\(role)\" number=\"1\" color=\"#FF0000\"\(written)/>"
                return "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>whole</type><staff>\(staff)</staff><notations>\(sign)</notations></note>"
            }
            let body = attributes + note(staff: 3, step: "G", role: "top") + "<backup><duration>4</duration></backup>" + note(staff: 4, step: "C", role: "bottom")
            let name = "vertical-\(family)-\(notation)-\(timewise)-\(control)"
            let prepared = try await prepareStaffProduct(staffDocument([body], timewise: timewise), name: name)
            let presentation = staffPresentation(prepared, width: 1600)
            let mark = try #require(presentation.notationLayout.marks.first { $0.arpeggioInk != nil || $0.nonArpeggiateInk != nil })
            let upper = try #require(mark.arpeggioInk?.upper.yStaffSpaces ?? mark.nonArpeggiateInk?.upper.yStaffSpaces)
            let lower = try #require(mark.arpeggioInk?.lower.yStaffSpaces ?? mark.nonArpeggiateInk?.lower.yStaffSpaces)
            let clearance = family == "arpeggio" ? 0.5 : 0.45
            // Source facts: G4 lies on line 2, one 0.75-space interval above the
            // bottom of the 3-line staff. C4 is 1.25 spaces below staff 4.
            let expectedUpper = control == "automatic" ? 0.75 + clearance * ratio : 1.5 + (control == "relative" ? 1 : 0)
            let expectedLower = control == "automatic" ? -1.25 - clearance * ratio : 5 + (control == "relative" ? 1 : 0)
            #expect(abs(upper - expectedUpper) < 0.0000001)
            #expect(abs(lower - expectedLower) < 0.0000001)
            let raster = try captureStaffProduct(presentation, name: name)
            let red = raster.redPixels, blue = raster.bluePixels
            let expected = try expectedVerticalSignSupport(mark, presentation: presentation, raster: raster,
                upper: expectedUpper, lower: expectedLower, notationScale: ratio)
            let actual = Set(red.map { $0.1 * raster.width + $0.0 })
            #expect(actual.symmetricDifference(expected).isEmpty, "\(name): independent native support missing=\(expected.subtracting(actual).count), extra=\(actual.subtracting(expected).count)")
            let redTop = try #require(red.map(\.1).min()), redBottom = try #require(red.map(\.1).max())
            let blueTop = try #require(blue.map(\.1).min()), blueBottom = try #require(blue.map(\.1).max())
            centers[control] = Double(redTop + redBottom - blueTop - blueBottom) / 2
            print("STAFF_VERTICAL|\(name)|upper=\(upper)|lower=\(lower)|red=\(redTop)...\(redBottom)|blue=\(blueTop)...\(blueBottom)")
            #expect(prepared.notationProjection.sourceNotes.map { $0.staff } == [3, 4])
            #expect(prepared.performancePlan.noteEvents.count == 2)
        }
        #expect(try #require(centers["relative"]) - #require(centers["default"]) == -14)
    }
}

@MainActor
@Test(arguments: [50, 100, 150], [false, true])
func staffLayoutProductDoubleTremoloRetainsThirdAndFourthStaffGeometry(notation: Int, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let attributes = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)<staff-details number=\"3\"><staff-lines>3</staff-lines><staff-size scaling=\"\(notation)\">75</staff-size></staff-details><staff-details number=\"4\"><staff-lines>5</staff-lines><staff-size scaling=\"\(notation)\">100</staff-size></staff-details></attributes>"
    func note(staff: Int, role: String) -> String {
        "<note color=\"#0000FF\"><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><stem>up</stem><staff>\(staff)</staff><notations><ornaments><tremolo type=\"\(role)\" color=\"#FF0000\">2</tremolo></ornaments></notations></note>"
    }
    let name = "product-double-tremolo-\(notation)-\(timewise)"
    let prepared = try await prepareStaffProduct(staffDocument([attributes + note(staff: 3, role: "start") + note(staff: 4, role: "stop")], timewise: timewise), name: name)
    let presentation = staffPresentation(prepared)
    let raster = try captureStaffProduct(presentation, name: name)
    let span = try #require(presentation.notationLayout.doubleTremolos.first)
    #expect(span.start.staffAnchor.staffNumbers == [3] && span.end.staffAnchor.staffNumbers == [4])
    let metrics = presentation.viewportLayout.engravingMetrics
    let scale = Double(notation) / 100
    let clearance = (0.85 + (metrics.beamSpacing + metrics.beamThickness) / 2) * scale
    // C4 is one physical space below a G-clef staff's bottom. These are source
    // facts: staff 3 has two 0.75-space intervals, staff 4 four 1-space intervals.
    #expect(abs(span.start.y - (2.25 - clearance)) < 0.0000001)
    #expect(abs(span.end.y - (5 - clearance)) < 0.0000001)
    #expect(abs(span.scale - scale) < 0.0000001)
    #expect(!raster.bluePixels.isEmpty && !raster.redPixels.isEmpty)
    let geometry = presentation.viewportLayout.staffGeometry
    let top: (GrandStaffStaffAnchor) -> Double = { anchor in
        Double(geometry.topY(atNormalizedX: 0, staffAnchor: anchor) / geometry.unit)
    }
    let full = span.geometry(topY: top)
    let clipped = try #require(span.positioned(lower: span.start.x + (span.end.x - span.start.x) / 3,
        upper: span.start.x + 2 * (span.end.x - span.start.x) / 3, origin: 5, retainEndpoints: false))
    let part = clipped.geometry(topY: top)
    #expect(abs(full.slope - part.slope) < 0.0000001)
    #expect(full.startStemExtension == part.startStemExtension && full.endStemExtension == part.endStemExtension)
}

@MainActor
@Test(arguments: ["pedal-above", "pedal-below", "bracket-above", "bracket-below", "dashes-above", "dashes-below"], [false, true])
func staffLayoutBareDirectionLinesFollowActualEndpointStaffHeight(kind: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    let family = String(kind.split(separator: "-")[0]), below = kind.hasSuffix("below")
    let expected = below ? [5.2, 12.2] : [-4.2, -4.2]
    func document(explicit: Bool) -> String {
        func direction(_ role: String, index: Int) -> String {
            let position = explicit ? " default-y=\"\(-10 * expected[index])\"" : ""
            let options = family == "pedal" ? " line=\"yes\" sign=\"no\"" : family == "bracket" ? " line-end=\"none\"" : ""
            return "<direction placement=\"\(below ? "below" : "above")\"><direction-type><\(family) type=\"\(role)\" number=\"1\" color=\"#FF0000\"\(options)\(position)/></direction-type><staff>3</staff></direction>"
        }
        let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
        let note = "<note color=\"#0000FF\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>3</staff></note>"
        let first = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)<staff-details number=\"3\"><staff-lines>5</staff-lines><staff-size scaling=\"50\">75</staff-size></staff-details></attributes>" + direction("start", index: 0) + note
        let second = "<attributes><staff-details number=\"3\"><staff-lines>9</staff-lines><staff-size scaling=\"150\">125</staff-size></staff-details></attributes>" + direction("stop", index: 1) + note
        let third = "<attributes><staff-details number=\"3\"><staff-lines>5</staff-lines><staff-size scaling=\"100\">100</staff-size></staff-details></attributes>" + note
        return staffDocument([first, second, third], timewise: timewise)
    }
    let name = "bare-direction-\(kind)-\(timewise)"
    let automatic = try await prepareStaffProduct(document(explicit: false), name: name + "-automatic")
    let literal = try await prepareStaffProduct(document(explicit: true), name: name + "-literal")
    #expect(automatic.performancePlan.noteEvents == literal.performancePlan.noteEvents)
    #expect(automatic.notationProjection.sourceNotes == literal.notationProjection.sourceNotes)
    #expect(automatic.notationProjection.performedOccurrences == literal.notationProjection.performedOccurrences)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: automatic.notationProjection, measureSpans: automatic.measureSpans))
    #expect(prepared.directionLines.count == 1)
    let body = try #require(prepared.directionLines.first?.body)
    #expect(abs(body.start.y - expected[0]) < 1e-9)
    #expect(abs(body.end.y - expected[1]) < 1e-9)
    #expect(body.start.staffAnchor.staffNumbers == [3] && body.end.staffAnchor.staffNumbers == [3])
    let actualImage = try captureStaffProduct(staffPresentation(automatic), name: name + "-automatic")
    let expectedImage = try captureStaffProduct(staffPresentation(literal), name: name + "-literal")
    #expect(!actualImage.redPixels.isEmpty && !actualImage.bluePixels.isEmpty)
    let samePixels = actualImage.width == expectedImage.width && actualImage.height == expectedImage.height && actualImage.bytes == expectedImage.bytes
    #expect(samePixels, "Bare line anchors must match literal MusicXML tenths at each real staff height")
    print("STAFF_BARE_DIRECTION|\(name)|y=\(body.start.y),\(body.end.y)|expected=\(expected)|equal=\(samePixels)")
}

@MainActor
@Test(arguments: [false, true])
func staffLayoutBarlineContinuationInheritsActualOwningStaffHeight(timewise: Bool) async throws {
    try PianoNotationFont.register()
    func document(explicit: Bool) -> String {
        let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
        func note(_ role: String) -> String {
            "<note color=\"#0000FF\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>3</staff><notations><ornaments><wavy-line type=\"\(role)\" number=\"1\" placement=\"below\" default-y=\"-115\" color=\"#FF0000\"/></ornaments></notations></note>"
        }
        let barlinePosition = explicit ? " default-y=\"-115\"" : ""
        let first = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)<staff-details number=\"3\"><staff-lines>9</staff-lines><staff-size>125</staff-size></staff-details></attributes>" + note("start") + "<barline location=\"right\"><wavy-line type=\"continue\" number=\"1\" placement=\"below\" color=\"#FF0000\"\(barlinePosition)/></barline>"
        let second = "<note><rest/><duration>1</duration><type>quarter</type><staff>3</staff></note>" + note("stop")
        return staffDocument([first, second], timewise: timewise)
    }
    let name = "barline-continuation-height-\(timewise)"
    let automatic = try await prepareStaffProduct(document(explicit: false), name: name + "-automatic")
    let literal = try await prepareStaffProduct(document(explicit: true), name: name + "-literal")
    #expect(automatic.performancePlan.noteEvents == literal.performancePlan.noteEvents)
    #expect(automatic.notationProjection.sourceNotes == literal.notationProjection.sourceNotes)
    #expect(automatic.notationProjection.performedOccurrences == literal.notationProjection.performedOccurrences)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: automatic.notationProjection, measureSpans: automatic.measureSpans))
    #expect(prepared.noteLines.count == 2)
    let before = try #require(prepared.noteLines.first), after = try #require(prepared.noteLines.last)
    #expect(before.end.staffAnchor.staffNumbers == [3] && after.start.staffAnchor.staffNumbers == [3], "A barline continuation belongs to its paired note line's staff")
    #expect(abs(before.end.y - 11.5) < 1e-9 && abs(after.start.y - 11.5) < 1e-9)
    let actualImage = try captureStaffProduct(staffPresentation(automatic), name: name + "-automatic")
    let expectedImage = try captureStaffProduct(staffPresentation(literal), name: name + "-literal")
    #expect(!actualImage.redPixels.isEmpty && !actualImage.bluePixels.isEmpty)
    let samePixels = actualImage.width == expectedImage.width && actualImage.height == expectedImage.height && actualImage.bytes == expectedImage.bytes
    #expect(samePixels, "Continuation ink must clear the actual third staff exactly as explicit source coordinates do")
    print("STAFF_BARLINE_CONTINUATION|\(name)|staff=\(before.end.staffAnchor.staffNumbers)|y=\(before.end.y)|equal=\(samePixels)")
}

@MainActor
@Test(arguments: ["right", "left"], [false, true])
func staffLayoutBarlineContinuationKeepsItsMeasureSideAcrossAttributeRestore(side: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    func document(literal: Bool) -> String {
        let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
        func note(_ role: String, y: Int) -> String {
            "<note color=\"#0000FF\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>3</staff><notations><ornaments><wavy-line type=\"\(role)\" number=\"1\" placement=\"below\" default-y=\"\(y)\" color=\"#FF0000\"/></ornaments></notations></note>"
        }
        // In measure two staff 2 grows from 4 to 8 spaces, shifting staff 3's
        // top down by exactly 4 spaces. A literal left-boundary control at -75
        // therefore denotes the same global point as the right boundary's -115.
        let location = literal ? "left" : side
        let position = literal ? " default-y=\"\(side == "right" ? -75 : -45)\"" : ""
        let boundary = "<barline location=\"\(location)\"><wavy-line type=\"continue\" number=\"1\" placement=\"below\" color=\"#FF0000\"\(position)/></barline>"
        let first = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)<staff-details number=\"3\"><staff-lines>9</staff-lines><staff-size>125</staff-size></staff-details></attributes>" + note("start", y: -115) + (location == "right" ? boundary : "")
        let second = "<attributes><staff-details number=\"2\"><staff-lines>9</staff-lines></staff-details><staff-details number=\"3\"><staff-lines>5</staff-lines><staff-size>75</staff-size></staff-details></attributes>" + (location == "left" ? boundary : "") + "<note><rest/><duration>1</duration><type>quarter</type><staff>3</staff></note>" + note("stop", y: -45)
        return staffDocument([first, second], timewise: timewise)
    }
    let name = "barline-continuation-side-\(side)-\(timewise)"
    let automatic = try await prepareStaffProduct(document(literal: false), name: name + "-automatic")
    let literal = try await prepareStaffProduct(document(literal: true), name: name + "-literal")
    #expect(automatic.performancePlan.noteEvents == literal.performancePlan.noteEvents)
    #expect(automatic.notationProjection.sourceNotes == literal.notationProjection.sourceNotes)
    #expect(automatic.notationProjection.performedOccurrences == literal.notationProjection.performedOccurrences)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: automatic.notationProjection, measureSpans: automatic.measureSpans))
    #expect(prepared.noteLines.count == 2)
    let before = try #require(prepared.noteLines.first)
    let expectedY = side == "right" ? 11.5 : 4.5
    #expect(abs(before.end.y - expectedY) < 1e-9)
    let presentation = staffPresentation(automatic)
    let geometry = presentation.viewportLayout.staffGeometry
    let tick = try #require(automatic.measureSpans.first?.endTick)
    let expectedTop = geometry.frame(atTick: side == "right" ? 0 : tick).staff(3).top
    #expect(abs(geometry.topY(atNormalizedX: 0, staffAnchor: before.end.staffAnchor) - expectedTop) < 1e-9)
    let actualImage = try captureStaffProduct(presentation, name: name + "-automatic")
    let expectedImage = try captureStaffProduct(staffPresentation(literal), name: name + "-literal")
    #expect(!actualImage.redPixels.isEmpty)
    // The literal control deliberately owns a left barline, whose gray staff
    // connection differs from a right barline. Compare the red continuation
    // support only; R-G cancels every gray/blue background in this fixture.
    let actualInk = Set(actualImage.redPixels.map { $0.1 * actualImage.width + $0.0 })
    let expectedInk = Set(expectedImage.redPixels.map { $0.1 * expectedImage.width + $0.0 })
    let sameInk = actualImage.width == expectedImage.width && actualImage.height == expectedImage.height && actualInk == expectedInk
    #expect(sameInk, "A right boundary uses its completed measure; a left boundary uses the restored following measure")
    print("STAFF_BARLINE_SIDE|\(name)|y=\(before.end.y)|expected=\(expectedY)|equal=\(sameInk)|redDiff=\(actualInk.symmetricDifference(expectedInk).count)")
}

@MainActor
@Test(arguments: [0, 1, 100], ["uniform", "alternating", "runs"])
func staffLayoutNativePixelCoincidentLineControl(staffSize: Int, style: String) async throws {
    try PianoNotationFont.register()
    let details = (1...32).map { line in
        let red = style == "uniform" || (style == "alternating" ? line % 2 == 1 : (line - 1) / 8 % 2 == 0)
        return "<line-detail line=\"\(line)\" color=\"\(red ? "#80FF0000" : "#800000FF")\"/>"
    }.joined()
    let xml = staffDocument(["<attributes><divisions>1</divisions><staves>1</staves><clef><sign>G</sign><line>2</line></clef><staff-details><staff-lines>32</staff-lines>\(details)<staff-size scaling=\"0\">\(staffSize)</staff-size></staff-details></attributes><note print-object=\"no\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note>"], timewise: false)
    let name = "pixel-lines-\(staffSize)-\(style)"
    let prepared = try await prepareStaffProduct(xml, name: name)
    let presentation = staffPresentation(prepared, width: 120)
    let staff = presentation.viewportLayout.staffGeometry.header.staff(1)
    #expect(staff.lineCount == 32 && staff.definition.lineStyles.count == 32)
    #expect(staff.dimensions.staffScale == Double(staffSize) / 100 && staff.dimensions.inkScale == 0)
    var first: StaffRaster?
    for (ordinal, scale) in [CGFloat(1), 2, 8, 1].enumerated() {
        let raster = try captureStaffProduct(presentation, name: name + "-\(ordinal)-\(Int(scale))x", displayScale: scale)
        #expect(!raster.redPixels.isEmpty || !raster.bluePixels.isEmpty)
        if ordinal == 0 { first = raster }
        if ordinal == 3, let first {
            let restored = raster.width == first.width && raster.height == first.height && raster.bytes == first.bytes
            #expect(restored, "Returning to the original pixel scale must restore the same native image")
        }
        let x = raster.width - 8 * Int(scale)
        let samples = (0..<raster.height).compactMap { y -> String? in
            let i = (y * raster.width + x) * 4
            guard min(raster.bytes[i], raster.bytes[i + 1], raster.bytes[i + 2]) < 250 else { return nil }
            return "\(y):\(raster.bytes[i]),\(raster.bytes[i+1]),\(raster.bytes[i+2]),\(raster.bytes[i+3])"
        }
        print("STAFF_PIXEL_LINES|\(name)|scale=\(scale)|ordinal=\(ordinal)|samples=\(samples.joined(separator: ";"))")
    }
}

@MainActor
@Test(arguments: ["billion-zero", "unrepresentable-zero", "lines65", "staff900"], [CGFloat(1), 2])
func staffLayoutNativeLineWorkPreservesSourceCountsAtResourceBoundaries(kind: String, scale: CGFloat) async throws {
    try PianoNotationFont.register()
    let count = kind == "billion-zero" ? 1_000_000_000 : kind == "unrepresentable-zero" ? Int.max : kind == "lines65" ? 65 : 5
    let staffSize = kind.hasSuffix("zero") ? 0 : kind == "staff900" ? 900 : 100
    let coloredLines = kind.hasSuffix("zero") ? [1, count] : Array(1...count)
    let details = coloredLines.map { "<line-detail line=\"\($0)\" color=\"#80FF0000\"/>" }.joined()
    let xml = staffDocument(["<attributes><divisions>1</divisions><staves>1</staves><clef><sign>G</sign><line>2</line></clef><staff-details><staff-lines>\(count)</staff-lines>\(details)<staff-size scaling=\"0\">\(staffSize)</staff-size></staff-details></attributes><note print-object=\"no\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note>"], timewise: false)
    let name = "bounded-line-work-\(kind)-\(Int(scale))x"
    let prepared = try await prepareStaffProduct(xml, name: name)
    let presentation = staffPresentation(prepared, width: 120)
    let staff = presentation.viewportLayout.staffGeometry.header.staff(1)
    #expect(staff.lineCount == count && staff.dimensions.staffScale == Double(staffSize) / 100)
    let representable = kind != "unrepresentable-zero"
    #expect(staff.dimensions.hasStaffCoordinates == representable)
    let indices = staff.visibleLineIndices(in: 0...CGFloat(presentation.viewportLayout.requiredHeight), padding: 1,
        displayScale: scale, aligned: { ($0 * scale).rounded() / scale })
    if kind == "billion-zero" {
        #expect(indices == [0, 1, count - 1], "Only the red, default-gray, red source runs share this one native row")
    } else {
        #expect(indices.count == (representable ? count : 0))
    }
    let raster = try captureStaffProduct(presentation, name: name, displayScale: scale)
    #expect(raster.redPixels.isEmpty == !representable)
    if !kind.hasSuffix("zero") {
        let centers = raster.redLineCenters(at: 50 * Int(scale))
        #expect(centers.count == count)
        let first = try #require(centers.first), last = try #require(centers.last)
        #expect(abs((last - first) / Double(count - 1) - 14 * Double(staffSize) / 100 * Double(scale)) < 0.01)
    }
    print("STAFF_BOUNDED_LINES|\(name)|declared=\(count)|selected=\(indices.count)|representable=\(representable)|image=\(raster.width)x\(raster.height)")
}

private func crossStaffConnectionDocument(family: String, count: Int, reversedSizes: Bool, timewise: Bool) -> String {
    let upper = count - 1, lower = count
    let clefs = (1...count).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    func notes() -> String {
        let n = family == "beam" ? 4 : 2
        return (0..<n).map { index in
            let staff = index % 2 == 0 ? upper : lower
            let role = index == 0 ? "start" : "stop"
            let step = family == "tie" || index % 2 == 0 ? "G" : "C"
            let octave = step == "G" ? 4 : 5
            let soundingTie = family == "tie" ? "<tie type=\"\(role)\"/>" : ""
            let beam = family == "beam" ? "<beam number=\"1\" color=\"#FF0000\">\(index == 0 ? "begin" : index == n - 1 ? "end" : "continue")</beam>" : ""
            let mark: String
            switch family {
            case "tie": mark = "<tied type=\"\(role)\" number=\"1\" placement=\"above\" color=\"#FF0000\"/>"
            case "slur": mark = "<slur type=\"\(role)\" number=\"1\" placement=\"above\" color=\"#FF0000\"/>"
            case "wavy-line": mark = "<ornaments><wavy-line type=\"\(role)\" number=\"1\" placement=\"below\" color=\"#FF0000\"/></ornaments>"
            case "slide", "glissando": mark = "<\(family) type=\"\(role)\" number=\"1\" line-type=\"solid\" color=\"#FF0000\"/>"
            default: mark = ""
            }
            return "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(family == "beam" ? 1 : 4)</duration>\(soundingTie)<voice>1</voice><type>\(family == "beam" ? "eighth" : "half")</type><stem>\(staff == upper ? "down" : "up")</stem><staff>\(staff)</staff>\(beam)" + (mark.isEmpty ? "" : "<notations>\(mark)</notations>") + "</note>"
        }.joined()
    }
    let first = "<attributes><divisions>2</divisions><staves>\(count)</staves><part-symbol>none</part-symbol>\(clefs)<staff-details number=\"\(upper)\"><staff-lines>5</staff-lines><staff-size scaling=\"\(reversedSizes ? 150 : 50)\">75</staff-size></staff-details><staff-details number=\"\(lower)\"><staff-lines>3</staff-lines><staff-size scaling=\"\(reversedSizes ? 50 : 150)\">125</staff-size></staff-details></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>" + notes()
    let restored = "<attributes><staff-details number=\"\(upper)\"><staff-lines>5</staff-lines><staff-size scaling=\"100\">100</staff-size></staff-details><staff-details number=\"\(lower)\"><staff-lines>5</staff-lines><staff-size scaling=\"100\">100</staff-size></staff-details></attributes>" + notes() + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    return staffDocument([first, restored], timewise: timewise)
}

@MainActor
@Test(arguments: ["tie", "slur", "beam", "slide", "glissando", "wavy-line"], [false, true])
func staffLayoutCrossStaffConnectionsPreserveInkVisitsAndViewportClipping(family: String, timewise: Bool) async throws {
    try PianoNotationFont.register()
    var previous: PreparedScorePerformance?
    for reversed in [false, true] {
        let name = "cross-staff-\(family)-\(timewise)-\(reversed)"
        let actual = try await prepareStaffProduct(crossStaffConnectionDocument(family: family, count: 4, reversedSizes: reversed, timewise: timewise), name: name + "-four", options: .referencePlayback)
        let control = try await prepareStaffProduct(crossStaffConnectionDocument(family: family, count: 2, reversedSizes: reversed, timewise: timewise), name: name + "-two", options: .referencePlayback)
        if let previous {
            #expect(actual.performancePlan.noteEvents == previous.performancePlan.noteEvents)
            #expect(actual.notationProjection.sourceNotes == previous.notationProjection.sourceNotes)
            #expect(actual.notationProjection.performedOccurrences == previous.notationProjection.performedOccurrences)
        } else { previous = actual }
        let sourceIDs = Set(actual.notationProjection.sourceNotes.map(\.id))
        let visits = actual.notationProjection.performedOccurrences
        #expect(Set(actual.notationProjection.sourceNotes.map(\.staff)) == [3, 4])
        #expect(Set(visits.map(\.sourceNoteID)) == sourceIDs)
        #expect(visits.count == sourceIDs.count * 2 && Set(visits.map(\.id)).count == visits.count)
        #expect(actual.measureSpans.count == 4)
        let scroll = try #require(actual.measureSpans.first?.endTick)
        let wide = staffPresentation(actual, tick: scroll), reference = staffPresentation(control, tick: scroll)
        switch family {
        case "tie": #expect(wide.notationLayout.ties.count == 4)
        case "slur": #expect(wide.notationLayout.slurs.count == 4)
        case "beam": #expect(wide.notationLayout.beams.count == 4)
        default: #expect(wide.notationLayout.noteLines.count == 4)
        }
        let image = try captureStaffProduct(wide, name: name + "-four")
        let expectedImage = try captureStaffProduct(reference, name: name + "-two")
        #expect(!image.redPixels.isEmpty && !expectedImage.redPixels.isEmpty)
        let item = try #require(wide.notationLayout.items.first), referenceItem = try #require(reference.notationLayout.items.first)
        let dx = wide.viewportLayout.xPosition(item.xPosition, clamped: false) + image.translation.x
            - reference.viewportLayout.xPosition(referenceItem.xPosition, clamped: false) - expectedImage.translation.x
        let dy = wide.viewportLayout.staffGeometry.header.staff(3).top + image.translation.y
            - reference.viewportLayout.staffGeometry.header.staff(1).top - expectedImage.translation.y
        #expect(abs(dx - dx.rounded()) < 1e-8 && abs(dy - dy.rounded()) < 1e-8)
        let xOffset = Int(dx.rounded()), yOffset = Int(dy.rounded())
        let ink = Set(image.redPixels.map { "\($0.0),\($0.1)" })
        let referenceInk = Set(expectedImage.redPixels.map { "\($0.0 + xOffset),\($0.1 + yOffset)" })
        let equal = ink == referenceInk
        #expect(equal, "Moving the same two active staves to positions 3/4 must translate, not distort, their actual connection ink")
        let narrow = staffPresentation(actual, tick: scroll, width: 240)
        let narrowImage = try captureStaffProduct(narrow, name: name + "-narrow")
        let common = try #require(narrow.notationLayout.items.first { a in wide.notationLayout.items.contains { $0.id == a.id } })
        let wideCommon = try #require(wide.notationLayout.items.first { $0.id == common.id })
        let cropX = narrow.viewportLayout.xPosition(common.xPosition, clamped: false) + narrowImage.translation.x
            - wide.viewportLayout.xPosition(wideCommon.xPosition, clamped: false) - image.translation.x
        let cropY = narrow.viewportLayout.staffGeometry.header.staff(3).top + narrowImage.translation.y
            - wide.viewportLayout.staffGeometry.header.staff(3).top - image.translation.y
        #expect(abs(cropX - cropX.rounded()) < 1e-8 && abs(cropY - cropY.rounded()) < 1e-8)
        let cx = Int(cropX.rounded()), cy = Int(cropY.rounded())
        let left = Int(ceil(narrow.viewportLayout.contentMinX))
        func visible(_ x: Int, _ y: Int) -> Bool { x >= left && x < narrowImage.width && y >= 0 && y < narrowImage.height }
        let cropped = Set(image.redPixels.map { ($0.0 + cx, $0.1 + cy) }.filter { visible($0.0, $0.1) }.map { "\($0.0),\($0.1)" })
        let narrowInk = Set(narrowImage.redPixels.filter { visible($0.0, $0.1) }.map { "\($0.0),\($0.1)" })
        #expect(!cropped.isEmpty && !narrowInk.isEmpty)
        let sameCrop = cropped == narrowInk
        #expect(sameCrop, "A narrow viewport must retain the original cross-staff connection on fully visible pixels")
        print("STAFF_CROSS_CONNECTION|\(name)|visits=\(visits.count)|events=\(actual.performancePlan.noteEvents.count)|translate=\(dx),\(dy)|inkDiff=\(ink.symmetricDifference(referenceInk).count)|crop=\(cropX),\(cropY)|cropDiff=\(cropped.symmetricDifference(narrowInk).count)")
    }
}

