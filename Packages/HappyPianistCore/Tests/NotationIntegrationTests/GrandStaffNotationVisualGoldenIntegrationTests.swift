#if os(macOS)
import CoreGraphics
import CryptoKit
import Foundation
import NotationRasterTestSupport
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Suite(.serialized)
struct GrandStaffNotationVisualGoldenIntegrationTests {
    @Test
    func standardViewportMatchesMacOSGolden() throws {
        let fixture = try StandardVisualFixture()
        let presentation = fixture.presentation(width: 800)
        let notes = presentation.notationLayout.items.map {
            "\($0.tick):s\($0.staffNumber):step\($0.staffStep):\($0.noteheadGlyphToken?.rawValue ?? "-")"
        }
        #expect(notes == [
            "0:s1:step5:noteheadBlack", "0:s1:step6:noteheadBlack", "0:s2:step3:noteheadHalf",
            "3840:s1:step7:noteheadBlack", "5760:s1:step8:noteheadBlack", "7680:s1:step9:noteheadDoubleWhole",
        ])
        #expect(presentation.notationLayout.rests.map { "\($0.tick):s\($0.staffNumber):\($0.noteType.rawValue)" }
            == ["7680:s2:half", "11520:s1:quarter"])
        #expect(presentation.notationLayout.items.filter(\.isHighlighted).count == 2)
        let first = try visualGoldenRaster(presentation, fullCanvas: false)
        try expectVisualGolden("standard", first)
        #expect(first.sampledInk(dark: false) > 100)
        let repeated = try visualGoldenRaster(presentation, fullCanvas: false)
        #expect(first.bytes == repeated.bytes)
    }

    @Test(arguments: [640.0, 800.0, 1200.0], [false, true])
    func completeStavesKeepStrictPixels(width: Double, dark: Bool) throws {
        let presentation = try StandardVisualFixture().presentation(width: width)
        let layout = presentation.viewportLayout
        for item in presentation.notationLayout.items {
            let y = layout.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber) + layout.canvasYOffset
            #expect(y - layout.lineSpacing > 0 && y + layout.lineSpacing < layout.requiredHeight)
        }
        for scale in [1.0, 2.0] {
            let first = try visualGoldenRaster(presentation, fullCanvas: true, dark: dark, scale: scale, displayScale: scale)
            let name = "full-\(Int(width))-\(dark ? "dark" : "light")-\(Int(scale))x"
            try expectVisualGolden(name, first, dark: dark)
            let repeated = try visualGoldenRaster(presentation, fullCanvas: true, dark: dark, scale: scale, displayScale: scale)
            #expect(first.bytes == repeated.bytes)
            #expect(first.hasYellow && first.hasCyan, "Both highlighted source notes must remain visible.")
        }
    }

    @Test
    func writtenPaperKeepsStrictMacOSPixels() async throws {
        let fixture = try StandardVisualFixture()
        let first = try await fixture.paper()
        try expectVisualGolden("paper", first)
        let repeated = try await fixture.paper()
        #expect(first.bytes == repeated.bytes)
        #expect(first.width == 1600 && first.height == 1600)
    }
}

private struct StandardVisualFixture {
    let score: MusicXMLScore
    let projection: ScoreNotationProjection
    let overlay: ScoreNotationProjection.Overlay

    init() throws {
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
            .parse(fileURL: testFixtureURL("NotationFidelity/standard-visual.musicxml"))
        // This fixture explicitly assigns notes on the upper staff to the right
        // hand and those on the lower staff to the left as performance facts.
        let hands = Dictionary(uniqueKeysWithValues: score.notes.compactMap { note -> (ScoreSourceNoteID, ScoreHandAssignment)? in
            guard let id = note.sourceID else { return nil }
            return (MusicXMLCoreMapping.noteID(id), .init(hand: note.staff == 2 ? .left : .right, provenance: .user))
        })
        let plan = makeTestScorePerformancePlan(from: score, handAssignments: hands)
        projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
        let upper = try #require(plan.noteEvents.first { $0.staff == 1 })
        let lower = try #require(plan.noteEvents.first { $0.staff == 2 })
        #expect(upper.handAssignment.hand == .right && lower.handAssignment.hand == .left)
        overlay = .init(activeEventIDs: [upper.id, lower.id], activeTickRange: nil)
    }

    func presentation(width: Double) -> GrandStaffNotationPresentation {
        GrandStaffNotationPresentationViewModel().makePresentation(
            size: CGSize(width: width, height: 320), lineSpacing: 14,
            projection: projection, overlay: overlay,
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            context: .init(keySignatures: [1: .init(fifths: 1), 2: .init(fifths: 1)],
                meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)]),
            focusedHand: nil, scrollTick: 960)
    }

    @MainActor
    func paper() async throws -> VisualGoldenRaster {
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score),
            title: "Notation fidelity", composer: "", size: .init(width: 800, height: 800), maximumPages: 1)
        return try VisualGoldenRaster(try #require(pages.first))
    }
}

private struct VisualGoldenRaster {
    let image: CGImage
    let bytes: Data
    var width: Int { image.width }
    var height: Int { image.height }

    init(_ image: CGImage) throws {
        self.image = image
        #expect(image.bitsPerComponent == 8 && image.bitsPerPixel == 32)
        #expect(image.bytesPerRow == image.width * 4)
        #expect(image.colorSpace?.name == CGColorSpace.sRGB)
        bytes = try #require(image.dataProvider?.data) as Data
    }

    func sampledInk(dark: Bool) -> Int {
        var count = 0
        for i in stride(from: 0, to: bytes.count, by: 64) {
            let red: UInt8 = bytes[i], green: UInt8 = bytes[i + 1], blue: UInt8 = bytes[i + 2]
            let ink = dark ? (red > 5 || green > 5 || blue > 5) : (red < 250 || green < 250 || blue < 250)
            if ink { count += 1 }
        }
        return count
    }

    var hasYellow: Bool {
        bytes.withUnsafeBytes {
            notationPixelMatches($0, width: width, height: height, predicate: VectorPixelYellow, contrast: 30).count > 0
        }
    }

    var hasCyan: Bool {
        bytes.withUnsafeBytes {
            notationPixelMatches($0, width: width, height: height, predicate: VectorPixelCyan, contrast: 30).count > 0
        }
    }

    func description(_ name: String, dark: Bool) -> String {
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return "\(name)|\(width)x\(height)|sha256=\(hash)|sampledInk=\(sampledInk(dark: dark))"
    }
}

@MainActor
private func visualGoldenRaster(_ presentation: GrandStaffNotationPresentation, fullCanvas: Bool,
                                dark: Bool = false, scale: Double = 1, displayScale: Double = 2) throws -> VisualGoldenRaster {
    try PianoNotationFont.register()
    let viewport = presentation.viewportLayout
    let size = CGSize(width: viewport.size.width, height: fullCanvas ? ceil(viewport.requiredHeight) : 320)
    let content = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(presentation: presentation, in: context, displayScale: displayScale)
    }
    .frame(width: size.width, height: size.height)
    .background(dark ? Color.black : Color.white)
    .foregroundStyle(dark ? Color.white : Color.black)
    .environment(\.colorScheme, dark ? .dark : .light)
    .environment(\.dynamicTypeSize, .large)
    .environment(\.displayScale, displayScale)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = .init(width: size.width, height: size.height)
    renderer.isOpaque = true
    var image: CGImage?
    renderer.render(rasterizationScale: scale) { renderedSize, render in
        let width = Int(ceil(renderedSize.width * scale)), height = Int(ceil(renderedSize.height * scale))
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return }
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.setFillColor(CGColor(gray: dark ? 0 : 1, alpha: 1))
        bitmap.fill(CGRect(origin: .zero, size: renderedSize))
        render(bitmap)
        image = bitmap.makeImage()
    }
    return try VisualGoldenRaster(try #require(image))
}

private func expectVisualGolden(_ name: String, _ snapshot: VisualGoldenRaster, dark: Bool = false) throws {
    let lines = try String(contentsOf: testFixtureURL("NotationFidelity/visual-macos.golden.txt"), encoding: .utf8)
        .split(whereSeparator: \.isNewline).map(String.init)
    let expected = try #require(lines.first { $0.hasPrefix(name + "|") })
    #expect(snapshot.description(name, dark: dark) == expected)
}
#endif
