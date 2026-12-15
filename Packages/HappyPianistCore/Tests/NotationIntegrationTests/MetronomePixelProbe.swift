import CoreGraphics
import CryptoKit
import Foundation
import Testing

/// Pixel observations of the actual native Canvas/paper output, independent of
/// point-mark path construction. Max horizontal runs also expose beam layers.
struct MetronomePixels {
    let red: Int
    let bounds: CGRect?
    let blueBounds: CGRect?
    let hash: String
    let longestRuns: [Int]
    let staffLineCenters: [Double]
    let redComponents: Int?

    init(_ image: CGImage, countComponents: Bool = false) throws {
        let width = image.width, height = image.height
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pointer = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        var count = 0, minX = width, maxX = -1, minY = height, maxY = -1
        var blueCount = 0, blueMinX = width, blueMaxX = -1, blueMinY = height, blueMaxY = -1
        var rows = [Int](repeating: 0, count: height)
        var staffRows = [Int](repeating: 0, count: height)
        var redPixels: Set<Int> = []
        for y in 0..<height {
            var run = 0
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Int(pointer[i]), g = Int(pointer[i + 1]), b = Int(pointer[i + 2])
                let isRed = r > g + 30 && r > b + 30
                if isRed {
                    if countComponents { redPixels.insert(y * width + x) }
                    count += 1; minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                    run += 1; rows[y] = max(rows[y], run)
                } else { run = 0 }
                let brightest = max(r, max(g, b)), darkest = min(r, min(g, b))
                // A colored point mark can interrupt a staff line; measure the
                // neutral pixels across the row, not one uninterrupted segment.
                if brightest < 254 && brightest - darkest <= 3 { staffRows[y] += 1 }
                if b > r + 30 && b > g + 30 {
                    blueCount += 1; blueMinX = min(blueMinX, x); blueMaxX = max(blueMaxX, x)
                    blueMinY = min(blueMinY, y); blueMaxY = max(blueMaxY, y)
                }
            }
        }
        if countComponents {
            var components = 0
            while let seed = redPixels.first {
                redPixels.remove(seed)
                components += 1
                var pending = [seed]
                while let pixel = pending.popLast() {
                    let x = pixel % width, y = pixel / width
                    for row in max(0, y - 1)...min(height - 1, y + 1) {
                        for column in max(0, x - 1)...min(width - 1, x + 1) {
                            let neighbor = row * width + column
                            if redPixels.remove(neighbor) != nil { pending.append(neighbor) }
                        }
                    }
                }
            }
            redComponents = components
        } else { redComponents = nil }
        red = count
        bounds = count == 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        blueBounds = blueCount == 0 ? nil : CGRect(x: blueMinX, y: blueMinY, width: blueMaxX - blueMinX + 1, height: blueMaxY - blueMinY + 1)
        hash = SHA256.hash(data: Data(bytes: pointer, count: width * height * 4)).map { String(format: "%02x", $0) }.joined()
        longestRuns = rows
        var bands: [ClosedRange<Int>] = []
        for y in 0..<height where Double(staffRows[y]) >= Double(width) * 0.55 {
            if let last = bands.last, last.upperBound == y - 1 {
                bands[bands.count - 1] = last.lowerBound...y
            } else { bands.append(y...y) }
        }
        staffLineCenters = bands.map { Double($0.lowerBound + $0.upperBound) / 2 }
    }
    var record: [String: Any] {
        ["red": red, "sha256": hash, "staffLineCenters": staffLineCenters, "redBounds": bounds.map { [$0.minX, $0.minY, $0.width, $0.height] } ?? [],
         "blueBounds": blueBounds.map { [$0.minX, $0.minY, $0.width, $0.height] } ?? []]
    }
    func horizontalBands(minimumFraction: Double) -> Int {
        guard let bounds else { return 0 }
        var count = 0, previous = false
        for run in longestRuns {
            let active = Double(run) >= bounds.width * minimumFraction
            if active && !previous { count += 1 }
            previous = active
        }
        return count
    }
}
