import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import NotationRasterTestSupport
@testable import PianoNotation
import SwiftUI
import Testing

struct NotationRasterInk {
    let red: Int
    let redBounds: CGRect?
    /// Integrated red-channel contrast, including antialiased edge coverage.
    let redCoverage: Int
    let blue: Int
    let hash: String
}

/// Inspect the same native Canvas used by the product, without launching its
/// unrelated R1 services. Each probe captures the complete prepared canvas.
@MainActor
func notationRasterInk(_ presentation: GrandStaffNotationPresentation,
                       colorScheme: ColorScheme = .light, exportURL: URL? = nil) throws -> NotationRasterInk {
    let layout = presentation.viewportLayout
    let size = CGSize(width: layout.size.width, height: ceil(layout.requiredHeight))
    let dark = colorScheme == .dark
    let content = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(presentation: presentation, in: context, displayScale: 2)
    }
    .frame(width: size.width, height: size.height)
    .background(dark ? Color.black : Color.white)
    .foregroundStyle(dark ? Color.white : Color.black)
    .environment(\.colorScheme, colorScheme)
    .environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
    var ink: NotationRasterInk?
    var exported = exportURL == nil
    renderer.render(rasterizationScale: 1) { renderedSize, render in
        let width = Int(ceil(renderedSize.width))
        let height = Int(ceil(renderedSize.height))
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo) else { return }
        bitmap.setFillColor(CGColor(gray: dark ? 0 : 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        render(bitmap)
        if let exportURL, let image = bitmap.makeImage(),
           let destination = CGImageDestinationCreateWithURL(exportURL as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, image, nil)
            exported = CGImageDestinationFinalize(destination)
        }
        guard let data = bitmap.data else { return }
        let bytes = UnsafeRawBufferPointer(start: data, count: width * height * 4)
        let result = vector_canvas(data.assumingMemoryBound(to: UInt8.self), width, height)
        let redBounds = result.red > 0 ? CGRect(x: result.minX, y: result.minY,
            width: result.maxX - result.minX + 1, height: result.maxY - result.minY + 1) : nil
        ink = .init(red: result.red, redBounds: redBounds, redCoverage: result.redCoverage,
                    blue: result.blue, hash: notationRasterSHA256(bytes))
    }
    #expect(exported)
    return try #require(ink)
}

func notationRasterSHA256(_ bytes: UnsafeRawBufferPointer) -> String {
    var hash = SHA256()
    hash.update(bufferPointer: bytes)
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
}

// A single exact predicate is shared by all pixel-coordinate probes. Count
// first so sparse ink never allocates a full-image-sized coordinate array.
func notationPixelMatches(_ bytes: UnsafeRawBufferPointer, width: Int, height: Int,
                          bytesPerRow: Int? = nil, predicate: VectorPixelPredicate, contrast: UInt8 = 20) -> VectorPixelMatches {
    vector_pixel_matches(bytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
        width, height, bytesPerRow ?? width * 4, predicate, contrast, nil)
}

extension VectorPixelMatches {
    var bounds: CGRect? {
        count > 0 ? CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1) : nil
    }
}

func notationPixelIndices(_ bytes: UnsafeRawBufferPointer, width: Int, height: Int,
                          predicate: VectorPixelPredicate, contrast: UInt8 = 20) -> (matches: VectorPixelMatches, indices: [Int]) {
    let matches = notationPixelMatches(bytes, width: width, height: height, predicate: predicate, contrast: contrast)
    let indices = Array<Int>(unsafeUninitializedCapacity: matches.count) { buffer, count in
        let filled = vector_pixel_matches(bytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
            width, height, width * 4, predicate, contrast, buffer.baseAddress)
        count = filled.count
    }
    return (matches, indices)
}
