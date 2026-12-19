import CoreGraphics
import MusicCore
import ScorePerformance
import CryptoKit
import Foundation
import ImageIO
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
@testable import HappyPianistAVP
import SwiftUI
import Testing

@MainActor
@Test
func grandStaffNotationStandardImageRendererMatchesVisualGolden() throws {
    let model = try visualNotationModel()
    let standard = try visualSnapshot(model: model)
    let expected = try visualGoldenLines()[0]

    #expect(standard.description == expected)
    #expect(standard.sampledInkPixelCount > 100)
}

private func visualGoldenLines() throws -> [String] {
    try String(
        contentsOf: testFixtureURL("NotationFidelity/visual.golden.txt"),
        encoding: .utf8
    )
    .split(whereSeparator: \.isNewline)
    .map(String.init)
}

private struct VisualNotationModel {
    let measureSpans: [ScoreMeasureSpan]
    let projection: ScoreNotationProjection
    let overlay: ScoreNotationProjection.Overlay
    let context: GrandStaffNotationContext
}

private struct ChromaticInk {
    var red = 0
    var green = 0
    var blue = 0
    var blueOverGreen = 0
    var yellow = 0
    var cyan = 0

    mutating func add(red r: Int, green g: Int, blue b: Int) {
        red += max(0, r - max(g, b))
        green += max(0, g - max(r, b))
        blue += max(0, b - max(r, g))
        // Blue ink blended with red can remain red-dominant; red and gray have equal green and blue.
        blueOverGreen += max(0, b - g)
        yellow += max(0, min(r, g) - b)
        cyan += max(0, min(g, b) - r)
    }
}

private struct VisualSnapshot {
    let name: String
    let width: Int
    let height: Int
    let hash: String
    let sampledInkPixelCount: Int
    let chromaticInk: ChromaticInk?
    let pixels: Data?
    let contentTranslation: CGPoint?

    var description: String {
        "\(name)|\(width)x\(height)|sha256=\(hash)|sampledInk=\(sampledInkPixelCount)"
    }
}

@MainActor
private func visualSnapshot(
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
        projection: model.projection,
        overlay: model.overlay,
        measureSpans: model.measureSpans,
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

    let hash = SHA256.hash(data: Data(bytes)).map {
        let value = String($0, radix: 16)
        return value.count == 1 ? "0\(value)" : value
    }.joined()
    var sampledInkPixelCount = 0
    for offset in stride(from: 0, to: byteCount, by: 64) {
        if bytes[offset] < 250 || bytes[offset + 1] < 250 || bytes[offset + 2] < 250 {
            sampledInkPixelCount += 1
        }
    }
    var ink: ChromaticInk?
    if inspectColors {
        var measured = ChromaticInk()
        for offset in stride(from: 0, to: byteCount, by: 4) {
            measured.add(red: Int(bytes[offset]), green: Int(bytes[offset + 1]), blue: Int(bytes[offset + 2]))
        }
        ink = measured
    }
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

private func visualNotationModel() throws -> VisualNotationModel {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
        .parse(fileURL: testFixtureURL("NotationFidelity/standard-visual.musicxml"))
    let plan = makeTestScorePerformancePlan(from: score)
    let highlightedUpper = try #require(plan.noteEvents.first { $0.staff == 1 })
    let highlightedLower = try #require(plan.noteEvents.first { $0.staff == 2 })
    return VisualNotationModel(
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        projection: try ScoreNotationProjection(sourceScore: score).associatingPerformance(
            plan: plan, sourceScore: score, performedScore: score),
        overlay: ScoreNotationProjection.Overlay(
            activeEventIDs: [highlightedUpper.id, highlightedLower.id],
            activeTickRange: nil
        ),
        context: GrandStaffNotationContext(keySignatures: [1: .init(fifths: 1), 2: .init(fifths: 1)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)])
    )
}
