import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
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
        var red = 0
        var minX = width, minY = height, maxX = -1, maxY = -1
        var redCoverage = 0
        var blue = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            redCoverage += max(0, r - max(g, b))
            if r > g + 20 && r > b + 20 {
                red += 1
                let pixel = i / 4
                let x = pixel % width, y = pixel / width
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
            if b > r + 20 && b > g + 20 { blue += 1 }
        }
        let hash = SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined()
        let redBounds = red > 0 ? CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1) : nil
        ink = .init(red: red, redBounds: redBounds, redCoverage: redCoverage, blue: blue, hash: hash)
    }
    #expect(exported)
    return try #require(ink)
}
