import CoreGraphics
import Foundation
import NotationRasterTestSupport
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
        var rows = [Int](repeating: 0, count: height)
        var staffRows = [Int](repeating: 0, count: height)
        let ink = rows.withUnsafeMutableBufferPointer { runs in
            staffRows.withUnsafeMutableBufferPointer { neutral in
                metronome_raster(pointer, width, height, runs.baseAddress, neutral.baseAddress)
            }
        }
        if countComponents {
            var indices = [Int](repeating: 0, count: ink.red)
            let count = indices.withUnsafeMutableBufferPointer {
                metronome_red_indices(pointer, width * height, $0.baseAddress, $0.count)
            }
            try #require(count == ink.red)
            var redPixels = Set(indices)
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
        func bounds(_ value: MetronomeRasterBounds) -> CGRect? {
            value.maxX >= value.minX ? CGRect(x: value.minX, y: value.minY,
                width: value.maxX - value.minX + 1, height: value.maxY - value.minY + 1) : nil
        }
        red = ink.red
        self.bounds = bounds(ink.redBounds)
        blueBounds = bounds(ink.blueBounds)
        hash = notationRasterSHA256(UnsafeRawBufferPointer(start: pointer, count: width * height * 4))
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
