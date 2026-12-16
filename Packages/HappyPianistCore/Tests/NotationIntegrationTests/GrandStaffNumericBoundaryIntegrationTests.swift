import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import MusicCore
import MusicXML
import NotationRasterTestSupport
import PianoPerformance
import ScorePerformance
import SwiftUI
import Testing
@testable import PianoNotation
@testable import ScorePreparation

private func numericHash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

@MainActor
private struct NumericBoundarySnapshot {
    let value: PreparedScorePerformance
    let prepared: GrandStaffNotationLayoutService.Prepared
    let presentation: GrandStaffNotationPresentation
    let scroll: NotationRasterInk
    let paperRedBounds: CGRect?
    let paperRed: Int
    let paperHash: String
    var source: MusicXMLScore { value.scoreContext.sourceScore }
    var projection: ScoreNotationProjection { value.notationProjection }
    var metrics: GrandStaffEngravingMetrics { presentation.viewportLayout.engravingMetrics }

    init(xml: String, name: String, scrollTick: Double = 0, width: CGFloat = 1100) async throws {
        try PianoNotationFont.register()
        let evidence = ProcessInfo.processInfo.environment["HAPPYPIANIST_NUMERIC_EVIDENCE"]
        let directory = evidence.map { URL(filePath: $0) }
            ?? notationTestTemporaryDirectory.appendingPathComponent("numeric-boundary-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { if evidence == nil { try? FileManager.default.removeItem(at: directory) } }
        let data = Data(xml.utf8), url = directory.appendingPathComponent(name + ".musicxml")
        try data.write(to: url)
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "02130213-1415-4617-8819-AABBCCDDEE00")!,
            from: url, options: .written)
        let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        value = try facts.project(performancePlan: facts.performancePlan)
        #expect(value.scoreContext.sourceScore.source?.originalData == data)
        let timeline = try #require(value.attributeTimeline)
        prepared = GrandStaffNotationLayoutService().prepare(
            input: .init(projection: value.notationProjection, measureSpans: value.measureSpans))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: width, height: 1800), lineSpacing: 14, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: Int(scrollTick)), focusedHand: nil, scrollTick: scrollTick)
        scroll = try notationRasterInk(presentation, exportURL: evidence != nil ? directory.appendingPathComponent(name + "-scroll.png") : nil)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: value.writtenNotationProjection, measureSpans: value.writtenMeasureSpans,
            attributeTimeline: timeline, title: "", composer: "", size: .init(width: 1100, height: 2400), maximumPages: 1)
        let paper = try #require(pages.first)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let bitmap = try #require(CGContext(data: nil, width: paper.width, height: paper.height, bitsPerComponent: 8,
            bytesPerRow: paper.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
        bitmap.draw(paper, in: CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
        let bytes = UnsafeRawBufferPointer(start: try #require(bitmap.data), count: paper.width * paper.height * 4)
        let red = notationPixelMatches(bytes, width: paper.width, height: paper.height, predicate: VectorPixelRedDominant)
        paperRed = red.count
        paperRedBounds = red.bounds
        paperHash = notationRasterSHA256(bytes)
        if evidence != nil {
            let destination = try #require(CGImageDestinationCreateWithURL(
                directory.appendingPathComponent(name + "-paper.png") as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, paper, nil)
            #expect(CGImageDestinationFinalize(destination))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let plan = value.performancePlan
            try encoder.encode(plan).write(to: directory.appendingPathComponent(name + "-performance.json"))
            let record: [String: Any] = [
                "inputSHA256": numericHash(data), "scrollSHA256": scroll.hash, "paperSHA256": paperHash,
                "scrollRed": scroll.red, "paperRed": paperRed,
                "sourceNotes": value.scoreContext.sourceScore.notes.map { $0.sourceID?.description ?? "" },
                "sdkDefaults": String(reflecting: value.scoreContext.sourceScore.layoutDefaults),
                "typedStaffAttributes": String(reflecting: value.scoreContext.sourceScore.writtenAttributes),
                "neutralStaffLayout": String(reflecting: value.notationProjection.staffLayout),
                "neutralDefaults": String(reflecting: value.notationProjection.printLayout.engraving),
                "fallbacks": String(reflecting: value.notationProjection.fallbacks),
                "nativeNoteLines": String(reflecting: presentation.notationLayout.noteLines),
                "nativeDirectionLines": String(reflecting: presentation.notationLayout.directionLines),
                "nativeEndings": String(reflecting: presentation.notationLayout.endings),
                "preparedEndings": String(reflecting: prepared.endings),
                "viewport": String(reflecting: presentation.viewportLayout),
                "symbolFailures": String(reflecting: prepared.symbolFailures),
                "pointInks": presentation.notationLayout.marks.compactMap { mark -> [String: Any]? in
                    guard let ink = mark.pointInk else { return nil }
                    let layout = presentation.viewportLayout
                    let unit = layout.globalUnit
                    let offset = mark.writtenXOffset == nil ? (mark.rightOffsetStaffSpaces ?? 0) : 0
                    let left = mark.placement == .left ? -mark.dimensions.inkScale : 0
                    let x = layout.xPosition(mark.xPosition, clamped: !mark.hasWrittenPointGeometry(metrics: layout.engravingMetrics)) + (offset + left) * unit
                    let y = layout.staffGeometry.frame(atTick: mark.tick, atSource: mark.sourceLocation).staff(mark.staffNumber).bottom
                        + mark.pointBaselineFromStaffBottom(metrics: layout.engravingMetrics) * unit
                    return ["id": mark.id, "kind": String(reflecting: mark.kind), "path": String(describing: ink.path),
                        "bounds": [ink.bounds.minX, ink.bounds.minY, ink.bounds.maxX, ink.bounds.maxY],
                        "nativeAnchor": [Double(x), Double(y)]]
                },
                "nativeChords": String(reflecting: presentation.notationLayout.chords),
                "nativeDoubleTremolos": String(reflecting: presentation.notationLayout.doubleTremolos),
                "nativeCurves": String(reflecting: presentation.notationLayout.slurs) + String(reflecting: presentation.notationLayout.ties)
            ]
            try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
                .write(to: directory.appendingPathComponent(name + ".json"))
        }
    }

    func compareSound(_ control: Self) {
        #expect(value.performancePlan.noteEvents == control.value.performancePlan.noteEvents)
        #expect(value.performancePlan.tempoEvents == control.value.performancePlan.tempoEvents)
        #expect(value.performancePlan.controllerEvents == control.value.performancePlan.controllerEvents)
        #expect(value.performancePlan.physicalKeyPlan == control.value.performancePlan.physicalKeyPlan)
        #expect(value.scoreContext.handAssignments == control.value.scoreContext.handAssignments)
        #expect(source.notes.map(\.sourceID) == control.source.notes.map(\.sourceID))
    }
}

private func numericNote(_ step: String = "C", staff: Int = 1, prefix: String = "", attributes: String = "",
                         type: String = "quarter", typeAttributes: String = "", suffix: String = "",
                         duration: Int? = 1) -> String {
    "<note\(attributes)>\(prefix)<pitch><step>\(step)</step><octave>4</octave></pitch>"
        + (duration.map { "<duration>\($0)</duration>" } ?? "")
        + "<voice>1</voice><type\(typeAttributes)>\(type)</type><staff>\(staff)</staff>\(suffix)</note>"
}

private func numericDocument(_ content: String, defaults: String = "", timewise: Bool = false,
                             name: String = "<part-name print-object=\"no\">Piano</part-name>") -> String {
    let root = timewise ? "score-timewise" : "score-partwise"
    let header = (defaults.isEmpty ? "" : "<defaults>\(defaults)</defaults>")
        + "<part-list><score-part id=\"P1\">\(name)</score-part></part-list>"
    let music = "<attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
        + "<sound tempo=\"90\" dynamics=\"72\" damper-pedal=\"yes\"/>"
        + content + "<sound damper-pedal=\"no\"/>"
    let measure = timewise ? "<measure number=\"1\"><part id=\"P1\">\(music)</part></measure>"
        : "<part id=\"P1\"><measure number=\"1\">\(music)</measure></part>"
    return "<\(root) version=\"4.0\">\(header)\(measure)</\(root)>"
}

@MainActor @Test(arguments: ["words", "music", "name", "lyric", "note"], [false, true])
private func numericBoundaryZeroFontSizeReachesBothNativeSurfaces(role: String, timewise: Bool) async throws {
    func xml(_ size: String?) -> String {
        let font = size.map { " font-size=\"\($0)\"" } ?? ""
        let text = "<direction><direction-type><words color=\"#FF0000\">dolce</words></direction-type></direction>"
        let music = "<direction><direction-type><dynamics color=\"#FF0000\"><ff/></dynamics></direction-type></direction>"
        var defaults = "", name = "<part-name print-object=\"no\">Piano</part-name>", content = ""
        switch role {
        case "words": defaults = "<word-font\(font)/>"; content = text
        case "music": defaults = "<music-font\(font)/>"; content = music
        case "name":
            defaults = "<word-font\(font)/>"
            name += "<part-name-display><display-text color=\"#FF0000\">Piano B</display-text><accidental-text color=\"#FF0000\">flat</accidental-text></part-name-display>"
        case "lyric": defaults = "<lyric-font\(font)/>"
        default: break
        }
        let lyric = role == "lyric" ? "<lyric><syllabic>single</syllabic><text color=\"#FF0000\">la</text></lyric>" : ""
        content += numericNote(attributes: role == "note" ? " color=\"#FF0000\"\(font)" : "", suffix: lyric)
            + numericNote("E")
        let document = numericDocument(content, defaults: defaults, timewise: timewise, name: name)
        guard role == "name" else { return document }
        return document.replacingOccurrences(of: "<part-list>", with:
            "<part-list><part-group type=\"start\" number=\"1\"><group-name-display><display-text color=\"#FF0000\">Piano B</display-text><accidental-text color=\"#FF0000\">flat</accidental-text></group-name-display></part-group>")
            .replacingOccurrences(of: "</part-list>", with: "<part-group type=\"stop\" number=\"1\"/></part-list>")
    }
    let key = "font-\(role)-\(timewise)"
    let zero = try await NumericBoundarySnapshot(xml: xml("0"), name: key + "-zero")
    let missing = try await NumericBoundarySnapshot(xml: xml(nil), name: key + "-missing")
    let restored = try await NumericBoundarySnapshot(xml: xml("9"), name: key + "-restored")
    zero.compareSound(missing); zero.compareSound(restored)
    #expect(missing.scroll.red > 0 && missing.paperRed > 0)
    #expect(restored.scroll.red > 0 && restored.paperRed > 0)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0, "A source size of zero has no visible ink")
    #expect(zero.scroll.hash != missing.scroll.hash && zero.paperHash != missing.paperHash)
    if role == "words" || role == "name" {
        #expect(zero.source.layoutDefaults.engraving.wordFont.fontSize == .points(0))
        #expect(zero.projection.printLayout.engraving.wordFont.fontSize == .points(0))
        #expect(zero.metrics.wordFontRatio(.points(0), referenceEmStaffSpaces: 0.85) == 0)
    }
    if role == "music" { #expect(zero.metrics.musicSizeRatio == 0) }
}

@MainActor @Test(arguments: [false, true])
private func numericBoundaryZeroLineWidthSurvivesTypedProjectionAndDrawing(timewise: Bool) async throws {
    let wedge = "<direction><direction-type><wedge type=\"crescendo\" color=\"#FF0000\"/></direction-type><staff>1</staff></direction>"
    let stop = "<direction><direction-type><wedge type=\"stop\"/></direction-type><staff>1</staff></direction>"
    func xml(_ width: String?) -> String {
        numericDocument(wedge + numericNote() + numericNote("E") + stop,
            defaults: width.map { "<appearance><line-width type=\"wedge\">\($0)</line-width></appearance>" } ?? "",
            timewise: timewise)
    }
    let key = "width-wedge-\(timewise)"
    let zero = try await NumericBoundarySnapshot(xml: xml("0"), name: key + "-zero")
    let missing = try await NumericBoundarySnapshot(xml: xml(nil), name: key + "-missing")
    let restored = try await NumericBoundarySnapshot(xml: xml("2"), name: key + "-restored")
    zero.compareSound(missing); zero.compareSound(restored)
    #expect(zero.source.layoutDefaults.engraving.lineWidths[.wedge] == 0)
    #expect(zero.projection.printLayout.engraving.lineWidths[.wedge] == 0)
    #expect(zero.metrics.hairpinThickness == 0)
    #expect(missing.scroll.red > 0 && missing.paperRed > 0)
    #expect(restored.scroll.red > 0 && restored.paperRed > 0)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
}

@MainActor @Test(arguments: ["cue", "grace", "grace-cue", "large"], [false, true])
private func numericBoundaryZeroNoteSizeSurvivesTypedProjectionAndDrawing(kind: String, timewise: Bool) async throws {
    let sourceRole: MusicXMLEngravingDefaults.NoteSizeRole = switch kind {
    case "cue": .cue; case "grace": .grace; case "grace-cue": .graceCue; default: .large
    }
    let neutralRole: ScoreNoteSize = switch kind {
    case "cue": .cue; case "grace": .grace; case "grace-cue": .graceCue; default: .large
    }
    let grace = kind.hasPrefix("grace")
    let prefix = (grace ? "<grace/>" : "") + (kind.contains("cue") ? "<cue/>" : "")
    let type = kind == "cue" || kind == "large" ? " size=\"\(kind)\"" : ""
    let content = numericNote(prefix: prefix, attributes: " color=\"#FF0000\"", typeAttributes: type,
        duration: grace ? nil : 1) + numericNote("E", duration: grace ? 2 : 1)
    func xml(_ size: String?) -> String {
        numericDocument(content, defaults: size.map {
            "<appearance><note-size type=\"\(kind)\">\($0)</note-size></appearance>"
        } ?? "", timewise: timewise)
    }
    let key = "note-size-\(kind)-\(timewise)"
    let zero = try await NumericBoundarySnapshot(xml: xml("0"), name: key + "-zero")
    let missing = try await NumericBoundarySnapshot(xml: xml(nil), name: key + "-missing")
    let restored = try await NumericBoundarySnapshot(xml: xml("100"), name: key + "-restored")
    zero.compareSound(missing); zero.compareSound(restored)
    #expect(zero.source.layoutDefaults.engraving.noteSizes[sourceRole] == 0)
    #expect(zero.projection.printLayout.engraving.noteSizes[neutralRole] == 0)
    #expect(zero.metrics.noteSizeRatio(neutralRole) == 0)
    #expect(missing.scroll.red > 0 && missing.paperRed > 0)
    #expect(restored.scroll.red > 0 && restored.paperRed > 0)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
}

@MainActor @Test(arguments: ["bracket-length", "ending-length", "ending-text-x", "ending-text-y"])
private func numericBoundaryLineDecorationCapsReachActualInk(kind: String) async throws {
    func xml(_ explicit: Bool) -> String {
        let value = explicit ? (kind == "ending-text-x" ? "2570" : "650") : "8"
        let notes = numericNote() + numericNote("E")
        if kind == "bracket-length" {
            let a = "<direction><direction-type><bracket type=\"start\" line-end=\"down\" end-length=\"\(value)\" color=\"#FF0000\"/></direction-type><staff>1</staff></direction>"
            let b = "<direction><direction-type><bracket type=\"stop\" line-end=\"down\" end-length=\"\(value)\"/></direction-type><staff>1</staff></direction>"
            return numericDocument(a + notes + b)
        }
        let attribute = kind == "ending-length" ? "end-length" : kind == "ending-text-x" ? "text-x" : "text-y"
        let a = "<barline location=\"left\"><ending number=\"1\" type=\"start\" \(attribute)=\"\(value)\" color=\"#FF0000\">Prima</ending></barline>"
        let b = "<barline location=\"right\"><ending number=\"1\" type=\"stop\" color=\"#FF0000\"/></barline>"
        return numericDocument(a + notes + b)
    }
    let source = try await NumericBoundarySnapshot(xml: xml(true), name: kind)
    let control = try await NumericBoundarySnapshot(xml: xml(false), name: kind + "-control")
    source.compareSound(control)
    if kind == "bracket-length" {
        let line = try #require(source.presentation.notationLayout.directionLines.first)
        let jog = try #require(line.decorations.first)
        if case let .jog(values) = jog.kind { #expect(values == [65]) }
        else { Issue.record("Expected the authored bracket jog") }
    } else {
        let ending = try #require((kind == "ending-text-x" ? source.prepared.endings
            : source.presentation.notationLayout.endings).first)
        if kind == "ending-length" { #expect(ending.jogs.first?.length == 65) }
        else {
            let label = try #require(ending.label), start = try #require(ending.body?.start)
            if kind == "ending-text-x" {
                #expect(label.anchor.x - start.x == 257)
                #expect(source.presentation.notationLayout.endings.first?.label == nil)
            }
            else { #expect(label.anchor.y - start.y == -65) }
        }
    }
    #expect(source.scroll.hash != control.scroll.hash)
    #expect(source.paperHash != control.paperHash)
}

@MainActor @Test(arguments: ["tied", "slur", "slide", "glissando", "bracket", "dashes", "ending"])
private func numericBoundaryReversedWrittenEndpointsReachActualInk(kind: String) async throws {
    func xml(_ explicit: Bool) -> String {
        let first = explicit ? " default-x=\"120\" default-y=\"20\"" : ""
        let last = explicit ? " default-x=\"-30\" default-y=\"50\"" : ""
        let color = " color=\"#FF0000\""
        if ["tied", "slur", "slide", "glissando"].contains(kind) {
            let notation1 = "<notations><\(kind) type=\"start\" line-type=\"solid\"\(color)\(first)/></notations>"
            let notation2 = "<notations><\(kind) type=\"stop\" line-type=\"solid\"\(color)\(last)/></notations>"
            let content = numericNote(suffix: notation1) + numericNote(kind == "tied" ? "C" : "E", suffix: notation2)
            return numericDocument(content)
        }
        let notes = numericNote() + numericNote("E")
        if kind == "ending" {
            let start = explicit ? " relative-x=\"180\" default-y=\"20\"" : ""
            let end = explicit ? " relative-x=\"-180\" default-y=\"50\"" : ""
            let a = "<barline location=\"left\"><ending number=\"1\" type=\"start\"\(color)\(start)>Prima</ending></barline>"
            let b = "<barline location=\"right\"><ending number=\"1\" type=\"stop\"\(color)\(end)/></barline>"
            return numericDocument(a + notes + b)
        }
        let extra = kind == "bracket" ? " line-end=\"down\"" : ""
        let a = "<direction><direction-type><\(kind) type=\"start\"\(extra)\(color)\(first)/></direction-type><staff>1</staff></direction>"
        let b = "<direction><direction-type><\(kind) type=\"stop\"\(extra)\(color)\(last)/></direction-type><staff>2</staff></direction>"
        return numericDocument(a + notes + b)
    }
    let source = try await NumericBoundarySnapshot(xml: xml(true), name: "reverse-\(kind)")
    let control = try await NumericBoundarySnapshot(xml: xml(false), name: "reverse-\(kind)-control")
    source.compareSound(control)
    if kind == "slide" || kind == "glissando" {
        let line = try #require(source.presentation.notationLayout.noteLines.first)
        #expect(line.start.x > line.end.x)
    } else if kind == "ending" {
        let body = try #require(source.presentation.notationLayout.endings.first?.body)
        #expect(body.start.x > body.end.x)
    } else if kind == "bracket" || kind == "dashes" {
        let body = try #require(source.presentation.notationLayout.directionLines.first?.body)
        #expect(body.start.x > body.end.x)
    }
    #expect(source.scroll.red > 0 && source.paperRed > 0)
    #expect(source.scroll.hash != control.scroll.hash && source.paperHash != control.paperHash)
}

@MainActor @Test(arguments: ["tied", "slur"], ["solid", "wavy"])
private func numericBoundaryReverseCurveXWithUnchangedY(kind: String, lineType: String) async throws {
    func xml(reversed: Bool) -> String {
        let a = reversed ? "120" : "0", b = reversed ? "-30" : "90"
        let start = "<notations><\(kind) type=\"start\" color=\"#FF0000\" line-type=\"\(lineType)\" default-x=\"\(a)\" default-y=\"20\"/></notations>"
        let stop = "<notations><\(kind) type=\"stop\" default-x=\"\(b)\" default-y=\"20\"/></notations>"
        return numericDocument(numericNote(suffix: start) + numericNote(kind == "tied" ? "C" : "E", suffix: stop))
    }
    let key = "reverse-x-only-\(kind)-\(lineType)"
    let source = try await NumericBoundarySnapshot(xml: xml(reversed: true), name: key)
    let control = try await NumericBoundarySnapshot(xml: xml(reversed: false), name: key + "-control")
    source.compareSound(control)
    #expect(source.scroll.red > 0 && source.paperRed > 0)
    #expect(control.scroll.red > 0 && control.paperRed > 0)
    #expect(source.scroll.hash != control.scroll.hash && source.paperHash != control.paperHash,
        "Only the source X coordinates differ; Y, source identities, style and sound are unchanged")
}

@MainActor @Test(arguments: ["words", "music", "name"])
private func numericBoundaryLocalPositiveFontOverridesGlobalZero(role: String) async throws {
    func xml(globalZero: Bool, localPositive: Bool) -> String {
        let font = localPositive ? " font-size=\"9\"" : ""
        let defaults = globalZero ? (role == "music" ? "<music-font font-size=\"0\"/>" : "<word-font font-size=\"0\"/>") : ""
        var content = ""
        if role == "words" {
            content = "<direction><direction-type><words color=\"#FF0000\"\(font)>dolce</words></direction-type></direction>"
        } else if role == "music" {
            content = "<direction><direction-type><dynamics color=\"#FF0000\"\(font)><ff/></dynamics></direction-type></direction>"
        }
        var document = numericDocument(content + numericNote() + numericNote("E"), defaults: defaults)
        if role == "name" {
            let display = "<display-text color=\"#FF0000\"\(font)>Piano B</display-text><accidental-text color=\"#FF0000\"\(font)>flat</accidental-text>"
            document = document.replacingOccurrences(of: "<part-name print-object=\"no\">Piano</part-name>",
                with: "<part-name print-object=\"no\">Piano</part-name><part-name-display>\(display)</part-name-display>")
                .replacingOccurrences(of: "<part-list>", with:
                    "<part-list><part-group type=\"start\" number=\"1\"><group-name-display>\(display)</group-name-display></part-group>")
                .replacingOccurrences(of: "</part-list>", with: "<part-group type=\"stop\" number=\"1\"/></part-list>")
        }
        return document
    }
    let key = "font-local-over-zero-\(role)"
    let local = try await NumericBoundarySnapshot(xml: xml(globalZero: true, localPositive: true), name: key + "-local")
    let inherited = try await NumericBoundarySnapshot(xml: xml(globalZero: true, localPositive: false), name: key + "-inherited")
    let control = try await NumericBoundarySnapshot(xml: xml(globalZero: false, localPositive: true), name: key + "-control")
    local.compareSound(inherited); local.compareSound(control)
    #expect(inherited.scroll.red == 0 && inherited.paperRed == 0)
    #expect(local.scroll.red > 0 && local.paperRed > 0,
        "The local absolute 9pt value overrides the inherited zero in the same document")
    #expect(control.scroll.red > 0 && control.paperRed > 0)
    if role != "music" {
        #expect(local.scroll.red == control.scroll.red && local.paperRed == control.paperRed)
    }
    if role != "name" {
        let actual = try #require(local.presentation.notationLayout.marks.first(where: { $0.pointInk != nil })?.pointInk)
        let expected = try #require(control.presentation.notationLayout.marks.first(where: { $0.pointInk != nil })?.pointInk)
        #expect(actual.path == expected.path)
        #expect(actual.bounds == expected.bounds)
    }
}

@MainActor @Test(arguments: ["dash-length", "space-length"])
private func numericBoundaryLargeDashValuesReachNativeStroke(attribute: String) async throws {
    func xml(_ value: String) -> String {
        let start = "<direction><direction-type><bracket type=\"start\" line-end=\"none\" line-type=\"dashed\" \(attribute)=\"\(value)\" color=\"#FF0000\"/></direction-type></direction>"
        let stop = "<direction><direction-type><bracket type=\"stop\" line-end=\"none\"/></direction-type></direction>"
        return numericDocument(start + numericNote() + numericNote("E") + stop)
    }
    let source = try await NumericBoundarySnapshot(xml: xml("650"), name: "large-" + attribute)
    let control = try await NumericBoundarySnapshot(xml: xml("8"), name: "large-" + attribute + "-control")
    source.compareSound(control)
    let appearance = try #require(source.presentation.notationLayout.directionLines.first?.appearance)
    #expect(attribute == "dash-length" ? appearance.dashLength == 65 : appearance.spaceLength == 65)
    #expect(source.scroll.hash != control.scroll.hash && source.paperHash != control.paperHash)
}

@MainActor @Test(arguments: ["note", "rest"])
private func numericBoundaryDotLocalFontOverridesZeroWithoutDivision(kind: String) async throws {
    func xml(local: Bool, inheritedZero: Bool) -> String {
        let dot = "<dot color=\"#FF0000\"\(local ? " font-size=\"9\"" : "")/>"
        let note = kind == "note"
            ? numericNote(prefix: "<cue/>", typeAttributes: " size=\"cue\"", duration: 3)
                .replacingOccurrences(of: "</type>", with: "</type>" + dot)
            : "<note><cue/><rest/><duration>3</duration><voice>1</voice><type size=\"cue\">quarter</type>\(dot)<staff>1</staff></note>"
        return numericDocument(note + numericNote("E"), defaults: inheritedZero ? "<music-font font-size=\"0\"/>" : "")
    }
    let key = "dot-local-over-zero-" + kind
    let source = try await NumericBoundarySnapshot(xml: xml(local: true, inheritedZero: true), name: key)
    let zero = try await NumericBoundarySnapshot(xml: xml(local: false, inheritedZero: true), name: key + "-zero")
    let control = try await NumericBoundarySnapshot(xml: xml(local: true, inheritedZero: false), name: key + "-control")
    source.compareSound(zero); source.compareSound(control)
    #expect(source.scroll.red > 0 && source.paperRed > 0)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
    #expect(control.scroll.red > 0 && control.paperRed > 0)
    let dots = source.presentation.notationLayout.items.flatMap(\.augmentationDots)
        + source.presentation.notationLayout.rests.flatMap(\.augmentationDots)
    #expect(dots.count == 1)
    #expect(dots.first?.scale == 0.7)
    #expect(dots.allSatisfy { $0.scale.isFinite && $0.xOffsetStaffSpaces.isFinite && $0.staffStep.isFinite })
}

@MainActor @Test(arguments: ["stem", "beam", "barline", "tie-solid", "tie-dashed", "enclosure"])
private func numericBoundaryZeroLineWidthReachesStrokeAndFillConsumers(kind: String) async throws {
    let roles: [String] = switch kind {
    case "barline": ["light barline", "heavy barline"]
    case "tie-solid", "tie-dashed": ["tie middle", "tie tip"]
    default: [kind]
    }
    func xml(width: String?, enclosure: Bool = true) -> String {
        var content: String
        switch kind {
        case "stem":
            content = numericNote().replacingOccurrences(of: "<staff>", with: "<stem color=\"#FF0000\">up</stem><staff>") + numericNote("E")
        case "beam":
            content = numericNote(type: "eighth", suffix: "<beam color=\"#FF0000\" number=\"1\">begin</beam>")
                + numericNote("E", type: "eighth", suffix: "<beam color=\"#FF0000\" number=\"1\">end</beam>")
        case "barline":
            content = numericNote() + numericNote("E") + "<barline location=\"right\"><bar-style color=\"#FF0000\">light-heavy</bar-style></barline>"
        case "tie-solid", "tie-dashed":
            let type = kind == "tie-solid" ? "solid" : "dashed"
            content = numericNote(suffix: "<notations><tied type=\"start\" color=\"#FF0000\" line-type=\"\(type)\"/></notations>")
                + numericNote(suffix: "<notations><tied type=\"stop\"/></notations>")
        default:
            content = "<direction><direction-type><words color=\"#FF0000\" enclosure=\"\(enclosure ? "circle" : "none")\">A</words></direction-type></direction>"
                + numericNote() + numericNote("E")
        }
        let defaults = width.map { value in "<appearance>" + roles.map { "<line-width type=\"\($0)\">\(value)</line-width>" }.joined() + "</appearance>" } ?? ""
        return numericDocument(content, defaults: defaults)
    }
    let key = "zero-width-consumer-" + kind
    let zero = try await NumericBoundarySnapshot(xml: xml(width: "0"), name: key + "-zero")
    let missing = try await NumericBoundarySnapshot(xml: xml(width: nil), name: key + "-missing")
    let restored = try await NumericBoundarySnapshot(xml: xml(width: "2"), name: key + "-restored")
    zero.compareSound(missing); zero.compareSound(restored)
    #expect(missing.scroll.red > 0 && missing.paperRed > 0)
    #expect(restored.scroll.red > 0 && restored.paperRed > 0)
    if kind == "enclosure" {
        let without = try await NumericBoundarySnapshot(xml: xml(width: nil, enclosure: false), name: key + "-without")
        zero.compareSound(without)
        #expect(zero.scroll.hash == without.scroll.hash && zero.paperHash == without.paperHash)
        #expect(zero.scroll.red < missing.scroll.red && zero.paperRed < missing.paperRed)
    } else {
        #expect(zero.scroll.red == 0 && zero.paperRed == 0)
    }
    #expect(zero.prepared.symbolFailures.isEmpty && restored.prepared.symbolFailures.isEmpty)
}

@MainActor @Test
private func numericBoundaryAllSupportedWidthRolesRetainTypedZero() async throws {
    let roles = ["staff", "stem", "wedge", "beam", "leger", "light barline", "heavy barline", "bracket",
        "enclosure", "ending", "extend", "tuplet bracket", "tie middle", "tie tip", "slur middle", "slur tip",
        "octave shift", "dashes", "pedal"]
    let appearance = "<appearance>" + roles.map { "<line-width type=\"\($0)\">0</line-width>" }.joined() + "</appearance>"
    let zero = try await NumericBoundarySnapshot(xml: numericDocument(numericNote() + numericNote("E"), defaults: appearance), name: "width-table-zero")
    let missing = try await NumericBoundarySnapshot(xml: numericDocument(numericNote() + numericNote("E")), name: "width-table-missing")
    zero.compareSound(missing)
    #expect(zero.source.layoutDefaults.engraving.lineWidths.count == roles.count)
    #expect(zero.source.layoutDefaults.engraving.lineWidths.values.allSatisfy { $0 == 0 })
    #expect(zero.projection.printLayout.engraving.lineWidths.count == roles.count)
    #expect(zero.projection.printLayout.engraving.lineWidths.values.allSatisfy { $0 == 0 })
    for role in zero.projection.printLayout.engraving.lineWidths.keys {
        #expect(zero.metrics.lineWidth(role, fallback: 0.16) == 0)
        #expect(missing.metrics.lineWidth(role, fallback: 0.16) == 0.16)
    }
    #expect(zero.scroll.hash != missing.scroll.hash && zero.paperHash != missing.paperHash)
}

@MainActor @Test
private func numericBoundaryZeroFontKeepsCanonicalGlyphAvailabilitySeparate() async throws {
    func xml(font: String, glyph: String) -> String {
        numericDocument(numericNote(suffix: "<notations><technical><other-technical smufl=\"\(glyph)\" font-size=\"\(font)\" color=\"#FF0000\"/></technical></notations>") + numericNote("E"))
    }
    let zero = try await NumericBoundarySnapshot(xml: xml(font: "0", glyph: "pluckedWithFingernails"), name: "symbol-zero-known")
    let positive = try await NumericBoundarySnapshot(xml: xml(font: "9", glyph: "pluckedWithFingernails"), name: "symbol-positive-known")
    zero.compareSound(positive)
    #expect(zero.prepared.symbolFailures.isEmpty && positive.prepared.symbolFailures.isEmpty)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
    #expect(positive.scroll.red > 0 && positive.paperRed > 0)
}

@MainActor @Test(arguments: ["key", "meter", "meter-text", "notehead-text"])
private func numericBoundaryZeroHeaderAndHeadTextFontHasNoInk(role: String) async throws {
    func xml(_ size: String?, omitText: Bool = false) -> String {
        let font = size.map { " font-size=\"\($0)\"" } ?? ""
        let text = "<notehead-text><display-text color=\"#FF0000\"\(font)>A</display-text><accidental-text color=\"#FF0000\"\(font)>sharp</accidental-text></notehead-text>"
        let first = numericNote().replacingOccurrences(of: "</type>", with: "</type>" + (role == "notehead-text" && !omitText ? text : ""))
        var document = numericDocument(first + numericNote("E"))
        if role == "key" {
            document = document.replacingOccurrences(of: "</divisions>",
                with: "</divisions><key color=\"#FF0000\"\(font)><fifths>3</fifths></key>")
        } else if role == "meter" || role == "meter-text" {
            document = document.replacingOccurrences(of: "<time>", with: "<time color=\"#FF0000\"\(font)>")
            if role == "meter-text" {
                document = document.replacingOccurrences(of: "<beats>2</beats><beat-type>4</beat-type>", with: "<senza-misura>libero</senza-misura>")
            }
        }
        return document
    }
    let key = "font-extra-" + role
    let zero = try await NumericBoundarySnapshot(xml: xml("0"), name: key + "-zero")
    let missing = try await NumericBoundarySnapshot(xml: xml(nil), name: key + "-missing")
    let restored = try await NumericBoundarySnapshot(xml: xml("9"), name: key + "-restored")
    zero.compareSound(missing); zero.compareSound(restored)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
    #expect(missing.scroll.red > 0 && missing.paperRed > 0)
    #expect(restored.scroll.red > 0 && restored.paperRed > 0)
    if role == "notehead-text" {
        let bare = try await NumericBoundarySnapshot(xml: xml(nil, omitText: true), name: key + "-bare")
        zero.compareSound(bare)
        #expect(zero.scroll.hash == bare.scroll.hash && zero.paperHash == bare.paperHash,
            "Removing only zero-sized label ink retains the actual base notehead")
    }
}

@MainActor @Test(arguments: ["slide", "glissando"])
private func numericBoundaryReverseHiddenCrossStaffLineClipsItsActualInk(kind: String) async throws {
    func xml(explicit: Bool) -> String {
        let a = explicit ? " default-x=\"1000\" default-y=\"20\"" : ""
        let b = explicit ? " default-x=\"-500\" default-y=\"20\"" : ""
        let lineType = kind == "slide" ? "dashed" : "wavy"
        let start = "<notations><\(kind) type=\"start\" color=\"#FF0000\" line-type=\"\(lineType)\"\(a)/></notations>"
        let stop = "<notations><\(kind) type=\"stop\"\(b)/></notations>"
        return numericDocument(numericNote(suffix: start)
            + numericNote("E", staff: 2, attributes: " print-object=\"no\"", suffix: stop))
    }
    let key = "reverse-hidden-clipped-" + kind
    let source = try await NumericBoundarySnapshot(xml: xml(explicit: true), name: key, width: 300)
    let control = try await NumericBoundarySnapshot(xml: xml(explicit: false), name: key + "-control", width: 300)
    source.compareSound(control)
    let original = try #require(source.prepared.noteLines.first)
    let visible = try #require(source.presentation.notationLayout.noteLines.first)
    #expect(original.start.x > original.end.x && visible.start.x > visible.end.x)
    #expect(original.start.staffAnchor != original.end.staffAnchor)
    #expect(source.scroll.red > 0 && source.paperRed > 0)
    #expect(source.scroll.hash != control.scroll.hash && source.paperHash != control.paperHash)
}

@Test
private func numericBoundaryLineClipPreservesDirectionAndRejectsUnrepresentableArithmetic() throws {
    func point(_ x: Double, _ y: Double, _ staff: Int) -> GrandStaffLinePoint {
        .init(x: x, staffAnchor: .init(staff), y: y)
    }
    let reversed = GrandStaffLineBody(start: point(10, 4, 1), end: point(0, 8, 2), phase: 2)
    let clipped = try #require(reversed.clipped(lower: 2, upper: 8, origin: 2))
    #expect(clipped.start.x == 6 && clipped.end.x == 0 && clipped.phase == 4)
    #expect(abs(clipped.start.y - 4.8) < 1e-12 && abs(clipped.end.y - 7.2) < 1e-12)
    let vertical = GrandStaffLineBody(start: point(5, 4, 1), end: point(5, 8, 2), phase: 0)
    let upright = try #require(vertical.clipped(lower: 2, upper: 8, origin: 2))
    #expect(upright.start.x == 3 && upright.end.x == 3)
    #expect(upright.start.staffAnchor == vertical.start.staffAnchor && upright.end.staffAnchor == vertical.end.staffAnchor)
    #expect(upright.start.y == 4 && upright.end.y == 8)
    let pointOnly = GrandStaffLineBody(start: point(5, 4, 1), end: point(5, 4, 1), phase: 0)
    #expect(pointOnly.clipped(lower: 2, upper: 8, origin: 0) == pointOnly)
    let enormous = GrandStaffLineBody(start: point(.greatestFiniteMagnitude, 4, 1),
        end: point(-Double.greatestFiniteMagnitude, 8, 2), phase: 0)
    #expect(enormous.clipped(lower: 0, upper: 10, origin: 0) == nil)
    #expect(reversed.clipped(lower: .nan, upper: 8, origin: 0) == nil)
    #expect(reversed.clipped(lower: 2, upper: 8, origin: .infinity) == nil)
}

@MainActor @Test(arguments: ["words", "wedge"])
private func numericBoundaryUnrepresentableSizeRetainsSourceWithoutNativeOverflow(kind: String) async throws {
    let huge = "1" + String(repeating: "0", count: 20)
    func xml(_ value: String) -> String {
        let content: String
        let defaults: String
        if kind == "words" {
            content = "<direction><direction-type><words color=\"#FF0000\">dolce</words></direction-type></direction>"
                + numericNote() + numericNote("E")
            defaults = "<word-font font-size=\"\(value)\"/>"
        } else {
            content = "<direction><direction-type><wedge type=\"crescendo\" color=\"#FF0000\"/></direction-type></direction>"
                + numericNote() + numericNote("E")
                + "<direction><direction-type><wedge type=\"stop\"/></direction-type></direction>"
            defaults = "<appearance><line-width type=\"wedge\">\(value)</line-width></appearance>"
        }
        return numericDocument(content, defaults: defaults)
    }
    let key = "native-unrepresentable-" + kind
    let source = try await NumericBoundarySnapshot(xml: xml(huge), name: key)
    let zero = try await NumericBoundarySnapshot(xml: xml("0"), name: key + "-zero")
    let visible = try await NumericBoundarySnapshot(xml: xml("9"), name: key + "-visible")
    source.compareSound(zero); source.compareSound(visible)
    #expect(source.scroll.red == 0 && source.paperRed == 0)
    #expect(visible.scroll.red > 0 && visible.paperRed > 0)
    #expect(source.prepared.symbolFailures.isEmpty)
    let value = try #require(Double(huge))
    if kind == "words" {
        #expect(source.source.layoutDefaults.engraving.wordFont.fontSize == .points(value))
        #expect(source.projection.printLayout.engraving.wordFont.fontSize == .points(value))
    } else {
        #expect(source.source.layoutDefaults.engraving.lineWidths[.wedge] == value)
        #expect(source.metrics.hairpinThickness == value / 10)
    }
}

@Test
private func numericBoundaryZeroGlyphSizePreservesUnavailableGlyphFailure() throws {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(musicFont: .init(fontSize: .points(0))))
    var failures: [GrandStaffSymbolInk.Failure] = []
    let known = try #require(GrandStaffSymbolInk.glyph("pluckedWithFingernails", attributes: .init(),
        metrics: metrics, onFailure: { failures.append($0) }))
    #expect(known.path.isEmpty && known.advance == 0 && failures.isEmpty)
    let unknown = GrandStaffSymbolInk.glyph("notAnAvailableMusicGlyph", attributes: .init(), metrics: metrics,
        onFailure: { failures.append($0) })
    #expect(unknown == nil && failures == [.unavailableGlyph("notAnAvailableMusicGlyph")])
}

@Test
private func numericBoundaryClippingRetainsExactUnclippedSourceEndpoints() throws {
    let a = GrandStaffLinePoint(x: 1_000_000_000, staffAnchor: .init(1), y: 1_000_000_000)
    let b = GrandStaffLinePoint(x: 0.1, staffAnchor: .init(2), y: 0.1)
    let line = GrandStaffLineBody(start: a, end: b, phase: 0)
    #expect(try #require(line.clipped(lower: -1, upper: 1_000_000_001, origin: 0)) == line)
}

@MainActor @Test(arguments: ["1000000000000000000", "1500000000000000000"], [false, true])
private func numericBoundaryWideSourceLineSurvivesSmallNativeViewport(tenths: String, reversed: Bool) async throws {
    func xml(huge: Bool) -> String {
        let magnitude = huge ? tenths : "1000"
        let first = reversed ? magnitude : "-" + magnitude
        let last = reversed ? "-" + magnitude : magnitude
        let a = "<notations><slide type=\"start\" color=\"#FF0000\" line-type=\"solid\" default-x=\"\(first)\" default-y=\"20\"/></notations>"
        let b = "<notations><slide type=\"stop\" default-x=\"\(last)\" default-y=\"20\"/></notations>"
        return numericDocument(numericNote(suffix: a) + numericNote("E", suffix: b))
    }
    let key = "wide-line-clipped-\(tenths)-\(reversed)"
    let source = try await NumericBoundarySnapshot(xml: xml(huge: true), name: key, width: 300)
    let control = try await NumericBoundarySnapshot(xml: xml(huge: false), name: key + "-control", width: 300)
    source.compareSound(control)
    let original = try #require(source.prepared.noteLines.first)
    #expect(GrandStaffStaffGeometry.Dimensions.canRepresent([original.start.x, original.end.x]))
    #expect(abs(original.end.x - original.start.x) == Double(tenths)! / 5)
    #expect(source.scroll.red > 0 && source.paperRed > 0)
    #expect(control.scroll.red > 0 && control.paperRed > 0)
    let visible = try #require(source.presentation.notationLayout.noteLines.first)
    #expect(reversed ? visible.start.x > visible.end.x : visible.start.x < visible.end.x)
    #expect(visible.start.y == -2 && visible.end.y == -2)
}

@Test(arguments: [false, true])
private func numericBoundaryHorizontalClippingRetainsExactSourceHeight(reversed: Bool) throws {
    let firstX = 2.0790356504917145, lastX = 7.833
    let a = GrandStaffLinePoint(x: reversed ? lastX : firstX, staffAnchor: .init(1), y: 9.5)
    let b = GrandStaffLinePoint(x: reversed ? firstX : lastX, staffAnchor: .init(1), y: 9.5)
    let line = GrandStaffLineBody(start: a, end: b, phase: 0)
    let clipped = try #require(line.clipped(lower: 3.04, upper: 5.96, origin: 0))
    #expect(clipped.start.x == (reversed ? 5.96 : 3.04) && clipped.end.x == (reversed ? 3.04 : 5.96))
    #expect(clipped.start.y.bitPattern == a.y.bitPattern)
    #expect(clipped.end.y.bitPattern == b.y.bitPattern)
}

@Test(arguments: [100_000_000_000_000_000.0, 150_000_000_000_000_000.0], [false, true])
private func numericBoundaryWideDiagonalClippingKeepsSmallVisibleCoordinates(magnitude: Double, reversed: Bool) throws {
    let a = GrandStaffLinePoint(x: reversed ? magnitude : -magnitude, staffAnchor: .init(1),
        y: reversed ? magnitude : -magnitude)
    let b = GrandStaffLinePoint(x: -a.x, staffAnchor: .init(1), y: -a.y)
    #expect(GrandStaffStaffGeometry.Dimensions.canRepresent([a.x, a.y, b.x, b.y]))
    let source = GrandStaffLineBody(start: a, end: b, phase: 0)
    let clipped = try #require(source.clipped(lower: -1, upper: 1, origin: 0))
    #expect(clipped.start.x == (reversed ? 1 : -1) && clipped.end.x == (reversed ? -1 : 1))
    #expect(clipped.start.y == clipped.start.x && clipped.end.y == clipped.end.x)
    #expect(clipped.phase.isFinite && clipped.phase >= 0)
}

@MainActor @Test(arguments: [false, true])
private func numericBoundaryZeroStaffLineWidthKeepsCollapsedStaffHidden(local: Bool) async throws {
    func xml(_ width: String?) -> String {
        let localWidth = local ? width.map { " width=\"\($0)\"" } ?? "" : ""
        let lines = (1...5).map { "<line-detail line=\"\($0)\" color=\"#FF0000\"\(localWidth)/>" }.joined()
        let details = "<staff-details number=\"1\"><staff-lines>5</staff-lines>\(lines)<staff-size scaling=\"100\">0</staff-size></staff-details>"
        let defaults = !local ? width.map { "<appearance><line-width type=\"staff\">\($0)</line-width></appearance>" } ?? "<appearance/>" : ""
        return numericDocument(numericNote() + numericNote("E"), defaults: defaults)
            .replacingOccurrences(of: "</attributes>", with: details + "</attributes>")
    }
    let key = "declared-zero-staff-width-\(local ? "local" : "global")"
    let zero = try await NumericBoundarySnapshot(xml: xml("0"), name: key + "-zero")
    let missing = try await NumericBoundarySnapshot(xml: xml(nil), name: key + "-missing")
    let restored = try await NumericBoundarySnapshot(xml: xml("2"), name: key + "-restored")
    zero.compareSound(missing); zero.compareSound(restored)
    #expect(zero.projection.sourceNotes == missing.projection.sourceNotes)
    #expect(zero.projection.sourceNotes == restored.projection.sourceNotes)
    #expect(zero.presentation.notationLayout.items == missing.presentation.notationLayout.items)
    #expect(zero.presentation.notationLayout.items == restored.presentation.notationLayout.items)
    for value in [zero, missing, restored] {
        let staff = value.presentation.viewportLayout.staffGeometry.header.staff(1)
        #expect(staff.dimensions.staffScale == 0 && staff.dimensions.inkScale == 1)
    }
    if local {
        let measure = try #require(zero.source.measures.first)
        let timeline = try MusicXMLStaffLayoutTimeline(measures: zero.source.measures,
            attributes: zero.source.writtenAttributes, notes: zero.source.notes)
        let typed = timeline.definition(measure: measure.sourceMeasureID, offset: 0, staff: 1).lineStyles
        let neutral = zero.presentation.viewportLayout.staffGeometry.header.staff(1).definition.lineStyles
        #expect(typed.count == 5 && typed.values.allSatisfy { $0.width == 0 })
        #expect(neutral.count == 5 && neutral.values.allSatisfy { $0.appearance.width == 0 })
    } else {
        #expect(zero.source.layoutDefaults.engraving.lineWidths[.staff] == 0)
        #expect(zero.projection.printLayout.engraving.lineWidths[.staff] == 0)
        #expect(zero.metrics.staffLineThickness == 0)
    }
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
    #expect(missing.scroll.red > 0 && missing.paperRed > 0)
    #expect(restored.scroll.red > 0 && restored.paperRed > 0)
}

@MainActor @Test
private func numericBoundaryLocalStaffLineWidthHasNoArbitraryUpperCap() async throws {
    func xml(_ explicit: Bool) -> String {
        let width = explicit ? " width=\"650\"" : ""
        let details = "<staff-details number=\"1\"><staff-lines>5</staff-lines><line-detail line=\"3\" color=\"#FF0000\"\(width)/></staff-details>"
        return numericDocument(numericNote() + numericNote("E"))
            .replacingOccurrences(of: "</attributes>", with: details + "</attributes>")
    }
    let source = try await NumericBoundarySnapshot(xml: xml(true), name: "staff-line-width-650")
    let control = try await NumericBoundarySnapshot(xml: xml(false), name: "staff-line-width-control")
    source.compareSound(control)
    let measure = try #require(source.source.measures.first)
    let timeline = try MusicXMLStaffLayoutTimeline(measures: source.source.measures,
        attributes: source.source.writtenAttributes, notes: source.source.notes)
    #expect(timeline.definition(measure: measure.sourceMeasureID, offset: 0, staff: 1)
        .lineStyles[3]?.width == 650)
    #expect(source.projection.staffLayout.definition(staffNumber: 1, atTick: 0)?
        .lineStyles[3]?.appearance.width == 650)
    #expect(source.presentation.viewportLayout.staffGeometry.header.staff(1)
        .definition.lineStyles[3]?.appearance.width == 650)
    #expect(source.scroll.red > control.scroll.red && source.paperRed > control.paperRed)
    #expect(source.scroll.hash != control.scroll.hash && source.paperHash != control.paperHash)
}

@MainActor @Test
private func numericBoundaryWideWaveUsesVisiblePeriodicIndices() async throws {
    func xml(_ mode: String) -> String {
        let magnitude = mode == "wide" ? "1500000000000000000" : "1000"
        let color = mode == "transparent" ? "#00FF0000" : "#FF0000"
        let start = "<notations><glissando type=\"start\" color=\"\(color)\" font-size=\"0.05\" default-x=\"-\(magnitude)\" default-y=\"20\"/></notations>"
        let stop = "<notations><glissando type=\"stop\" default-x=\"\(magnitude)\" default-y=\"20\"/></notations>"
        return numericDocument(numericNote(suffix: start) + numericNote("E", suffix: stop))
    }
    let wide = try await NumericBoundarySnapshot(xml: xml("wide"), name: "wide-wave-periodic", width: 300)
    let ordinary = try await NumericBoundarySnapshot(xml: xml("ordinary"), name: "wide-wave-periodic-control", width: 300)
    let transparent = try await NumericBoundarySnapshot(xml: xml("transparent"), name: "wide-wave-periodic-transparent", width: 300)
    wide.compareSound(ordinary); wide.compareSound(transparent)
    let line = try #require(wide.presentation.notationLayout.noteLines.first)
    let wave = try #require(line.wave)
    let glyph = try #require(wide.metrics.lineGlyphMetrics(for: wave.tile))
    let advance = glyph.advance * Double(wide.presentation.viewportLayout.lineSpacing) * wave.fontScale
    #expect(advance > 0 && advance < 1)
    let sourceStart = wide.presentation.viewportLayout.staffLinePoint(x: line.start.x,
        staffAnchor: line.start.staffAnchor, y: line.start.y)
    #expect(abs(Double(sourceStart.x)) / advance > Double(Int.max))
    for value in [wide, ordinary] {
        #expect(value.presentation.notationLayout.items.map(\.xPosition) == transparent.presentation.notationLayout.items.map(\.xPosition))
        #expect(value.presentation.viewportLayout.staffGeometry.header.staff(1).top == transparent.presentation.viewportLayout.staffGeometry.header.staff(1).top)
        #expect(value.scroll.hash != transparent.scroll.hash && value.paperHash != transparent.paperHash,
            "Small authored wave ink must remain different from making the same line transparent; RGB threshold counts may round subpixel coverage away")
    }
}

@Test(arguments: [1.0, 2.0], [false, true])
private func numericBoundaryWideNonBinarySlopeIntersectionsStayOnSourceLine(endMultiplier: Double, reversed: Bool) throws {
    let first = CGPoint(x: -1e17, y: -1.1e17)
    let last = CGPoint(x: endMultiplier * 1e17, y: endMultiplier * 1.1e17)
    let start = reversed ? last : first, end = reversed ? first : last
    for lower in [-1.0, 0.0] {
        let clipped = try #require(GrandStaffLineBody.clippedCoordinates(
            start: start, end: end, lower: lower, upper: 1))
        print("NUMERIC_NONBINARY_CLIP|endMultiplier=\(endMultiplier)|reversed=\(reversed)|lower=\(lower)|actualXBits=\(Double(clipped.start.x).bitPattern),\(Double(clipped.end.x).bitPattern)|expectedXBits=\((reversed ? 1.0 : lower).bitPattern),\((reversed ? lower : 1.0).bitPattern)|xDifference=\(Double(clipped.start.x) - (reversed ? 1 : lower)),\(Double(clipped.end.x) - (reversed ? lower : 1))|y=\(clipped.start.y),\(clipped.end.y)")
        #expect(Double(clipped.start.x) == (reversed ? 1 : lower))
        #expect(Double(clipped.end.x) == (reversed ? lower : 1))
        #expect(Double(clipped.start.y) == 1.1 * Double(clipped.start.x))
        #expect(Double(clipped.end.y) == 1.1 * Double(clipped.end.x))
        #expect(clipped.leadingDistance.isFinite && clipped.leadingDistance >= 0)
    }
}

private struct NumericWaveReferenceRaster {
    let bounds: CGRect
    let coverage: Int
    let hash: String
    let textAdvance: Double
    let repeatAdvance: Double
    let inkAdvance: Double
}

@MainActor
private func numericWaveReferenceRaster(_ source: NumericBoundarySnapshot, transparent: NumericBoundarySnapshot,
                                        reference: Bool, pathControl: Bool = false, pixelScale: CGFloat,
                                        output: URL) throws -> NumericWaveReferenceRaster {
    let layout = source.presentation.viewportLayout
    let size = CGSize(width: layout.size.width, height: ceil(layout.requiredHeight))
    let line = try #require(source.presentation.notationLayout.noteLines.first)
    let wave = try #require(line.wave)
    let glyph = try #require(source.metrics.lineGlyphMetrics(for: wave.tile))
    let advance = glyph.advance * layout.lineSpacing * wave.fontScale
    let ink = GrandStaffWrittenTextInk.measure(wave.tile.glyph, attributes: .init(), musicFont: true,
        referenceEmStaffSpaces: 4, metrics: source.metrics.withMusicSizeRatio(1))
    var textAdvance = 0.0
    let content = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(presentation: reference ? transparent.presentation : source.presentation,
            in: context, displayScale: 2)
        let text = Text(wave.tile.glyph)
            .font(.custom(source.metrics.musicFontResolution.postScriptName, fixedSize: layout.smuflFontSize * wave.fontScale))
            .foregroundStyle(Color(red: 1, green: 0, blue: 0, opacity: Double(128) / 255 * 0.82))
        let resolved = context.resolve(text)
        let measured = resolved.measure(in: size)
        textAdvance = Double(measured.width)
        if reference {
            let start = layout.staffLinePoint(x: line.start.x, staffAnchor: line.start.staffAnchor, y: line.start.y)
            let end = layout.staffLinePoint(x: line.end.x, staffAnchor: line.end.staffAnchor, y: line.end.y)
            let dx = end.x - start.x, dy = end.y - start.y, length = hypot(dx, dy)
            let padding = max(layout.lineSpacing, wave.halfHeight(metrics: source.metrics) * layout.lineSpacing)
            let baseline = (glyph.bounds.minY + glyph.bounds.maxY) / 2 * layout.lineSpacing * wave.fontScale
            var local = context
            local.translateBy(x: 0, y: (layout.canvasYOffset * 2).rounded() / 2)
            local.clip(to: Path(CGRect(x: layout.contentMinX, y: -layout.canvasYOffset,
                width: layout.size.width - layout.contentMinX, height: layout.size.height)))
            local.concatenate(.init(a: dx / length, b: dy / length, c: -dy / length, d: dx / length,
                tx: start.x, ty: start.y))
            local.clip(to: Path(CGRect(x: 0, y: -padding, width: length, height: 2 * padding)))
            // This finite control draws each original SwiftUI Text glyph at its
            // measured advance-centered baseline. The fixture uses a normal font.
            for index in 0...Int(ceil(length / advance)) {
                let center = (Double(index) + 0.5) * advance
                if pathControl {
                    let unit = layout.smuflFontSize * wave.fontScale / 4
                    let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
                        tx: center - measured.width / 2, ty: baseline)
                    local.fill(Path(ink.path).applying(transform), with: .color(
                        Color(red: 1, green: 0, blue: 0, opacity: Double(128) / 255 * 0.82)))
                } else {
                    local.draw(resolved, at: CGPoint(x: center - measured.width / 2,
                        y: baseline - resolved.firstBaseline(in: size)), anchor: .topLeading)
                }
            }
        }
    }
    .frame(width: size.width, height: size.height)
    .background(Color.white).foregroundStyle(Color.black)
    .environment(\.colorScheme, .light).environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = .init(width: size.width, height: size.height)
    var result: NumericWaveReferenceRaster?
    renderer.render(rasterizationScale: pixelScale) { renderedSize, render in
        let width = Int(ceil(renderedSize.width * pixelScale)), height = Int(ceil(renderedSize.height * pixelScale))
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        bitmap.scaleBy(x: pixelScale, y: pixelScale)
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(origin: .zero, size: renderedSize))
        render(bitmap)
        guard let raw = bitmap.data, let image = bitmap.makeImage(),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let bytes = UnsafeRawBufferPointer(start: raw, count: width * height * 4)
        let inkPixels = vector_canvas(raw.assumingMemoryBound(to: UInt8.self), width, height)
        result = .init(bounds: CGRect(x: inkPixels.minX, y: inkPixels.minY,
            width: max(0, inkPixels.maxX - inkPixels.minX + 1), height: max(0, inkPixels.maxY - inkPixels.minY + 1)),
            coverage: inkPixels.redCoverage, hash: notationRasterSHA256(bytes), textAdvance: textAdvance, repeatAdvance: advance,
            inkAdvance: ink.advance * layout.lineSpacing * wave.fontScale)
    }
    return try #require(result)
}

@MainActor @Test(arguments: ["forward", "reverse", "cross"])
private func numericBoundaryWavePatternKeepsSingleGlyphPlacement(direction: String) async throws {
    let evidence = ProcessInfo.processInfo.environment["HAPPYPIANIST_NUMERIC_EVIDENCE"]
    let directory = evidence.map { URL(filePath: $0) }
        ?? notationTestTemporaryDirectory.appendingPathComponent("numeric-wave-reference-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { if evidence == nil { try? FileManager.default.removeItem(at: directory) } }
    func xml(_ visible: Bool) -> String {
        let a = direction == "reverse" ? "120" : "0", b = direction == "reverse" ? "-30" : "60"
        let color = visible ? "#80FF0000" : "#00FF0000"
        let start = "<notations><ornaments><wavy-line type=\"start\" smufl=\"wiggleCircularConstant\" default-x=\"\(a)\" default-y=\"30\" color=\"\(color)\"/></ornaments></notations>"
        let stop = "<notations><ornaments><wavy-line type=\"stop\" default-x=\"\(b)\" default-y=\"30\"/></ornaments></notations>"
        return numericDocument(numericNote(suffix: start) + numericNote("E", staff: direction == "cross" ? 2 : 1, suffix: stop),
            defaults: "<music-font font-size=\"9\"/>")
    }
    let key = "pattern-placement-" + direction
    let source = try await NumericBoundarySnapshot(xml: xml(true), name: key)
    let transparent = try await NumericBoundarySnapshot(xml: xml(false), name: key + "-transparent")
    source.compareSound(transparent)
    #expect(source.presentation.viewportLayout == transparent.presentation.viewportLayout)
    #expect(source.scroll.red > 0 && source.paperRed > 0)
    var records: [[String: Any]] = []
    for pixelScale in [1.0, 2.0] {
        let actual = try numericWaveReferenceRaster(source, transparent: transparent, reference: false,
            pixelScale: pixelScale, output: directory.appendingPathComponent(key + "-\(Int(pixelScale))x-actual.png"))
        let control = try numericWaveReferenceRaster(source, transparent: transparent, reference: true,
            pixelScale: pixelScale, output: directory.appendingPathComponent(key + "-\(Int(pixelScale))x-single-glyph-control.png"))
        #expect(actual.coverage > 0 && control.coverage > 0)
        let edges = [actual.bounds.minX-control.bounds.minX, actual.bounds.minY-control.bounds.minY,
            actual.bounds.maxX-control.bounds.maxX, actual.bounds.maxY-control.bounds.maxY]
        #expect(edges.allSatisfy { abs($0) <= 1 }, "Native pattern must keep the original single-glyph ink bounds within one device pixel")
        records.append(["pixelScale": pixelScale, "actualHash": actual.hash, "controlHash": control.hash,
            "actualBounds": [actual.bounds.minX, actual.bounds.minY, actual.bounds.maxX, actual.bounds.maxY],
            "controlBounds": [control.bounds.minX, control.bounds.minY, control.bounds.maxX, control.bounds.maxY],
            "edgeDifferences": edges, "actualCoverage": actual.coverage, "controlCoverage": control.coverage,
            "textAdvance": actual.textAdvance, "repeatAdvance": actual.repeatAdvance, "inkAdvance": actual.inkAdvance])
        if direction == "forward" {
            let outline = try numericWaveReferenceRaster(source, transparent: transparent, reference: true,
                pathControl: true, pixelScale: pixelScale,
                output: directory.appendingPathComponent(key + "-\(Int(pixelScale))x-single-outline-control.png"))
            records[records.count - 1]["pathControl"] = ["hash": outline.hash, "coverage": outline.coverage,
                "bounds": [outline.bounds.minX, outline.bounds.minY, outline.bounds.maxX, outline.bounds.maxY]]
        }
    }
    try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
        .write(to: directory.appendingPathComponent(key + "-native-control.json"))
}

@MainActor @Test
private func numericBoundaryTinyWaveUsesNativeRepetitionWithSourceFactsIntact() async throws {
    func xml(_ visible: Bool) -> String {
        let color = visible ? "#FF0000" : "#00FF0000"
        let start = "<notations><glissando type=\"start\" color=\"\(color)\" font-size=\"0.00005\" default-x=\"-1500000000000000000\" default-y=\"20\"/></notations>"
        let stop = "<notations><glissando type=\"stop\" default-x=\"1500000000000000000\" default-y=\"20\"/></notations>"
        return numericDocument(numericNote(suffix: start) + numericNote("E", suffix: stop))
    }
    let clock = ContinuousClock(), began = ContinuousClock.now
    let source = try await NumericBoundarySnapshot(xml: xml(true), name: "tiny-native-wave", width: 300)
    let elapsed = began.duration(to: clock.now)
    let transparent = try await NumericBoundarySnapshot(xml: xml(false), name: "tiny-native-wave-transparent", width: 300)
    source.compareSound(transparent)
    let written = try #require(source.source.notes.first?.performanceNotations.first)
    #expect(written.line.style.fontSize == .points(0.00005))
    let line = try #require(source.presentation.notationLayout.noteLines.first)
    let wave = try #require(line.wave)
    let glyph = try #require(source.metrics.lineGlyphMetrics(for: wave.tile))
    #expect(wave.fontScale == source.metrics.musicFontRatio(.points(0.00005)))
    let advance = glyph.advance * source.presentation.viewportLayout.lineSpacing * wave.fontScale
    let visibleWidth = source.presentation.viewportLayout.size.width - source.presentation.viewportLayout.contentMinX
    #expect(advance > 0 && visibleWidth / advance > 1_000_000)
    #expect(line.sourceWidth == 3e17 && line.start.x < line.end.x)
    let record: [String: Any] = ["fontSize": 0.00005, "fontScale": wave.fontScale,
        "nativeAdvance": advance, "visibleWidth": visibleWidth, "logicalVisibleCells": visibleWidth / advance,
        "sourceRenderSeconds": Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18,
        "scrollRed": source.scroll.red, "paperRed": source.paperRed,
        "scrollHash": source.scroll.hash, "paperHash": source.paperHash,
        "transparentScrollHash": transparent.scroll.hash, "transparentPaperHash": transparent.paperHash,
        "sdkLine": String(reflecting: written.line), "nativeLine": String(reflecting: line)]
    let evidence = ProcessInfo.processInfo.environment["HAPPYPIANIST_NUMERIC_EVIDENCE"]
    let directory = evidence.map { URL(filePath: $0) }
        ?? notationTestTemporaryDirectory.appendingPathComponent("numeric-tiny-wave-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { if evidence == nil { try? FileManager.default.removeItem(at: directory) } }
    try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        .write(to: directory.appendingPathComponent("tiny-native-wave-workload.json"))
}

@MainActor
@Test(arguments: [false, true])
private func localFingeringFontFallbackPreservesSourceAndPlayback(timewise: Bool) async throws {
    func sample(_ name: String, _ family: String, _ traits: String = "") async throws -> NumericBoundarySnapshot {
        let fingering = """
        <notations><technical><fingering placement="above" color="#FF0000" font-family="\(family)" \(traits)>3</fingering>
        <fingering substitution="yes" color="#0000FF" placement="above" font-family="Menlo">2</fingering></technical></notations>
        """
        let xml = numericDocument(numericNote(suffix: fingering) + numericNote("E"), timewise: timewise)
        let sample = try await NumericBoundarySnapshot(xml: xml, name: "local-fingering-\(timewise)-\(name)")
        let written = try #require(sample.source.notes.first?.fingerings.first)
        let neutral = try #require(sample.projection.sourceNotes.first?.fingerings.first)
        #expect(written.appearance.style.sourceAttributes.sourceValue(for: "font-family") == family)
        #expect(written.sourceID.map(MusicXMLCoreMapping.fingeringID) == neutral.fingering.sourceID)
        #expect(neutral.appearance.style == MusicXMLCoreMapping.style(written.appearance.style))
        let mark = try #require(sample.presentation.notationLayout.marks.first { $0.kind == .fingering })
        #expect(mark.text == "3–2")
        #expect(mark.pointInk?.coloredRuns.map(\.argb) == [0xFFFF0000, 0xFF0000FF])
        #expect(sample.scroll.red > 0 && sample.paperRed > 0)
        return sample
    }
    let plain = try await sample("plain", "Helvetica")
    let styled = try await sample("styled", "Helvetica-BoldOblique")
    let overridden = try await sample("normal", "Helvetica-BoldOblique", #"font-style="normal" font-weight="normal""#)
    let monospaced = try await sample("monospaced", "Menlo", #"font-style="italic" font-weight="bold""#)
    let fallback = try await sample("fallback", "ZapfDingbatsITC, MissingFontForNotationTest, Menlo, Helvetica",
        #"font-style="italic" font-weight="bold""#)
    for (actual, expected) in [(overridden, plain), (fallback, monospaced)] {
        actual.compareSound(expected)
        #expect(actual.scroll.hash == expected.scroll.hash)
        #expect(actual.paperHash == expected.paperHash)
    }
    styled.compareSound(plain)
    #expect(styled.scroll.hash != plain.scroll.hash)
    #expect(styled.paperHash != plain.paperHash)
}

// One authored mark per source, so a visible sibling cannot mask omitted ink.
@MainActor
@Test(arguments: ["staccato", "accent", "strong-accent", "tenuto", "detached-legato",
    "staccatissimo", "spiccato", "stress", "unstress", "soft-accent", "breath-mark", "caesura",
    "scoop", "plop", "doit", "falloff", "trill-mark", "mordent", "inverted-mordent", "turn",
    "inverted-turn", "delayed-turn", "delayed-inverted-turn", "vertical-turn", "inverted-vertical-turn",
    "shake", "haydn", "schleifer", "tremolo", "unmeasured-tremolo"], [false, true])
func localPointFontSizeReachesNativeInk(kind: String, timewise: Bool) async throws {
    let ornamentKinds = ["trill-mark", "mordent", "inverted-mordent", "turn", "inverted-turn",
        "delayed-turn", "delayed-inverted-turn", "vertical-turn", "inverted-vertical-turn", "shake",
        "haydn", "schleifer", "tremolo", "unmeasured-tremolo"]
    let isOrnament = ornamentKinds.contains(kind)
    let isGesture = ["scoop", "plop", "doit", "falloff"].contains(kind)
    let isTremolo = kind.hasSuffix("tremolo")
    let group = isOrnament ? "ornaments" : "articulations"
    for staff in [1, 2] {
        func sample(_ size: String?, expected: MusicXMLFontSize?) async throws -> NumericBoundarySnapshot {
            let font = size.map { " font-size=\"\($0)\"" } ?? ""
            let side = staff == 1 ? "above" : "below"
            let placement = isTremolo ? "" : " placement=\"\(side)\""
            let position = isGesture || isTremolo ? "" : " default-y=\"\(staff == 1 ? 75 : -35)\""
            let attributes = " color=\"#FF0000\"\(font)\(placement)\(position)"
            let element: String = switch kind {
            case "breath-mark": "<breath-mark\(attributes)>comma</breath-mark>"
            case "caesura": "<caesura\(attributes)>curved</caesura>"
            case "tremolo": "<tremolo type=\"single\"\(attributes)>3</tremolo>"
            case "unmeasured-tremolo": "<tremolo type=\"unmeasured\" smufl=\"buzzRoll\"\(attributes)>0</tremolo>"
            case "mordent", "inverted-mordent": "<\(kind) long=\"yes\" approach=\"above\" departure=\"below\"\(attributes)/>"
            default: "<\(kind)\(attributes)/>"
            }
            let body = numericNote(staff: staff, suffix: "<notations><\(group)>\(element)</\(group)></notations>") + numericNote("E", staff: staff)
            let xml = numericDocument(body, timewise: timewise)
            let name = "\(kind)-\(timewise ? "timewise" : "partwise")-staff\(staff)-\(size ?? "absent")"
            if let path = ProcessInfo.processInfo.environment["NOTATION_POINT_FONT_SIZE_EVIDENCE"] {
                let directory = URL(fileURLWithPath: path)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try Data(xml.utf8).write(to: directory.appendingPathComponent(name + ".musicxml"))
            }
            let result = try await NumericBoundarySnapshot(xml: xml, name: name)
            let note = try #require(result.source.notes.first)
            let style: MusicXMLStyle
            if isOrnament || kind == "breath-mark" || kind == "caesura" {
                let mark = try #require(note.performanceNotations.first { $0.rawElementToken == (isTremolo ? "tremolo" : kind) })
                #expect(mark.sourceID != nil)
                style = mark.line.style
            } else {
                let mark = try #require(note.appearance.articulationAppearances.first { $0.rawElementToken == kind })
                #expect(mark.sourceID != nil)
                style = mark.style
            }
            #expect(style.fontSize == expected)
            #expect(style.sourceAttributes.sourceValue(for: "font-size") == size)
            #expect(result.prepared.symbolFailures.isEmpty && result.prepared.imageFailures.isEmpty)
            print("POINT_FONT_SIZE|\(name)|\(result.scroll.red)|\(result.paperRed)|\(result.scroll.hash)|\(result.paperHash)")
            return result
        }
        let ordinary = try await sample(nil, expected: nil)
        let small = try await sample("xx-small", expected: .relative(.xxSmall))
        let large = try await sample("xx-large", expected: .relative(.xxLarge))
        let zero = try await sample("0", expected: .points(0))
        ordinary.compareSound(small); ordinary.compareSound(large); ordinary.compareSound(zero)
        #expect(small.scroll.red > 0 && ordinary.scroll.red > small.scroll.red && large.scroll.red > ordinary.scroll.red)
        #expect(small.paperRed > 0 && ordinary.paperRed > small.paperRed && large.paperRed > ordinary.paperRed)
        #expect(zero.scroll.red == 0 && zero.paperRed == 0)
        #expect(Set([ordinary.scroll.hash, small.scroll.hash, large.scroll.hash, zero.scroll.hash]).count == 4)
        #expect(Set([ordinary.paperHash, small.paperHash, large.paperHash, zero.paperHash]).count == 4)
    }
}

@MainActor
private func tremoloSnapshot(_ kind: String, _ timewise: Bool, _ name: String, start: String,
                             stop: String = "", body: String = "", defaults: String = "",
                             secondSign: String = "") async throws -> NumericBoundarySnapshot {
    let paired = kind.hasPrefix("pair")
    let stem = kind == "stemless" ? "none" : (kind == "down" ? "down" : "up")
    func note(_ second: Bool) -> String {
        let staff = second && kind.hasPrefix("pair-cross") ? 2 : 1
        let octave = second && kind == "pair-cross-low" ? 3 : 4
        let type = paired ? (second ? "stop" : "start") : (kind == "buzz" ? "unmeasured" : "single")
        let strokes = type == "unmeasured" ? 0 : 3
        let style = second ? stop : start
        let ornament = "<tremolo type=\"\(type)\" \(style)>\(strokes)</tremolo>"
        let sign = second && !paired ? "" : "<notations><ornaments>\(ornament)\(secondSign)</ornaments></notations>"
        let rhythm = paired
            ? "<type>half</type><time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>"
            : "<type>quarter</type>"
        return "<note \(body)><pitch><step>E</step><octave>\(octave)</octave></pitch><duration>1</duration><voice>1</voice>"
            + "\(rhythm)<stem>\(stem)</stem><staff>\(staff)</staff>\(sign)</note>"
    }
    let xml = numericDocument(note(false) + note(true), defaults: defaults, timewise: timewise)
    let key = "tremolo-\(kind)-\(timewise ? "timewise" : "partwise")-\(name)"
    let snapshot = try await NumericBoundarySnapshot(xml: xml, name: key)
    #expect(snapshot.prepared.symbolFailures.isEmpty && snapshot.prepared.imageFailures.isEmpty)
    let signs = snapshot.source.notes.flatMap(\.performanceNotations).filter { $0.rawElementToken == "tremolo" }
    #expect(signs.count == (paired || !secondSign.isEmpty ? 2 : 1))
    #expect(signs.allSatisfy { $0.sourceID != nil })
    if paired {
        let span = try #require(snapshot.projection.doubleTremoloPairing.spans.first)
        #expect(span.strokes == 3)
        #expect(span.startEndpoints.first?.notation.sourceID != nil)
        #expect(span.stopEndpoints.first?.notation.sourceID != nil)
        let expectedStaff = kind.hasPrefix("pair-cross") ? 2 : 1
        #expect(snapshot.projection.sourceNotes.compactMap(\.staff) == [1, expectedStaff])
        let native = snapshot.presentation.notationLayout
        #expect(native.items.sorted { $0.tick < $1.tick }.map(\.staffNumber) == [1, expectedStaff])
        if let segment = native.doubleTremolos.first {
            #expect(segment.start.staffAnchor.staffNumbers == [1])
            #expect(segment.end.staffAnchor.staffNumbers == Set([expectedStaff]))
            if expectedStaff == 2 {
                let geometry = snapshot.presentation.viewportLayout.staffGeometry
                let start = geometry.topY(atNormalizedX: 0, staffAnchor: segment.start.staffAnchor)
                let end = geometry.topY(atNormalizedX: 0, staffAnchor: segment.end.staffAnchor)
                #expect(end - start >= 8 * geometry.unit)
            }
        }
    }
    print("TREMOLO_INK|\(key)|\(snapshot.scroll.red)|\(snapshot.paperRed)|\(snapshot.scroll.hash)|\(snapshot.paperHash)")
    return snapshot
}

@MainActor @Test(arguments: ["pair", "pair-cross"], [false, true])
private func doubleTremoloSourceTypographyReachesNativeInk(kind: String, timewise: Bool) async throws {
    let red = "color=\"#FF0000\""
    let blue = "color=\"#0000FF\""
    let ordinary = try await tremoloSnapshot(kind, timewise, "ordinary", start: red)
    if kind == "pair-cross" && !timewise {
        let low = try await tremoloSnapshot("pair-cross-low", timewise, "ordinary", start: red)
        #expect(low.scroll.red > 0 && low.paperRed > 0)
        #expect(low.scroll.hash != ordinary.scroll.hash && low.paperHash != ordinary.paperHash)
    }
    let large = try await tremoloSnapshot(kind, timewise, "large", start: red + " font-size=\"xx-large\"")
    let small = try await tremoloSnapshot(kind, timewise, "small", start: "", stop: red + " font-size=\"xx-small\"")
    let zero = try await tremoloSnapshot(kind, timewise, "zero", start: red, stop: "font-size=\"0\"")
    let conflict = try await tremoloSnapshot(kind, timewise, "conflict", start: red + " font-size=\"xx-large\"",
        stop: blue + " font-size=\"0\"")
    let source = try #require(conflict.source.notes.first?.performanceNotations.first)
    #expect(source.line.style.fontSize == .relative(.xxLarge))
    let raw = try #require(conflict.projection.doubleTremoloPairing.spans.first)
    #expect(raw.startEndpoints.first?.notation.style.fontSize == .relative(.xxLarge))
    #expect(raw.stopEndpoints.first?.notation.style.fontSize == .points(0))
    #expect(raw.stopEndpoints.first?.notation.style.color == 0xFF0000FF)
    for test in [large, small, zero, conflict] { test.compareSound(ordinary) }
    for (snapshot, ratio) in [(ordinary, 1.0), (small, 0.6), (large, 1.73), (conflict, 1.73)] {
        let span = try #require(snapshot.presentation.notationLayout.doubleTremolos.first)
        #expect(abs(span.scale - ratio) < 0.000001)
        #expect(span.argb == 0xFFFF0000)
        #expect(snapshot.scroll.red > 0 && snapshot.paperRed > 0)
    }
    #expect(large.scroll.hash == conflict.scroll.hash && large.paperHash == conflict.paperHash)
    #expect(large.scroll.red > ordinary.scroll.red && ordinary.scroll.red > small.scroll.red)
    #expect(large.paperRed > ordinary.paperRed && ordinary.paperRed > small.paperRed)
    #expect(zero.scroll.red == 0 && zero.paperRed == 0)
    #expect(zero.prepared.doubleTremolos.isEmpty)
    #expect(zero.presentation.notationLayout.chords.allSatisfy { $0.doubleTremoloStrokes == 0 })
    #expect(large.prepared.tremoloHeadroomStaffSpaces > ordinary.prepared.tremoloHeadroomStaffSpaces)
}

@MainActor @Test(arguments: ["up", "down", "stemless", "buzz", "pair", "pair-cross"], [false, true])
private func tremoloLocalPositiveFontOverridesZeroBody(kind: String, timewise: Bool) async throws {
    let red = "color=\"#FF0000\""
    for global in [false, true] {
        let defaults = global ? "<music-font font-size=\"0\"/>" : ""
        let body = global ? "" : "font-size=\"0\""
        let label = global ? "global" : "body"
        let inherited = try await tremoloSnapshot(kind, timewise, label + "-inherited", start: red,
            body: body, defaults: defaults)
        let local = try await tremoloSnapshot(kind, timewise, label + "-local", start: red + " font-size=\"18\"",
            body: body, defaults: defaults)
        local.compareSound(inherited)
        #expect(local.presentation.notationLayout.chords.count == 2)
        #expect(local.presentation.notationLayout.chords.allSatisfy { $0.glyphScale(metrics: local.metrics) == 0 })
        #expect(inherited.scroll.red == 0 && inherited.paperRed == 0)
        #expect(local.scroll.red > 0 && local.paperRed > 0)
        if kind.hasPrefix("pair") {
            #expect(local.prepared.doubleTremolos.first?.scale == 2)
            #expect(inherited.prepared.doubleTremolos.isEmpty)
        }
    }
}

@MainActor @Test(arguments: ["up", "down", "stemless", "buzz", "pair", "pair-cross"], [false, true])
private func tremoloWrittenCoordinatesMoveNativeInk(kind: String, timewise: Bool) async throws {
    let paired = kind.hasPrefix("pair")
    func sample(_ name: String, _ position: String) async throws -> NumericBoundarySnapshot {
        let style = "color=\"#FF0000\" font-size=\"12\" " + position
        return try await tremoloSnapshot(kind, timewise, name, start: style, stop: paired ? position : "")
    }
    let control = try await sample("position-base", "default-x=\"0\" default-y=\"20\"")
    let relative = try await sample("position-relative", "default-x=\"0\" default-y=\"20\" relative-x=\"10\" relative-y=\"10\"")
    let absolute = try await sample("position-absolute", "default-x=\"10\" default-y=\"30\"")
    control.compareSound(relative)
    relative.compareSound(absolute)
    #expect(relative.scroll.hash == absolute.scroll.hash && relative.paperHash == absolute.paperHash)
    let before = try #require(control.scroll.redBounds)
    let after = try #require(relative.scroll.redBounds)
    let unit = control.presentation.viewportLayout.globalUnit
    #expect(abs(after.midX - before.midX - unit) <= 1.1)
    #expect(abs(after.midY - before.midY + unit) <= 1.1)
    let paperBefore = try #require(control.paperRedBounds)
    let paperAfter = try #require(relative.paperRedBounds)
    #expect(paperAfter.midX > paperBefore.midX && paperAfter.midY < paperBefore.midY)
    #expect(abs(paperAfter.midX - paperBefore.midX + paperAfter.midY - paperBefore.midY) <= 1.5)
}

@MainActor @Test(arguments: ["up", "stemless", "buzz", "pair", "pair-cross"], [false, true])
private func displacedTremoloInkSurvivesCropping(kind: String, timewise: Bool) async throws {
    let source = "color=\"#FF0000\" relative-x=\"300\" default-y=\"160\""
    let snapshot = try await tremoloSnapshot(kind, timewise, "displaced", start: source, stop: "default-y=\"160\"")
    let before = try #require(snapshot.scroll.redBounds)
    #expect(before.minY > 0 && snapshot.paperRed > 0)
    let view = GrandStaffNotationPresentationViewModel()
    let moved = view.makePresentation(size: .init(width: 440, height: 1200), lineSpacing: 14,
        prepared: snapshot.prepared, overlay: .empty, context: nil, focusedHand: nil,
        scrollTick: Double(ScoreTimebase.ticksPerQuarter))
    let viewport = moved.viewportLayout
    #expect(moved.notationLayout.items.first { $0.tick == 0 }.map { $0.xPosition < -0.2 } ?? true)
    let after = try #require(try notationRasterInk(moved).redBounds)
    #expect(after.minX >= viewport.contentMinX - 1 && after.maxX < viewport.size.width)
    #expect(abs(after.midY - before.midY) <= 1.1)
}

@MainActor @Test(arguments: ["up", "stemless"], [false, true])
private func positionedTremoloDeclarationsKeepIndependentInk(kind: String, timewise: Bool) async throws {
    let left = "color=\"#FF0000\" default-x=\"-20\" default-y=\"30\""
    let right = "color=\"#FF0000\" default-x=\"20\" default-y=\"30\""
    let result = try await tremoloSnapshot(kind, timewise, "separate", start: left,
        secondSign: "<tremolo type=\"single\" \(right)>3</tremolo>")
    let chord = try #require(result.presentation.notationLayout.chords.first)
    #expect(chord.singleTremolos.count == 2)
    #expect(Set(chord.singleTremolos.flatMap(\.sourceIDs)).count == 2)
    let ink = try #require(result.scroll.redBounds)
    let unit = result.presentation.viewportLayout.globalUnit
    #expect(ink.width > 4 * unit && ink.height < 3 * unit)
    let paper = try #require(result.paperRedBounds)
    #expect(paper.width > 2 * paper.height)
}

@MainActor @Test(arguments: [false, true])
private func beamedTremoloUsesItsLocalStaffFrame(timewise: Bool) async throws {
    func sample(_ size: Int, zeroStart: Bool = false, zeroEnd: Bool = false) async throws -> NumericBoundarySnapshot {
        let details = "<attributes><staff-details number=\"1\"><staff-size scaling=\"\(size)\">75</staff-size></staff-details></attributes>"
        let tremolo = "<notations><ornaments><tremolo color=\"#FF0000\" font-size=\"12\" default-y=\"0\">3</tremolo></ornaments></notations>"
        let body = numericNote("D", duration: 2) + details
            + numericNote("E", attributes: zeroStart ? " font-size=\"0\"" : "", type: "eighth",
                          suffix: "<beam number=\"1\">begin</beam>" + tremolo)
            + numericNote("F", attributes: zeroEnd ? " font-size=\"0\"" : "", type: "eighth", suffix: "<beam number=\"1\">end</beam>")
        let xml = numericDocument(body, timewise: timewise)
            .replacingOccurrences(of: "<divisions>1</divisions>", with: "<divisions>2</divisions>")
        let snapshot = try await NumericBoundarySnapshot(xml: xml, name: "tremolo-beam-\(timewise)-\(size)\(zeroStart ? "-zero-start" : "")\(zeroEnd ? "-zero-end" : "")")
        let chord = try #require(snapshot.presentation.notationLayout.chords.first { !$0.singleTremolos.isEmpty })
        #expect(snapshot.presentation.beamedChordIDs.contains(chord.id))
        let layout = snapshot.presentation.viewportLayout
        let frame = layout.staffGeometry.frame(atTick: chord.tick, atSource: chord.sourceLocation)
        #expect(frame.staff(1).inkScale == CGFloat(size) / 100)
        #expect(frame.staff(1).spacing == 0.75 * layout.globalUnit)
        let bounds = try #require(snapshot.scroll.redBounds)
        #expect(abs(bounds.midY - frame.staff(1).top - layout.canvasYOffset) < 1.1)
        return snapshot
    }
    let small = try await sample(50), medium = try await sample(100), large = try await sample(150)
    small.compareSound(medium)
    large.compareSound(medium)
    #expect(small.scroll.red < medium.scroll.red && medium.scroll.red < large.scroll.red)
    #expect(small.paperRed < medium.paperRed && medium.paperRed < large.paperRed)
    for (first, last) in [(false, true), (true, false), (true, true)] {
        let zeroBody = try await sample(100, zeroStart: first, zeroEnd: last)
        zeroBody.compareSound(medium)
        #expect(zeroBody.scroll.red > 0 && zeroBody.paperRed > 0)
    }
}
