import CoreGraphics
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

private let scopeOutput = ProcessInfo.processInfo.environment["P1_SCOPE_OUTPUT"]
    .map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.temporaryDirectory.appendingPathComponent(
        "NumericCoordinateRegression-" + UUID().uuidString)

@MainActor
private func scopeCapture(_ value: GrandStaffNotationPresentation, name: String) throws -> String {
    let layout = value.viewportLayout
    let size = CGSize(width: layout.size.width, height: ceil(layout.requiredHeight))
    let canvas = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(presentation: value, in: context, displayScale: 2)
    }.frame(width: size.width, height: size.height)
     .background(Color.white).foregroundStyle(Color.black)
     .environment(\.colorScheme, .light).environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: canvas)
    renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
    var result: String?
    renderer.render(rasterizationScale: 1) { rendered, render in
        let width = Int(ceil(rendered.width)), height = Int(ceil(rendered.height))
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        render(bitmap)
        guard let image = bitmap.makeImage(), let bytes = bitmap.data,
              let destination = CGImageDestinationCreateWithURL(scopeOutput.appendingPathComponent(name + ".png") as CFURL,
                  "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return }
        result = SHA256.hash(data: Data(bytes: bytes, count: width * height * 4))
            .map { String(format: "%02x", $0) }.joined()
    }
    return try #require(result)
}

@MainActor
private func scopePrepared(_ xml: String, name: String) throws -> (MusicXMLScore, ScoreNotationProjection, GrandStaffNotationPresentation) {
    try FileManager.default.createDirectory(at: scopeOutput, withIntermediateDirectories: true)
    try xml.write(to: scopeOutput.appendingPathComponent(name + ".musicxml"), atomically: true, encoding: .utf8)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let value = GrandStaffNotationPresentationViewModel().makePresentation(
        size: CGSize(width: 1000, height: 600), lineSpacing: 14, projection: projection, overlay: .empty,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0),
        focusedHand: nil, scrollTick: 0)
    return (score, projection, value)
}

private func scopeDocument(_ content: String) -> String {
    "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\"><measure number=\"1\"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>\(content)</measure></part></score-partwise>"
}

@MainActor
@Test(arguments: ["tied", "slur"], ["x", "y"])
func scopeAuditRemainingCurveControlCaps(kind: String, axis: String) throws {
    defer { if ProcessInfo.processInfo.environment["P1_SCOPE_OUTPUT"] == nil { try? FileManager.default.removeItem(at: scopeOutput) } }
    try PianoNotationFont.register()
    let coordinate = axis == "x" ? 2570 : 650
    func xml(_ explicit: Bool) -> String {
        (0..<2).map { index in
            let role = index == 0 ? "start" : "stop"
            let tie = kind == "tied" ? "<tie type=\"\(role)\"/>" : ""
            let step = kind == "tied" || index == 0 ? "C" : "E"
            let control = explicit && index == 0 ? " bezier-\(axis)=\"\(coordinate)\"" : ""
            return "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration>\(tie)<voice>1</voice><type>quarter</type><staff>1</staff><notations><\(kind) type=\"\(role)\" color=\"#FF0000\"\(control)/></notations></note>"
        }.joined()
    }
    let name = "curve-\(kind)-\(axis)"
    let (_, projection, source) = try scopePrepared(scopeDocument(xml(true)), name: name)
    let (_, _, plain) = try scopePrepared(scopeDocument(xml(false)), name: name + "-control")
    let curve = try #require(kind == "tied" ? source.notationLayout.ties.first?.appearance : source.notationLayout.slurs.first?.appearance)
    let actual = axis == "x" ? curve.start.controlX : curve.start.controlY
    let hash = try scopeCapture(source, name: name)
    let controlHash = try scopeCapture(plain, name: name + "-control")
    print("SCOPE_CURVE_CAP|\(name)|source_spans=\(projection.curvePairing.spans.count)|actual=\(String(describing: actual))|expected=\(Double(coordinate)/10)|png=\(hash)|control=\(controlHash)")
    #expect(actual == Double(coordinate) / 10, "Representable authored Bezier controls must not silently become automatic controls")
    #expect(hash != controlHash, "A declared representable curve control must reach actual native ink")
}

@MainActor
@Test(arguments: ["slide", "glissando"])
func scopeAuditRemainingNoteLineCaps(kind: String) throws {
    defer { if ProcessInfo.processInfo.environment["P1_SCOPE_OUTPUT"] == nil { try? FileManager.default.removeItem(at: scopeOutput) } }
    try PianoNotationFont.register()
    func xml(_ explicit: Bool) -> String {
        (0..<2).map { index in
            let role = index == 0 ? "start" : "stop"
            let position = explicit ? " default-y=\"650\"" : ""
            return "<note><pitch><step>\(index == 0 ? "C" : "E")</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><\(kind) type=\"\(role)\" line-type=\"solid\" color=\"#FF0000\"\(position)/></notations></note>"
        }.joined()
    }
    let name = "note-line-\(kind)"
    let (_, _, source) = try scopePrepared(scopeDocument(xml(true)), name: name)
    let (_, _, plain) = try scopePrepared(scopeDocument(xml(false)), name: name + "-control")
    let segment = try #require(source.notationLayout.noteLines.first)
    let hash = try scopeCapture(source, name: name)
    let controlHash = try scopeCapture(plain, name: name + "-control")
    print("SCOPE_NOTE_LINE_CAP|\(name)|actual_y=\(segment.start.y)|expected_y=-65|png=\(hash)|control=\(controlHash)")
    #expect(segment.start.y == -65 && segment.end.y == -65, "Representable authored line endpoints must retain the global tenths coordinate")
    #expect(hash != controlHash, "A declared line displacement must reach actual native ink")
}
