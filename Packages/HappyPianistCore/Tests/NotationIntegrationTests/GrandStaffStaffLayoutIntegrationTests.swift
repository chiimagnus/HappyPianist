import CoreGraphics
import CoreText
import CryptoKit
import Foundation
import HappyPianistTestFixtures
import ImageIO
import MusicCore
import MusicXML
import NotationRasterTestSupport
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

private func staffEvidenceDirectory() throws -> URL {
    let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_STAFF_LAYOUT_EVIDENCE"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
        ?? notationTestTemporaryDirectory.appending(path: "HappyPianistStaffLayout-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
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
    var redPixels: [(Int, Int)] { pixels(VectorPixelRedOverGreen) }
    var bluePixels: [(Int, Int)] { pixels(VectorPixelBlue) }
    var yellowPixels: [(Int, Int)] { pixels(VectorPixelYellow) }
    var cyanPixels: [(Int, Int)] { pixels(VectorPixelCyan) }
    private func pixels(_ predicate: VectorPixelPredicate) -> [(Int, Int)] {
        bytes.withUnsafeBytes {
            notationPixelIndices($0, width: width, height: height, predicate: predicate).indices
                .map { ($0 % width, $0 / width) }
        }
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
    let alpha = Double((mark.arpeggioInk?.argb ?? 0xFFFF0000) >> 24) / 255
    let red = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [1, 0, 0, 0.65 * alpha])!
    context.setFillColor(red); context.setStrokeColor(red)
    let originX = layout.xPosition(mark.xPosition, clamped: false) + raster.translation.x
    let offsetY = raster.translation.y
    if let ink = mark.arpeggioInk {
        // Rebuild the run from the embedded font itself. This oracle uses neither
        // the catalog's centered bounds nor the layout's tile or cap coordinates.
        let font = CTFontCreateWithName(layout.engravingMetrics.musicFontResolution.postScriptName as CFString,
            4 * unit * notationScale, nil)
        func glyph(_ code: UniChar) throws -> (path: CGPath, advance: CGFloat) {
            var character = code, glyph = CGGlyph()
            try #require(CTFontGetGlyphsForCharacters(font, &character, &glyph, 1))
            let path = try #require(CTFontCreatePathForGlyph(font, glyph, nil))
            let advance = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1)
            return (path, advance)
        }
        let down = token == .arpeggiatoDown
        let wave = try glyph(down ? 0xEAAA : 0xEAA9)
        let cap = token == .arpeggiato ? nil : try glyph(down ? 0xEAAE : 0xEAAD)
        let box = (cap?.path ?? wave.path).boundingBoxOfPath
        let right = originX + (ink.automaticRight + ink.relativeX) * unit
        let low = Double(raster.height) - bottom * unit - offsetY
        let height = (bottom - top) * unit
        context.clip(to: CGRect(x: right - box.height, y: low, width: box.height, height: height))
        context.translateBy(x: right + box.minY, y: low)
        context.rotate(by: .pi / 2)
        var cursor = down ? 0 : height
        let contour = CGMutablePath()
        if let cap {
            cursor -= down ? box.minX : box.maxX
            contour.addPath(cap.path, transform: .init(translationX: cursor, y: 0))
            if down { cursor += cap.advance }
        }
        while down ? cursor + wave.path.boundingBoxOfPath.minX < height
                   : cursor - wave.advance + wave.path.boundingBoxOfPath.maxX > 0 {
            if !down { cursor -= wave.advance }
            contour.addPath(wave.path, transform: .init(translationX: cursor, y: 0))
            if down { cursor += wave.advance }
        }
        context.addPath(contour)
        context.fillPath()
        if alpha < 1 {
            // Compare 8-bit coverage even for a subpixel stroke below the usual red threshold.
            let expected = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            var maxDelta = 0, peak = 0
            for y in (Int(top * unit + offsetY) - 1)...(Int(bottom * unit + offsetY) + 1) {
                for x in (Int(right - box.height) - 1)...(Int(right) + 1) {
                    let i = (y * raster.width + x) * 4
                    let coverage = Int(expected[i]) - Int(expected[i + 1])
                    let actual = Int(raster.bytes[i]) - Int(raster.bytes[i + 1])
                    peak = max(peak, coverage)
                    maxDelta = max(maxDelta, abs(coverage - actual))
                }
            }
            if notationScale >= 0.02 { #expect(peak > 0) }
            #expect(maxDelta == 0)
            print("ARPEGGIO_COVERAGE|\(token)|period=\(wave.advance)|peak=\(peak)|maxDelta=\(maxDelta)")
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
    let bytes = UnsafeRawBufferPointer(start: try #require(context.data), count: raster.width * raster.height * 4)
    return Set(notationPixelIndices(bytes, width: raster.width, height: raster.height,
        predicate: VectorPixelRedOverGreen).indices)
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
    let endpointSource = ScoreSourceLocation(measure: prepared.measureSpans[1].occurrenceID,
        elementPath: [1, 1, 1])
    #expect(connector.body.end.staffAnchor == .init(3, atTick: endpointTick, atSource: endpointSource))
    #expect(abs(connector.body.end.y - 6.12) < 0.0000001)
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 2000, height: 600), lineSpacing: 14, prepared: natural, overlay: .empty,
        context: prepared.attributeTimeline.map { .init(attributeTimeline: $0, atTick: 0) },
        focusedHand: nil, scrollTick: 0)
    let visible = try #require(presentation.notationLayout.lyrics.connectors.first)
    guard case let .extend(width) = visible.kind else { Issue.record("Expected an automatic extension"); return }
    let raster = try captureStaffProduct(presentation, name: name)
    let layout = presentation.viewportLayout
    let endpointFrame = layout.staffGeometry.frame(atTick: endpointTick, atSource: endpointSource)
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
    let spans = try #require(timeline.spans[firstMeasure.sourceMeasureID])
    #expect(spans.first?.staffCount == 1, "The entering state precedes the first attribute declaration")
    let effective = try #require(spans.last { $0.startOffset == 0 })
    #expect(effective.staffCount == count)
    let firstNote = try #require(score.notes.first { $0.sourceID?.sourceMeasureIndex == firstMeasure.sourceMeasureIndex })
    let reference = try #require(firstNote.sourceReference)
    for staff in 1...max(2, count) {
        #expect(timeline.definition(measure: firstMeasure.sourceMeasureID, offset: 0, staff: staff,
            sourceReference: reference).isPresent == (staff <= count))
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
    let events = prepared.performancePlan.noteEvents
    let sources = prepared.notationProjection.sourceNotes.map(\.id)
    let step = ScoreTimebase.ticksPerQuarter / 4
    try #require(events.count == 32 && sources.count == 4)
    for pulse in 0..<16 {
        let attack = events.filter { $0.performedOnTick == pulse * step }.sorted { $0.midiNote < $1.midiNote }
        let offset = pulse.isMultiple(of: 2) ? 0 : 2
        #expect(attack.map(\.midiNote) == [60, 79])
        #expect(attack.map(\.staff) == [4, 3])
        #expect(attack.map(\.sourceNoteID) == [sources[offset], sources[offset + 1]])
        #expect(attack.allSatisfy { $0.purpose == .tremolo && $0.performedOffTick == (pulse + 1) * step })
    }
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
        for (upperSize, lowerSize) in [(1, 100), (2, 100), (6, 100), (7, 100), (50, 150), (100, 100), (150, 50)] {
            let upperScale = Double(upperSize) / 100, lowerScale = Double(lowerSize) / 100
            let name = "arpeggio-transverse-\(staffSize)-\(timewise)-\(direction)-\(upperSize)-\(lowerSize)"
            let xml = arpeggioTransverseDocument(staffSize: staffSize,
                timewise: timewise, direction: direction, upperSize: upperSize, lowerSize: lowerSize)
            let prepared = try await prepareStaffProduct(upperSize < 10
                ? xml.replacingOccurrences(of: "#FF0000", with: "#80FF0000") : xml, name: name)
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
            let sourceWidth = (direction == "none" ? 0.476 : 0.94) * upperScale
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
    let automaticPaths = side == "right" ? [[1, 0, 1], [1, 1, 1], [1, 1, 2]]
        : [[1, 0, 1], [1, 1, 2], [1, 1, 3]]
    let literalPaths = [[1, 0, 1], [1, 1, 2], [1, 1, 3]]
    #expect(automatic.notationProjection.sourceNotes.map { $0.sourceLocation?.elementPath } == automaticPaths.map { Optional($0) })
    #expect(literal.notationProjection.sourceNotes.map { $0.sourceLocation?.elementPath } == literalPaths.map { Optional($0) })
    #expect(automatic.notationProjection.performedOccurrences.map { $0.sourceLocation?.elementPath } == automaticPaths.map { Optional($0) })
    #expect(literal.notationProjection.performedOccurrences.map { $0.sourceLocation?.elementPath } == literalPaths.map { Optional($0) })
    let expectedNotes = try zip(literal.notationProjection.sourceNotes, automaticPaths).map { note, path in
        let owner = try #require(note.sourceLocation)
        return ScoreNotationProjection.SourceNote(id: note.id, chordID: note.chordID,
            writtenOnTick: note.writtenOnTick, writtenDurationTicks: note.writtenDurationTicks,
            writtenPitch: note.writtenPitch, unpitched: note.unpitched, writtenRhythm: note.writtenRhythm,
            noteheadToken: note.noteheadToken, appearance: note.appearance, isRest: note.isRest,
            isMeasureRest: note.isMeasureRest, isPrintObjectVisible: note.isPrintObjectVisible,
            staff: note.staff, voice: note.voice, voiceToken: note.voiceToken,
            isGrace: note.isGrace, isCue: note.isCue, graceSlash: note.graceSlash,
            stem: note.stem, beams: note.beams, articulations: note.articulations,
            tuplets: note.tuplets, arpeggiates: note.arpeggiates,
            performanceNotations: note.performanceNotations, fingerings: note.fingerings,
            keySignature: note.keySignature, meter: note.meter, clef: note.clef,
            transpose: note.transpose, octaveShifts: note.octaveShifts,
            sourceLocation: .init(measure: owner.measure, elementPath: path))
    }
    let expectedOccurrences = try zip(literal.notationProjection.performedOccurrences, automaticPaths).map { occurrence, path in
        let owner = try #require(occurrence.sourceLocation)
        return ScoreNotationProjection.PerformedOccurrence(id: occurrence.id,
            sourceNoteID: occurrence.sourceNoteID, performanceEventIDs: occurrence.performanceEventIDs,
            writtenOnTick: occurrence.writtenOnTick, handAssignment: occurrence.handAssignment,
            sourceLocation: .init(measure: owner.measure, elementPath: path))
    }
    #expect(automatic.notationProjection.sourceNotes == expectedNotes)
    #expect(automatic.notationProjection.performedOccurrences == expectedOccurrences)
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


@MainActor
@Test
func staffLayoutGraceOnlyMeasureBoundaryRetainsSourceOrderAcrossRestore() async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let first = "<attributes><divisions>1</divisions><staves>4</staves>\(clefs)<staff-details number=\"3\"><staff-lines>9</staff-lines><staff-size>125</staff-size></staff-details></attributes><note color=\"#0000FF\"><grace slash=\"yes\"/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type><staff>3</staff><notations><ornaments><wavy-line type=\"start\" number=\"1\" placement=\"below\" default-y=\"-115\" color=\"#FF0000\"/></ornaments></notations></note><barline location=\"right\"><wavy-line type=\"continue\" number=\"1\" placement=\"below\" color=\"#FF0000\"/></barline>"
    let second = "<attributes><staff-details number=\"3\"><staff-lines>5</staff-lines><staff-size>75</staff-size></staff-details></attributes><note><rest/><duration>1</duration><type>quarter</type><staff>3</staff></note><note color=\"#0000FF\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>3</staff><notations><ornaments><wavy-line type=\"stop\" number=\"1\" placement=\"below\" default-y=\"-45\" color=\"#FF0000\"/></ornaments></notations></note>"
    let xml = staffDocument([first, second], timewise: false).replacingOccurrences(of: "<measure number=\"1\">", with: "<measure number=\"1\" implicit=\"yes\">")
    let prepared = try await prepareStaffProduct(xml, name: "grace-only-boundary")
    let measures = prepared.scoreContext.sourceScore.measures
    #expect(measures.count == 2)
    let firstMeasure = try #require(measures.first)
    #expect(firstMeasure.startTick == firstMeasure.endTick)
    let pairing = prepared.notationProjection.noteLinePairing
    print("STAFF_GRACE_BOUNDARY|measures=\(measures.map { "\($0.startTick)...\($0.endTick)" })|spans=\(pairing.spans.count)|occurrences=\(pairing.occurrences.count)|barlineVisits=\(pairing.occurrences.flatMap(\.barlineVisits).count)|unresolved=\(pairing.unresolvedBarlineContinuations.count)|unpaired=\(pairing.unpairedBarlineVisits.count)|events=\(prepared.performancePlan.noteEvents.count)")
    let presentation = staffPresentation(prepared)
    _ = try captureStaffProduct(presentation, name: "grace-only-boundary")
    #expect(pairing.unresolvedBarlineContinuations.isEmpty && pairing.unpairedBarlineVisits.isEmpty)
    #expect(pairing.occurrences.flatMap(\.barlineVisits).count == 1)
}

@MainActor
@Test(arguments: [false, true], [false, true])
func zeroDurationProductNotesKeepTheirWrittenAttributesAndStaffFrames(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map {
        "<clef number=\"\($0)\"><sign>\($0 == 3 ? "F" : "G")</sign><line>\($0 == 3 ? 4 : 2)</line></clef>"
    }.joined()
    let first = """
    <attributes><divisions>1</divisions><key number="3"><fifths>-3</fifths></key>
    <time number="3"><beats>3</beats><beat-type>8</beat-type></time><staves>4</staves>\(clefs)
    <staff-details number="3"><staff-lines>9</staff-lines><staff-size>125</staff-size></staff-details></attributes>
    <attributes><level reference="yes" parentheses="yes">reference</level>
    <key number="3"><fifths>-1</fifths></key><time number="3"><beats>2</beats><beat-type>4</beat-type></time>
    <clef number="3" color="#00AA00"><sign>C</sign><line>3</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note color="#0000FF"><grace slash="yes"/><pitch><step>C</step><octave>4</octave></pitch><type>eighth</type><staff>3</staff>
    <notations><slur type="start" number="1" color="#FF0000" bezier-x="20" bezier-y="25"/>
    <ornaments><wavy-line type="start" number="1" placement="below" default-y="-115" color="#FF0000"/></ornaments></notations></note>
    <barline location="right"><wavy-line type="continue" number="1" placement="below" color="#FF0000"/></barline>
    """
    let second = """
    <attributes><key number="3"><fifths>2</fifths></key><time number="3"><beats>4</beats><beat-type>4</beat-type></time>
    <clef number="3"><sign>G</sign><line>2</line></clef><staff-details number="3"><staff-lines>5</staff-lines><staff-size>75</staff-size></staff-details></attributes>
    <note><rest/><duration>1</duration><type>quarter</type><staff>3</staff></note>
    <note color="#0000FF"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>3</staff>
    <notations><slur type="stop" number="1" color="#FF0000" bezier-x="-20" bezier-y="25"/>
    <ornaments><wavy-line type="stop" number="1" placement="below" default-y="-45" color="#FF0000"/></ornaments></notations></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let xml = staffDocument([first, second], timewise: timewise)
        .replacingOccurrences(of: "<measure number=\"1\">", with: "<measure number=\"1\" implicit=\"yes\">")
    let name = "zero-product-\(timewise)-\(performed)"
    let prepared = try await prepareStaffProduct(xml, name: name,
        options: performed ? .referencePlayback : .written)
    let grace = try #require(prepared.notationProjection.sourceNotes.first { $0.isGrace })
    let ordinary = try #require(prepared.notationProjection.sourceNotes.last { !$0.isRest && !$0.isGrace })
    #expect(grace.writtenOnTick == 0 && grace.writtenDurationTicks == 0)
    #expect(grace.clef?.signToken == "F" && grace.clef?.line == 4)
    #expect(grace.keySignature?.fifths == -3)
    #expect(grace.meter?.components == [.init(beatGroups: [3], beatType: 8)])
    #expect(ordinary.clef?.signToken == "G" && ordinary.clef?.line == 2)
    #expect(ordinary.keySignature?.fifths == 2)
    #expect(ordinary.meter?.components == [.init(beatGroups: [4], beatType: 4)])
    let owners = Set(prepared.measureSpans.map(\.occurrenceID))
    for visit in prepared.notationProjection.performedOccurrences {
        let location = try #require(visit.sourceLocation)
        #expect(owners.contains(location.measure))
        #expect(location.measure.sourceMeasureID.sourceMeasureIndex == visit.id.sourceID.sourceMeasureIndex)
        let clef = prepared.attributeTimeline?.clef(atTick: visit.writtenOnTick, partID: "P1",
            staffNumber: 3, atSource: location)
        #expect(clef?.signToken == (visit.sourceNoteID == grace.id ? "F" : "G"))
    }
    #expect(prepared.notationProjection.performedOccurrences.filter { $0.sourceNoteID == grace.id }.count == (performed ? 2 : 1))
    let presentation = staffPresentation(prepared)
    let graceVisit = try #require(prepared.notationProjection.performedOccurrences.first { $0.sourceNoteID == grace.id })
    let ordinaryVisit = try #require(prepared.notationProjection.performedOccurrences.first { $0.sourceNoteID == ordinary.id })
    let graceItem = try #require(presentation.notationLayout.items.first { $0.occurrenceID == graceVisit.id.description })
    let ordinaryItem = try #require(presentation.notationLayout.items.first { $0.occurrenceID == ordinaryVisit.id.description })
    // F on line 4 puts written C4 ten diatonic steps above the bottom line.
    #expect(graceItem.staffStep == 10)
    #expect(ordinaryItem.staffStep == -2)
    let graceFrame = presentation.viewportLayout.staffGeometry.frame(at: graceItem.xPosition).staff(3)
    let ordinaryFrame = presentation.viewportLayout.staffGeometry.frame(at: ordinaryItem.xPosition).staff(3)
    #expect(graceFrame.definition.lineCount == 9 && graceFrame.dimensions.staffScale == 1.25)
    #expect(ordinaryFrame.definition.lineCount == 5 && ordinaryFrame.dimensions.staffScale == 0.75)
    #expect(graceItem.xPosition < ordinaryItem.xPosition)
    let line = prepared.notationProjection.noteLinePairing
    #expect(line.unresolvedBarlineContinuations.isEmpty && line.unpairedBarlineVisits.isEmpty)
    #expect(line.occurrences.count == (performed ? 2 : 1))
    #expect(line.occurrences.allSatisfy { $0.barlineVisits.count == 1 })
    let references = prepared.notationProjection.attributeChanges.filter { $0.editorial?.isReference == true }
    #expect(references.count == (performed ? 2 : 1))
    for reference in references {
        #expect(reference.sourceLocation?.measure.sourceMeasureID.sourceMeasureIndex == 1)
        #expect(reference.sourceLocation?.elementPath != nil)
        #expect(reference.precedingClef?.signToken == "F")
    }
    let layoutSource = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: prepared.notationProjection, measureSpans: prepared.measureSpans))
    #expect(layoutSource.noteLines.count == (performed ? 4 : 2))
    let completeSourceLayout = GrandStaffNotationLayoutService().makeLayout(prepared: layoutSource,
        viewportWidthStaffSpaces: 1_000_000, scrollTick: 0)
    let ownersByItem = Dictionary(uniqueKeysWithValues: prepared.notationProjection.performedOccurrences.compactMap { occurrence in
        occurrence.sourceLocation.map { (occurrence.id.description, $0.measure) }
    })
    for measure in prepared.measureSpans {
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: [measure.occurrenceID])
        let selected = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: layoutSource, overlay: overlay,
            context: prepared.attributeTimeline.map { .init(attributeTimeline: $0, atTick: measure.startTick) },
            focusedHand: nil, scrollTick: Double(measure.startTick))
        let expectedReferences = references.filter { $0.sourceLocation?.measure == measure.occurrenceID }
        for reference in expectedReferences { #expect(selected.notationLayout.attributeChanges.contains { $0.id == reference.id }) }
        #expect(selected.notationLayout.noteLines.count == 1)
        for segment in selected.notationLayout.noteLines {
            #expect(segment.start.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation != nil })
            #expect(segment.end.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation != nil })
        }
        let sourceSlurs = completeSourceLayout.slurs.filter {
            $0.startOccurrenceID.flatMap { ownersByItem[$0] } == measure.occurrenceID
                || $0.endOccurrenceID.flatMap { ownersByItem[$0] } == measure.occurrenceID
        }
        #expect(selected.notationLayout.slurs.count == sourceSlurs.count && !sourceSlurs.isEmpty)
        for source in sourceSlurs {
            let actual = try #require(selected.notationLayout.slurs.first { $0.id == source.id })
            #expect(actual.startOccurrenceID == source.startOccurrenceID)
            #expect(actual.endOccurrenceID == source.endOccurrenceID)
            let retained = Set((selected.notationLayout.items + selected.notationLayout.offscreenItems).map(\.id))
            #expect([source.startOccurrenceID, source.endOccurrenceID].compactMap { $0 }.allSatisfy(retained.contains))
        }
        let selectedRaster = try captureStaffProduct(selected, name: name + "-selected-\(measure.occurrenceIndex)")
        #expect(!selectedRaster.bluePixels.isEmpty && !selectedRaster.redPixels.isEmpty)
        let green = selectedRaster.bytes.withUnsafeBytes {
            notationPixelMatches($0, width: selectedRaster.width, height: selectedRaster.height,
                predicate: VectorPixelGreen).count
        }
        #expect((green > 0) == (measure.sourceMeasureIndex == 1))
    }
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(!raster.bluePixels.isEmpty && !raster.redPixels.isEmpty)
    print("ZERO_PRODUCT|\(name)|clefs=\(grace.clef?.signToken ?? "nil"),\(ordinary.clef?.signToken ?? "nil")|keys=\(String(describing: grace.keySignature?.fifths)),\(String(describing: ordinary.keySignature?.fifths))|steps=\(graceItem.staffStep),\(ordinaryItem.staffStep)|lines=\(graceFrame.definition.lineCount),\(ordinaryFrame.definition.lineCount)|visits=\(line.occurrences.count)|events=\(prepared.performancePlan.noteEvents.count)")
}


@MainActor
@Test(arguments: [false, true], [("head", false), ("head", true), ("tail", false), ("tail", true),
                                ("consecutive", false), ("consecutive", true)])
func zeroDurationNativeColumnsAndFinalOwners(timewise: Bool, scenario: (String, Bool)) async throws {
    try PianoNotationFont.register()
    let (placement, performed) = scenario
    let zeroCount = placement == "consecutive" ? 2 : 1
    func attributes(_ lines: Int, _ size: Int) -> String {
        let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
        return "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>4</staves>\(clefs)<staff-details number=\"3\"><staff-lines>\(lines)</staff-lines><staff-size>\(size)</staff-size></staff-details></attributes>"
    }
    let normal = attributes(5, 100) + """
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>3</staff></note>
    <backup><duration>1</duration></backup>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>4</staff></note>
    """
    func zero(_ index: Int) -> String {
        let color = index == zeroCount - 1 ? "#0000FF" : "#FF0000"
        let lines = index == 0 ? 9 : 7, size = index == 0 ? 125 : 75
        return attributes(lines, size) + """
        <direction placement="below"><direction-type><words color="#FF0000">zero \(index)</words></direction-type>
        <direction-type><bracket type="start" number="1" line-type="solid" line-end="up" color="#FF0000"/></direction-type>
        <direction-type><wedge type="crescendo" number="1" color="#FF0000"/></direction-type><staff>3</staff></direction>
        <note color="\(color)"><grace slash="yes"/><pitch><step>G</step><octave>4</octave></pitch><voice>1</voice><type>eighth</type><staff>3</staff>
        <lyric number="1" color="#FF0000"><syllabic>begin</syllabic><text>ze</text></lyric></note>
        <note color="\(color)"><grace/><chord/><pitch><step>B</step><octave>4</octave></pitch><voice>1</voice><type>eighth</type><staff>4</staff></note>
        <note color="\(color)"><grace/><pitch><step>A</step><octave>4</octave></pitch><voice>1</voice><type>eighth</type><staff>3</staff>
        <lyric number="1" color="#FF0000"><syllabic>end</syllabic><text>ro</text></lyric></note>
        <direction placement="below"><direction-type><bracket type="stop" number="1" line-type="solid" line-end="up" color="#FF0000"/></direction-type>
        <direction-type><wedge type="stop" number="1" color="#FF0000"/></direction-type><staff>3</staff></direction>
        """
    }
    var bodies = (0..<zeroCount).map(zero)
    if placement == "head" { bodies.append(normal) } else { bodies.insert(normal, at: 0) }
    bodies[0] = bodies[0].replacingOccurrences(of: "</attributes>",
        with: "</attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>")
    bodies[bodies.count - 1] += "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    let name = "zero-columns-\(timewise)-\(placement)-\(performed)"
    let xml = staffDocument(bodies, timewise: timewise)
    let product = try await prepareStaffProduct(xml, name: name, options: performed ? .referencePlayback : .written)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: product.notationProjection, measureSpans: product.measureSpans))
    let initial = staffPresentation(product, width: 1800)
    let complete = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 1_000_000, scrollTick: 0)
    let initialIDs = Set(initial.notationLayout.items.map(\.id))
    let outside = complete.items.filter { !initialIDs.contains($0.id) }
    print("ZERO_OWNER_VIEWPORT|\(name)|initial=\(initialIDs.count)|complete=\(complete.items.count)|offscreen=\(outside.map { ($0.id, ($0.xPosition - 0.5) * 1_000_000) })")
    let middleTick = (product.measureSpans.map(\.endTick).max() ?? 0) / 2
    let presentation = staffPresentation(product, tick: middleTick, width: 3200)
    let items = presentation.notationLayout.items
    let sources = Dictionary(uniqueKeysWithValues: product.notationProjection.sourceNotes.map { ($0.id, $0) })
    let visits = Dictionary(uniqueKeysWithValues: product.notationProjection.performedOccurrences.map { ($0.id.description, $0) })
    let zeros = product.measureSpans.filter { $0.startTick == $0.endTick }
    let completeChords = Dictionary(uniqueKeysWithValues: complete.chords.map { ($0.id, $0) })
    for beam in complete.beams {
        let owners = Set(beam.chordIDs.compactMap { completeChords[$0]?.sourceLocation?.measure })
        #expect(owners.count == 1, "Automatic beams must remain within their actual source measure: \(owners)")
    }
    #expect(zeros.count == zeroCount * (performed ? 2 : 1))
    for measure in product.measureSpans {
        let owned = items.filter { visits[$0.id]?.sourceLocation?.measure == measure.occurrenceID }
        #expect(owned.count == (measure.startTick == measure.endTick ? 3 : 2))
        if measure.startTick == measure.endTick {
            let chords = Dictionary(grouping: owned, by: \.chordID)
            let shared = try #require(chords.values.first { $0.count == 2 })
            #expect(shared[0].xPosition == shared[1].xPosition)
            let single = try #require(chords.values.first { $0.count == 1 }?.first)
            #expect(single.xPosition > shared[0].xPosition)
            let zeroOrdinal = placement == "head" ? 0 : measure.sourceMeasureIndex - 2
            let expectedLines = zeroOrdinal == 0 ? 9 : 7
            let expectedScale = zeroOrdinal == 0 ? 1.25 : 0.75
            for item in owned where item.staffNumber == 3 {
                let frame = presentation.viewportLayout.staffGeometry.frame(at: item.xPosition).staff(3)
                #expect(frame.definition.lineCount == expectedLines && frame.dimensions.staffScale == expectedScale)
            }
            let labels = prepared.lyrics.labels.filter { visits[$0.owner.description]?.sourceLocation?.measure == measure.occurrenceID }
            #expect(labels.count == 2)
            for label in labels {
                #expect(label.point.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation?.measure == measure.occurrenceID })
            }
        } else {
            #expect(Set(owned.map(\.xPosition)).count == 1, "Ordinary voices on different staves retain one rhythmic column")
        }
        for item in owned {
            let visit = try #require(visits[item.id])
            let source = try #require(sources[visit.sourceNoteID])
            #expect(source.id == visit.id.sourceID && source.writtenDurationTicks == item.durationTicks)
        }
    }
    #expect(prepared.directionLines.filter { $0.body != nil }.count == zeros.count)
    #expect(prepared.wedges.count == zeros.count)
    for measure in product.measureSpans {
        let selection = ScoreNotationProjection.Overlay(activeEventIDs: [],
            activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: [measure.occurrenceID])
        let local = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: prepared,
            overlay: selection, context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: measure.startTick) },
            focusedHand: nil, scrollTick: Double(measure.startTick))
        let layout = local.notationLayout
        let expectedIDs = Set(complete.items.filter { $0.sourceLocation?.measure == measure.occurrenceID }.map(\.id))
        #expect(Set(layout.items.map(\.id)) == expectedIDs)
        #expect(Set(layout.marks.map(\.id)) == Set(complete.marks.filter { $0.sourceLocation?.measure == measure.occurrenceID }.map(\.id)))
        #expect(layout.attributeChanges.allSatisfy { $0.sourceLocation?.measure == measure.occurrenceID })
        let isZero = measure.startTick == measure.endTick
        let ordinal = placement == "head" ? 0 : measure.sourceMeasureIndex - 2
        let lines = isZero ? (ordinal == 0 ? 9 : 7) : 5
        let scale = isZero ? (ordinal == 0 ? 1.25 : 0.75) : 1
        #expect(layout.lyrics.labels.count == (isZero ? 2 : 0))
        #expect(layout.directionLines.filter { $0.body != nil }.count == (isZero ? 1 : 0))
        #expect(layout.wedges.count == (isZero ? 1 : 0))
        #expect(local.viewportLayout.staffGeometry.header.staff(3).lineCount == lines)
        #expect(local.viewportLayout.staffGeometry.header.staff(3).dimensions.staffScale == scale)
        #expect(layout.staffRegions.allSatisfy { $0.state.definition(3).lineCount == lines })
        let states = GrandStaffStaffGeometry.allStates(product.notationProjection.staffLayout,
            overlay: selection, measures: product.measureSpans)
        #expect(!states.isEmpty && states.allSatisfy { $0.definition(3).lineCount == lines })
        let selectedInk = try captureStaffProduct(local, name: name + "-visit-\(measure.occurrenceIndex)")
        if isZero {
            #expect(!selectedInk.redPixels.isEmpty)
            #expect(selectedInk.bluePixels.isEmpty == (ordinal != zeroCount - 1))
        } else {
            #expect(selectedInk.redPixels.isEmpty && selectedInk.bluePixels.isEmpty,
                "Neighboring zero-duration owners must not leak independent marks or noteheads into this system")
        }
    }
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(!raster.bluePixels.isEmpty && !raster.redPixels.isEmpty)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(
        projection: product.notationProjection, measureSpans: product.measureSpans,
        attributeTimeline: try #require(product.attributeTimeline), title: name, composer: "",
        size: .init(width: 1800, height: 2000), maximumPages: 1)
    let page = try #require(pages.first)
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, page, nil)
    #expect(CGImageDestinationFinalize(destination))
    let bytes = try #require(page.dataProvider?.data) as Data
    let blue = bytes.withUnsafeBytes {
        notationPixelMatches($0, width: page.width, height: page.height, bytesPerRow: page.bytesPerRow,
            predicate: VectorPixelBlue).count
    }
    #expect(blue > 0, "The actual final zero-duration owner must remain visible in paper ink")
    print("ZERO_COLUMN_MATRIX|\(name)|zeroVisits=\(zeros.count)|items=\(items.count)|directions=\(prepared.directionLines.count)|wedges=\(prepared.wedges.count)|paperBlue=\(blue)")
}

@MainActor
@Test(arguments: [false, true], [false, true])
func zeroDurationSplitPartsRemainTogetherInSelectedSystemsAndPaper(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    let ids = ["R", "L"]
    let list = "<part-list><part-group type=\"start\" number=\"1\"><group-symbol>brace</group-symbol></part-group>"
        + ids.map { "<score-part id=\"\($0)\"><part-name>Piano \($0 == "R" ? "Right" : "Left")</part-name></score-part>" }.joined()
        + "<part-group type=\"stop\" number=\"1\"/></part-list>"
    func body(_ id: String) -> String {
        let upper = id == "R"
        let attributes = "<attributes><divisions>1</divisions><clef><sign>\(upper ? "G" : "F")</sign><line>\(upper ? 2 : 4)</line></clef><staff-details><staff-lines>\(upper ? 5 : 9)</staff-lines><staff-size>\(upper ? 100 : 125)</staff-size></staff-details></attributes>"
        let notes = upper
            ? "<note color=\"#FF0000\"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
            : ["G", "A"].map { "<note color=\"#0000FF\"><grace/><pitch><step>\($0)</step><octave>3</octave></pitch><type>eighth</type><staff>1</staff></note>" }.joined()
        return attributes + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
            + notes + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    let content = timewise
        ? "<measure number=\"1\" implicit=\"yes\">" + ids.map { "<part id=\"\($0)\">\(body($0))</part>" }.joined() + "</measure>"
        : ids.map { "<part id=\"\($0)\"><measure number=\"1\" implicit=\"yes\">\(body($0))</measure></part>" }.joined()
    let name = "zero-split-\(timewise)-\(performed)"
    let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(content)</\(root)>",
        name: name, options: performed ? .referencePlayback : .written)
    #expect(Set(product.scoreContext.logicalInstrument.memberPartIDs) == ["R", "L"])
    #expect(product.scoreContext.sourceScore.measures.map { $0.endTick - $0.startTick } == [3840, 0])
    let projection = product.notationProjection
    let visits = Dictionary(grouping: product.measureSpans, by: \.occurrenceIndex)
    #expect(visits.count == (performed ? 2 : 1))
    #expect(projection.sourceNotes.count == 3)
    #expect(projection.performedOccurrences.count == 3 * visits.count)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: product.measureSpans))
    for (index, measures) in visits.sorted(by: { $0.key < $1.key }) {
        #expect(Set(measures.map(\.partID)) == [product.scoreContext.structuralPartID])
        let owners = Set(projection.performedOccurrences.compactMap(\.sourceLocation).map(\.measure)
            .filter { $0.occurrenceIndex == index })
        #expect(Set(owners.map { $0.sourceMeasureID.partID }) == ["R", "L"])
        let lower = try #require(measures.map(\.startTick).min())
        let upper = try #require(measures.map(\.endTick).max())
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: lower..<upper,
            activeMeasureOccurrences: owners)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: prepared, overlay: overlay,
            context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: lower) },
            focusedHand: nil, scrollTick: Double(lower))
        let items = presentation.notationLayout.items
        #expect(items.count == 3 && Set(items.map(\.staffNumber)) == [1, 2])
        #expect(Set(items.compactMap { $0.sourceLocation?.measure }) == owners)
        #expect(Set(items.filter { $0.staffNumber == 1 }.map(\.id)) == Set(projection.performedOccurrences.filter {
            $0.sourceLocation?.measure.sourceMeasureID.partID == "R" && $0.sourceLocation?.measure.occurrenceIndex == index
        }.map { $0.id.description }))
        #expect(presentation.viewportLayout.staffGeometry.header.staff(1).lineCount == 5)
        #expect(presentation.viewportLayout.staffGeometry.header.staff(2).lineCount == 9)
        let raster = try captureStaffProduct(presentation, name: name + "-visit-\(index)")
        #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
        let redTop = try #require(raster.redPixels.map(\.1).min())
        let blueTop = try #require(raster.bluePixels.map(\.1).min())
        #expect(blueTop > redTop)
    }
    let pages = try await GrandStaffScorePaperRenderer.openingPages(
        projection: projection, measureSpans: product.measureSpans,
        attributeTimeline: try #require(product.attributeTimeline), title: name, composer: "",
        size: .init(width: 1600, height: 1800), maximumPages: 1)
    let page = try #require(pages.first)
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, page, nil)
    #expect(CGImageDestinationFinalize(destination))
    let bytes = try #require(page.dataProvider?.data) as Data
    let red = bytes.withUnsafeBytes {
        notationPixelMatches($0, width: page.width, height: page.height,
            bytesPerRow: page.bytesPerRow, predicate: VectorPixelRedOverGreen).count
    }
    let blue = bytes.withUnsafeBytes {
        notationPixelMatches($0, width: page.width, height: page.height,
            bytesPerRow: page.bytesPerRow, predicate: VectorPixelBlue).count
    }
    #expect(red > 0 && blue > 0, "The positive-duration and locally zero-duration Parts both reach actual paper ink")
    print("ZERO_SPLIT_PRODUCT|\(name)|visits=\(visits.count)|items=\(projection.performedOccurrences.count)|paperRed=\(red)|paperBlue=\(blue)")
}

@MainActor
@Test(arguments: [false, true], [false, true])
func zeroDurationVerticalAttachmentsKeepTheirActualColumnAndPaperOwner(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    let clefs = (1...4).map { "<clef number=\"\($0)\"><sign>G</sign><line>2</line></clef>" }.joined()
    let first = """
    <attributes><divisions>1</divisions><staves>4</staves>\(clefs)
    <staff-details number="3"><staff-lines>9</staff-lines><staff-size>125</staff-size></staff-details></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note color="#0000FF"><grace/><pitch><step>G</step><octave>4</octave></pitch><type>eighth</type><staff>3</staff>
    <notations><arpeggiate color="#FF0000" number="1"/><non-arpeggiate type="top" color="#FF0000" number="2"/></notations></note>
    <note color="#0000FF"><grace/><chord/><pitch><step>B</step><octave>4</octave></pitch><type>eighth</type><staff>4</staff>
    <notations><arpeggiate color="#FF0000" number="1"/><non-arpeggiate type="bottom" color="#FF0000" number="2"/></notations></note>
    <note color="#0000FF"><grace/><pitch><step>A</step><octave>4</octave></pitch><type>eighth</type><staff>3</staff>
    <notations><arpeggiate color="#FF0000" number="1"/><non-arpeggiate type="top" color="#FF0000" number="2"/></notations></note>
    <note color="#0000FF"><grace/><chord/><pitch><step>C</step><octave>5</octave></pitch><type>eighth</type><staff>4</staff>
    <notations><arpeggiate color="#FF0000" number="1"/><non-arpeggiate type="bottom" color="#FF0000" number="2"/></notations></note>
    """
    let second = """
    <attributes><staff-details number="3"><staff-lines>5</staff-lines><staff-size>75</staff-size></staff-details></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>3</staff></note>
    <barline location="right"><repeat direction="backward"/></barline>
    """
    let name = "zero-vertical-\(timewise)-\(performed)"
    let product = try await prepareStaffProduct(staffDocument([first, second], timewise: timewise),
        name: name, options: performed ? .referencePlayback : .written)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: product.notationProjection, measureSpans: product.measureSpans))
    let complete = GrandStaffNotationLayoutService().makeLayout(prepared: prepared,
        viewportWidthStaffSpaces: 1_000_000, scrollTick: 0)
    let signs = complete.marks.filter { $0.arpeggioInk != nil || $0.nonArpeggiateInk != nil }
    let zeroMeasures = product.measureSpans.filter { $0.startTick == $0.endTick }
    #expect(signs.count == zeroMeasures.count * 4)
    #expect(Set(signs.map(\.id)).count == signs.count)
    let itemsByID = Dictionary(uniqueKeysWithValues: complete.items.map { ($0.id, $0) })
    for mark in signs {
        #expect(mark.sourceLocation != nil)
        let owner = try #require(mark.attachedItemID.flatMap { itemsByID[$0] })
        #expect(mark.xPosition == owner.xPosition)
    }
    for measure in zeroMeasures {
        let selection = ScoreNotationProjection.Overlay(activeEventIDs: [],
            activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: [measure.occurrenceID])
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: prepared, overlay: selection,
            context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: measure.startTick) },
            focusedHand: nil, scrollTick: Double(measure.startTick))
        let owned = presentation.notationLayout.marks.filter { $0.arpeggioInk != nil || $0.nonArpeggiateInk != nil }
        #expect(owned.count == 4)
        #expect(Set(owned.map(\.xPosition)).count == 2)
        #expect(owned.allSatisfy { $0.sourceLocation?.measure == measure.occurrenceID })
        let raster = try captureStaffProduct(presentation, name: name + "-visit-\(measure.occurrenceIndex)")
        #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
    }
}

private func captureStaffPaper(_ image: CGImage, name: String) throws -> StaffRaster {
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: name + ".png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    let bytes = Array(try #require(image.dataProvider?.data) as Data)
    var packed: [UInt8] = []
    for y in 0..<image.height {
        packed.append(contentsOf: bytes[(y * image.bytesPerRow)..<(y * image.bytesPerRow + image.width * 4)])
    }
    return .init(width: image.width, height: image.height, bytes: packed, translation: .zero)
}

@MainActor
@Test(arguments: [false, true], [false, true])
func zeroDurationSplitPartOwnersSurviveRepeatJumpAndEmptyNoteMeasures(timewise: Bool, wordsOnly: Bool) async throws {
    try PianoNotationFont.register()
    let ids = ["R", "L"]
    let list = "<part-list><part-group type=\"start\"><group-symbol>brace</group-symbol></part-group>"
        + ids.map { "<score-part id=\"\($0)\"><part-name>Piano \($0 == "R" ? "Right" : "Left")</part-name></score-part>" }.joined()
        + "<part-group type=\"stop\"/></part-list>"
    func body(_ id: String, _ number: Int) -> String {
        let upper = id == "R"
        let attributes: String
        if number == 1 {
            let musical = upper ? "" : "<key><fifths>-3</fifths></key><time><beats>3</beats><beat-type>8</beat-type></time>"
            attributes = "<attributes><divisions>1</divisions>\(musical)<clef><sign>\(upper ? "G" : "F")</sign><line>\(upper ? 2 : 4)</line></clef><staff-details><staff-lines>\(upper ? 5 : 9)</staff-lines><staff-size>\(upper ? 100 : 125)</staff-size></staff-details></attributes>"
        } else if number == 2 && !upper {
            attributes = "<attributes><key><fifths>2</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef><staff-details><staff-lines>5</staff-lines><staff-size>75</staff-size></staff-details></attributes>"
        } else { attributes = "" }
        let content: String
        if !upper && number == 1 {
            content = wordsOnly
                ? "<direction><direction-type><words color=\"#0000FF\" font-size=\"30\">LEFT OWNER</words></direction-type><staff>1</staff></direction>"
                : ["G", "A"].map { "<note color=\"#0000FF\"><grace/><pitch><step>\($0)</step><octave>3</octave></pitch><type>eighth</type><staff>1</staff></note>" }.joined()
        } else {
            let step = ["C", "D", "E", "F"][number - 1]
            content = "<note color=\"\(upper ? "#FF0000" : "#000000")\"><pitch><step>\(step)</step><octave>\(upper ? 4 : 3)</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
        }
        let left = number == 1 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : ""
        let right = number == 2 ? "<barline location=\"right\"><repeat direction=\"backward\" after-jump=\"no\"/></barline>" : ""
        let sound = upper && number == 3 ? "<direction><direction-type><words>D.C.</words></direction-type><sound dacapo=\"yes\"/></direction>"
            : upper && number == 4 ? "<direction><direction-type><words>Fine</words></direction-type><sound fine=\"yes\"/></direction>" : ""
        return attributes + left + content + sound + right
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    let content = timewise
        ? (1...4).map { number in "<measure number=\"\(number)\" implicit=\"yes\">" + ids.map { "<part id=\"\($0)\">\(body($0, number))</part>" }.joined() + "</measure>" }.joined()
        : ids.map { id in "<part id=\"\(id)\">" + (1...4).map { "<measure number=\"\($0)\" implicit=\"yes\">\(body(id, $0))</measure>" }.joined() + "</part>" }.joined()
    let name = "zero-split-jump-\(timewise)-\(wordsOnly)"
    let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(content)</\(root)>", name: name, options: .referencePlayback)
    let projection = product.notationProjection
    #expect(Set(product.scoreContext.logicalInstrument.memberPartIDs) == ["R", "L"])
    #expect(product.scoreContext.orderSelection.applied == .performed)
    #expect(projection.measureOccurrences == product.scoreContext.preparedScore.measures.map { MusicXMLCoreMapping.measure($0).occurrenceID })
    #expect(product.writtenNotationProjection.measureOccurrences == product.scoreContext.sourceScore.measures.map { MusicXMLCoreMapping.measure($0).occurrenceID })
    let primary = product.measureSpans.sorted { $0.occurrenceIndex < $1.occurrenceIndex }
    let sequence = primary.map(\.sourceMeasureIndex)
    let sourceNotes = Dictionary(uniqueKeysWithValues: projection.sourceNotes.map { ($0.id, $0) })
    let timeline = try #require(product.attributeTimeline)
    for occurrence in projection.performedOccurrences {
        let source = try #require(sourceNotes[occurrence.sourceNoteID])
        let owner = try #require(occurrence.sourceLocation)
        #expect(source.id.sourceMeasureIndex == owner.measure.sourceMeasureID.sourceMeasureIndex)
        if source.id.partID == "L" {
            #expect(timeline.clef(atTick: occurrence.writtenOnTick, partID: "L", staffNumber: 1, atSource: owner)?.clef == source.clef)
            #expect(timeline.keySignature(atTick: occurrence.writtenOnTick, partID: "L", staffNumber: 1, atSource: owner)?.signature == source.keySignature)
            #expect(timeline.meter(atTick: occurrence.writtenOnTick, partID: "L", staffNumber: 1, atSource: owner) == source.meter)
        }
    }
    #expect(zip(sequence, sequence.dropFirst()).contains { $0 == 2 && $1 == 1 })
    #expect(zip(sequence, sequence.dropFirst()).contains { $0 == 3 && $1 == 1 })
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: product.measureSpans))
    for measure in primary {
        let owners = Set(projection.measureOccurrences.filter { $0.occurrenceIndex == measure.occurrenceIndex })
        #expect(owners.count == 2)
        #expect(Set(owners.map { $0.sourceMeasureID.partID }) == ["R", "L"])
        #expect(owners.allSatisfy { $0.sourceMeasureID.sourceMeasureIndex == measure.sourceMeasureIndex })
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: owners)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: prepared, overlay: overlay,
            context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: measure.startTick) },
            focusedHand: nil, scrollTick: Double(measure.startTick))
        let layout = presentation.notationLayout
        #expect(Set(layout.items.map(\.occurrenceID)) == Set(projection.performedOccurrences.filter {
            $0.sourceLocation.map { owners.contains($0.measure) } == true
        }.map { $0.id.description }))
        #expect(layout.items.allSatisfy { $0.sourceLocation.map { owners.contains($0.measure) } == true })
        #expect(layout.marks.allSatisfy { $0.sourceLocation.map { owners.contains($0.measure) } == true })
        let lower = presentation.viewportLayout.staffGeometry.header.staff(2)
        #expect(lower.lineCount == (measure.sourceMeasureIndex == 1 ? 9 : 5))
        #expect(lower.dimensions.staffScale == (measure.sourceMeasureIndex == 1 ? 1.25 : 0.75))
        if measure.sourceMeasureIndex == 1 {
            #expect(layout.items.count == (wordsOnly ? 1 : 3))
            if wordsOnly {
                #expect(layout.marks.contains { $0.text == "LEFT OWNER" && $0.sourceLocation?.measure.sourceMeasureID.partID == "L" })
            }
            let raster = try captureStaffProduct(presentation, name: name + "-visit-\(measure.occurrenceIndex)")
            #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
        }
    }
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
        measureSpans: product.measureSpans, attributeTimeline: try #require(product.attributeTimeline),
        title: name, composer: "", size: .init(width: 1600, height: 2000), maximumPages: 2)
    var red = 0, blue = 0
    for (index, page) in pages.enumerated() {
        let raster = try captureStaffPaper(page, name: name + "-paper-\(index)")
        red += raster.redPixels.count; blue += raster.bluePixels.count
    }
    #expect(red > 0 && blue > 0)
    print("ZERO_SPLIT_JUMP|\(name)|sequence=\(sequence)|owners=\(projection.measureOccurrences.count)|paperRed=\(red)|paperBlue=\(blue)")
}

@MainActor
@Test(arguments: [false, true])
func zeroDurationEndingUsesItsActualWrittenBarlines(timewise: Bool) async throws {
    try PianoNotationFont.register()
    func attributes(_ lines: Int, _ size: Int) -> String {
        "<attributes><divisions>1</divisions><staves>1</staves><clef><sign>G</sign><line>2</line></clef><staff-details><staff-lines>\(lines)</staff-lines><staff-size>\(size)</staff-size></staff-details></attributes>"
    }
    func grace(_ step: String) -> String {
        "<note color=\"#0000FF\"><grace/><pitch><step>\(step)</step><octave>5</octave></pitch><type>eighth</type></note>"
    }
    let bodies = [
        attributes(9, 125) + "<barline location=\"left\"><ending number=\"1\" type=\"start\" color=\"#FF0000\">1.</ending></barline>" + grace("C"),
        attributes(7, 75) + grace("E") + "<barline location=\"right\"><ending number=\"1\" type=\"stop\" color=\"#FF0000\"/></barline>",
        attributes(5, 100) + "<note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
    ]
    let name = "zero-ending-\(timewise)"
    let product = try await prepareStaffProduct(staffDocument(bodies, timewise: timewise), name: name)
    #expect(product.measureSpans.map(\.startTick) == [0, 0, 0])
    #expect(product.notationProjection.endingPairing.performedSpans.count == 1)
    let source = try #require(product.notationProjection.endingPairing.performedSpans.first)
    #expect(source.start.measureOccurrenceID.sourceMeasureID.sourceMeasureIndex == 1)
    #expect(source.end.measureOccurrenceID.sourceMeasureID.sourceMeasureIndex == 2)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: product.notationProjection, measureSpans: product.measureSpans))
    #expect(prepared.endings.count == 1)
    let segment = try #require(prepared.endings.first)
    let body = try #require(segment.body)
    #expect(body.end.x > body.start.x)
    #expect(body.start.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation?.measure == source.start.measureOccurrenceID })
    #expect(body.end.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation?.measure == source.end.measureOccurrenceID })
    let complete = staffPresentation(product, width: 2000)
    let raster = try captureStaffProduct(complete, name: name)
    let red = raster.redPixels, blue = raster.bluePixels
    #expect(!red.isEmpty && !blue.isEmpty)
    #expect((red.map { $0.0 }.min() ?? Int.max) < (blue.map { $0.0 }.min() ?? 0))
    #expect((red.map { $0.0 }.max() ?? 0) > (blue.map { $0.0 }.max() ?? Int.max))
    for measure in product.measureSpans.prefix(2) {
        let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: 0..<0,
            activeMeasureOccurrences: [measure.occurrenceID])
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: prepared, overlay: overlay,
            context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: 0) },
            focusedHand: nil, scrollTick: 0)
        #expect(presentation.notationLayout.endings.count == 1)
        let selected = try captureStaffProduct(presentation, name: name + "-selected-\(measure.sourceMeasureIndex)")
        #expect(!selected.redPixels.isEmpty && !selected.bluePixels.isEmpty)
    }
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: product.notationProjection,
        measureSpans: product.measureSpans, attributeTimeline: try #require(product.attributeTimeline),
        title: name, composer: "", size: .init(width: 1600, height: 1200), maximumPages: 1)
    let page = try captureStaffPaper(try #require(pages.first), name: name + "-paper")
    #expect(!page.redPixels.isEmpty && !page.bluePixels.isEmpty)
    print("ZERO_ENDING|\(name)|start=\(body.start.x)|end=\(body.end.x)|red=\(red.count)|blue=\(blue.count)")
}

@MainActor
@Test
func selectedPaperSystemKeepsItsOwnImplicitBarlineGeometry() async throws {
    try PianoNotationFont.register()
    let url = HappyPianistTestFixtures.url(named: "Notation/zero-owner-restored-staves.musicxml")
    let data = try Data(contentsOf: url)
    #expect(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        == "4c2e156c0cc90133431b30bce08f2cc2f92bb4e50d2040798082a6917378548e")
    let name = "zero-owner-restored-staves"
    let product = try await prepareStaffProduct(String(decoding: data, as: UTF8.self), name: name)
    #expect(product.performancePlan.noteEvents.count == 15)
    let measure = try #require(product.writtenMeasureSpans.first { $0.sourceMeasureIndex == 2 })
    let owners = Set(product.writtenNotationProjection.measureOccurrences.filter {
        $0.occurrenceIndex == measure.occurrenceIndex
    })
    #expect(owners.count == 2)
    let timeline = try #require(product.attributeTimeline)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: product.writtenNotationProjection, measureSpans: product.writtenMeasureSpans,
        usesWrittenPrintLayout: true))
    let firstMeasure = try #require(product.writtenMeasureSpans.first { $0.sourceMeasureIndex == 1 })
    let firstOwners = Set(product.writtenNotationProjection.measureOccurrences.filter {
        $0.occurrenceIndex == firstMeasure.occurrenceIndex
    })
    func openingPresentation() -> GrandStaffNotationPresentation {
        GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1100, height: 900), lineSpacing: 12, prepared: prepared,
            overlay: .init(activeEventIDs: [], activeTickRange: firstMeasure.startTick..<firstMeasure.endTick,
                activeMeasureOccurrences: firstOwners),
            context: .init(attributeTimeline: timeline, atTick: firstMeasure.startTick), focusedHand: nil,
            scrollTick: Double(firstMeasure.startTick) + Double(firstMeasure.endTick - firstMeasure.startTick) / 2)
    }
    let firstPresentation = openingPresentation()
    let firstLayout = firstPresentation.viewportLayout
    let firstFrame = firstLayout.staffGeometry.header
    #expect(firstFrame.staffNumbers.map { firstFrame.staff($0).lineCount } == [5, 3, 5, 5, 5])
    #expect(firstFrame.staffNumbers.map { firstFrame.staff($0).dimensions.staffScale } == [0.75, 0.75, 1.25, 1.25, 1.25])
    let firstRaster = try captureStaffProduct(firstPresentation, name: name + "-first-selected")
    var firstRecords: [[String: Any]] = []
    var firstOutsideGray = 0
    for barline in firstPresentation.notationLayout.barlines {
        var anchors: [[String: Any]] = []
        for anchor in barline.staffAnchors {
            let actual = firstLayout.staffGeometry.frame(atTick: anchor.tick ?? barline.tick,
                atSource: anchor.sourceLocation).staff(anchor.staff)
            let expected = firstFrame.staff(anchor.staff)
            anchors.append(["staff": anchor.staff, "visible": actual.prints,
                "top": Double(actual.top), "bottom": Double(actual.bottom),
                "expectedTop": Double(expected.top), "expectedBottom": Double(expected.bottom),
                "owner": String(describing: anchor.sourceLocation)])
            if actual.prints {
                #expect(abs(actual.top - expected.top) < 0.000001)
                #expect(abs(actual.bottom - expected.bottom) < 0.000001)
            }
        }
        let x = Int(firstLayout.xPosition(barline.xPosition, clamped: false) + firstRaster.translation.x)
        let firstY = max(0, Int(ceil(firstFrame.bottom + firstRaster.translation.y + firstLayout.globalUnit)))
        if firstY < firstRaster.height {
            for y in firstY..<firstRaster.height { for px in max(0, x - 1)...min(firstRaster.width - 1, x + 1) {
                let i = (y * firstRaster.width + px) * 4
                let r = Int(firstRaster.bytes[i]), g = Int(firstRaster.bytes[i + 1]), b = Int(firstRaster.bytes[i + 2])
                if r < 245 && max(r, g, b) - min(r, g, b) <= 2 { firstOutsideGray += 1 }
            } }
        }
        firstRecords.append(["tick": barline.tick, "x": barline.xPosition, "pixelX": x, "anchors": anchors])
    }
    #expect(firstOutsideGray == 0)
    let firstRegions: [[String: Any]] = firstLayout.staffGeometry.regions.map { region in
        ["startX": String(region.startX), "endX": String(region.endX),
         "lines": firstFrame.staffNumbers.map { region.state.definition($0).lineCount },
         "scales": firstFrame.staffNumbers.map { region.state.definition($0).staffScale }]
    }
    var itemFrames: [[String: Any]] = []
    for item in firstPresentation.notationLayout.items {
        let drawn = firstLayout.staffGeometry.frame(at: item.xPosition).staff(item.staffNumber)
        let owned = firstLayout.staffGeometry.frame(atTick: item.tick, atSource: item.sourceLocation).staff(item.staffNumber)
        #expect(drawn.definition == owned.definition)
        #expect(abs(drawn.top - owned.top) < 0.000001 && abs(drawn.bottom - owned.bottom) < 0.000001)
        itemFrames.append(["staff": item.staffNumber, "x": item.xPosition,
            "drawnLines": drawn.lineCount, "ownedLines": owned.lineCount,
            "drawnScale": drawn.dimensions.staffScale, "ownedScale": owned.dimensions.staffScale,
            "drawnBottom": Double(drawn.bottom), "ownedBottom": Double(owned.bottom),
            "source": String(describing: item.sourceLocation)])
    }
    let declarationSources = product.writtenNotationProjection.staffLayout.staves.values.flatMap { $0 }
        .filter { $0.sourceLocation?.measure == firstMeasure.occurrenceID && $0.sourceLocation?.elementPath != nil }
        .compactMap(\.sourceLocation).sorted { $1.isAfter($0) }
    let groupOwner = try #require(product.writtenNotationProjection.staffLayout.groupSpans.compactMap(\.sourceLocation)
        .first { $0.measure == firstMeasure.occurrenceID && $0.elementPath == nil })
    let a = try #require(declarationSources.first), b = try #require(declarationSources.last)
    let sourceOrder: [String: Any] = [
        "a": String(describing: a), "b": String(describing: b), "owner": String(describing: groupOwner),
        "aAfterOwner": a.isAfter(groupOwner), "ownerAfterA": groupOwner.isAfter(a),
        "bAfterOwner": b.isAfter(groupOwner), "ownerAfterB": groupOwner.isAfter(b),
        "bAfterA": b.isAfter(a)
    ]
    var repeated: [[String: Any]] = []
    for index in 0..<8 {
        let value = index == 0 ? firstPresentation : openingPresentation()
        let frame = value.viewportLayout.staffGeometry.frame(at: 0.5)
        let lines = firstFrame.staffNumbers.map { frame.staff($0).lineCount }
        let scales = firstFrame.staffNumbers.map { frame.staff($0).dimensions.staffScale }
        #expect(lines == [5, 3, 5, 5, 5])
        #expect(scales == [0.75, 0.75, 1.25, 1.25, 1.25])
        repeated.append(["index": index, "lines": lines, "scales": scales])
        if index > 0 { _ = try captureStaffProduct(value, name: name + "-first-repeat-\(index)") }
    }
    try JSONSerialization.data(withJSONObject: ["barlines": firstRecords, "outsideGray": firstOutsideGray,
        "regions": firstRegions, "itemFrames": itemFrames, "sourceOrder": sourceOrder, "repeatedFrames": repeated,
        "visibleBottom": Double(firstFrame.bottom), "globalUnit": Double(firstLayout.globalUnit),
        "owners": firstOwners.map { String(describing: $0) }.sorted()],
        options: [.prettyPrinted, .sortedKeys]).write(to: staffEvidenceDirectory().appending(path: name + "-first-geometry.json"))
    print("ZERO_OWNER_OPENING|outsideGray=\(firstOutsideGray)|bottom=\(firstFrame.bottom)|bars=\(firstRecords.count)")
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1100, height: 900), lineSpacing: 12, prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: owners),
        context: .init(attributeTimeline: timeline, atTick: measure.startTick), focusedHand: nil,
        scrollTick: Double(measure.startTick) + Double(measure.endTick - measure.startTick) / 2)
    let layout = presentation.viewportLayout, header = layout.staffGeometry.header
    #expect(header.staffNumbers.filter { header.staff($0).prints } == [1])
    let bottom = header.staff(1).bottom
    var records: [[String: Any]] = []
    for barline in presentation.notationLayout.barlines {
        var anchors: [[String: Any]] = []
        for anchor in barline.staffAnchors {
            let staff = layout.staffGeometry.frame(atTick: anchor.tick ?? barline.tick, atSource: anchor.sourceLocation).staff(anchor.staff)
            anchors.append(["staff": anchor.staff, "visible": staff.prints, "bottom": Double(staff.bottom),
                "owner": String(describing: anchor.sourceLocation?.measure)])
            if staff.prints { #expect(staff.bottom <= bottom) }
        }
        records.append(["tick": barline.tick, "x": barline.xPosition, "anchors": anchors])
    }
    let raster = try captureStaffProduct(presentation, name: name + "-selected")
    var outsideGray = 0
    for barline in presentation.notationLayout.barlines {
        let x = Int(layout.xPosition(barline.xPosition, clamped: false) + raster.translation.x)
        let firstY = max(0, Int(ceil(bottom + raster.translation.y + layout.globalUnit)))
        guard firstY < raster.height else { continue }
        for y in firstY..<raster.height { for px in max(0, x - 1)...min(raster.width - 1, x + 1) {
            let i = (y * raster.width + px) * 4
            let r = Int(raster.bytes[i]), g = Int(raster.bytes[i + 1]), b = Int(raster.bytes[i + 2])
            if r < 245 && max(r, g, b) - min(r, g, b) <= 2 { outsideGray += 1 }
        } }
    }
    #expect(outsideGray == 0)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(
        projection: product.writtenNotationProjection, measureSpans: product.writtenMeasureSpans, attributeTimeline: timeline,
        title: "Part groups", composer: "", size: .init(width: 1100, height: 2200), maximumPages: 2)
    #expect(pages.count == 1)
    _ = try captureStaffPaper(try #require(pages.first), name: name + "-paper")
    try JSONSerialization.data(withJSONObject: ["barlines": records, "outsideGray": outsideGray,
        "visibleBottom": Double(bottom), "owners": owners.map { String(describing: $0) }.sorted()],
        options: [.prettyPrinted, .sortedKeys]).write(to: staffEvidenceDirectory().appending(path: name + "-geometry.json"))
    print("ZERO_OWNER_BOUNDARY|outsideGray=\(outsideGray)|bars=\(records.count)|notes=\(product.performancePlan.noteEvents.count)")
}

@MainActor
@Test(arguments: [false, true], ["note", "rest", "grace", "words", "wedge", "line", "attributes"])
func implicitOpeningBoundaryUsesTheFirstActualContent(timewise: Bool, kind: String) async throws {
    try PianoNotationFont.register()
    let initial = "<attributes><divisions>1</divisions><staves>1</staves><clef><sign>G</sign><line>2</line></clef></attributes>"
    let prefix = "<attributes><staff-details><staff-lines>3</staff-lines><staff-size scaling=\"100\">75</staff-size></staff-details></attributes>"
    let later = "<attributes><staff-details><staff-lines>7</staff-lines></staff-details></attributes>"
    let content: String
    switch kind {
    case "note":
        content = "<note color=\"#FF0000\"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>"
    case "rest":
        content = "<note color=\"#FF0000\"><rest/><duration>1</duration><type>quarter</type></note>"
    case "grace":
        content = "<note color=\"#FF0000\"><grace/><pitch><step>C</step><octave>5</octave></pitch><type>eighth</type></note>"
    case "words":
        content = "<direction><direction-type><words color=\"#FF0000\">First content</words></direction-type></direction>"
    case "wedge":
        content = "<direction><direction-type><wedge type=\"crescendo\" number=\"1\" color=\"#FF0000\"/></direction-type></direction>"
    case "line":
        content = "<direction><direction-type><bracket type=\"start\" number=\"1\" line-end=\"down\" color=\"#FF0000\"/></direction-type></direction>"
    default:
        content = ""
    }
    let stop = kind == "wedge"
        ? "<direction><direction-type><wedge type=\"stop\" number=\"1\" color=\"#FF0000\"/></direction-type></direction>"
        : kind == "line"
            ? "<direction><direction-type><bracket type=\"stop\" number=\"1\" line-end=\"down\" color=\"#FF0000\"/></direction-type></direction>"
            : ""
    let next = "<note color=\"#0000FF\"><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>" + stop
    let name = "zero-opening-content-\(kind)-\(timewise)"
    let product = try await prepareStaffProduct(zeroBoundaryXML([initial + prefix + content + later, next], timewise: timewise), name: name)
    let measure = try #require(product.writtenMeasureSpans.first)
    let projection = product.writtenNotationProjection
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: projection, measureSpans: product.writtenMeasureSpans, usesWrittenPrintLayout: true))
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1000, height: 650), lineSpacing: 14, prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: [measure.occurrenceID]),
        context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: measure.startTick) },
        focusedHand: nil, scrollTick: Double(measure.startTick))
    let layout = presentation.viewportLayout
    // The fixed header owns the first implicit opening; the body must not
    // introduce a second barline or use the later declaration for its header.
    let closing = try #require(presentation.notationLayout.barlines.first)
    #expect(presentation.notationLayout.barlines.count == 1)
    let last = try #require(closing.staffAnchors.first)
    let firstStaff = layout.staffGeometry.header.staff(1)
    let lastStaff = layout.staffGeometry.frame(atTick: last.tick ?? closing.tick, atSource: last.sourceLocation).staff(1)
    let selected = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: measure.startTick..<measure.endTick,
        activeMeasureOccurrences: [measure.occurrenceID])
    let range = try #require(prepared.activePositionRange(selected))
    #expect(range.lowerBound == 0 && range.lowerBound < range.upperBound)
    #expect(last.sourceLocation?.measure == measure.occurrenceID && closing.tick == measure.endTick)
    #expect(firstStaff.lineCount == (kind == "attributes" ? 7 : 3))
    #expect(firstStaff.dimensions.staffScale == 0.75)
    #expect(lastStaff.lineCount == 7 && lastStaff.dimensions.staffScale == 0.75)
    let raster = try captureStaffProduct(presentation, name: name)
    if ["note", "rest", "grace", "words"].contains(kind) { #expect(!raster.redPixels.isEmpty) }
    try JSONSerialization.data(withJSONObject: [
        "kind": kind, "opening": "fixed header",
        "closing": String(describing: last.sourceLocation),
        "openingLines": firstStaff.lineCount, "closingLines": lastStaff.lineCount,
        "headerLines": layout.staffGeometry.header.staff(1).lineCount,
        "openingScale": firstStaff.dimensions.staffScale,
        "firstPosition": range.lowerBound, "lastX": closing.xPosition,
        "redPixels": raster.redPixels.count
    ], options: [.prettyPrinted, .sortedKeys]).write(to: staffEvidenceDirectory().appending(path: name + "-geometry.json"))
    print("ZERO_OPENING_CONTENT|\(kind)|timewise=\(timewise)|opening=\(firstStaff.lineCount)|header=\(layout.staffGeometry.header.staff(1).lineCount)|closing=\(lastStaff.lineCount)")
}

@MainActor
@Test(arguments: [false, true])
func selectedSharedBarlineKeepsTheIncomingRepeatOnly(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let note = "<note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>"
    let first = "<attributes><divisions>1</divisions><staves>1</staves><clef><sign>G</sign><line>2</line></clef></attributes>" + note
        + "<barline location=\"right\"><bar-style color=\"#FF0000\">light-heavy</bar-style><repeat direction=\"backward\"/></barline>"
    let second = "<barline location=\"left\"><bar-style color=\"#0000FF\">heavy-light</bar-style><repeat direction=\"forward\"/></barline>" + note
    let name = "zero-owner-repeat-\(timewise)"
    let product = try await prepareStaffProduct(staffDocument([first, second, note], timewise: timewise), name: name)
    let measure = try #require(product.measureSpans.first { $0.sourceMeasureIndex == 2 })
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: product.notationProjection, measureSpans: product.measureSpans))
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1200, height: 600), lineSpacing: 14, prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: measure.startTick..<measure.endTick,
            activeMeasureOccurrences: [measure.occurrenceID]),
        context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: measure.startTick) },
        focusedHand: nil, scrollTick: Double(measure.startTick))
    let boundary = try #require(presentation.notationLayout.barlines.first { $0.tick == measure.startTick })
    #expect(boundary.appearance.forward && !boundary.appearance.backward)
    #expect(boundary.appearance.layers.map(\.argb) == [0xFF0000FF])
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
    #expect(product.performancePlan.noteEvents.count == 3)
}

private func zeroBoundaryXML(_ measures: [String], timewise: Bool) -> String {
    let root = timewise ? "score-timewise" : "score-partwise"
    let list = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = measures.enumerated().map { index, content in
        "<measure number=\"\(index + 1)\" implicit=\"yes\">"
            + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    return "<\(root) version=\"4.0\">\(list)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
}

@MainActor
@Test(arguments: [false, true])
func sameTickRestUsesItsWrittenStaffCenter(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let first = "<attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef><staff-details><staff-lines>9</staff-lines><staff-size>125</staff-size></staff-details></attributes><note color=\"#FF0000\"><grace/><rest/><type>quarter</type></note>"
    var rasters: [StaffRaster] = []
    for lines in [5, 9] {
        let name = "zero-rest-center-\(timewise)-\(lines)"
        let second = "<attributes><staff-details><staff-lines>\(lines)</staff-lines></staff-details></attributes><note color=\"#0000FF\"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
        let product = try await prepareStaffProduct(zeroBoundaryXML([first, second], timewise: timewise), name: name)
        let owner = try #require(product.notationProjection.measureOccurrences.first { $0.sourceMeasureID.sourceMeasureIndex == 1 })
        let presentation = staffPresentation(product, overlay: .init(activeEventIDs: [], activeTickRange: 0..<1, activeMeasureOccurrences: [owner]))
        let rest = try #require(presentation.notationLayout.rests.first)
        #expect(rest.sourceLocation?.measure == owner)
        #expect(rest.staffStep == 8)
        #expect(presentation.viewportLayout.staffGeometry.frame(atTick: rest.tick, atSource: rest.sourceLocation).staff(1).lineCount == 9)
        let raster = try captureStaffProduct(presentation, name: name)
        #expect(!raster.redPixels.isEmpty)
        rasters.append(raster)
        print("ZERO_REST_CENTER|\(name)|step=\(rest.staffStep)|red=\(raster.redPixels.count)")
    }
    #expect(rasters[0].width == rasters[1].width && rasters[0].height == rasters[1].height)
    #expect(Set(rasters[0].redPixels.map { $0.1 * rasters[0].width + $0.0 })
        == Set(rasters[1].redPixels.map { $0.1 * rasters[1].width + $0.0 }))
}

@MainActor
@Test(arguments: [false, true])
func trailingGraceAtPositiveMeasureEndKeepsItsActualOwner(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let first = "<attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes><note color=\"#0000FF\"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note><note color=\"#FF0000\"><grace/><pitch><step>D</step><octave>4</octave></pitch><type>eighth</type></note>"
    let second = "<print new-system=\"yes\"/><note color=\"#0000FF\"><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
    let name = "zero-tail-grace-\(timewise)"
    let product = try await prepareStaffProduct(zeroBoundaryXML([first, second], timewise: timewise), name: name)
    let grace = try #require(product.notationProjection.sourceNotes.first { $0.isGrace })
    let firstMeasure = try #require(product.measureSpans.first)
    #expect(grace.writtenOnTick == firstMeasure.endTick)
    #expect(grace.sourceLocation?.measure == firstMeasure.occurrenceID)
    let visit = try #require(product.notationProjection.performedOccurrences.first { $0.sourceNoteID == grace.id })
    #expect(visit.sourceLocation?.measure == firstMeasure.occurrenceID)
    let presentation = staffPresentation(product, overlay: .init(activeEventIDs: [],
        activeTickRange: firstMeasure.startTick..<firstMeasure.endTick, activeMeasureOccurrences: [firstMeasure.occurrenceID]))
    #expect(presentation.notationLayout.items.contains { $0.occurrenceID == visit.id.description })
    let raster = try captureStaffProduct(presentation, name: name)
    #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: product.notationProjection,
        measureSpans: product.measureSpans, attributeTimeline: try #require(product.attributeTimeline),
        title: name, composer: "", size: .init(width: 1400, height: 1200), maximumPages: 1)
    let page = try #require(pages.first)
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, page, nil)
    #expect(CGImageDestinationFinalize(destination))
    print("ZERO_TAIL_GRACE|\(name)|tick=\(grace.writtenOnTick)|owner=\(String(describing: grace.sourceLocation))|red=\(raster.redPixels.count)")
}

@MainActor
@Test(arguments: [false, true], ["multiple-rest", "measure-repeat"])
func selectedMeasureStyleRetainsCoveredOwnersAndActualBoundaries(timewise: Bool, family: String) async throws {
    try PianoNotationFont.register()
    let initial = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes><note color=\"#0000FF\"><grace/><pitch><step>C</step><octave>5</octave></pitch><type>eighth</type></note>"
    let body = family == "multiple-rest"
        ? "<note><rest measure=\"yes\"/><duration>4</duration></note>"
        : "<note color=\"#0000FF\"><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><type>whole</type></note>"
    let declaration = family == "multiple-rest" ? "<multiple-rest>2</multiple-rest>" : "<measure-repeat type=\"start\">2</measure-repeat>"
    let stop = family == "multiple-rest" ? "" : "<attributes><measure-style><measure-repeat type=\"stop\"/></measure-style></attributes>"
    let name = "zero-style-owner-\(timewise)-\(family)"
    let product = try await prepareStaffProduct(zeroBoundaryXML([initial,
        "<attributes><measure-style color=\"#FF0000\">\(declaration)</measure-style></attributes>" + body,
        "<print new-system=\"yes\"/>" + body,
        stop + "<note color=\"#0000FF\"><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>"
    ], timewise: timewise), name: name)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: product.notationProjection, measureSpans: product.measureSpans))
    let full = staffPresentation(product, width: 2400)
    let placement = try #require(full.notationLayout.measureStyles.first)
    let symbol = placement.symbol
    let left = try #require(full.notationLayout.barlines.filter { $0.tick == symbol.startTick }.map(\.xPosition).max())
    let right = try #require(full.notationLayout.barlines.first { $0.tick == symbol.endTick }?.xPosition)
    #expect(abs(placement.xPosition - (left + right) / 2) < 1e-12)
    let selected = try #require(product.measureSpans.first { $0.sourceMeasureIndex == 3 })
    let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: selected.startTick..<selected.endTick,
        activeMeasureOccurrences: [selected.occurrenceID])
    let scoped = GrandStaffNotationPresentationViewModel().makePresentation(size: .init(width: 1200, height: 600),
        lineSpacing: 14, prepared: prepared, overlay: overlay,
        context: product.attributeTimeline.map { .init(attributeTimeline: $0, atTick: selected.startTick) },
        focusedHand: nil, scrollTick: Double(selected.startTick))
    #expect(scoped.notationLayout.measureStyles.count == 1)
    let fullRaster = try captureStaffProduct(full, name: name + "-full")
    let raster = try captureStaffProduct(scoped, name: name + "-selected")
    #expect(!fullRaster.redPixels.isEmpty && !raster.redPixels.isEmpty)
    print("ZERO_STYLE_OWNER|\(name)|actualX=\(placement.xPosition)|expectedX=\((left + right) / 2)|selected=\(scoped.notationLayout.measureStyles.count)|red=\(raster.redPixels.count)")
}

@MainActor
@Test(arguments: [false, true])
func writtenSplitPartMeasuresAlignWithoutChangingTheirSourceTicks(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let parts = ["R", "L"]
    let list = "<part-list><part-group type=\"start\"><group-symbol>brace</group-symbol></part-group>"
        + parts.map { "<score-part id=\"\($0)\"><part-name>Piano \($0 == "R" ? "Right" : "Left")</part-name></score-part>" }.joined()
        + "<part-group type=\"stop\"/></part-list>"
    func measure(_ part: String, _ index: Int) -> String {
        let initial = index == 1 ? "<attributes><divisions>1</divisions><clef><sign>\(part == "R" ? "G" : "F")</sign><line>\(part == "R" ? 2 : 4)</line></clef></attributes>" : "<print new-system=\"yes\"/>"
        let grace = part == "L" && index == 1
        return initial + "<note color=\"\(index == 1 ? "#0000FF" : "#FF0000")\">\(grace ? "<grace/>" : "")<pitch><step>\(index == 1 ? "C" : "E")</step><octave>\(part == "R" ? 5 : 3)</octave></pitch>\(grace ? "" : "<duration>1</duration>")<type>\(grace ? "eighth" : "quarter")</type></note>"
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise
        ? (1...2).map { index in "<measure number=\"\(index)\" implicit=\"yes\">" + parts.map { "<part id=\"\($0)\">\(measure($0, index))</part>" }.joined() + "</measure>" }.joined()
        : parts.map { part in "<part id=\"\(part)\">" + (1...2).map { "<measure number=\"\($0)\" implicit=\"yes\">\(measure(part, $0))</measure>" }.joined() + "</part>" }.joined()
    let name = "zero-written-split-\(timewise)"
    let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(body)</\(root)>", name: name)
    let ticks = Dictionary(grouping: product.scoreContext.sourceScore.notes, by: \.partID).mapValues { $0.map(\.tick) }
    #expect(ticks["R"] == [0, 3840] && ticks["L"] == [0, 0])
    let full = staffPresentation(product, width: 2400)
    let later = full.notationLayout.items.filter { $0.sourceLocation?.measure.sourceMeasureID.sourceMeasureIndex == 2 }
    #expect(later.count == 2)
    let positions = later.map(\.xPosition)
    #expect(abs((positions.max() ?? 0) - (positions.min() ?? 0)) < 1e-12)
    let earlier = full.notationLayout.items.filter { $0.sourceLocation?.measure.sourceMeasureID.sourceMeasureIndex == 1 }
    #expect((positions.min() ?? 0) > (earlier.map(\.xPosition).max() ?? 0))
    let owners = Set(product.notationProjection.measureOccurrences.filter { $0.sourceMeasureID.sourceMeasureIndex == 2 })
    let selected = staffPresentation(product, tick: 3840, overlay: .init(activeEventIDs: [], activeTickRange: 3840..<7680,
        activeMeasureOccurrences: owners))
    #expect(selected.notationLayout.items.count == 2)
    let fullRaster = try captureStaffProduct(full, name: name + "-full")
    let selectedRaster = try captureStaffProduct(selected, name: name + "-selected")
    #expect(!fullRaster.redPixels.isEmpty && !selectedRaster.redPixels.isEmpty && selectedRaster.bluePixels.isEmpty)
    let geometry = full.notationLayout.items.map { ["id": $0.id, "tick": $0.tick, "x": $0.xPosition,
        "owner": String(describing: $0.sourceLocation)] as [String: Any] }
    try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
        .write(to: staffEvidenceDirectory().appending(path: name + "-geometry.json"))
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: product.notationProjection,
        measureSpans: product.measureSpans, attributeTimeline: try #require(product.attributeTimeline),
        title: name, composer: "", size: .init(width: 1400, height: 1200), maximumPages: 1)
    let page = try #require(pages.first)
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, page, nil)
    #expect(CGImageDestinationFinalize(destination))
    print("ZERO_WRITTEN_SPLIT|\(name)|positions=\(positions)|sourceTicks=\(ticks)")
}

@MainActor
@Test(arguments: [false, true], [false, true])
func localPartStateQueriesKeepTheSameActualMeasure(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    let parts = ["R", "L"]
    let names = ["R": "Piano Right", "L": "Piano Left"]
    let lines = [9, 3, 7], signs = ["F", "C", "G"], clefLines = [4, 2, 2]
    let list = "<part-list><part-group type=\"start\"><group-symbol>brace</group-symbol></part-group>"
        + parts.map { "<score-part id=\"\($0)\"><part-name>\(names[$0]!)</part-name></score-part>" }.joined()
        + "<part-group type=\"stop\"/></part-list>"
    func measure(_ part: String, _ index: Int) -> String {
        let initial = "<attributes>\(index == 0 ? "<divisions>1</divisions>" : "")"
            + "<clef><sign>\(part == "R" ? "G" : signs[index])</sign><line>\(part == "R" ? 2 : clefLines[index])</line></clef>"
            + "<staff-details><staff-lines>\(part == "R" ? 5 : lines[index])</staff-lines></staff-details></attributes>"
        let grace = part == "L" && index < 2
        let note = "<note color=\"\(part == "R" ? "#0000FF" : "#FF0000")\">\(grace ? "<grace/>" : "")<pitch><step>C</step><octave>\(part == "R" ? 5 : 3)</octave></pitch>\(grace ? "" : "<duration>1</duration>")<type>\(grace ? "eighth" : "quarter")</type></note>"
        return (index > 0 ? "<print new-system=\"yes\"/>" : "") + initial
            + (index == 0 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
            + note + (index == 2 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise
        ? (0..<3).map { index in "<measure number=\"\(index + 1)\" implicit=\"yes\">" + parts.map { "<part id=\"\($0)\">\(measure($0, index))</part>" }.joined() + "</measure>" }.joined()
        : parts.map { part in "<part id=\"\(part)\">" + (0..<3).map { "<measure number=\"\($0 + 1)\" implicit=\"yes\">\(measure(part, $0))</measure>" }.joined() + "</part>" }.joined()
    let name = "zero-local-state-\(timewise)-\(performed)"
    let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(body)</\(root)>",
        name: name, options: performed ? .referencePlayback : .written)
    let sourceTicks = Dictionary(grouping: product.scoreContext.sourceScore.notes, by: \.partID).mapValues { $0.map(\.tick) }
    #expect(sourceTicks["R"] == [0, 3840, 7680] && sourceTicks["L"] == [0, 0, 0])
    let timeline = try #require(product.attributeTimeline), scope = try #require(timeline.displayStaffScopes[2])
    let full = staffPresentation(product, width: 3600)
    let upper = full.notationLayout.items.filter { $0.sourceLocation?.measure.sourceMeasureID.partID == "R" }
    #expect(upper.count == (performed ? 6 : 3))
    for item in upper {
        let source = try #require(item.sourceLocation)
        let index = source.measure.sourceMeasureID.sourceMeasureIndex - 1
        let frame = full.viewportLayout.staffGeometry.frame(atTick: item.tick, atSource: source)
        let staff = frame.staff(2)
        #expect(staff.lineCount == lines[index], "A different Part's local clock cannot choose the target staff state")
        let groupMembers = frame.state.groups.compactMap { group -> [Int]? in
            if case .partGroup = group.identity { return group.staffNumbers }
            return nil
        }
        #expect(groupMembers == [[1, 2]], "The declared cross-Part brace keeps both present staffs in the same visit")
        #expect(timeline.clef(atTick: item.tick, partID: scope.partID, staffNumber: scope.staff ?? 1,
            atSource: source)?.signToken == signs[index])
    }
    let selectedOwners = Set(product.notationProjection.measureOccurrences.filter { $0.occurrenceIndex == 1 })
    let selected = staffPresentation(product, tick: 3840,
        overlay: .init(activeEventIDs: [], activeTickRange: 3840..<7680, activeMeasureOccurrences: selectedOwners))
    #expect(selected.notationLayout.items.count == 2)
    #expect(selected.viewportLayout.staffGeometry.header.staff(2).lineCount == 3)
    let image = try captureStaffProduct(selected, name: name + "-selected")
    #expect(!image.redPixels.isEmpty && !image.bluePixels.isEmpty)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: product.notationProjection,
        measureSpans: product.measureSpans, attributeTimeline: timeline,
        title: name, composer: "", size: .init(width: 1400, height: 1800), maximumPages: 1)
    let destination = try #require(CGImageDestinationCreateWithURL(
        staffEvidenceDirectory().appending(path: name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(pages.first), nil)
    #expect(CGImageDestinationFinalize(destination))
    print("ZERO_LOCAL_STATE|\(name)|staves=\(upper.map { full.viewportLayout.staffGeometry.frame(atTick: $0.tick, atSource: $0.sourceLocation).staff(2).lineCount })|sourceTicks=\(sourceTicks)")
}

@MainActor
@Test(arguments: [false, true], [false, true])
func localPartInterpolationUsesItsActualMeasureWithoutANoteAnchor(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    for leadingZero in [false, true] {
        for boundaryOnly in [false, true] {
            let parts = ["R", "L"]
            func body(_ part: String, _ measure: Int) -> String {
                let attributes = measure == 0
                    ? "<attributes><divisions>2</divisions><clef><sign>G</sign><line>2</line></clef></attributes>" : ""
                func note(grace: Bool, duration: Int = 2) -> String {
                    "<note>\(grace ? "<grace/>" : "")<pitch><step>C</step><octave>4</octave></pitch>\(grace ? "" : "<duration>\(duration)</duration>")<type>\(grace ? "eighth" : duration == 4 ? "half" : "quarter")</type></note>"
                }
                if measure == 0 {
                    return attributes + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
                        + note(grace: leadingZero && part == "L")
                }
                if measure == 2 {
                    return note(grace: false) + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
                }
                let color = part == "R" ? "#0000FF" : "#FF0000"
                let start = "<direction placement=\"above\"><direction-type><words color=\"\(color)\" font-size=\"14\">LOCAL</words></direction-type><direction-type><bracket type=\"start\" number=\"1\" line-end=\"none\" line-type=\"solid\" color=\"\(color)\"/></direction-type><offset>1</offset></direction>"
                let stop = "<direction placement=\"above\"><direction-type><bracket type=\"stop\" number=\"1\" line-end=\"none\" line-type=\"solid\" color=\"\(color)\"/></direction-type><offset>3</offset></direction>"
                return "<print new-system=\"yes\"/>" + start + stop
                    + (boundaryOnly ? "<forward><duration>4</duration></forward>" : note(grace: false, duration: 4))
            }
            let list = "<part-list><score-part id=\"R\"><part-name>Piano Right</part-name></score-part><score-part id=\"L\"><part-name>Piano Left</part-name></score-part></part-list>"
            let root = timewise ? "score-timewise" : "score-partwise"
            let measures = timewise
                ? (0..<3).map { index in "<measure number=\"\(index + 1)\" implicit=\"yes\">" + parts.map { "<part id=\"\($0)\">\(body($0, index))</part>" }.joined() + "</measure>" }.joined()
                : parts.map { part in "<part id=\"\(part)\">" + (0..<3).map { "<measure number=\"\($0 + 1)\" implicit=\"yes\">\(body(part, $0))</measure>" }.joined() + "</part>" }.joined()
            let name = "zero-local-interpolation-\(timewise)-\(performed)-\(leadingZero)-\(boundaryOnly)"
            let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(measures)</\(root)>",
                name: name, options: performed ? .referencePlayback : .written)
            let facts = product.performancePlan.noteEvents
            let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
                projection: product.notationProjection, measureSpans: product.measureSpans))
            let complete = GrandStaffNotationLayoutService().makeLayout(
                prepared: prepared, viewportWidthStaffSpaces: 10000, scrollTick: 0)
            let marks = complete.marks.filter { $0.text == "LOCAL" }
            #expect(marks.count == (performed ? 4 : 2))
            for occurrence in performed ? [1, 4] : [1] {
                let pair = marks.filter { $0.sourceLocation?.measure.occurrenceIndex == occurrence }
                #expect(pair.count == 2)
                if pair.count == 2 { #expect(pair[0].xPosition == pair[1].xPosition) }
                let lines = complete.directionLines.filter { $0.startEndpoint.sourceLocation?.measure.occurrenceIndex == occurrence }
                #expect(lines.count == 2)
                if lines.count == 2 {
                    #expect(lines[0].body?.start.x == lines[1].body?.start.x)
                    #expect(lines[0].body?.end.x == lines[1].body?.end.x)
                }
            }
            let owners = Set(product.notationProjection.measureOccurrences.filter { $0.occurrenceIndex == 1 })
            let primary = try #require(product.notationProjection.measureSpans.first { $0.partID == "R" && $0.occurrenceIndex == 1 })
            let selected = staffPresentation(product, tick: primary.startTick, overlay: .init(activeEventIDs: [],
                activeTickRange: primary.startTick..<primary.endTick, activeMeasureOccurrences: owners))
            let raster = try captureStaffProduct(selected, name: name + "-selected")
            #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
            #expect(Set(raster.redPixels.map(\.0)) == Set(raster.bluePixels.map(\.0)))
            #expect(product.performancePlan.noteEvents == facts)
            print("ZERO_LOCAL_INTERPOLATION|\(name)|marks=\(marks.map { ($0.tick, $0.xPosition) })|redX=\(raster.redPixels.map(\.0).min() ?? -1)...\(raster.redPixels.map(\.0).max() ?? -1)|blueX=\(raster.bluePixels.map(\.0).min() ?? -1)...\(raster.bluePixels.map(\.0).max() ?? -1)")
        }
    }
}

@MainActor
@Test(arguments: [false, true], [false, true])
func localPartHarmonicAndWedgeAnchorsKeepTheirActualVisit(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    for family in ["harmony", "figure", "wedge"] {
        for leadingZero in [false, true] {
            func body(_ part: String, _ index: Int) -> String {
                let grace = index == 0 && part == "L" && leadingZero
                let attrs = index == 0
                    ? "<attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>" : ""
                let color = part == "R" ? "#0000FF" : "#FF0000"
                let mark: String
                if index != 1 { mark = "" }
                else if family == "harmony" {
                    mark = "<harmony color=\"\(color)\" default-x=\"20\"><root><root-step default-x=\"0\">C</root-step></root><kind>major</kind></harmony>"
                } else if family == "figure" {
                    mark = "<figured-bass color=\"\(color)\"><figure><figure-number default-x=\"0\">6</figure-number><extend/></figure><duration>3</duration></figured-bass>"
                } else {
                    mark = "<direction placement=\"above\"><direction-type><wedge type=\"crescendo\" number=\"1\" color=\"\(color)\"/></direction-type><offset>1</offset></direction>"
                        + "<direction placement=\"above\"><direction-type><wedge type=\"stop\" number=\"1\" color=\"\(color)\"/></direction-type><offset>3</offset></direction>"
                }
                let rest = index == 1 && family == "figure"
                let content = rest ? "<rest measure=\"yes\"/>" : "<pitch><step>C</step><octave>4</octave></pitch>"
                let duration = index == 1 ? 4 : 2
                let note = "<note>\(grace ? "<grace/>" : "")\(content)\(grace ? "" : "<duration>\(duration)</duration>")<type>\(grace ? "eighth" : duration == 4 ? "half" : "quarter")</type></note>"
                return attrs + (index == 0 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
                    + mark + note + (index == 2 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
            }
            let parts = ["R", "L"]
            let list = "<part-list><score-part id=\"R\"><part-name>Piano Right</part-name></score-part><score-part id=\"L\"><part-name>Piano Left</part-name></score-part></part-list>"
            let root = timewise ? "score-timewise" : "score-partwise"
            let measures = timewise
                ? (0..<3).map { index in "<measure number=\"\(index + 1)\" implicit=\"yes\">" + parts.map { "<part id=\"\($0)\">\(body($0, index))</part>" }.joined() + "</measure>" }.joined()
                : parts.map { part in "<part id=\"\(part)\">" + (0..<3).map { "<measure number=\"\($0 + 1)\" implicit=\"yes\">\(body(part, $0))</measure>" }.joined() + "</part>" }.joined()
            let name = "zero-local-attachment-\(family)-\(timewise)-\(performed)-\(leadingZero)"
            let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(measures)</\(root)>",
                name: name, options: performed ? .referencePlayback : .written)
            let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
                projection: product.notationProjection, measureSpans: product.measureSpans))
            let complete = GrandStaffNotationLayoutService().makeLayout(
                prepared: prepared, viewportWidthStaffSpaces: 10000, scrollTick: 0)
            let marks = complete.marks.filter { $0.pointInk?.harmonicGeometry != nil }
            if family != "wedge" { #expect(marks.count == (performed ? 4 : 2)) }
            for visit in performed ? [1, 4] : [1] {
                let pair = marks.filter { $0.sourceLocation?.measure.occurrenceIndex == visit }
                if family != "wedge" {
                    let a = try #require(pair.first?.pointInk?.harmonicAnchor)
                    let b = try #require(pair.last?.pointInk?.harmonicAnchor)
                    #expect(pair.count == 2 && a == b)
                }
                if family == "figure" {
                    let lines = prepared.figureExtensions.segments.filter {
                        if case let .measure(measure, _) = $0.startOwner { return measure.occurrenceIndex == visit }
                        return false
                    }
                    #expect(lines.count == 2)
                    if lines.count == 2 {
                        #expect(lines[0].body.start.x == lines[1].body.start.x)
                        #expect(lines[0].body.end.x == lines[1].body.end.x)
                    }
                } else if family == "wedge" {
                    let lines = prepared.wedges.filter {
                        $0.start.staffAnchor.weights.keys.contains { $0.sourceLocation?.measure.occurrenceIndex == visit }
                    }
                    #expect(lines.count == 2)
                    if lines.count == 2 {
                        #expect(lines[0].start.x == lines[1].start.x)
                        #expect(lines[0].end.x == lines[1].end.x)
                    }
                }
            }
            let owners = Set(product.notationProjection.measureOccurrences.filter { $0.occurrenceIndex == 1 })
            let primary = try #require(product.notationProjection.measureSpans.first { $0.partID == "R" && $0.occurrenceIndex == 1 })
            let selected = staffPresentation(product, tick: primary.startTick, overlay: .init(activeEventIDs: [],
                activeTickRange: primary.startTick..<primary.endTick, activeMeasureOccurrences: owners))
            let raster = try captureStaffProduct(selected, name: name + "-selected")
            #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
            #expect(Set(raster.redPixels.map(\.0)) == Set(raster.bluePixels.map(\.0)))
            print("ZERO_LOCAL_ATTACHMENT|\(name)|anchors=\(marks.compactMap { $0.pointInk?.harmonicAnchor })|redX=\(raster.redPixels.map(\.0).min() ?? -1)...\(raster.redPixels.map(\.0).max() ?? -1)|blueX=\(raster.bluePixels.map(\.0).min() ?? -1)...\(raster.bluePixels.map(\.0).max() ?? -1)")
        }
    }
}

@MainActor
@Test(arguments: [false, true], [false, true])
func structuralPartClockDoesNotFollowSourcePartOrder(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    for leadingZero in [false, true] {
        let parts = ["L", "R"], lines = [9, 3, 7], signs = ["F", "C", "G"]
        func measure(_ part: String, _ index: Int) -> String {
            let grace = part == "L" && index == 0 && leadingZero
            let clefLine = part == "R" ? 2 : [4, 2, 2][index]
            let attributes = "<attributes>\(index == 0 ? "<divisions>1</divisions>" : "")"
                + "<clef><sign>\(part == "R" ? "G" : signs[index])</sign><line>\(clefLine)</line></clef>"
                + "<staff-details><staff-lines>\(part == "R" ? 5 : lines[index])</staff-lines></staff-details></attributes>"
            let note = "<note color=\"\(part == "R" ? "#0000FF" : "#FF0000")\">\(grace ? "<grace/>" : "")"
                + "<pitch><step>C</step><octave>\(part == "R" ? 5 : 3)</octave></pitch>"
                + "\(grace ? "" : "<duration>1</duration>")<type>\(grace ? "eighth" : "quarter")</type></note>"
            return attributes
                + (part == "R" && index == 0 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
                + note + (part == "R" && index == 2 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
        }
        let list = "<part-list><part-group type=\"start\"><group-symbol>brace</group-symbol></part-group>"
            + "<score-part id=\"L\"><part-name>Piano Left</part-name></score-part>"
            + "<score-part id=\"R\"><part-name>Piano Right</part-name></score-part><part-group type=\"stop\"/></part-list>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise
            ? (0..<3).map { index in "<measure number=\"\(index + 1)\" implicit=\"yes\">"
                + parts.map { "<part id=\"\($0)\">\(measure($0, index))</part>" }.joined() + "</measure>" }.joined()
            : parts.map { part in "<part id=\"\(part)\">" + (0..<3).map {
                "<measure number=\"\($0 + 1)\" implicit=\"yes\">\(measure(part, $0))</measure>"
            }.joined() + "</part>" }.joined()
        let name = "zero-structural-clock-\(timewise)-\(performed)-\(leadingZero)"
        let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(body)</\(root)>",
            name: name, options: performed ? .referencePlayback : .written)
        #expect(product.scoreContext.structuralPartID == "R")
        let source = product.scoreContext.sourceScore
        #expect(source.partMetadata.map(\.partID) == ["L", "R"])
        let sourceTicks = Dictionary(grouping: source.notes, by: \.partID).mapValues { $0.map(\.tick) }
        let sourceStarts = Dictionary(grouping: source.measures, by: \.partID).mapValues { $0.map(\.startTick) }
        let writtenStarts = ["R": [0, 3840, 7680], "L": leadingZero ? [0, 0, 3840] : [0, 3840, 7680]]
        #expect(sourceTicks == writtenStarts && sourceStarts == writtenStarts)
        let structuralStarts = performed ? [0, 3840, 7680, 11520, 15360, 19200] : [0, 3840, 7680]
        #expect(product.measureSpans.map(\.startTick) == structuralStarts)
        let projectedStarts = Dictionary(grouping: product.notationProjection.measureSpans, by: \.partID)
            .mapValues { $0.map(\.startTick) }
        #expect(projectedStarts == (performed ? ["R": structuralStarts, "L": structuralStarts] : writtenStarts))
        #expect(product.notationProjection.measureSpans.first?.partID == "L")
        #expect(Set(product.measureSpans.map(\.partID)) == ["R"])
        let timeline = try #require(product.attributeTimeline)
        let leftStaff = try #require(timeline.displayStaffScopes.first { $0.value.partID == "L" }?.key)
        let service = GrandStaffNotationLayoutService()
        let prepared = service.prepare(input: .init(projection: product.notationProjection, measureSpans: product.measureSpans))
        let visits = performed ? [1, 4] : [1]
        for visit in visits {
            let primary = try #require(product.measureSpans.first { $0.occurrenceIndex == visit })
            let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 10000, scrollTick: Double(primary.startTick))
            let upper = try #require(layout.items.first {
                $0.sourceLocation?.measure.sourceMeasureID.partID == "R" && $0.sourceLocation?.measure.occurrenceIndex == visit
            })
            let lower = try #require(layout.items.first {
                $0.sourceLocation?.measure.sourceMeasureID.partID == "L" && $0.sourceLocation?.measure.occurrenceIndex == visit
            })
            #expect(upper.xPosition == lower.xPosition)
            #expect(upper.xPosition == 0.5, "An unsourced scroll tick belongs to the actual structural Part")
            for tick in [primary.startTick, primary.startTick + 1920] {
                let presentation = staffPresentation(product, tick: tick)
                #expect(presentation.viewportLayout.staffGeometry.header.staff(leftStaff).lineCount == 3)
                #expect(presentation.notationLayout.context?.clefs[leftStaff]?.signToken == "C")
                let members = presentation.viewportLayout.staffGeometry.header.state.groups.compactMap { group -> [Int]? in
                    if case .partGroup = group.identity { return group.staffNumbers }
                    return nil
                }
                #expect(members == [[1, 2]])
                let raster = try captureStaffProduct(presentation, name: name + "-\(visit)-\(tick)")
                #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
            }
            print("ZERO_STRUCTURAL_CLOCK|\(name)|visit=\(visit)|tick=\(primary.startTick)|x=\(upper.xPosition)|sourcePart=L|structuralPart=R")
        }
    }
}

@MainActor
@Test
func defaultPartBraceOrderUsesOriginalPartListOrderAcrossPreparations() async throws {
    let url = HappyPianistTestFixtures.url(named: "Notation/default-part-brace-order.musicxml")
    let bytes = try Data(contentsOf: url)
    #expect(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        == "6cb658068699dfdcbb99ce3d6b81b0d585a97ee43bca7d12d7398c99bc548d26")
    let original = try await prepareStaffProduct(url: url, name: "zero-default-brace-order-0", options: .referencePlayback)
    for index in 0..<3 {
        let product = index == 0 ? original : try await prepareStaffProduct(
            url: url, name: "zero-default-brace-order-\(index)", options: .referencePlayback)
        #expect(product.writtenNotationProjection == original.writtenNotationProjection)
        #expect(product.notationProjection == original.notationProjection)
        #expect(product.performancePlan.noteEvents == original.performancePlan.noteEvents)
        for projection in [product.writtenNotationProjection, product.notationProjection] {
            let parts = projection.staffLayout.groupSpans.compactMap { group -> String? in
                if case let .part(part) = group.identity { return part }
                return nil
            }
            #expect(parts == ["P1", "P2"])
        }
    }
    let presentation = staffPresentation(original)
    let raster = try captureStaffProduct(presentation, name: "zero-default-brace-order")
    #expect(raster.width > 0 && presentation.viewportLayout.staffGeometry.header.staffNumbers == [1, 2, 3, 4])
}

@MainActor
@Test(arguments: [false, true], [false, true])
func localPartTremoloAndFanUseTheSameSourceCoordinates(timewise: Bool, performed: Bool) async throws {
    try PianoNotationFont.register()
    for family in ["tremolo", "fan"] {
        for leadingZero in [false, true] {
            let divisions = family == "fan" ? 4 : 2
            func body(_ part: String, _ measure: Int) -> String {
                let color = part == "R" ? "#0000FF" : "#FF0000"
                let attributes = measure == 0
                    ? "<attributes><divisions>\(divisions)</divisions><clef><sign>G</sign><line>2</line></clef></attributes>" : ""
                if measure != 1 {
                    let grace = part == "L" && measure == 0 && leadingZero
                    return attributes
                        + (measure == 0 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
                        + "<note>\(grace ? "<grace/>" : "")<pitch><step>C</step><octave>4</octave></pitch>"
                        + "\(grace ? "" : "<duration>\(divisions)</duration>")<type>\(grace ? "eighth" : "quarter")</type></note>"
                        + (measure == 2 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
                }
                let count = family == "fan" ? 3 : 2
                return (0..<count).map { index in
                    let duration = family == "fan" ? 1 : 2
                    let beams = family == "fan" ? (1...2).map { level in
                        "<beam number=\"\(level)\" color=\"\(color)\"\(index == 0 && level == 1 ? " fan=\"accel\"" : "")>"
                            + "\(index == 0 ? "begin" : index == count - 1 ? "end" : "continue")</beam>"
                    }.joined() : ""
                    let tremolo = family == "tremolo"
                        ? "<notations><ornaments><tremolo type=\"\(index == 0 ? "start" : "stop")\" color=\"\(color)\">2</tremolo></ornaments></notations>" : ""
                    return "<note><pitch><step>C</step><octave>4</octave></pitch><duration>\(duration)</duration>"
                        + "<type>\(family == "fan" ? "16th" : "quarter")</type><stem>up</stem>\(beams)\(tremolo)</note>"
                }.joined()
            }
            let parts = ["R", "L"], root = timewise ? "score-timewise" : "score-partwise"
            let list = "<part-list><score-part id=\"R\"><part-name>Piano Right</part-name></score-part><score-part id=\"L\"><part-name>Piano Left</part-name></score-part></part-list>"
            let measures = timewise
                ? (0..<3).map { index in "<measure number=\"\(index + 1)\" implicit=\"yes\">"
                    + parts.map { "<part id=\"\($0)\">\(body($0, index))</part>" }.joined() + "</measure>" }.joined()
                : parts.map { part in "<part id=\"\(part)\">" + (0..<3).map {
                    "<measure number=\"\($0 + 1)\" implicit=\"yes\">\(body(part, $0))</measure>"
                }.joined() + "</part>" }.joined()
            let name = "zero-local-connection-\(family)-\(timewise)-\(performed)-\(leadingZero)"
            let product = try await prepareStaffProduct("<\(root) version=\"4.0\">\(list)\(measures)</\(root)>",
                name: name, options: performed ? .referencePlayback : .written)
            let service = GrandStaffNotationLayoutService()
            let prepared = service.prepare(input: .init(projection: product.notationProjection, measureSpans: product.measureSpans))
            let full = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 10000, scrollTick: 0)
            let visits = performed ? [1, 4] : [1]
            if family == "tremolo" {
                #expect(prepared.doubleTremolos.count == visits.count * 2)
                for segment in prepared.doubleTremolos {
                    let start = try #require(full.items.first { $0.chordID == segment.startChordID })
                    let end = try #require(full.items.first { $0.chordID == segment.endChordID })
                    #expect(segment.start.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation == start.sourceLocation })
                    #expect(segment.end.staffAnchor.weights.keys.allSatisfy { $0.sourceLocation == end.sourceLocation })
                }
                for visit in visits {
                    let pair = prepared.doubleTremolos.filter { segment in
                        full.items.first { $0.chordID == segment.startChordID }?.sourceLocation?.measure.occurrenceIndex == visit
                    }
                    #expect(pair.count == 2)
                    if pair.count == 2 {
                        #expect(pair[0].start.x == pair[1].start.x)
                        #expect(pair[0].end.x == pair[1].end.x)
                    }
                }
            } else {
                #expect(full.beams.count == visits.count * 2)
                for visit in visits {
                    let pair = full.beams.filter { beam in
                        full.items.first { $0.chordID == beam.chordIDs.first }?.sourceLocation?.measure.occurrenceIndex == visit
                    }
                    #expect(pair.count == 2)
                    if pair.count == 2 {
                        let a = pair[0].chordIDs.compactMap { pair[0].fanSpacingByChordID[$0] }
                        let b = pair[1].chordIDs.compactMap { pair[1].fanSpacingByChordID[$0] }
                        #expect(a.count == 3 && b.count == 3)
                        #expect(a == b)
                        print("ZERO_LOCAL_FAN|\(name)|visit=\(visit)|a=\(a)|b=\(b)")
                    }
                }
            }
            let primary = try #require(product.measureSpans.first { $0.occurrenceIndex == 1 })
            let owners = Set(product.notationProjection.measureOccurrences.filter { $0.occurrenceIndex == 1 })
            let presentation = staffPresentation(product, tick: primary.startTick,
                overlay: .init(activeEventIDs: [], activeTickRange: primary.startTick..<primary.endTick, activeMeasureOccurrences: owners))
            let frame = presentation.viewportLayout.staffGeometry.header
            let delta = try #require(Int(exactly: frame.staff(2).top - frame.staff(1).top))
            let raster = try captureStaffProduct(presentation, name: name + "-selected")
            #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
            let red = Set(raster.redPixels.map { $0.0 + raster.width * ($0.1 - delta) })
            let blue = Set(raster.bluePixels.map { $0.0 + raster.width * $0.1 })
            let sameSupport = red == blue
            #expect(sameSupport, "The same written connection has the same native support after its actual staff translation")
            print("ZERO_LOCAL_CONNECTION|\(name)|delta=\(delta)|red=\(red.count)|blue=\(blue.count)|same=\(sameSupport)")
        }
    }
}


@MainActor
@Test(arguments: [false, true])
func staffLayoutMultipartLeftBarlineKeepsItsOwnEnteringStaff(timewise: Bool) async throws {
    try PianoNotationFont.register()
    let xml = timewise ? ##"<score-timewise version="4.0"><part-list><score-part id="P1"><part-name print-object="no">Piano Right</part-name></score-part><score-part id="P2"><part-name print-object="no">Piano Left</part-name></score-part></part-list><measure number="1"><part id="P1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>1</staves><clef><sign>G</sign><line>2</line></clef></attributes><note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note></part><part id="P2"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>F</sign><line>4</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><note><pitch><step>G</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note><backup><duration>1</duration></backup><note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>2</staff></note></part></measure><measure number="2"><part id="P1"><note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note></part><part id="P2"><barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline><attributes><staves>1</staves></attributes><note><pitch><step>A</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note></part></measure></score-timewise>"## : ##"<score-partwise version="4.0"><part-list><score-part id="P1"><part-name print-object="no">Piano Right</part-name></score-part><score-part id="P2"><part-name print-object="no">Piano Left</part-name></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>1</staves><clef><sign>G</sign><line>2</line></clef></attributes><note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note></measure><measure number="2"><note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note></measure></part><part id="P2"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>F</sign><line>4</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><note><pitch><step>G</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note><backup><duration>1</duration></backup><note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>2</staff></note></measure><measure number="2"><barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline><attributes><staves>1</staves></attributes><note><pitch><step>A</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note></measure></part></score-partwise>"##
    let expectedSHA = timewise
        ? "b7ab285d073d3b82c5ea799005fdc4d340d2c0b1920205c5a8fca0dd7cb2a63b"
        : "0f10f144381be9bedc4758e181bc43aa5a13a20c86b253ea298ad36bdcf56f58"
    #expect(SHA256.hash(data: Data(xml.utf8)).map { String(format: "%02x", $0) }.joined() == expectedSHA)
    let name = "multipart-left-entering-\(timewise)"
    // Existing real multi-Part read/filter/prepare/hand-router/project entry.
    // No synthetic hand assignment, event mutation or fabricated source position.
    let actual = try await PartGroupSnapshot(xml: xml, name: name,
        selectedPartIDs: ["P1", "P2"], expectedMembers: [], scrollMeasure: "2")
    let value = actual.value
    let source = value.scoreContext.sourceScore
    let projection = value.notationProjection
    #expect(Set(value.scoreContext.logicalInstrument.memberPartIDs) == Set(["P1", "P2"]))
    #expect(source.notes.count == 5)
    let measure = try #require(source.measures.first {
        $0.partID == "P2" && $0.sourceMeasureNumberToken == "2"
    })
    let original = try #require(source.writtenBarlines.first {
        $0.sourceMeasureID == measure.sourceMeasureID
    })
    let originalReference = try #require(original.sourceReference)
    #expect(originalReference.partwiseElementPath == [2, 1, 0])
    let owner = MusicXMLCoreMapping.measureOccurrence(measure.occurrenceID)
    let before = ScoreSourceLocation(measure: owner, elementPath: originalReference.partwiseElementPath)
    let typed = try #require(projection.writtenBarlines.first { $0.sourceLocation == before })
    #expect(typed.location == .left && typed.style == .heavy && typed.color == 0xFFFF0000)
    #expect(typed.tick == measure.startTick)
    let afterNote = try #require(source.notes.first {
        $0.sourceID?.partID == "P2" && $0.sourceID?.sourceMeasureIndex == measure.sourceMeasureIndex
    })
    let afterReference = try #require(afterNote.sourceReference)
    #expect(afterReference.partwiseElementPath == [2, 1, 2])
    let after = ScoreSourceLocation(measure: owner, elementPath: afterReference.partwiseElementPath)
    #expect(afterNote.tick == typed.tick)
    let p2Staves = projection.staffLayout.staffNumbers(inPart: "P2")
    #expect(p2Staves.count == 2)
    let lower = try #require(p2Staves.last)
    #expect(projection.staffLayout.pianoDefinition(staffNumber: lower, atTick: typed.tick, atSource: before).isPresent)
    #expect(!projection.staffLayout.pianoDefinition(staffNumber: lower, atTick: afterNote.tick, atSource: after).isPresent)
    let upper = try #require(p2Staves.first)
    #expect(projection.staffLayout.pianoDefinition(staffNumber: upper, atTick: afterNote.tick, atSource: after).isPresent)

    // Use the real prepared/presented barlines, including the common implicit
    // owners from BOTH Parts, rather than prepare(written: [typed], measures: []).
    let presentation = actual.presentation
    let viewport = presentation.viewportLayout
    let heavy = GrandStaffBarlineInk(style: .heavy, metrics: viewport.engravingMetrics)
    let colored = presentation.notationLayout.barlines.filter { barline in
        barline.tick == typed.tick && barline.appearance.layers.contains {
            $0.argb == 0xFFFF0000 && $0.ink == heavy
        }
    }
    #expect(!colored.isEmpty)
    let lowerAnchors = colored.flatMap(\.staffAnchors).filter { $0.staff == lower }
    #expect(lowerAnchors.contains { $0.tick == typed.tick && $0.sourceLocation == before },
        "The red heavy lower-staff line must retain P2's own pre-attributes source")
    // Nonfatal expectations above allow the independent pixel region to run
    // even when the specific red lower anchor is missing.
    let raster = try captureStaffProduct(presentation, name: name + "-lower-region")
    let frame = viewport.staffGeometry.frame(atTick: typed.tick, atSource: before)
    let staff = frame.staff(lower)
    #expect(staff.prints)
    let x = try #require(presentation.notationLayout.barlines.filter { $0.tick == typed.tick }
        .map { viewport.xPosition($0.xPosition, clamped: false) }.min())
    let unit = viewport.globalUnit
    let region = CGRect(x: x + raster.translation.x - unit * 2,
        y: staff.top + raster.translation.y + unit * 0.5,
        width: unit * 4, height: staff.height - unit)
    #expect(region.height > 0)
    let redInLower = raster.redPixels.filter {
        region.contains(CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)))
    }.count
    #expect(redInLower > 0,
        "Native Canvas must paint the only red declaration inside P2's entering lower staff")
    print("STAFF_MULTIPART_BOUNDARY|\(name)|source=\(originalReference.partwiseElementPath)|lower=\(lower)|anchors=\(lowerAnchors)|redInLower=\(redInLower)|region=\(region)")
}

// Append to GrandStaffStaffLayoutIntegrationTests.swift; reuse its existing private
// capture helper and the target's PartGroupSnapshot. No renderer is duplicated.
private enum NonControllingControlOriginals {
    static let inputs: [String: (xml: String, sha256: String)] = [
        "restore-R": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <key><fifths>0</fifths></key>
        <time><beats>1</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef>
      </attributes>
      <note color="#00AA00"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline>
      <note color="#00AA00"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="2">
      <print new-system="yes"/>
      <attributes>
        <time><beats>2</beats><beat-type>4</beat-type></time>
      </attributes>
      <note color="#FF00FF"><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <key><fifths>0</fifths></key>
        <time><beats>2</beats><beat-type>4</beat-type></time>
        <clef><sign>F</sign><line>4</line></clef>
      </attributes>
      <note color="#00AA00"><pitch><step>C</step><octave>3</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
    <measure number="2">
      <print new-system="yes"/>
      <attributes>
        <key><fifths>2</fifths></key>
        <time><beats>2</beats><beat-type>4</beat-type></time>
        <clef><sign>C</sign><line>3</line></clef>
      </attributes>
      <note color="#FF00FF"><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "14dcdaf552e15db8006881f6ca0832e31319e6f596e57b0b4c4a730ef42a7ae2"),
        "restore-L": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <key><fifths>0</fifths></key>
        <time><beats>2</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef>
      </attributes>
      <note color="#00AA00"><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
    <measure number="2">
      <print new-system="yes"/>
      <attributes>
        <key><fifths>2</fifths></key>
        <time><beats>2</beats><beat-type>4</beat-type></time>
        <clef><sign>C</sign><line>3</line></clef>
      </attributes>
      <note color="#FF00FF"><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <key><fifths>0</fifths></key>
        <time><beats>1</beats><beat-type>4</beat-type></time>
        <clef><sign>F</sign><line>4</line></clef>
      </attributes>
      <note color="#00AA00"><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline>
      <note color="#00AA00"><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="2">
      <print new-system="yes"/>
      <attributes>
        <time><beats>2</beats><beat-type>4</beat-type></time>
      </attributes>
      <note color="#FF00FF"><pitch><step>C</step><octave>3</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "6cd15e26573d8000149ba6d650a67c392871ff6296dbe4598a95df6917a7def5"),
        "zero": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
      <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" implicit="yes" non-controlling="yes">
      <barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline>
    </measure>
    <measure number="1b" implicit="yes" non-controlling="yes">
      <barline location="left"><bar-style color="#0000FF">heavy</bar-style></barline>
    </measure>
    <measure number="1c" non-controlling="yes">
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="2">
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1">
      <attributes><divisions>1</divisions><clef><sign>F</sign><line>4</line></clef></attributes>
      <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
      <note><pitch><step>D</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="2">
      <note><pitch><step>E</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "e9df74610ca1dca4dcaa94b410146b6ce53818c8fd5a969988c162ef89642cc4"),
        "canvas": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <time><beats>1</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef>
      </attributes>
      <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline>
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <time><beats>2</beats><beat-type>4</beat-type></time>
        <clef><sign>F</sign><line>4</line></clef>
      </attributes>
      <note><pitch><step>C</step><octave>3</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "cb0118a93d04f48271d43cb4367479c3ef45628dd368ee7a5f46c9c96ba4b06b")
    ]

    static func original(_ key: String) throws -> String {
        let input = try #require(inputs[key])
        #expect(SHA256.hash(data: Data(input.xml.utf8))
            .map { String(format: "%02x", $0) }.joined() == input.sha256)
        return input.xml
    }
}

@MainActor
@Test(arguments: ["R", "L"])
func writtenNonControllingRestoresCommonOwnersAndAttributes(subdividedPart: String) async throws {
    try PianoNotationFont.register()
    let xml = try NonControllingControlOriginals.original("restore-" + subdividedPart)
    let name = "noncontrolling-restore-" + subdividedPart
    let actual = try await PartGroupSnapshot(xml: xml, name: name,
        selectedPartIDs: ["R", "L"], expectedMembers: [])
    let control = try await PartGroupSnapshot(
        xml: xml.replacingOccurrences(of: #" non-controlling="yes""#, with: ""),
        name: name + "-omitted", selectedPartIDs: ["R", "L"], expectedMembers: [])
    actual.compareSound(control)
    #expect(actual.value.measureSpans == control.value.measureSpans)
    #expect(actual.value.notationProjection.measureSpans == control.value.notationProjection.measureSpans)
    #expect(actual.value.notationProjection.performedOccurrences.map(\.id)
        == control.value.notationProjection.performedOccurrences.map(\.id))

    let source = actual.value.scoreContext.sourceScore
    let projection = actual.value.notationProjection
    let otherPart = subdividedPart == "R" ? "L" : "R"
    let short = source.measures.filter { $0.partID == subdividedPart }
    let long = source.measures.filter { $0.partID == otherPart }
    let q = ScoreTimebase.ticksPerQuarter
    #expect(Set(actual.value.scoreContext.logicalInstrument.memberPartIDs) == ["R", "L"])
    #expect(short.map(\.sourceMeasureNumberToken) == ["1", "1a", "2"])
    #expect(long.map(\.sourceMeasureNumberToken) == ["1", "2"])
    #expect(short.map(\.sourceMeasureIndex) == [1, 2, 3] && long.map(\.sourceMeasureIndex) == [1, 2])
    #expect(short.map(\.occurrenceIndex) == [0, 1, 2] && long.map(\.occurrenceIndex) == [0, 1])
    #expect(short.map(\.startTick) == [0, q, 2 * q] && short.map(\.endTick) == [q, 2 * q, 4 * q])
    #expect(long.map(\.startTick) == [0, 2 * q] && long.map(\.endTick) == [2 * q, 4 * q])
    #expect(source.notes.filter { $0.partID == subdividedPart }.map(\.tick) == [0, q, 2 * q])
    #expect(source.notes.filter { $0.partID == otherPart }.map(\.tick) == [0, 2 * q])
    #expect(actual.value.performancePlan.noteEvents.count == 5)

    let otherStaffs = projection.staffLayout.staffNumbers(inPart: otherPart)
    try #require(otherStaffs.count == 1)
    let otherStaff = try #require(otherStaffs.first)
    let during = staffPresentation(actual.value, tick: q, width: 2400)
    let restored = staffPresentation(actual.value, tick: 2 * q, width: 2400)
    let duringContext = try #require(during.viewportLayout.context)
    let restoredContext = try #require(restored.viewportLayout.context)
    #expect(duringContext.clefs[otherStaff]?.signToken == (otherPart == "R" ? "G" : "F"))
    #expect(duringContext.clefs[otherStaff]?.line == (otherPart == "R" ? 2 : 4))
    #expect(duringContext.keySignatures[otherStaff]?.fifths == 0)
    #expect(restoredContext.clefs[otherStaff]?.signToken == "C")
    #expect(restoredContext.clefs[otherStaff]?.line == 3)
    #expect(restoredContext.keySignatures[otherStaff]?.fifths == 2)
    #expect(during.viewportLayout.header.keys[otherStaff] == nil)
    #expect(restored.viewportLayout.header.keys[otherStaff]?.glyphs.count == 2)
    #expect(during.viewportLayout.header.clefs[otherStaff]?.glyph
        != restored.viewportLayout.header.clefs[otherStaff]?.glyph)

    // These are the original owners, not a range-overlap replacement for Overlay.contains.
    let firstOwners = Set(projection.measureOccurrences.filter { $0.sourceMeasureID.sourceNumberToken != "2" })
    let commonOwners = Set(projection.measureOccurrences.filter { $0.sourceMeasureID.sourceNumberToken == "2" })
    #expect(firstOwners.count == 3 && commonOwners.count == 2)
    let first = staffPresentation(actual.value, width: 2400,
        overlay: .init(activeEventIDs: [], activeTickRange: 0..<(2 * q), activeMeasureOccurrences: firstOwners))
    let common = staffPresentation(actual.value, tick: 2 * q, width: 2400,
        overlay: .init(activeEventIDs: [], activeTickRange: (2 * q)..<(4 * q), activeMeasureOccurrences: commonOwners))
    #expect(first.notationLayout.items.count == 3 && common.notationLayout.items.count == 2)
    #expect(Set(first.notationLayout.items.compactMap { $0.sourceLocation?.measure }) == firstOwners)
    #expect(Set(common.notationLayout.items.compactMap { $0.sourceLocation?.measure }) == commonOwners)
    let commonX = common.notationLayout.items.map(\.xPosition)
    try #require(commonX.count == 2)
    #expect(abs(commonX[0] - commonX[1]) < 1e-12)

    _ = try captureStaffProduct(during, name: name + "-during")
    _ = try captureStaffProduct(restored, name: name + "-restored")
    // Both parts request a new system at common "2". Green is the complete first
    // region; magenta is common "2". One continuous note-ink band per actual staff.
    #expect(actual.paperNoteRowBands == ["green": 2, "magenta": 2])
    print("NONCONTROLLING_RESTORE|\(subdividedPart)|commonX=\(commonX)|firstOwners=\(firstOwners)|commonOwners=\(commonOwners)|paperBands=\(actual.paperNoteRowBands)")
}

@MainActor
@Test
func writtenNonControllingZeroOwnersKeepOrderWithoutSplittingSoundingColumn() async throws {
    try PianoNotationFont.register()
    let xml = try NonControllingControlOriginals.original("zero")
    let actual = try await PartGroupSnapshot(xml: xml, name: "noncontrolling-zero",
        selectedPartIDs: ["R", "L"], expectedMembers: [])
    let control = try await PartGroupSnapshot(
        xml: xml.replacingOccurrences(of: #" non-controlling="yes""#, with: ""),
        name: "noncontrolling-zero-omitted", selectedPartIDs: ["R", "L"], expectedMembers: [])
    actual.compareSound(control)
    #expect(actual.value.measureSpans == control.value.measureSpans)
    #expect(actual.value.notationProjection.measureSpans == control.value.notationProjection.measureSpans)
    #expect(actual.value.notationProjection.performedOccurrences.map(\.id)
        == control.value.notationProjection.performedOccurrences.map(\.id))

    let source = actual.value.scoreContext.sourceScore
    let projection = actual.value.notationProjection
    let layout = actual.presentation.notationLayout
    let q = ScoreTimebase.ticksPerQuarter
    let right = source.measures.filter { $0.partID == "R" }
    let left = source.measures.filter { $0.partID == "L" }
    #expect(right.map(\.sourceMeasureNumberToken) == ["1", "1a", "1b", "1c", "2"])
    #expect(right.map(\.sourceMeasureIndex) == [1, 2, 3, 4, 5] && right.map(\.occurrenceIndex) == [0, 1, 2, 3, 4])
    #expect(left.map(\.sourceMeasureNumberToken) == ["1", "2"] && left.map(\.occurrenceIndex) == [0, 1])
    #expect(right.map(\.startTick) == [0, q, q, q, 2 * q] && right.map(\.endTick) == [q, q, q, 2 * q, 3 * q])
    #expect(left.map(\.startTick) == [0, 2 * q] && left.map(\.endTick) == [2 * q, 3 * q])
    #expect(source.notes.filter { $0.partID == "R" }.map(\.tick) == [0, q, 2 * q])
    #expect(source.notes.filter { $0.partID == "L" }.map(\.tick) == [0, q, 2 * q])
    #expect(actual.value.performancePlan.noteEvents.count == 6)
    let zeroMeasures = right.filter { $0.startTick == $0.endTick }
    try #require(zeroMeasures.count == 2)
    let zeroOwners = zeroMeasures.map { MusicXMLCoreMapping.measure($0).occurrenceID }
    #expect(Set(zeroOwners).count == 2)
    let rightStaff = try #require(projection.staffLayout.staffNumbers(inPart: "R").first)
    let colors: [UInt32] = [0xFFFF0000, 0xFF0000FF]
    let zeroX = try zip(zeroOwners, colors).map { owner, color in
        let written = try #require(projection.writtenBarlines.first {
            $0.measureOccurrenceID == owner && $0.location == .left && $0.color == color
        })
        #expect(written.tick == q)
        let boundary = try #require(layout.barlines.first { boundary in
            boundary.appearance.layers.contains { $0.argb == color }
                && boundary.staffAnchors.contains { $0.staff == rightStaff && $0.sourceLocation?.measure == owner }
        })
        return boundary.xPosition
    }
    let sounding = layout.items.filter { $0.tick == q }
    try #require(sounding.count == 2)
    let rightNote = try #require(sounding.first { $0.sourceLocation?.measure.sourceMeasureID.partID == "R" })
    let leftNote = try #require(sounding.first { $0.sourceLocation?.measure.sourceMeasureID.partID == "L" })
    #expect(rightNote.sourceLocation?.measure.occurrenceIndex == 3)
    #expect(leftNote.sourceLocation?.measure.occurrenceIndex == 0)
    #expect(zeroX[0] < zeroX[1] && zeroX[1] < rightNote.xPosition)
    #expect(abs(rightNote.xPosition - leftNote.xPosition) < 1e-12)
    let next = layout.items.filter { $0.sourceLocation?.measure.sourceMeasureID.sourceNumberToken == "2" }
    try #require(next.count == 2)
    #expect(abs(next[0].xPosition - next[1].xPosition) < 1e-12)
    let raster = try captureStaffProduct(actual.presentation, name: "noncontrolling-zero-roi")
    #expect(!raster.redPixels.isEmpty && !raster.bluePixels.isEmpty)
    print("NONCONTROLLING_ZERO|zeroX=\(zeroX)|soundingX=\(sounding.map(\.xPosition))|owners=\(zeroOwners)")
}

@MainActor
@Test
func writtenNonControllingCanvasHasContinuousLowerStaffAndRealEndInk() async throws {
    try PianoNotationFont.register()
    let xml = try NonControllingControlOriginals.original("canvas")
    let actual = try await PartGroupSnapshot(xml: xml, name: "noncontrolling-canvas",
        selectedPartIDs: ["R", "L"], expectedMembers: [])
    let presentation = actual.presentation
    let layout = presentation.notationLayout
    let viewport = presentation.viewportLayout
    let projection = actual.value.notationProjection
    let source = actual.value.scoreContext.sourceScore
    let q = ScoreTimebase.ticksPerQuarter
    let upperStaff = try #require(projection.staffLayout.staffNumbers(inPart: "R").first)
    let lowerStaff = try #require(projection.staffLayout.staffNumbers(inPart: "L").first)
    let upperLast = try #require(source.measures.last { $0.partID == "R" })
    let lowerLast = try #require(source.measures.last { $0.partID == "L" })
    let upperOwner = MusicXMLCoreMapping.measure(upperLast).occurrenceID
    let lowerOwner = MusicXMLCoreMapping.measure(lowerLast).occurrenceID
    let middle = try #require(layout.barlines.first { boundary in
        boundary.tick == q && boundary.appearance.layers.contains { $0.argb == 0xFFFF0000 }
            && boundary.staffAnchors.contains { $0.staff == upperStaff && $0.sourceLocation?.measure == upperOwner }
    })
    let upperEnd = try #require(layout.barlines.first { boundary in
        boundary.tick == 2 * q && boundary.staffAnchors.contains {
            $0.staff == upperStaff && $0.sourceLocation?.measure == upperOwner
        }
    })
    let lowerEnd = try #require(layout.barlines.first { boundary in
        boundary.tick == 2 * q && boundary.staffAnchors.contains {
            $0.staff == lowerStaff && $0.sourceLocation?.measure == lowerOwner
        }
    })
    let upperNote = try #require(layout.items.first { $0.sourceLocation?.measure.sourceMeasureID.partID == "R" })
    let lowerNote = try #require(layout.items.first { $0.sourceLocation?.measure.sourceMeasureID.partID == "L" })
    let upper = viewport.staffGeometry.frame(atTick: upperNote.tick, atSource: upperNote.sourceLocation).staff(upperStaff)
    let lower = viewport.staffGeometry.frame(atTick: lowerNote.tick, atSource: lowerNote.sourceLocation).staff(lowerStaff)
    try #require(upper.prints && lower.prints && upper.lineCount == 5 && lower.lineCount == 5)
    let raster = try captureStaffProduct(presentation, name: "noncontrolling-canvas-roi")
    let middleX = viewport.xPosition(middle.xPosition, clamped: false) + raster.translation.x
    // Use the actual upper terminal owner as the expected common end. An
    // incorrectly shortened lower end must not shorten the ROI itself.
    let endX = viewport.xPosition(upperEnd.xPosition, clamped: false) + raster.translation.x
    try #require(endX - middleX > 8)
    #expect(abs(upperEnd.xPosition - lowerEnd.xPosition) < 1e-12)

    func ink(_ x: CGFloat, _ y: CGFloat, halfHeight: CGFloat, redOnly: Bool = false) -> Int {
        let x0 = Int(floor(x - 2)), x1 = Int(ceil(x + 2))
        let y0 = Int(floor(y - halfHeight)), y1 = Int(ceil(y + halfHeight))
        #expect(x0 >= 0 && x1 < raster.width && y0 >= 0 && y1 < raster.height)
        guard x0 >= 0, x1 < raster.width, y0 >= 0, y1 < raster.height else { return 0 }
        var count = 0
        for row in y0...y1 {
            for column in x0...x1 {
                let i = (row * raster.width + column) * 4
                let r = Int(raster.bytes[i]), g = Int(raster.bytes[i + 1]), b = Int(raster.bytes[i + 2])
                if redOnly ? r - max(g, b) > 20 : min(r, min(g, b)) < 245 { count += 1 }
            }
        }
        return count
    }
    let upperMiddle = (0..<4).map { gap in
        ink(middleX, upper.top + (CGFloat(gap) + 0.5) * upper.spacing + raster.translation.y,
            halfHeight: upper.spacing * 0.12, redOnly: true)
    }
    let lowerMiddle = (0..<4).map { gap in
        ink(middleX, lower.top + (CGFloat(gap) + 0.5) * lower.spacing + raster.translation.y,
            halfHeight: lower.spacing * 0.12)
    }
    let upperTerminal = (0..<4).map { gap in
        ink(endX, upper.top + (CGFloat(gap) + 0.5) * upper.spacing + raster.translation.y,
            halfHeight: upper.spacing * 0.12)
    }
    let lowerTerminal = (0..<4).map { gap in
        ink(endX, lower.top + (CGFloat(gap) + 0.5) * lower.spacing + raster.translation.y,
            halfHeight: lower.spacing * 0.12)
    }
    let continuation = [CGFloat(0.35), CGFloat(0.70)].flatMap { fraction in
        (0..<5).map { line in
            ink(middleX + (endX - middleX) * fraction,
                lower.top + CGFloat(line) * lower.spacing + raster.translation.y, halfHeight: 1.5)
        }
    }
    #expect(upperMiddle.allSatisfy { $0 > 0 })
    #expect(lowerMiddle.allSatisfy { $0 == 0 })
    #expect(upperTerminal.allSatisfy { $0 > 0 } && lowerTerminal.allSatisfy { $0 > 0 })
    #expect(continuation.allSatisfy { $0 > 0 })
    let record: [String: Any] = [
        "middleX": Double(middleX), "endX": Double(endX),
        "upperMiddleRed": upperMiddle, "lowerMiddleDark": lowerMiddle,
        "upperTerminalDark": upperTerminal, "lowerTerminalDark": lowerTerminal,
        "lowerContinuationDark": continuation,
        "upperOwner": String(describing: upperOwner), "lowerOwner": String(describing: lowerOwner)
    ]
    try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        .write(to: staffEvidenceDirectory().appending(path: "noncontrolling-canvas-roi.json"))
    print("NONCONTROLLING_CANVAS|middle=\(middleX)|end=\(endX)|lowerMiddle=\(lowerMiddle)|lowerEnd=\(lowerTerminal)|continuation=\(continuation)")
}

// Append after the existing Staff integration tests and previous NC controls.
// Uses the existing native capture helper; the SDK test calls the public parser/resolver.
private enum NonControllingConsumerOriginals {
    static let inputs: [String: (xml: String, sha256: String)] = [
        "print-partwise": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <part id="R">
    <measure number="1" implicit="yes" width="240">
      <print new-system="yes"><measure-layout><measure-distance>80</measure-distance></measure-layout></print>
      <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
      <note><grace/><pitch><step>C</step><octave>5</octave></pitch><type>eighth</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <print new-system="no"><measure-layout><measure-distance>30</measure-distance></measure-layout><part-name-display><display-text>Right Internal</display-text></part-name-display></print>
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
    <measure number="2" width="360">
      <print new-system="no"><measure-layout><measure-distance>60</measure-distance></measure-layout></print>
      <attributes><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1" implicit="yes" width="240">
      <print new-system="yes"><measure-layout><measure-distance>80</measure-distance></measure-layout></print>
      <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
      <note><grace/><pitch><step>C</step><octave>3</octave></pitch><type>eighth</type></note>
    </measure>
    <measure number="2" width="360">
      <print new-system="no"><measure-layout><measure-distance>60</measure-distance></measure-layout></print>
      <attributes><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
      <note><pitch><step>E</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "80961baf2b742298da888798690459525a56a18ec01180867b0adc8bba97a8d9"),
        "print-timewise": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-timewise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <measure number="1" implicit="yes" width="240">
    <part id="R">
      <print new-system="yes"><measure-layout><measure-distance>80</measure-distance></measure-layout></print>
      <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
      <note><grace/><pitch><step>C</step><octave>5</octave></pitch><type>eighth</type></note>
    </part>
    <part id="L">
      <print new-system="yes"><measure-layout><measure-distance>80</measure-distance></measure-layout></print>
      <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
      <note><grace/><pitch><step>C</step><octave>3</octave></pitch><type>eighth</type></note>
    </part>
  </measure>
  <measure number="1a" non-controlling="yes">
    <part id="R">
      <print new-system="no"><measure-layout><measure-distance>30</measure-distance></measure-layout><part-name-display><display-text>Right Internal</display-text></part-name-display></print>
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><type>half</type></note>
    </part>
  </measure>
  <measure number="2" width="360">
    <part id="R">
      <print new-system="no"><measure-layout><measure-distance>60</measure-distance></measure-layout></print>
      <attributes><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </part>
    <part id="L">
      <print new-system="no"><measure-layout><measure-distance>60</measure-distance></measure-layout></print>
      <attributes><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
      <note><pitch><step>E</step><octave>3</octave></pitch><duration>1</duration><type>quarter</type></note>
    </part>
  </measure>
</score-timewise>
"""## + "\n", "d270c57a18c8188e90138d0dcc8cf6b1e5615dae822f6f9ac5d0723fbacbdf11"),
        "multiple-rest": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <part-group type="start" number="piano"><group-symbol>brace</group-symbol><group-barline>yes</group-barline><group-time/></part-group>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
    <part-group type="stop" number="piano"/>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes><divisions>1</divisions><key><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
      <note color="#FFFF00"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="2" implicit="yes">
      <print><measure-numbering>none</measure-numbering></print>
      <attributes><time color="#AA00AA"><beats>4</beats><beat-type>4</beat-type></time></attributes>
      <barline location="left"><bar-style color="#0000FF">heavy</bar-style></barline>
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="3" implicit="yes">
      <note><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="4" implicit="yes">
      <note><pitch><step>G</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1" implicit="yes">
      <attributes><divisions>1</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
      <note><grace/><pitch><step>C</step><octave>3</octave></pitch><type>eighth</type></note>
    </measure>
    <measure number="2">
      <print><measure-numbering color="#FF0000" halign="center" font-size="18">measure</measure-numbering></print>
      <attributes>
        <key color="#00FFFF"><cancel location="before-barline">2</cancel><fifths>0</fifths></key>
        <time color="#AA00AA"><beats>4</beats><beat-type>4</beat-type></time>
        <clef color="#00AA00" after-barline="no"><sign>C</sign><line>3</line></clef>
        <measure-style><multiple-rest use-symbols="no">2</multiple-rest></measure-style>
      </attributes>
      <barline location="left"><bar-style color="#0000FF">heavy</bar-style></barline>
      <note><rest measure="yes"/><duration>4</duration><type>whole</type></note>
    </measure>
    <measure number="3">
      <print><measure-numbering>none</measure-numbering></print>
      <note><rest measure="yes"/><duration>4</duration><type>whole</type></note>
    </measure>
    <measure number="4">
      <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "bd013bcabf992bd0a35c5e45bdb134d643178f771db987d2b16117158534e1b2"),
        "control": (##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <part-group type="start" number="piano"><group-symbol>brace</group-symbol><group-barline>yes</group-barline><group-time/></part-group>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
    <part-group type="stop" number="piano"/>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes><divisions>1</divisions><key><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
      <note color="#FFFF00"><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="2" implicit="yes">
      <print><measure-numbering>none</measure-numbering></print>
      <attributes><time color="#AA00AA"><beats>4</beats><beat-type>4</beat-type></time></attributes>
      <barline location="left"><bar-style color="#0000FF">heavy</bar-style></barline>
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="3" implicit="yes">
      <note><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="4" implicit="yes">
      <note><pitch><step>G</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1" implicit="yes">
      <attributes><divisions>1</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
      <note><grace/><pitch><step>C</step><octave>3</octave></pitch><type>eighth</type></note>
    </measure>
    <measure number="2">
      <print><measure-numbering color="#FF0000" halign="center" font-size="18">measure</measure-numbering></print>
      <attributes>
        <key color="#00FFFF"><cancel location="before-barline">2</cancel><fifths>0</fifths></key>
        <time color="#AA00AA"><beats>4</beats><beat-type>4</beat-type></time>
        <clef color="#00AA00" after-barline="no"><sign>C</sign><line>3</line></clef>
      </attributes>
      <barline location="left"><bar-style color="#0000FF">heavy</bar-style></barline>
      <note><rest measure="yes"/><duration>4</duration><type>whole</type></note>
    </measure>
    <measure number="3">
      <print><measure-numbering>none</measure-numbering></print>
      <note><rest measure="yes"/><duration>4</duration><type>whole</type></note>
    </measure>
    <measure number="4">
      <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n", "530cff556127846c315114fa1821043134bc92e2f9ac006625af7ff071f9a353")
    ]

    static func original(_ key: String) throws -> String {
        let entry = try #require(inputs[key])
        #expect(SHA256.hash(data: Data(entry.xml.utf8))
            .map { String(format: "%02x", $0) }.joined() == entry.sha256)
        return entry.xml
    }
}

@Test(arguments: [false, true])
func writtenNonControllingPrintResolverKeepsActualOwners(timewise: Bool) throws {
    let xml = try NonControllingConsumerOriginals.original(timewise ? "print-timewise" : "print-partwise")
    let q = ScoreTimebase.ticksPerQuarter
    let source = try MusicXMLParser(ticksPerQuarter: q).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: q).parse(data:
        Data(xml.replacingOccurrences(of: #" non-controlling="yes""#, with: "").utf8))
    #expect(source.source?.originalData == Data(xml.utf8))
    #expect(source.notes == control.notes && source.measures == control.measures)
    #expect(source.tempoEvents == control.tempoEvents && source.pedalEvents == control.pedalEvents)
    #expect(source.clefEvents == control.clefEvents && source.timeSignatureEvents == control.timeSignatureEvents)
    #expect(source.notes.compactMap(\.sourceID).count == source.notes.count)
    #expect(Set(source.notes.compactMap(\.sourceID)).count == source.notes.count)
    #expect(source.notes.compactMap(\.performedID).count == source.notes.count)
    let right = source.measures.filter { $0.partID == "R" }
    let left = source.measures.filter { $0.partID == "L" }
    #expect(right.map(\.sourceMeasureNumberToken) == ["1", "1a", "2"])
    #expect(left.map(\.sourceMeasureNumberToken) == ["1", "2"])
    #expect(right.map(\.sourceMeasureIndex) == [1, 2, 3] && left.map(\.sourceMeasureIndex) == [1, 2])
    #expect(right.map(\.occurrenceIndex) == [0, 1, 2] && left.map(\.occurrenceIndex) == [0, 1])
    #expect(right.map(\.startTick) == [0, 0, 2 * q] && right.map(\.endTick) == [0, 2 * q, 3 * q])
    #expect(left.map(\.startTick) == [0, 0] && left.map(\.endTick) == [0, q])
    #expect(source.notes.filter { $0.partID == "R" }.map(\.tick) == [0, 0, 2 * q])
    #expect(source.notes.filter { $0.partID == "L" }.map(\.tick) == [0, 0])
    let internalMeasure = try #require(right.first { $0.sourceMeasureNumberToken == "1a" })
    #expect(!left.contains { $0.sourceMeasureNumberToken == "1a" })
    #expect(source.measureLayouts[internalMeasure.sourceMeasureID]?.isNonControlling == true)
    #expect(source.sourceMeasureAttributes[internalMeasure.sourceMeasureID]?.sourceValue(for: "non-controlling") == "yes")
    for measure in source.measures where measure.sourceMeasureID != internalMeasure.sourceMeasureID {
        #expect((source.measureLayouts[measure.sourceMeasureID]?.isNonControlling ?? false) == false)
    }

    // Both are real public resolver selections. With timewise's shared measure
    // width, primary L still exposes a borrowed width on R's independent 1a.
    for primary in ["R", "L"] {
        let printLayout = source.resolvedPrintLayout(primaryPartID: primary)
        for measure in source.measures {
            let value = try #require(printLayout.measures[measure.sourceMeasureID])
            let isInternal = measure.sourceMeasureNumberToken == "1a"
            #expect(value.isNonControlling == isInternal)
            let rightName = value.partLabels.first { $0.partID == "R" }?.name?.runs.map(\.text).joined()
            let leftName = value.partLabels.first { $0.partID == "L" }?.name?.runs.map(\.text).joined()
            #expect(Set(value.partLabels.map(\.partID)) == ["R", "L"])
            #expect(leftName == "Piano Left")
            switch measure.sourceMeasureNumberToken {
            case "1":
                #expect(value.width == 240 && value.distance == 80 && value.newSystem == true)
                #expect(rightName == "Piano Right")
            case "1a":
                #expect(value.width == nil && value.distance == 30 && value.newSystem == false)
                #expect(rightName == "Right Internal")
            case "2":
                #expect(value.width == 360 && value.distance == 60 && value.newSystem == false)
                #expect(rightName == "Right Internal")
            default:
                Issue.record("Unexpected measure in the frozen print-owner original")
            }
        }
    }
    try Data(xml.utf8).write(to: staffEvidenceDirectory().appending(path: "noncontrolling-print-\(timewise).musicxml"))
    print("NONCONTROLLING_PRINT|timewise=\(timewise)|R=\(right.map(\.sourceMeasureID))|L=\(left.map(\.sourceMeasureID))")
}

@MainActor
private func checkNonControllingConsumerSoundAndOwners(_ actual: PartGroupSnapshot, _ control: PartGroupSnapshot) {
    actual.compareSound(control)
    #expect(actual.value.measureSpans == control.value.measureSpans)
    #expect(actual.value.notationProjection.measureSpans == control.value.notationProjection.measureSpans)
    #expect(actual.value.notationProjection.sourceNotes.map(\.id) == control.value.notationProjection.sourceNotes.map(\.id))
    #expect(actual.value.notationProjection.performedOccurrences.map(\.id)
        == control.value.notationProjection.performedOccurrences.map(\.id))
    let source = actual.value.scoreContext.sourceScore
    let q = ScoreTimebase.ticksPerQuarter
    let right = source.measures.filter { $0.partID == "R" }
    let left = source.measures.filter { $0.partID == "L" }
    #expect(Set(actual.value.scoreContext.logicalInstrument.memberPartIDs) == ["R", "L"])
    #expect(source.partGroups.map(\.memberPartIDs) == [["R", "L"]])
    #expect(right.map(\.sourceMeasureNumberToken) == ["1", "1a", "2", "3", "4"])
    #expect(left.map(\.sourceMeasureNumberToken) == ["1", "2", "3", "4"])
    #expect(right.map(\.occurrenceIndex) == [0, 1, 2, 3, 4] && left.map(\.occurrenceIndex) == [0, 1, 2, 3])
    #expect(right.map(\.startTick) == [0, q, 2 * q, 3 * q, 4 * q])
    #expect(right.map(\.endTick) == [q, 2 * q, 3 * q, 4 * q, 5 * q])
    #expect(left.map(\.startTick) == [0, 0, 4 * q, 8 * q])
    #expect(left.map(\.endTick) == [0, 4 * q, 8 * q, 9 * q])
    #expect(source.notes.filter { $0.partID == "R" }.map(\.tick) == [0, q, 2 * q, 3 * q, 4 * q])
    #expect(source.notes.filter { $0.partID == "L" }.map(\.tick) == [0, 0, 4 * q, 8 * q])
}

@MainActor
@Test
func writtenNonControllingSharedBoundaryUsesLocalClocksForGroupsAndBeforeInk() async throws {
    try PianoNotationFont.register()
    let xml = try NonControllingConsumerOriginals.original("control")
    let actual = try await PartGroupSnapshot(xml: xml, name: "noncontrolling-consumer-groups",
        selectedPartIDs: ["R", "L"])
    let control = try await PartGroupSnapshot(
        xml: xml.replacingOccurrences(of: #" non-controlling="yes""#, with: ""),
        name: "noncontrolling-consumer-groups-omitted", selectedPartIDs: ["R", "L"])
    checkNonControllingConsumerSoundAndOwners(actual, control)
    let source = actual.value.scoreContext.sourceScore
    let projection = actual.value.notationProjection
    let right = try #require(source.measures.first { $0.partID == "R" && $0.sourceMeasureNumberToken == "2" })
    let left = try #require(source.measures.first { $0.partID == "L" && $0.sourceMeasureNumberToken == "2" })
    let rightOwner = MusicXMLCoreMapping.measure(right).occurrenceID
    let leftOwner = MusicXMLCoreMapping.measure(left).occurrenceID
    let owners: Set = [rightOwner, leftOwner]
    let upperStaff = try #require(projection.staffLayout.staffNumbers(inPart: "R").first)
    let lowerStaff = try #require(projection.staffLayout.staffNumbers(inPart: "L").first)
    let full = staffPresentation(actual.value, width: 3200)
    let layout = full.notationLayout, viewport = full.viewportLayout
    let raster = try captureStaffProduct(full, name: "noncontrolling-consumer-groups-native")
    let blueLines = layout.barlines.filter {
        $0.appearance.layers.contains { $0.argb == 0xFF0000FF }
    }
    #expect(blueLines.count == 1)
    let boundary = try #require(blueLines.first)
    #expect(boundary.connection == .yes)
    #expect(Set(boundary.staffAnchors.map(\.staff)) == [upperStaff, lowerStaff])
    let rightAnchor = try #require(boundary.staffAnchors.first {
        $0.staff == upperStaff && $0.sourceLocation?.measure == rightOwner
    })
    let leftAnchor = try #require(boundary.staffAnchors.first {
        $0.staff == lowerStaff && $0.sourceLocation?.measure == leftOwner
    })
    #expect(rightAnchor.tick == right.startTick && leftAnchor.tick == left.startTick)
    #expect(rightAnchor.tick == 2 * ScoreTimebase.ticksPerQuarter && leftAnchor.tick == 0)
    #expect(rightAnchor.tick != leftAnchor.tick)

    let commonChanges = layout.attributeChanges.filter {
        $0.sourceLocation.map { owners.contains($0.measure) } == true
    }
    let expectedMeterIDs = Set(projection.attributeChanges.filter {
        $0.meter != nil && $0.sourceLocation.map { owners.contains($0.measure) } == true
    }.map(\.id))
    #expect(expectedMeterIDs.count == 2)
    let groupMeters = commonChanges.flatMap(\.groupMeters)
    #expect(groupMeters.count == 1)
    #expect(Set(groupMeters.flatMap(\.sourceIDs)) == expectedMeterIDs)
    #expect(groupMeters.allSatisfy { Set($0.staffNumbers) == [upperStaff, lowerStaff] })
    #expect(commonChanges.allSatisfy { $0.meterInk == nil })

    let leftChanges = commonChanges.filter { $0.sourceLocation?.measure == leftOwner }
    let clefs = leftChanges.flatMap { change in
        change.clefPlacements.filter { $0.source.signToken == "C" }.map { (change, $0) }
    }
    #expect(clefs.count == 1)
    let beforeKeys = leftChanges.compactMap { change in
        change.keyLayout.beforeBarline.map { (change, $0) }
    }
    #expect(beforeKeys.count == 1)
    #expect(leftChanges.allSatisfy { $0.keyLayout.inline.isEmpty })
    let boundaryX = viewport.xPosition(boundary.xPosition, clamped: false) + raster.translation.x
    for (change, clef) in clefs {
        let rightX = viewport.xPosition(change.xPosition, clamped: false) + CGFloat(clef.maxX) * viewport.globalUnit
        #expect(rightX + raster.translation.x < boundaryX)
    }
    for (change, run) in beforeKeys {
        #expect(run.glyphs.count == 2 && run.argb == 0xFF00FFFF)
        #expect(change.barlineXPosition.map { abs($0 - boundary.xPosition) < 1e-12 } == true)
        #expect(run.horizontalBounds(scale: 0.82).upperBound < 0)
    }

    // Only the L2 clef is green, its cancellation is cyan, and this joined
    // boundary is blue. Canvas does not draw the red paper measure number.
    let green = raster.bytes.withUnsafeBytes {
        notationPixelIndices($0, width: raster.width, height: raster.height, predicate: VectorPixelGreen).indices
            .map { ($0 % raster.width, $0 / raster.width) }
    }
    let cyan = raster.cyanPixels, blue = raster.bluePixels
    let greenMax = try #require(green.map(\.0).max()), cyanMax = try #require(cyan.map(\.0).max())
    let blueMin = try #require(blue.map(\.0).min())
    #expect(greenMax < blueMin && cyanMax < blueMin)
    if let (change, clef) = clefs.first {
        let leftX = viewport.xPosition(change.xPosition, clamped: false)
            + CGFloat(clef.minX) * viewport.globalUnit + raster.translation.x
        #expect(CGFloat(try #require(green.map(\.0).min())) >= leftX - 2)
    }
    let rightTick = try #require(rightAnchor.tick)
    let upper = viewport.staffGeometry.frame(atTick: rightTick, atSource: rightAnchor.sourceLocation).staff(upperStaff)
    let leftTick = try #require(leftAnchor.tick)
    let lower = viewport.staffGeometry.frame(atTick: leftTick, atSource: leftAnchor.sourceLocation).staff(lowerStaff)
    let gapY = (upper.bottom + lower.top) / 2 + raster.translation.y
    #expect(blue.contains { abs(CGFloat($0.0) - boundaryX) <= 2 && abs(CGFloat($0.1) - gapY) <= 2 })
    // The only R-G positive Canvas ink is the identical magenta 4/4 declaration.
    let meterPixels = raster.redPixels
    #expect(!meterPixels.isEmpty)
    #expect(CGFloat(try #require(meterPixels.map(\.0).min())) > boundaryX)
    let record: [String: Any] = [
        "representativeTick": boundary.tick, "rightTick": rightTick, "leftTick": leftTick,
        "rightOwner": String(describing: rightOwner), "leftOwner": String(describing: leftOwner),
        "groupMeterCount": groupMeters.count, "groupMeterSourceIDs": groupMeters.flatMap(\.sourceIDs),
        "expectedMeterSourceIDs": expectedMeterIDs.sorted(), "beforeClefCount": clefs.count,
        "beforeKeyCount": beforeKeys.count, "blueMinX": blueMin, "greenMaxX": greenMax, "cyanMaxX": cyanMax
    ]
    try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        .write(to: staffEvidenceDirectory().appending(path: "noncontrolling-consumer-groups.json"))
}

@MainActor
@Test
func writtenNonControllingMultipleRestAndPaperNumberUseOwningAnchors() async throws {
    try PianoNotationFont.register()
    let actual = try await PartGroupSnapshot(
        xml: NonControllingConsumerOriginals.original("multiple-rest"), name: "noncontrolling-consumer-multirest",
        selectedPartIDs: ["R", "L"])
    let control = try await PartGroupSnapshot(
        xml: NonControllingConsumerOriginals.original("control"), name: "noncontrolling-consumer-multirest-control",
        selectedPartIDs: ["R", "L"])
    checkNonControllingConsumerSoundAndOwners(actual, control)
    let source = actual.value.scoreContext.sourceScore
    let projection = actual.value.notationProjection
    let right2 = try #require(source.measures.first { $0.partID == "R" && $0.sourceMeasureNumberToken == "2" })
    let right3 = try #require(source.measures.first { $0.partID == "R" && $0.sourceMeasureNumberToken == "3" })
    let left2 = try #require(source.measures.first { $0.partID == "L" && $0.sourceMeasureNumberToken == "2" })
    let left3 = try #require(source.measures.first { $0.partID == "L" && $0.sourceMeasureNumberToken == "3" })
    let right2Owner = MusicXMLCoreMapping.measure(right2).occurrenceID
    let left2Owner = MusicXMLCoreMapping.measure(left2).occurrenceID
    let rightSideOwners = Set([right2, right3].map { MusicXMLCoreMapping.measure($0).occurrenceID })
    let leftSideOwners = Set([left2, left3].map { MusicXMLCoreMapping.measure($0).occurrenceID })
    let upperStaff = try #require(projection.staffLayout.staffNumbers(inPart: "R").first)
    let lowerStaff = try #require(projection.staffLayout.staffNumbers(inPart: "L").first)
    let full = staffPresentation(actual.value, width: 3200)
    let ordinary = staffPresentation(control.value, width: 3200)
    let layout = full.notationLayout, viewport = full.viewportLayout
    #expect(ordinary.notationLayout.barlines.contains { boundary in
        boundary.appearance.isVisible && boundary.staffAnchors.contains { anchor in
            anchor.staff == lowerStaff && anchor.tick == left3.startTick
                && anchor.sourceLocation.map { leftSideOwners.contains($0.measure) } == true
        }
    })
    #expect(!layout.barlines.contains { boundary in
        boundary.appearance.isVisible && boundary.staffAnchors.contains { anchor in
            anchor.staff == lowerStaff && anchor.tick == left3.startTick
                && anchor.sourceLocation.map { leftSideOwners.contains($0.measure) } == true
        }
    })
    let middle = try #require(layout.barlines.first { boundary in
        boundary.appearance.isVisible && boundary.staffAnchors.contains { anchor in
            anchor.staff == upperStaff && anchor.tick == right3.startTick
                && anchor.sourceLocation.map { rightSideOwners.contains($0.measure) } == true
        }
    })
    let rest = try #require(layout.measureStyles.map(\.symbol).first {
        guard $0.staffNumber == lowerStaff, $0.style.measure.occurrenceID == left2Owner else { return false }
        if case .multipleRest = $0.style.kind { return true }
        return false
    })
    #expect(rest.startTick == 0 && rest.endTick == 8 * ScoreTimebase.ticksPerQuarter)
    #expect(left2.endTick > right2.endTick)
    let blueBoundary = try #require(layout.barlines.first {
        $0.appearance.layers.contains { $0.argb == 0xFF0000FF }
            && $0.staffAnchors.contains { $0.sourceLocation?.measure == right2Owner && $0.tick == right2.startTick }
            && $0.staffAnchors.contains { $0.sourceLocation?.measure == left2Owner && $0.tick == left2.startTick }
    })

    let raster = try captureStaffProduct(full, name: "noncontrolling-consumer-multirest-native")
    let middleX = viewport.xPosition(middle.xPosition, clamped: false) + raster.translation.x
    let rightAnchor = try #require(middle.staffAnchors.first { $0.staff == upperStaff })
    let leftSource = try #require(projection.sourceNotes.first {
        $0.sourceLocation?.measure == MusicXMLCoreMapping.measure(left3).occurrenceID
    }?.sourceLocation)
    let rightTick = try #require(rightAnchor.tick)
    let upper = viewport.staffGeometry.frame(atTick: rightTick, atSource: rightAnchor.sourceLocation).staff(upperStaff)
    let lower = viewport.staffGeometry.frame(atTick: left3.startTick, atSource: leftSource).staff(lowerStaff)
    try #require(upper.prints && lower.prints && upper.lineCount == 5 && lower.lineCount == 5)
    func gapInk(_ y: CGFloat, spacing: CGFloat) -> Int {
        let x0 = Int(floor(middleX - 2)), x1 = Int(ceil(middleX + 2))
        let y0 = Int(floor(y - spacing * 0.10)), y1 = Int(ceil(y + spacing * 0.10))
        #expect(x0 >= 0 && x1 < raster.width && y0 >= 0 && y1 < raster.height)
        guard x0 >= 0, x1 < raster.width, y0 >= 0, y1 < raster.height else { return 0 }
        var count = 0
        for row in y0...y1 {
            for column in x0...x1 {
                let i = (row * raster.width + column) * 4
                if min(raster.bytes[i], min(raster.bytes[i + 1], raster.bytes[i + 2])) < 245 { count += 1 }
            }
        }
        return count
    }
    // The H-rest and its caps occupy the center, away from these outer gaps.
    let upperGaps = [CGFloat(0.5), CGFloat(3.5)].map {
        gapInk(upper.top + $0 * upper.spacing + raster.translation.y, spacing: upper.spacing)
    }
    let lowerGaps = [CGFloat(0.5), CGFloat(3.5)].map {
        gapInk(lower.top + $0 * lower.spacing + raster.translation.y, spacing: lower.spacing)
    }
    #expect(upperGaps.allSatisfy { $0 > 0 })
    #expect(lowerGaps.allSatisfy { $0 == 0 })

    // Read the real production paper. Unique colors supply an independent
    // position oracle: yellow R1 note, blue common-2 boundary, red L2 number.
    let pages = try await GrandStaffScorePaperRenderer.openingPages(
        projection: actual.value.writtenNotationProjection, measureSpans: actual.value.writtenMeasureSpans,
        attributeTimeline: try #require(actual.value.attributeTimeline), title: "NC owner anchors", composer: "",
        size: .init(width: 2200, height: 1200), maximumPages: 1)
    let page = try #require(pages.first)
    #expect(pages.count == 1)
    try #require(page.bitsPerComponent == 8 && page.bitsPerPixel == 32 && page.bytesPerRow == page.width * 4)
    try #require(page.alphaInfo == .noneSkipLast && page.bitmapInfo.intersection(.byteOrderMask).isEmpty)
    let pixels = try #require(page.dataProvider?.data) as Data
    try #require(pixels.count == page.bytesPerRow * page.height)
    func positions(_ predicate: VectorPixelPredicate) -> [(Int, Int)] {
        pixels.withUnsafeBytes {
            notationPixelIndices($0, width: page.width, height: page.height, predicate: predicate).indices
                .map { ($0 % page.width, $0 / page.width) }
        }
    }
    let number = positions(VectorPixelRedDominant)
    let line = positions(VectorPixelBlue)
    let firstNote = positions(VectorPixelYellow)
    let numberLeft = try #require(number.map(\.0).min()), numberRight = try #require(number.map(\.0).max())
    let lineLeft = try #require(line.map(\.0).min()), lineRight = try #require(line.map(\.0).max())
    let lineTop = try #require(line.map(\.1).min()), lineBottom = try #require(line.map(\.1).max())
    let firstRight = try #require(firstNote.map(\.0).max())
    let firstTop = try #require(firstNote.map(\.1).min()), firstBottom = try #require(firstNote.map(\.1).max())
    // Prove common 2 is internal to the same rendered system, not its left edge.
    #expect(firstRight < lineLeft && firstTop <= lineBottom && firstBottom >= lineTop)
    let numberCenter = Double(numberLeft + numberRight) / 2
    let lineCenter = Double(lineLeft + lineRight) / 2
    let tolerance = max(3, Double(numberRight - numberLeft + 1) * 0.15)
    #expect(abs(numberCenter - lineCenter) <= tolerance)
    let evidence = try staffEvidenceDirectory()
    let destination = try #require(CGImageDestinationCreateWithURL(
        evidence.appending(path: "noncontrolling-consumer-number-paper.png") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, page, nil)
    #expect(CGImageDestinationFinalize(destination))
    let record: [String: Any] = [
        "paperRawSHA256": SHA256.hash(data: pixels).map { String(format: "%02x", $0) }.joined(),
        "numberLeft": numberLeft, "numberRight": numberRight, "blueLeft": lineLeft, "blueRight": lineRight,
        "yellowRight": firstRight, "yellowTop": firstTop, "yellowBottom": firstBottom,
        "blueTop": lineTop, "blueBottom": lineBottom, "numberCenter": numberCenter,
        "lineCenter": lineCenter, "tolerance": tolerance, "upperInternalInk": upperGaps, "lowerInternalInk": lowerGaps,
        "barlineRepresentativeTick": blueBoundary.tick, "rightActualTick": right2.startTick,
        "leftActualTick": left2.startTick, "leftOwner": String(describing: left2Owner)
    ]
    try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        .write(to: evidence.appending(path: "noncontrolling-consumer-number-paper.json"))
}
