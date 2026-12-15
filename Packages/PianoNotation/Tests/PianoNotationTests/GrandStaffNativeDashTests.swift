import CoreGraphics
import Foundation
import ImageIO
@testable import PianoNotation
import SwiftUI
import Testing

private enum NativeDashBoundary: String, CaseIterable, Sendable {
    case zero, positive, negative, beforeBoundary, boundary, afterBoundary
    case finiteCycleNegative, roundGapInterior
    case longGap, longPaint, secondLongGapCycle, secondLongPaintCycle

    var styles: (source: StrokeStyle, reference: StrokeStyle) {
        let huge = CGFloat(1.4e308)
        let source: [CGFloat], phase: CGFloat, reference: [CGFloat], referencePhase: CGFloat
        switch self {
        case .zero:
            source = [huge, huge]; phase = 0; reference = []; referencePhase = 0
        case .positive:
            source = [huge, huge]; phase = 2; reference = []; referencePhase = 0
        case .negative:
            source = [huge, huge]; phase = -2; reference = [10_000, 10_000]; referencePhase = -2
        case .beforeBoundary:
            source = [huge, huge]; phase = huge.nextDown; reference = []; referencePhase = 0
        case .boundary:
            source = [huge, huge]; phase = huge; reference = [10_000, 10_000]; referencePhase = 10_000
        case .afterBoundary:
            source = [huge, huge]; phase = huge.nextUp; reference = [10_000, 10_000]; referencePhase = 10_000
        case .finiteCycleNegative:
            source = [10_000, 10_000]; phase = -20_002
            reference = [10_000, 10_000]; referencePhase = -2
        case .roundGapInterior:
            source = [10, 10_000]; phase = 20; reference = source; referencePhase = phase
        case .longGap:
            source = [10, huge]; phase = huge; reference = [10, 10_000]; referencePhase = 10_000
        case .longPaint:
            source = [huge, 10]; phase = huge; reference = [10_000, 10]; referencePhase = 10_000
        case .secondLongGapCycle:
            source = [10, huge / 4]; phase = huge / 2
            reference = [10, 10_000]; referencePhase = 9_990
        case .secondLongPaintCycle:
            source = [huge / 4, 10]; phase = huge / 2
            reference = [10_000, 10]; referencePhase = 9_990
        }
        let cap: CGLineCap = self == .roundGapInterior ? .round : .butt
        return (.init(lineWidth: 4, lineCap: cap, dash: source, dashPhase: phase),
                .init(lineWidth: 4, lineCap: cap, dash: reference, dashPhase: referencePhase))
    }
}

@MainActor
private func nativeStrokePixels(_ path: Path, style: StrokeStyle, shared: Bool,
                                label: String) throws -> Data {
    let size = CGSize(width: 256, height: 64)
    let content = Canvas { context, _ in
        if shared { context.strokeIfVisible(path, with: .color(.black), style: style) }
        else { context.stroke(path, with: .color(.black), style: style) }
    }
    .frame(width: size.width, height: size.height)
    .background(Color.white).foregroundStyle(.black)
    .environment(\.colorScheme, .light).environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
    renderer.isOpaque = true
    var result: Data?, image: CGImage?
    var captures = 0
    renderer.render(rasterizationScale: 1) { actualSize, draw in
        captures += 1
        #expect(actualSize == size)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bitmap = CGContext(data: nil, width: 256, height: 64, bitsPerComponent: 8,
            bytesPerRow: 1024, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return }
        draw(bitmap)
        if let bytes = bitmap.data { result = Data(bytes: bytes, count: 256 * 64 * 4) }
        image = bitmap.makeImage()
    }
    #expect(captures == 1)
    let bytes = try #require(result)
    #expect(bytes.count == 256 * 64 * 4)
    if let root = ProcessInfo.processInfo.environment["NOTATION_TEST_TEMP_DIRECTORY"] {
        let directory = URL(fileURLWithPath: root).appendingPathComponent("native-dash", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.write(to: directory.appendingPathComponent(label + ".rgba"))
        let metadata: [String: Any] = ["label": label, "sharedOutlet": shared, "width": 256, "height": 64,
            "bytesPerRow": 1024, "bitsPerComponent": 8, "alpha": "premultipliedLast", "byteOrder": "32Big",
            "colorSpace": "DeviceRGB", "lineWidth": Double(style.lineWidth), "lineCap": style.lineCap.rawValue,
            "dash": style.dash.map { String(describing: $0) }, "phase": String(describing: style.dashPhase)]
        try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])
            .write(to: directory.appendingPathComponent(label + ".json"))
        let image = try #require(image)
        let destination = try #require(CGImageDestinationCreateWithURL(
            directory.appendingPathComponent(label + ".png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
    return bytes
}

@MainActor
@Test(arguments: NativeDashBoundary.allCases)
private func nativeStrokeDashKeepsTheOriginalPaintAndGapPhase(_ boundary: NativeDashBoundary) throws {
    var path = Path()
    path.move(to: CGPoint(x: 16, y: 32)); path.addLine(to: CGPoint(x: 240, y: 32))
    let styles = boundary.styles
    let actual = try nativeStrokePixels(path, style: styles.source, shared: true,
        label: boundary.rawValue + "-actual")
    let expected = try nativeStrokePixels(path, style: styles.reference, shared: false,
        label: boundary.rawValue + "-reference")
    #expect(actual == expected)
}

@MainActor
@Test(arguments: [false, true])
private func nativeStrokeDashUsesTheWholeCurveLength(cubic: Bool) throws {
    var path = Path()
    path.move(to: CGPoint(x: 16, y: 32))
    if cubic {
        path.addCurve(to: CGPoint(x: 240, y: 32), control1: CGPoint(x: 16, y: 160),
            control2: CGPoint(x: 240, y: -96))
    } else {
        path.addQuadCurve(to: CGPoint(x: 240, y: 32), control: CGPoint(x: 128, y: -80))
    }
    let label = cubic ? "cubic" : "quadratic"
    let actual = try nativeStrokePixels(path,
        style: .init(lineWidth: 4, lineCap: .round, dash: [1.4e308, 1.4e308]),
        shared: true, label: label + "-actual")
    let expected = try nativeStrokePixels(path, style: .init(lineWidth: 4, lineCap: .round),
        shared: false, label: label + "-reference")
    #expect(actual == expected)
    #expect(actual != (try nativeStrokePixels(Path(), style: .init(lineWidth: 4),
        shared: false, label: label + "-blank")))
}

@MainActor
@Test
private func nativeStrokeDashKeepsOrdinaryPatternsAcrossSubpaths() throws {
    var path = Path()
    path.move(to: CGPoint(x: 16, y: 16)); path.addLine(to: CGPoint(x: 240, y: 16))
    path.move(to: CGPoint(x: 16, y: 48)); path.addLine(to: CGPoint(x: 240, y: 48))
    path.addLine(to: CGPoint(x: 128, y: 32)); path.closeSubpath()
    for (index, phase) in [CGFloat(-2), 0, 2, 22].enumerated() {
        let style = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round,
            dash: [13, 9], dashPhase: phase)
        let actual = try nativeStrokePixels(path, style: style, shared: true, label: "ordinary-\(index)-actual")
        let expected = try nativeStrokePixels(path, style: style, shared: false, label: "ordinary-\(index)-reference")
        #expect(actual == expected)
    }
}
