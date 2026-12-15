import CoreGraphics
import MusicCore
import ScorePerformance
import PianoPerformance
import CryptoKit
import Foundation
import ImageIO
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

// One immutable source preparation is shared by every viewport, theme and
// overlay of this fixture; the native Canvas is still drawn for each variant.
struct VisualNotationModel {
    let prepared: GrandStaffNotationLayoutService.Prepared
    let overlay: ScoreNotationProjection.Overlay
    let context: GrandStaffNotationContext

    var measureSpans: [ScoreMeasureSpan] { prepared.input.measureSpans }
    var projection: ScoreNotationProjection { prepared.input.projection }

    init(prepared: GrandStaffNotationLayoutService.Prepared,
         overlay: ScoreNotationProjection.Overlay, context: GrandStaffNotationContext) {
        self.prepared = prepared
        self.overlay = overlay
        self.context = context
    }

    init(measureSpans: [ScoreMeasureSpan], projection: ScoreNotationProjection,
         overlay: ScoreNotationProjection.Overlay, context: GrandStaffNotationContext) {
        self.init(prepared: GrandStaffNotationLayoutService().prepare(
            input: .init(projection: projection, measureSpans: measureSpans)),
            overlay: overlay, context: context)
    }
}

func visualColoredBounds(_ snapshot: VisualSnapshot, red: Bool = true) throws -> CGRect {
    let pixels = try #require(snapshot.pixels)
    return pixels.withUnsafeBytes {
        notationPixelMatches($0, width: snapshot.width, height: snapshot.height,
            predicate: red ? VectorPixelRedDominant : VectorPixelBlue, contrast: 8).bounds ?? .null
    }
}

struct VisualSnapshot {
    let name: String
    let width: Int
    let height: Int
    let hash: String
    let sampledInkPixelCount: Int
    let chromaticInk: VectorChromaticInk?
    let pixels: Data?
    let contentTranslation: CGPoint?

    var description: String {
        "\(name)|\(width)x\(height)|sha256=\(hash)|sampledInk=\(sampledInkPixelCount)"
    }
}

@MainActor
func visualSnapshot(
    model: VisualNotationModel,
    scrollTick: Double = 960,
    preparedPresentation: GrandStaffNotationPresentation? = nil,
    imageURL: URL? = nil,
    viewport: CGSize = CGSize(width: 800, height: 320),
    fullCanvas: Bool = false,
    inspectColors: Bool = false,
    capturePixels: Bool = false,
    colorScheme: ColorScheme = .light
) throws -> VisualSnapshot {
    try PianoNotationFont.register()
    let presentation = preparedPresentation ?? GrandStaffNotationPresentationViewModel().makePresentation(
        size: viewport,
        lineSpacing: 14,
        prepared: model.prepared,
        overlay: model.overlay,
        context: model.context,
        focusedHand: nil,
        scrollTick: scrollTick
    )
    // Research exports include the complete vertical canvas, not just the initial visible crop.
    let renderSize = (fullCanvas || imageURL != nil)
        ? CGSize(width: viewport.width, height: presentation.viewportLayout.requiredHeight)
        : viewport
    var contentTranslation: CGPoint?
    let content = Canvas { context, _ in
        contentTranslation = GrandStaffNotationRenderer().draw(
            presentation: presentation,
            in: context,
            displayScale: 2
        )
    }
    .frame(width: renderSize.width, height: renderSize.height)
    .background(colorScheme == .dark ? Color.black : Color.white)
    .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
    .environment(\.colorScheme, colorScheme)
    .environment(\.displayScale, 2)

    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: renderSize.width, height: renderSize.height)
    let name = "standard"
    var snapshot: VisualSnapshot?
    var wroteImage = imageURL == nil
    renderer.render(rasterizationScale: 1) { size, render in
        let width = Int(ceil(size.width))
        let height = Int(ceil(size.height))
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bitmap = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else { return }
        bitmap.setFillColor(CGColor(gray: colorScheme == .dark ? 0 : 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        render(bitmap)
        snapshot = normalizedSnapshot(name: name, bitmap: bitmap, width: width, height: height,
            inspectColors: inspectColors, capturePixels: capturePixels, contentTranslation: contentTranslation)
        if let imageURL,
           let image = bitmap.makeImage(),
           let destination = CGImageDestinationCreateWithURL(imageURL as CFURL, "public.png" as CFString, 1, nil)
        {
            CGImageDestinationAddImage(destination, image, nil)
            wroteImage = CGImageDestinationFinalize(destination)
        }
    }
    try #require(wroteImage, "Research image export failed")
    return try #require(snapshot)
}

@MainActor
func referenceSnapshots(_ model: VisualNotationModel, scrollTick: Double = 0) throws -> [(width: Int, snapshot: VisualSnapshot)] {
    try [480, 800, 1600].map { width in
        (width, try visualSnapshot(model: model, scrollTick: scrollTick,
            viewport: CGSize(width: CGFloat(width), height: 320), fullCanvas: true))
    }
}

private func normalizedSnapshot(
    name: String,
    bitmap: CGContext,
    width: Int,
    height: Int,
    inspectColors: Bool,
    capturePixels: Bool,
    contentTranslation: CGPoint?
) -> VisualSnapshot? {
    let byteCount = width * height * 4
    guard let data = bitmap.data else { return nil }
    let bytes = UnsafeRawBufferPointer(start: data, count: byteCount)

    let hash = notationRasterSHA256(bytes)
    let pixelCount = width * height
    let rgba = data.assumingMemoryBound(to: UInt8.self)
    let sampledInkPixelCount = vector_sampled_ink(rgba, pixelCount)
    let ink = inspectColors ? vector_chromatic(rgba, pixelCount) : nil
    return VisualSnapshot(
        name: name,
        width: width,
        height: height,
        hash: hash,
        sampledInkPixelCount: sampledInkPixelCount,
        chromaticInk: ink,
        pixels: capturePixels ? Data(bytes) : nil,
        contentTranslation: contentTranslation
    )
}
struct NotationVisualRuleProbe: Sendable, CustomStringConvertible {
    let rule: String
    let file: String
    let source: String
    let control: String
    var additionalRemovals: [String] = []
    var secondMeasure = false
    var expectsDifference = true
    var description: String { rule }
}
@MainActor
func compareNotationSourceRulePixels(_ probe: NotationVisualRuleProbe) throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/\(probe.file).musicxml")
    let source = try String(contentsOf: url, encoding: .utf8)
    try #require(source.contains(probe.source), "Probe source token missing")
    var control = source.replacingOccurrences(of: probe.source, with: probe.control)
    for token in probe.additionalRemovals {
        try #require(control.contains(token), "Paired source token missing")
        control = control.replacingOccurrences(of: token, with: "")
    }
    #expect(source != control)
    let tick = (probe.secondMeasure ? 5 : 2) * ScoreTimebase.ticksPerQuarter
    let sourceModel = try ruleVisualModel(xml: source, tick: tick)
    let controlModel = try ruleVisualModel(xml: control, tick: tick)
    let viewport = CGSize(width: 1600, height: 320)
    let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
    let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
    print("NOTATION_RULE_PROBE|\(probe.rule)|source=\(actual.hash)|control=\(comparison.hash)")
    #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
    #expect((actual.hash != comparison.hash) == probe.expectsDifference, Comment(rawValue: probe.rule))
}
@MainActor
func ruleVisualModel(xml: String, tick: Int) throws -> VisualNotationModel {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    return try ruleVisualModel(score: score, plan: makeTestScorePerformancePlan(from: score), tick: tick)
}

@MainActor
func ruleVisualModel(score: MusicXMLScore, plan: ScorePerformancePlan, tick: Int) throws -> VisualNotationModel {
    let timeline = try MusicXMLCoreMapping.attributeTimeline(score)
    return VisualNotationModel(
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
            plan: plan, sourceScore: score, performedScore: score),
        overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
    )
}
