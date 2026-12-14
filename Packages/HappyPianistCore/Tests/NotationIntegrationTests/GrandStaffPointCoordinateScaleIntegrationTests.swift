import CoreText
import CryptoKit
import Foundation
import ImageIO
import MusicCore
import MusicXML
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

enum PointCoordinateFixture {
    static let initialKinds = ["staccato", "turn", "words"]
    static let kinds = ["staccato", "accent", "strong-accent", "tenuto", "detached-legato",
        "staccatissimo", "spiccato", "stress", "unstress", "soft-accent", "breath", "caesura",
        "turn", "inverted-turn", "delayed-turn", "trill-mark", "shake", "schleifer", "mordent",
        "accidental", "auxiliary", "fermata", "curlew", "fingering", "substitution",
        "words", "dynamics", "tempo", "rehearsal", "segno", "coda", "pedal", "octave",
        "scoop", "plop", "doit", "falloff"]

    static func xml(kind: String, timewise: Bool, staff: Int, staffSize: Int = 75,
                    notationSize: Int, attributes: String, owner: String = "note", lineCount: Int = 5,
                    placement: String = "above", editorial: String = "", hidden: Bool = false,
                    stem: String = "none", lyric: Bool = false, repeats: Bool = false) -> String {
        let style = "color=\"#FF0000\" \(attributes)"
        let p = "placement=\"\(placement)\""
        let notationBody: String
        let directionBody: String
        switch kind {
        case "words":
            notationBody = ""; directionBody = "<words \(style)>Point</words>"
        case "dynamics":
            notationBody = ""; directionBody = "<dynamics \(style)><mf/></dynamics>"
        case "tempo":
            notationBody = ""; directionBody = "<metronome \(style)><beat-unit>quarter</beat-unit><beat-unit-dot/><per-minute>72</per-minute></metronome>"
        case "rehearsal":
            notationBody = ""; directionBody = "<rehearsal \(style)>A</rehearsal>"
        case "segno", "coda":
            notationBody = ""; directionBody = "<\(kind) \(style)/>"
        case "octave":
            notationBody = ""; directionBody = "<octave-shift type=\"down\" size=\"8\" \(style)/>"
        case "pedal":
            notationBody = ""; directionBody = "<pedal type=\"start\" line=\"no\" sign=\"yes\" \(style)/>"
        case "turn", "inverted-turn", "delayed-turn", "trill-mark", "shake", "schleifer":
            notationBody = "<ornaments><\(kind) \(style) \(p)/></ornaments>"; directionBody = ""
        case "mordent":
            notationBody = "<ornaments><mordent long=\"yes\" approach=\"above\" departure=\"below\" \(style) \(p)/></ornaments>"; directionBody = ""
        case "accidental":
            notationBody = "<accidental-mark parentheses=\"yes\" \(style) \(p)>sharp</accidental-mark>"; directionBody = ""
        case "auxiliary":
            notationBody = "<ornaments><turn/><accidental-mark parentheses=\"yes\" \(style) \(p)>flat</accidental-mark></ornaments>"; directionBody = ""
        case "fermata", "curlew":
            notationBody = "<fermata type=\"\(placement == "below" ? "inverted" : "upright")\" \(style)>\(kind == "curlew" ? "curlew" : "double-angled")</fermata>"; directionBody = ""
        case "fingering", "substitution":
            notationBody = "<technical><fingering \(style) \(p)\(kind == "substitution" ? " substitution=\"yes\"" : "")>2</fingering></technical>"; directionBody = ""
        case "breath":
            notationBody = "<articulations><breath-mark \(style) \(p)>comma</breath-mark></articulations>"; directionBody = ""
        case "caesura":
            notationBody = "<articulations><caesura \(style) \(p)>curved</caesura></articulations>"; directionBody = ""
        default:
            notationBody = "<articulations><\(kind) \(style) \(p)/></articulations>"; directionBody = ""
        }
        let level = editorial.isEmpty ? "" : "<level \(editorial)>Edition</level>"
        let notation = notationBody.isEmpty ? "" : "<notations\(hidden ? " print-object=\"no\"" : "")>\(level)\(notationBody)</notations>"
        let direction = directionBody.isEmpty ? "" : "<direction placement=\"\(placement)\">\(level)<direction-type>\(directionBody)</direction-type><staff>\(staff)</staff></direction>"
        let pitch = "<pitch><step>\(staff == 1 ? "E" : "G")</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch>"
        let size = ["cue", "grace-cue", "large"].contains(owner) ? " size=\"\(owner)\"" : ""
        let noteBody = owner == "rest" ? "<rest/>" : pitch
        let chord = owner == "chord" ? "<note color=\"#0000FF\"><chord/><pitch><step>\(staff == 1 ? "F" : "A")</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>\(stem)</stem><staff>\(staff)</staff></note>" : ""
        let lyrics = lyric ? "<lyric number=\"1\"><text>Coordinate</text></lyric>" : ""
        let content = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
        <staff-details number="\(staff)"><staff-lines>\(lineCount)</staff-lines><staff-size scaling="\(notationSize)">\(staffSize)</staff-size></staff-details></attributes>
        \(repeats ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
        \(direction)<note color="#0000FF">\(noteBody)
        <duration>1</duration><voice>1</voice><type\(size)>quarter</type>\(owner == "rest" ? "" : "<stem>\(stem)</stem>")<staff>\(staff)</staff>\(notation)\(lyrics)</note>\(chord)
        \(repeats ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
        """
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
    }
    static func spanXML(kind: String, timewise: Bool, staff: Int, staffSize: Int,
                        notationSize: Int, relativeY: Int = 0) throws -> String {
        var value = xml(kind: kind, timewise: timewise, staff: staff, staffSize: staffSize,
            notationSize: notationSize, attributes: "default-y=\"100\" relative-y=\"\(relativeY)\"",
            placement: kind == "pedal" ? "below" : "above")
        let noteStart = try #require(value.range(of: "<note color=\"#0000FF\">")?.lowerBound)
        let noteEnd = try #require(value.range(of: "</note>", range: noteStart..<value.endIndex)?.upperBound)
        let note = String(value[noteStart..<noteEnd])
        if kind == "turn" {
            let first = note.replacingOccurrences(of: "</ornaments>",
                with: "<wavy-line type=\"start\" color=\"#00AA00\"/></ornaments>")
            let last = note.replacingOccurrences(of: "</ornaments>",
                with: "<wavy-line type=\"stop\" color=\"#00AA00\"/></ornaments>")
            value.replaceSubrange(noteStart..<noteEnd, with: first + last)
        } else {
            let stop: String
            if kind == "words" {
                value = value.replacingOccurrences(of: "</direction-type><staff>",
                    with: "</direction-type><direction-type><dashes type=\"start\" color=\"#00AA00\"/></direction-type><staff>")
                stop = "<dashes type=\"stop\" color=\"#00AA00\"/>"
            } else if kind == "pedal" {
                value = value.replacingOccurrences(of: "line=\"no\"", with: "line=\"yes\"")
                stop = "<pedal type=\"stop\" line=\"yes\" sign=\"no\" color=\"#FF0000\"/>"
            } else {
                stop = "<octave-shift type=\"stop\" color=\"#FF0000\"/>"
            }
            value = value.replacingOccurrences(of: "</note>",
                with: "</note><direction><direction-type>\(stop)</direction-type><staff>\(staff)</staff></direction>\(note)")
        }
        return value.replacingOccurrences(of: "<beats>1</beats>", with: "<beats>2</beats>")
    }

}

/// CoreText supplies the native raster support of a music glyph at its exact
/// rendered phase. The font outline is a geometric bound, not a raster bound:
/// native font quantization can put covered pixels beyond that outline.
@MainActor
private struct PointCoordinateNativeGlyphOracle {
    struct Glyph {
        let font: CTFont
        let glyphs: [CGGlyph]
        let positions: [CGPoint]
        let origin: CGPoint
        let reflectedX: Bool
        let reflectedY: Bool
    }

    var glyphs: [Glyph] = []
    var hasPathInk = false

    init() {}

    init(context: GraphicsContext, presentation: GrandStaffNotationPresentation,
         translation: CGPoint) {
        let layout = presentation.viewportLayout, unit = layout.globalUnit
        let metrics = layout.engravingMetrics
        func isRed(_ argb: UInt32?) -> Bool {
            guard let argb else { return false }
            let r = Int((argb >> 16) & 255), g = Int((argb >> 8) & 255), b = Int(argb & 255)
            return r > g + 20 && r > b + 20 && (argb >> 24) > 0
        }
        func append(_ text: String, token: GrandStaffGlyphToken? = nil, at point: CGPoint,
                    scale: Double, centered: Bool = true, reflectedX: Bool = false,
                    reflectedY: Bool = false) {
            let font = CTFontCreateWithName(metrics.musicFontResolution.postScriptName as CFString,
                layout.smuflFontSize * scale, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
                attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            let runs = CTLineGetGlyphRuns(line) as! [CTRun]
            let resolved = context.resolve(Text(text).font(.custom(
                metrics.musicFontResolution.postScriptName, fixedSize: layout.smuflFontSize * scale)))
            let width = resolved.measure(in: .init(width: max(1, layout.size.width),
                height: max(1, layout.size.height))).width
            let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
            var outline = CGRect.null
            for run in runs {
                let count = CTRunGetGlyphCount(run)
                var codes = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, .init(location: 0, length: count), &codes)
                CTRunGetPositions(run, .init(location: 0, length: count), &positions)
                for (code, position) in zip(codes, positions) {
                    if let path = CTFontCreatePathForGlyph(font, code, nil) {
                        outline = outline.union(path.boundingBoxOfPath.offsetBy(dx: position.x, dy: position.y))
                    }
                }
                glyphs.append(.init(font: font, glyphs: codes,
                    positions: positions.map { .init(x: $0.x - (centered ? width / 2 : 0), y: $0.y) },
                    origin: point, reflectedX: reflectedX, reflectedY: reflectedY))
            }
            // An independent font outline must agree with the catalog before the
            // platform rasterizer is used to explain pixels outside that outline.
            if let token, let bounds = metrics.bounds(for: token), !outline.isNull {
                let expected = [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].map { $0 * scale * unit }
                let actual = [outline.minX - advance / 2, outline.minY,
                    outline.maxX - advance / 2, outline.maxY]
                for (a, b) in zip(actual, expected) { #expect(abs(a - b) < 1e-8) }
            }
        }
        func components(_ values: [GrandStaffEnclosedGlyph.Component], at point: CGPoint,
                        scale: Double, reflectedY: Bool = false) {
            for value in values {
                append(value.token.glyph, token: value.token,
                    at: .init(x: point.x + value.x * scale * unit,
                        y: point.y - value.y * scale * unit * (reflectedY ? -1 : 1)),
                    scale: scale * value.scale, reflectedY: reflectedY)
            }
        }
        func accidental(_ ink: GrandStaffAccidentalMarkInk, at point: CGPoint) {
            guard isRed(ink.argb) else { return }
            append(ink.glyphInk.glyph, at: point, scale: ink.scale)
            components(ink.glyphInk.enclosed.components, at: point, scale: ink.scale)
        }
        for mark in presentation.notationLayout.marks {
            guard layout.prints(atTick: mark.tick, staffNumber: mark.staffNumber) else { continue }
            let offset = mark.writtenXOffset == nil ? mark.rightOffsetStaffSpaces ?? 0 : 0
            let x = layout.xPosition(mark.xPosition, clamped: false) + offset * unit
            let bottom = layout.staffGeometry?.frame(atTick: mark.tick).staff(mark.staffNumber).bottom
                ?? (mark.staffNumber == 1 ? layout.trebleBottomLineY : layout.bassBottomLineY)
            let point = CGPoint(x: x + translation.x,
                y: bottom + mark.pointBaselineFromStaffBottom(metrics: metrics) * unit + translation.y)
            if mark.pointInk != nil {
                if isRed(mark.writtenARGB) { hasPathInk = true }
                continue
            }
            if case let .ornament(ink) = mark.kind {
                if isRed(ink.argb) {
                    if !ink.enclosure.isEmpty { hasPathInk = true }
                    for glyph in ink.glyphs {
                        append(glyph.token.glyph, token: glyph.token,
                            at: .init(x: point.x + glyph.x * unit, y: point.y), scale: ink.scale,
                            reflectedX: glyph.reflectedHorizontally)
                    }
                }
                for component in ink.accidentals {
                    accidental(component.ink, at: .init(x: point.x + component.x * unit,
                        y: point.y - component.y * unit))
                }
            } else if case let .accidentalMark(ink) = mark.kind {
                accidental(ink, at: point)
            } else if isRed(mark.writtenARGB), let token = mark.glyphToken {
                let reflected = token == .curlewSign && mark.placement == .below
                let scale = mark.ordinaryPointScale(metrics: metrics)
                let enclosures = GrandStaffGlyphEnclosure.editorial(mark.articulationAppearance?.editorial)
                if !enclosures.isEmpty, let enclosed = metrics.enclosedGlyph(token, enclosures: enclosures) {
                    components(enclosed.components, at: point, scale: scale, reflectedY: reflected)
                } else {
                    append(token.glyph, token: token, at: point, scale: scale, reflectedY: reflected)
                }
            } else if isRed(mark.writtenARGB) {
                hasPathInk = true
            }
        }
    }

    func bitmap(width: Int, height: Int, dark: Bool) throws -> CGContext? {
        guard !glyphs.isEmpty else { return nil }
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
        context.setFillColor(CGColor(gray: dark ? 0 : 1, alpha: 1))
        context.fill(.init(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            components: [1, 0, 0, 1])!)
        for glyph in glyphs {
            context.saveGState()
            context.translateBy(x: glyph.origin.x, y: CGFloat(height) - glyph.origin.y)
            context.scaleBy(x: glyph.reflectedX ? -1 : 1, y: glyph.reflectedY ? -1 : 1)
            var codes = glyph.glyphs, positions = glyph.positions
            CTFontDrawGlyphs(glyph.font, &codes, &positions, codes.count, context)
            context.restoreGState()
        }
        return context
    }
}

/// This probe measures colored pixels and staff lines from the product Canvas.
/// It deliberately does not derive expected positions from mark baseline code.
@MainActor
private struct PointCoordinateSnapshot {
    let score: MusicXMLScore
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let presentation: GrandStaffNotationPresentation
    let image: CGImage
    let redBounds: CGRect
    let blueBounds: CGRect
    let staffRows: [Double]
    let hash: String
    let redPixels: [CGPoint]
    let darkPixels: [CGPoint]
    let greenPixels: [CGPoint]
    let nativeGlyphOracle: PointCoordinateNativeGlyphOracle
    let canvasTranslation: CGPoint
    let darkBackground: Bool

    init(_ xml: String, width: Double = 1200, spacing: CGFloat = 16,
         colorScheme: ColorScheme = .light, scrollTick: Double = 0, requireRed: Bool = true,
         requireBlue: Bool = true, fixedHeight: Double? = nil) throws {
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
        plan = makeTestScorePerformancePlan(from: expanded)
        projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection,
            measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: width, height: 800), lineSpacing: spacing,
            prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: MusicXMLCoreMapping.attributeTimeline(expanded), atTick: Int(scrollTick)),
            focusedHand: nil, scrollTick: scrollTick)
        let layout = presentation.viewportLayout
        let size = CGSize(width: layout.size.width, height: fixedHeight ?? ceil(layout.requiredHeight))
        let dark = colorScheme == .dark
        var nativeOracle = PointCoordinateNativeGlyphOracle()
        var translation = CGPoint.zero
        let content = Canvas { [presentation] context, _ in
            translation = GrandStaffNotationRenderer().draw(presentation: presentation,
                in: context, displayScale: 2) ?? .zero
            nativeOracle = .init(context: context, presentation: presentation, translation: translation)
        }
        .frame(width: size.width, height: size.height)
        .background(dark ? Color.black : Color.white)
        .foregroundStyle(dark ? Color.white : Color.black)
        .environment(\.colorScheme, colorScheme)
        .environment(\.displayScale, 2)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        var captured: CGImage?
        var pixels = Data()
        renderer.render(rasterizationScale: 1) { renderedSize, render in
            let width = Int(ceil(renderedSize.width)), height = Int(ceil(renderedSize.height))
            let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bitmapInfo) else { return }
            bitmap.setFillColor(CGColor(gray: dark ? 0 : 1, alpha: 1))
            bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
            render(bitmap)
            guard let data = bitmap.data else { return }
            pixels = Data(bytes: data, count: width * height * 4)
            captured = bitmap.makeImage()
        }
        let renderedImage = try #require(captured)
        image = renderedImage
        nativeGlyphOracle = nativeOracle
        canvasTranslation = translation
        darkBackground = dark
        func bounds(red: Bool) -> CGRect? {
            var minX = renderedImage.width, minY = renderedImage.height, maxX = -1, maxY = -1
            for offset in stride(from: 0, to: pixels.count, by: 4) {
                let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
                // The blue owner and neutral fixture background have R == G.
                // R - G also detects red glyph coverage composited over that blue ink.
                guard red ? r > g + 20 : b > r + 20 && b > g + 20 else { continue }
                let x = offset / 4 % renderedImage.width, y = offset / 4 / renderedImage.width
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
            return maxX >= minX ? .init(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1) : nil
        }
        let red = bounds(red: true)
        if requireRed { #expect(red != nil, "This fixture must draw actual red point ink") }
        redBounds = red ?? .zero
        let blue = bounds(red: false)
        if requireBlue { #expect(blue != nil, "This fixture must draw the actual blue owning note or rest") }
        blueBounds = blue ?? .zero
        var colored: [CGPoint] = [], neutral: [CGPoint] = [], green: [CGPoint] = []
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
            let point = CGPoint(x: Double(offset / 4 % renderedImage.width) + 0.5,
                y: Double(offset / 4 / renderedImage.width) + 0.5)
            if r > g + 20 { colored.append(point) }
            if g > r + 20 && g > b + 20 { green.append(point) }
            if abs(r - g) <= 3 && abs(g - b) <= 3 && (dark ? r > 20 : r < 235) { neutral.append(point) }
        }
        redPixels = colored
        darkPixels = neutral
        greenPixels = green
        // Sample well to the right of the single note, away from clefs and bars.
        let columns = [0.65, 0.70, 0.75, 0.80].map { Int(Double(renderedImage.width) * $0) }
        let rows = (0..<renderedImage.height).filter { y in
            columns.allSatisfy { x in
                let offset = (y * renderedImage.width + x) * 4
                let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
                return abs(r - g) <= 3 && abs(g - b) <= 3 && (dark ? r > 20 : r < 235)
            }
        }
        var groups: [[Int]] = []
        for row in rows {
            if let last = groups.last?.last, row == last + 1 { groups[groups.count - 1].append(row) }
            else { groups.append([row]) }
        }
        staffRows = groups.map { Double($0.reduce(0, +)) / Double($0.count) }
        hash = SHA256.hash(data: pixels).map { String(format: "%02x", $0) }.joined()
    }

    var relativeRedY: Double { redBounds.midY - blueBounds.midY }
    var relativeRedX: Double { redBounds.midX - blueBounds.midX }

    func topLine(staff: Int, lineCount: Int = 5) throws -> Double {
        #expect(staffRows.count == 5 + lineCount, "The pixel probe must actually find both staves")
        let index = staff == 1 ? 0 : 5
        return try #require(staffRows.indices.contains(index) ? staffRows[index] : nil)
    }

    func checkFacts(against other: Self) {
        #expect(plan.noteEvents == other.plan.noteEvents)
        #expect(plan.tempoEvents == other.plan.tempoEvents)
        #expect(plan.controllerEvents == other.plan.controllerEvents)
        #expect(projection.sourceNotes.map(\.id) == other.projection.sourceNotes.map(\.id))
        #expect(projection.performedOccurrences.map(\.id) == other.projection.performedOccurrences.map(\.id))
        #expect(presentation.notationLayout.marks.map(\.id) == other.presentation.notationLayout.marks.map(\.id))
    }

    func checkMeasuredBounds(_ label: String = "") throws {
        let layout = presentation.viewportLayout
        let unit = layout.globalUnit
        let boxes = presentation.notationLayout.marks.compactMap { mark -> CGRect? in
            guard let bounds = mark.pointInkBounds(metrics: layout.engravingMetrics) else { return nil }
            let x = layout.xPosition(mark.xPosition, clamped: false)
                + (mark.writtenXOffset == nil ? mark.rightOffsetStaffSpaces ?? 0 : 0) * unit
            let bottom = layout.staffGeometry?.frame(atTick: mark.tick).staff(mark.staffNumber).bottom
                ?? (mark.staffNumber == 1 ? layout.trebleBottomLineY : layout.bassBottomLineY)
            let y = bottom + mark.pointBaselineFromStaffBottom(metrics: layout.engravingMetrics) * unit + canvasTranslation.y
            return CGRect(x: x + bounds.minX * unit, y: y - bounds.maxY * unit,
                width: bounds.width * unit, height: bounds.height * unit).integral
        }
        #expect(!boxes.isEmpty)
        let native = try nativeGlyphOracle.bitmap(width: image.width, height: image.height, dark: darkBackground)
        let bytes = native?.data?.assumingMemoryBound(to: UInt8.self)
        func hasNativeCoverage(_ x: Int, _ y: Int) -> Bool {
            guard let bytes else { return false }
            let offset = (y * image.width + x) * 4
            return Int(bytes[offset]) - Int(bytes[offset + 1]) > 20
        }
        #expect(redPixels.allSatisfy { point in
            boxes.contains { $0.contains(point) } || hasNativeCoverage(Int(point.x), Int(point.y))
        }, "\(label): actual red \(redBounds), measured outlines \(boxes): every pixel must intersect an outline cell or native CoreText glyph support")
        if bytes != nil, !nativeGlyphOracle.hasPathInk {
            let actual = Set(redPixels.map { Int($0.y) * image.width + Int($0.x) })
            var expected = Set<Int>()
            for y in 0..<image.height {
                for x in 0..<image.width where hasNativeCoverage(x, y) { expected.insert(y * image.width + x) }
            }
            let matches = actual == expected
            #expect(matches,
                "\(label): product glyph pixels must equal independently rasterized CoreText support; missing \(expected.subtracting(actual).count), extra \(actual.subtracting(expected).count)")
            if !matches, let rgba = image.dataProvider?.data as Data?, let bytes {
                let differences = actual.symmetricDifference(expected).sorted().prefix(8).map { index in
                    let offset = index * 4
                    let observed = Int(rgba[offset]) - Int(rgba[offset + 1])
                    let reference = Int(bytes[offset]) - Int(bytes[offset + 1])
                    return "(\(index % image.width),\(index / image.width)): \(observed)/\(reference)"
                }
                print("POINT_NATIVE_SUPPORT", label, differences)
            }
        }
        #expect(redBounds.minY > 0 && redBounds.maxY < CGFloat(image.height),
            "The complete measured point ink must remain on the rendered canvas")
    }

    func checkClippedTranslation(to shifted: Self, label: String) throws {
        // The source translates ink by (+16, -16) pt. The measured blue owner
        // accounts for any whole-score padding change between the two canvases.
        let dx = try #require(Int(exactly: 16 + shifted.blueBounds.midX - blueBounds.midX))
        let dy = try #require(Int(exactly: -16 + shifted.blueBounds.midY - blueBounds.midY))
        #expect(redBounds.maxX == CGFloat(image.width)
            || shifted.redBounds.maxX == CGFloat(shifted.image.width))
        let minX = max(Int(ceil(presentation.viewportLayout.contentMinX)),
            Int(ceil(shifted.presentation.viewportLayout.contentMinX)) - dx)
        let maxX = min(image.width, shifted.image.width - dx)
        let minY = max(0, -dy), maxY = min(image.height, shifted.image.height - dy)
        #expect(minX < maxX && minY < maxY)
        func visible(_ pixels: [CGPoint], offsetX: Int, offsetY: Int) -> Set<Int> {
            Set(pixels.compactMap { point in
                let x = Int(point.x) - offsetX, y = Int(point.y) - offsetY
                guard x >= minX, x < maxX, y >= minY, y < maxY else { return nil }
                return y * image.width + x
            })
        }
        let original = visible(redPixels, offsetX: 0, offsetY: 0)
        let translated = visible(shifted.redPixels, offsetX: dx, offsetY: dy)
        #expect(!original.isEmpty && !translated.isEmpty)
        #expect(original == translated, "\(label): exact red support must translate within the common visible viewport")
        if ProcessInfo.processInfo.environment["HAPPYPIANIST_POINT_COORDINATE_EVIDENCE"] != nil {
            print("POINT_CLIPPED_TRANSLATION", label, "delta", dx, dy,
                "bounds", redBounds, shifted.redBounds, "commonPixels", original.count, translated.count)
        }
    }

    func saveEvidence(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_POINT_COORDINATE_EVIDENCE"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = try #require(CGImageDestinationCreateWithURL(
            folder.appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesUseGlobalTenthsForActualRelativeInk(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        for kind in PointCoordinateFixture.initialKinds {
            func snapshot(_ y: Int) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                    notationSize: notationSize, attributes: "relative-y=\"\(y)\""))
            }
            let base = try snapshot(0), shifted = try snapshot(10)
            base.checkFacts(against: shifted)
            let displacement = shifted.relativeRedY - base.relativeRedY
            #expect(abs(displacement + 16) <= 1.1,
                "\(kind), staff \(staff), notation \(notationSize), timewise \(timewise): actual red-to-blue displacement \(displacement) must be -16 points")
            if !timewise, staff == 1 {
                try base.saveEvidence("red-\(kind)-\(notationSize)-base")
                try shifted.saveEvidence("red-\(kind)-\(notationSize)-relative10")
            }
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesUseActualStaffTopForDefaultY(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        for kind in PointCoordinateFixture.initialKinds {
            func snapshot(_ staffSize: Int) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                    staffSize: staffSize, notationSize: notationSize, attributes: "default-y=\"0\""))
            }
            let standard = try snapshot(100), smaller = try snapshot(75)
            standard.checkFacts(against: smaller)
            let reference = standard.redBounds.midY - (try standard.topLine(staff: staff))
            let actual = smaller.redBounds.midY - (try smaller.topLine(staff: staff))
            #expect(abs(actual - reference) <= 1.1,
                "\(kind), staff \(staff), notation \(notationSize), timewise \(timewise): default-y=0 must keep actual red ink on the actual staff top, delta \(actual - reference)")
        }
    }
}

@MainActor
@Test
private func pointCoordinatesBoundaryBeyondFormerRanges() throws {
    for staff in [1, 2] {
        for kind in PointCoordinateFixture.initialKinds {
            func snapshot(_ attributes: String) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.xml(kind: kind, timewise: false, staff: staff,
                    notationSize: 100, attributes: attributes))
            }
            let base = try snapshot("relative-y=\"0\"")
            let moved = try snapshot("relative-y=\"650\"")
            base.checkFacts(against: moved)
            #expect(abs(moved.relativeRedY - base.relativeRedY + 1040) <= 1.1,
                "\(kind), staff \(staff): 650 tenths must move actual ink 65 global spaces, not disappear into automatic placement")
            let combined = try snapshot("default-y=\"650\" relative-y=\"-640\"")
            let direct = try snapshot("default-y=\"10\"")
            combined.checkFacts(against: direct)
            #expect(combined.hash == direct.hash, "A large authored default and its relative correction must compose before rasterization")
            if staff == 1 { try moved.saveEvidence("boundary-\(kind)-relative650") }
        }
    }
}

@MainActor
@Test
private func pointCoordinatesMeasuredOutlinesAndNativeGlyphSupportAgree() throws {
    for notationSize in [50, 100, 150] {
        for kind in PointCoordinateFixture.kinds {
            let value = try PointCoordinateSnapshot(PointCoordinateFixture.xml(kind: kind, timewise: false,
                staff: 1, notationSize: notationSize, attributes: "relative-x=\"0\" relative-y=\"0\""))
            try value.checkMeasuredBounds("\(kind)/\(notationSize)")
            try value.saveEvidence("bounds-\(kind)-\(notationSize)")
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        for kind in PointCoordinateFixture.kinds {
            func snapshot(_ shift: Int) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                    notationSize: notationSize, attributes: "relative-x=\"\(shift)\" relative-y=\"\(shift)\""))
            }
            let base = try snapshot(0), shifted = try snapshot(10)
            base.checkFacts(against: shifted)
            try base.checkMeasuredBounds(); try shifted.checkMeasuredBounds()
            #expect(abs(shifted.relativeRedX - base.relativeRedX - 16) <= 1.1,
                "\(kind)/\(notationSize): written x must move actual red ink one global space")
            #expect(abs(shifted.relativeRedY - base.relativeRedY + 16) <= 1.1,
                "\(kind)/\(notationSize): written y must move actual red ink one global space")
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesEveryDrawingBranchUsesPhysicalStaffTop(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        for kind in PointCoordinateFixture.kinds where kind != "auxiliary" {
            func snapshot(_ staffSize: Int) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                    staffSize: staffSize, notationSize: notationSize, attributes: "default-y=\"0\""))
            }
            let base = try snapshot(100), changed = try snapshot(75)
            base.checkFacts(against: changed)
            try base.checkMeasuredBounds(); try changed.checkMeasuredBounds()
            let reference = base.redBounds.midY - (try base.topLine(staff: staff))
            let actual = changed.redBounds.midY - (try changed.topLine(staff: staff))
            #expect(abs(actual - reference) <= 1.1,
                "\(kind)/\(notationSize): the glyph anchor must follow the actual staff top independently of ink scale")
        }
    }
}

@MainActor
@Test
private func pointCoordinatesExtremeWrittenStemPreparesWithoutTrapping() throws {
    for number in [1e20, -1e20, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
        let value = String(format: "%.0f", number)
        let xml = PointCoordinateFixture.xml(kind: "staccato", timewise: false, staff: 1,
            notationSize: 100, attributes: "default-y=\"0\"")
            .replacingOccurrences(of: "<stem>none</stem>", with: "<stem default-y=\"\(value)\">up</stem>")
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: expanded)
        #expect(projection.performedOccurrences.count == 1)
        #expect(score.notes.first?.appearance.stem.sourceAttributes == MusicXMLOpaqueAttributes(["default-y": value]))
        let service = GrandStaffNotationLayoutService()
        let prepared = service.prepare(input: .init(projection: projection,
            measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
        let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 20, scrollTick: 0)
        #expect(layout.items.count == 1)
        #expect(layout.chords.first?.stem.written?.position?.defaultY == Double(value).map { $0 / 10 })
    }
}


@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesAttachedWavyLinesFollowActualOrnamentInk(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        let base = try PointCoordinateSnapshot(PointCoordinateFixture.spanXML(kind: "turn", timewise: timewise,
            staff: staff, staffSize: 75, notationSize: notationSize))
        let moved = try PointCoordinateSnapshot(PointCoordinateFixture.spanXML(kind: "turn", timewise: timewise,
            staff: staff, staffSize: 75, notationSize: notationSize, relativeY: 10))
        base.checkFacts(against: moved)
        func center(_ value: PointCoordinateSnapshot) throws -> Double {
            let lo = try #require(value.greenPixels.map(\.y).min())
            let hi = try #require(value.greenPixels.map(\.y).max())
            return (lo + hi) / 2 - value.blueBounds.midY
        }
        #expect(abs(moved.relativeRedY - base.relativeRedY + 16) <= 1.1)
        #expect(abs((try center(moved)) - (try center(base)) + 16) <= 1.1,
            "The actual green wavy line must follow both red ornament anchors in the global unit at \(notationSize)%")
        if !timewise, staff == 1 {
            try base.saveEvidence("span-turn-\(notationSize)-base")
            try moved.saveEvidence("span-turn-\(notationSize)-moved")
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesDirectionLinesKeepTheirActualPointJoin(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        for kind in ["words", "pedal", "octave"] {
            func value(_ staffSize: Int) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.spanXML(kind: kind, timewise: timewise, staff: staff,
                    staffSize: staffSize, notationSize: notationSize))
            }
            let standard = try value(100), smaller = try value(75)
            standard.checkFacts(against: smaller)
            func gap(_ snapshot: PointCoordinateSnapshot) throws -> Double {
                let layout = snapshot.presentation.viewportLayout
                let body = try #require(snapshot.presentation.notationLayout.directionLines.first?.body)
                let a = layout.staffLinePoint(x: body.start.x, staffBlend: body.start.staffBlend, y: body.start.y).x
                let b = layout.staffLinePoint(x: body.end.x, staffBlend: body.end.staffBlend, y: body.end.y).x
                let line = (kind == "words" ? snapshot.greenPixels : snapshot.redPixels)
                    .filter { $0.x > a + 2 && $0.x < b - 2 }
                let point = kind == "words" ? snapshot.redPixels : snapshot.redPixels.filter { $0.x < a - 2 }
                let lineMin = try #require(line.map(\.y).min()), lineMax = try #require(line.map(\.y).max())
                let pointMin = try #require(point.map(\.y).min()), pointMax = try #require(point.map(\.y).max())
                return (lineMin + lineMax - pointMin - pointMax) / 2
            }
            #expect(abs((try gap(smaller)) - (try gap(standard))) <= 1.1,
                "\(kind)/\(notationSize): actual point-to-span join must follow physical staff height")
            if !timewise, staff == 1 { try smaller.saveEvidence("span-\(kind)-\(notationSize)") }
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesZeroScalesAndUnrepresentablePositionsKeepSourceFacts(timewise: Bool, staff: Int) throws {
    for kind in ["staccato", "turn", "words", "auxiliary", "fingering", "doit"] {
        func snapshot(staffSize: Int = 75, notationSize: Int = 100, attributes: String,
                      requireRed: Bool = true, requireBlue: Bool = true) throws -> PointCoordinateSnapshot {
            try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                staffSize: staffSize, notationSize: notationSize, attributes: attributes),
                width: 320, requireRed: requireRed, requireBlue: requireBlue, fixedHeight: 800)
        }
        let base = try snapshot(attributes: "default-x=\"0\" default-y=\"0\"")
        for number in [1e20, -1e20, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
            let value = String(format: "%.0f", number), inverse = String(format: "%.0f", -number)
            let huge = try snapshot(attributes: "default-x=\"\(value)\" default-y=\"\(value)\"", requireRed: false)
            #expect(huge.redPixels.isEmpty)
            #expect(huge.presentation.notationLayout.marks.isEmpty)
            #expect(huge.plan.noteEvents == base.plan.noteEvents)
            #expect(huge.projection.sourceNotes.map(\.id) == base.projection.sourceNotes.map(\.id))
            #expect(huge.projection.performedOccurrences.map(\.id) == base.projection.performedOccurrences.map(\.id))
            let cancelled = try snapshot(attributes:
                "default-x=\"\(value)\" default-y=\"\(value)\" relative-x=\"\(inverse)\" relative-y=\"\(inverse)\"")
            base.checkFacts(against: cancelled)
            #expect(cancelled.hash == base.hash, "Finite authored coordinates compose before native representability is tested")
        }
        let zeroInk = try snapshot(notationSize: 0, attributes: "", requireRed: false, requireBlue: false)
        #expect(zeroInk.redPixels.isEmpty && zeroInk.blueBounds == .zero)
        #expect(zeroInk.plan.noteEvents == base.plan.noteEvents)
        for notationSize in [50, 100, 150] {
            let collapsed = try snapshot(staffSize: 0, notationSize: notationSize, attributes: "relative-y=\"0\"")
            let moved = try snapshot(staffSize: 0, notationSize: notationSize, attributes: "relative-y=\"10\"")
            collapsed.checkFacts(against: moved)
            #expect(abs(moved.relativeRedY - collapsed.relativeRedY + 16) <= 1.1)
        }
    }
}


@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesReserveActualLyricClearance(timewise: Bool, staff: Int) throws {
    for size in [50, 100, 150] {
        for kind in ["staccato", "breath", "turn", "mordent", "accidental", "fermata",
                     "fingering", "words", "tempo", "dynamics", "doit"] {
            let xml = PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                notationSize: size, attributes: "font-size=\"18\"", placement: "below",
                editorial: "parentheses=\"yes\" bracket=\"yes\"", lyric: true)
                .replacingOccurrences(of: "<text>Coordinate</text>", with: "<text color=\"#00AA00\">Coordinate</text>")
            let value = try PointCoordinateSnapshot(xml, width: size == 50 ? 320 : 1200,
                colorScheme: size == 150 ? .dark : .light)
            let lyricTop = try #require(value.greenPixels.map(\.y).min())
            #expect(lyricTop > value.redBounds.maxY,
                "\(kind)/\(size): actual green lyric ink must clear the entire actual red point symbol and enclosure")
            #expect(value.presentation.notationLayout.lyrics.labels.count == 1)
            #expect(value.plan.noteEvents.count == 1)
            if !timewise, staff == 1 { try value.saveEvidence("lyric-\(kind)-\(size)") }
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesRestoreStaffDimensionsAcrossAttributeAndRepeatVisits(timewise: Bool, staff: Int) throws {
    func score(_ kind: String, shift: Int) throws -> String {
        let first = PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
            notationSize: 50, attributes: "relative-y=\"\(shift)\"")
        let open = timewise ? "<measure number=\"1\"><part id=\"P1\">" : "<measure number=\"1\">"
        let close = timewise ? "</part></measure>" : "</measure>"
        func content(_ xml: String) throws -> String {
            let a = try #require(xml.range(of: open)?.upperBound)
            let b = try #require(xml.range(of: close, range: a..<xml.endIndex)?.lowerBound)
            return String(xml[a..<b])
        }
        let a = try content(first)
        let b = try content(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
            staffSize: 100, notationSize: 150, attributes: "relative-y=\"\(shift)\""))
        let attributesEnd = try #require(b.range(of: "</attributes>")?.upperBound)
        let c = String(b[attributesEnd...])
        let contents = [
            "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + a,
            b, c + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        ]
        let measures = contents.enumerated().map { index, body in
            timewise ? "<measure number=\"\(index + 1)\"><part id=\"P1\">\(body)</part></measure>"
                : "<measure number=\"\(index + 1)\">\(body)</measure>"
        }.joined()
        let start = try #require(first.range(of: open)?.lowerBound)
        let end = try #require(first.range(of: close, range: start..<first.endIndex)?.upperBound)
        return first.replacingCharacters(in: start..<end, with: measures)
    }
    for kind in ["staccato", "turn", "words", "doit"] {
        let baseXML = try score(kind, shift: 0), movedXML = try score(kind, shift: 10)
        let first = try PointCoordinateSnapshot(baseXML)
        #expect(first.projection.performedOccurrences.count == 6)
        #expect(Set(first.projection.performedOccurrences.map(\.id)).count == 6)
        for tick in first.projection.performedOccurrences.map(\.writtenOnTick) {
            let base = try PointCoordinateSnapshot(baseXML, width: 480, scrollTick: Double(tick))
            let moved = try PointCoordinateSnapshot(movedXML, width: 480, scrollTick: Double(tick))
            base.checkFacts(against: moved)
            #expect(abs(moved.relativeRedY - base.relativeRedY + 16) <= 1.1,
                "\(kind), performed tick \(tick): written units survive attribute inheritance and repeat restoration")
            let owner = try #require(base.presentation.notationLayout.marks.first { $0.tick == tick })
            let index = tick / ScoreTimebase.ticksPerQuarter % 3
            #expect(owner.dimensions.inkScale == (index == 0 ? 0.5 : 1.5))
            #expect(owner.dimensions.staffScale == (index == 0 ? 0.75 : 1))
        }
    }
}


@MainActor
@Test
private func pointCoordinatesSharedPositionConsumersRejectUnrepresentableInkOnASmallCanvas() throws {
    let kinds = ["stem", "rest-stem", "accidental", "dot", "clef", "meter", "key", "slur", "ending", "arpeggio"]
    for kind in kinds {
        for value in ["100000000000000000000", "-100000000000000000000",
                      String(format: "%.0f", Double.greatestFiniteMagnitude)] {
            let attrs = "default-x=\"\(value)\" default-y=\"\(value)\" color=\"#FF0000\""
            var xml = PointCoordinateFixture.xml(kind: "staccato", timewise: false, staff: 1,
                notationSize: 100, attributes: "default-y=\"0\"", owner: kind == "rest-stem" ? "rest" : "note")
                .replacingOccurrences(of: "color=\"#FF0000\"", with: "color=\"#000000\"")
            switch kind {
            case "stem":
                xml = xml.replacingOccurrences(of: "<stem>none</stem>", with: "<stem \(attrs)>up</stem>")
            case "rest-stem":
                xml = xml.replacingOccurrences(of: "<type>quarter</type>", with: "<type>quarter</type><stem \(attrs)>up</stem>")
            case "accidental":
                xml = xml.replacingOccurrences(of: "<stem>none</stem>", with: "<accidental \(attrs)>sharp</accidental><stem>none</stem>")
            case "dot":
                xml = xml.replacingOccurrences(of: "<type>quarter</type>", with: "<type>quarter</type><dot \(attrs)/>")
            case "clef":
                xml = xml.replacingOccurrences(of: "<clef number=\"1\">", with: "<clef number=\"1\" \(attrs)>")
            case "meter":
                xml = xml.replacingOccurrences(of: "<time>", with: "<time \(attrs)>")
            case "key":
                xml = xml.replacingOccurrences(of: "<time>", with: "<key \(attrs)><fifths>1</fifths></key><time>")
            case "slur":
                xml = xml.replacingOccurrences(of: "</notations>", with: "<slur type=\"start\" line-type=\"wavy\" \(attrs)/></notations>")
                let start = try #require(xml.range(of: "<note color=\"#0000FF\">")?.lowerBound)
                let end = try #require(xml.range(of: "</note>", range: start..<xml.endIndex)?.upperBound)
                let next = String(xml[start..<end]).replacingOccurrences(of: "type=\"start\"", with: "type=\"stop\"")
                xml.insert(contentsOf: next, at: end)
            case "ending":
                xml = xml.replacingOccurrences(of: "</attributes>", with: "</attributes><barline location=\"left\"><ending number=\"1\" type=\"start\" \(attrs)/></barline>")
                    .replacingOccurrences(of: "</note>", with: "</note><barline location=\"right\"><ending number=\"1\" type=\"stop\" \(attrs)/></barline>")
            case "arpeggio":
                xml = xml.replacingOccurrences(of: "</notations>", with: "<arpeggiate \(attrs)/></notations>")
            default: break
            }
            let value = try PointCoordinateSnapshot(xml, width: 320, requireRed: false,
                requireBlue: false, fixedHeight: 400)
            #expect(value.image.width == 320 && value.image.height == 400)
            #expect(value.redPixels.isEmpty, "\(kind): a rejected authored position must not become automatic red ink")
            #expect(value.presentation.viewportLayout.requiredHeight.isFinite)
            #expect(value.projection.sourceNotes.count == (kind == "slur" ? 2 : 1))
            if kind != "rest-stem" { #expect(value.plan.noteEvents.count == (kind == "slur" ? 2 : 1)) }
        }
    }
}

/// Exercise all distinct production render paths under systematic combinations
/// of ownership, typography, staff geometry, viewport size, theme and editorial ink.
@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesKeepOwnedInkAcrossSizesFramesAndStyles(timewise: Bool, staff: Int) throws {
    let branches = ["staccato", "breath", "turn", "mordent", "accidental", "fermata", "curlew",
        "fingering", "words", "tempo", "dynamics", "doit"]
    let owners = ["note", "cue", "grace-cue", "large", "rest", "chord"]
    for (scaleIndex, notationSize) in [50, 100, 150].enumerated() {
        for (ownerIndex, owner) in owners.enumerated() {
            let combination = scaleIndex * owners.count + ownerIndex
            let lineCount = [1, 5, 6][combination % 3]
            let width = [320.0, 640.0, 1200.0][(combination / 2) % 3]
            let fontSize = ["4.5", "9", "18", "large", "invalid", "medium"][combination % 6]
            let editorial = ["", "parentheses=\"yes\"", "bracket=\"yes\"",
                "parentheses=\"yes\" bracket=\"yes\"", "size=\"cue\"", "size=\"large\""][combination % 6]
            let below = combination.isMultiple(of: 2)
            for kind in branches where !(owner == "rest" && kind == "fingering") {
                func snapshot(_ shift: Int, viewportWidth: Double? = nil) throws -> PointCoordinateSnapshot {
                    try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                        notationSize: notationSize,
                        attributes: "font-size=\"\(fontSize)\" relative-x=\"\(shift)\" relative-y=\"\(shift)\"",
                        owner: owner, lineCount: lineCount, placement: below ? "below" : "above",
                        editorial: editorial), width: viewportWidth ?? width, colorScheme: below ? .dark : .light)
                }
                let base = try snapshot(0), shifted = try snapshot(10)
                base.checkFacts(against: shifted)
                let label = "\(kind), \(owner), notation \(notationSize), lines \(lineCount), width \(width), font \(fontSize)"
                try base.checkMeasuredBounds(label + "/base"); try shifted.checkMeasuredBounds(label + "/shifted")
                if base.redBounds.maxX == CGFloat(base.image.width) || shifted.redBounds.maxX == CGFloat(shifted.image.width) {
                    try base.checkClippedTranslation(to: shifted, label: label)
                    let wideBase = try snapshot(0, viewportWidth: 1200)
                    let wideShifted = try snapshot(10, viewportWidth: 1200)
                    base.checkFacts(against: wideBase); wideBase.checkFacts(against: wideShifted)
                    #expect(wideBase.redBounds.maxX < CGFloat(wideBase.image.width))
                    #expect(wideShifted.redBounds.maxX < CGFloat(wideShifted.image.width))
                    #expect(abs(wideShifted.relativeRedX - wideBase.relativeRedX - 16) <= 1.1, Comment(rawValue: label))
                    #expect(abs(wideShifted.relativeRedY - wideBase.relativeRedY + 16) <= 1.1, Comment(rawValue: label))
                    if !timewise, staff == 1 {
                        try base.saveEvidence("narrow-\(kind)-base")
                        try shifted.saveEvidence("narrow-\(kind)-shifted")
                        try wideBase.saveEvidence("wide-\(kind)-base")
                        try wideShifted.saveEvidence("wide-\(kind)-shifted")
                    }
                } else {
                    #expect(abs(shifted.relativeRedX - base.relativeRedX - 16) <= 1.1, Comment(rawValue: label))
                }
                if !timewise, staff == 1, notationSize == 50, owner == "grace-cue", kind == "accidental",
                   ProcessInfo.processInfo.environment["HAPPYPIANIST_POINT_COORDINATE_EVIDENCE"] != nil,
                   let rgba = shifted.image.dataProvider?.data as Data? {
                    let samples = shifted.redPixels.compactMap { point -> String? in
                        let offset = (Int(point.y) * shifted.image.width + Int(point.x)) * 4
                        let r = Int(rgba[offset]), g = Int(rgba[offset + 1]), b = Int(rgba[offset + 2])
                        guard r <= b + 20 else { return nil }
                        return "(\(Int(point.x)),\(Int(point.y))): RGBA=\(Array(rgba[offset..<offset + 4])), R-G=\(r-g), R-maxGB=\(r-max(g,b))"
                    }
                    print("POINT_RED_OVER_BLUE", samples)
                    try shifted.saveEvidence("red-over-blue-accidental-grace-cue-50")
                }
                #expect(abs(shifted.relativeRedY - base.relativeRedY + 16) <= 1.1,
                    "\(kind), \(owner), notation \(notationSize), lines \(lineCount), width \(width), font \(fontSize)")
            }
        }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity(timewise: Bool, staff: Int) throws {
    for notationSize in [50, 100, 150] {
        for kind in PointCoordinateFixture.kinds {
            func snapshot(_ attributes: String) throws -> PointCoordinateSnapshot {
                try .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                    notationSize: notationSize, attributes: attributes, repeats: true), width: 1800)
            }
            let combined = try snapshot("default-x=\"30\" default-y=\"80\" relative-x=\"-10\" relative-y=\"-15\"")
            let direct = try snapshot("default-x=\"20\" default-y=\"65\"")
            combined.checkFacts(against: direct)
            #expect(combined.hash == direct.hash, "\(kind)/\(notationSize): equivalent source coordinates must yield identical actual pixels")
            #expect(combined.projection.performedOccurrences.count == 2)
            let marks = combined.presentation.notationLayout.marks
            #expect(Set(marks.map(\.id)).count == marks.count)
            #expect(marks.filter { $0.kind != .repeatForward && $0.kind != .repeatBackward }.count == 2,
                "\(kind)/\(notationSize): each performed visit owns one point mark, in addition to repeat barline marks")
            try combined.checkMeasuredBounds()
        }
    }
}
