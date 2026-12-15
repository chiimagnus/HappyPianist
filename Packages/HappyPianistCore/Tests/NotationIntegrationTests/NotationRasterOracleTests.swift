import Foundation
import CoreGraphics
import NotationRasterTestSupport
import Testing

struct NotationRasterOracleTests {
    @Test(arguments: [1, 15, 16, 17, 31, 32, 33, 65, 1100], [1, 5])
    func rasterMatchesScalarOracle(width: Int, height: Int) {
        var rng: UInt64 = 0x73C9182D
        var random = (0..<(width * height * 4)).map { _ -> UInt8 in
            rng = rng &* 6364136223846793005 &+ 1
            return UInt8(truncatingIfNeeded: rng >> 32)
        }
        // Exactly the threshold, just over it, and neutral values; varied alpha.
        let palette: [[UInt8]] = [
            [120, 100, 100, 255], [121, 100, 100, 0], [100, 100, 121, 255],
            [100, 140, 100, 255], [100, 141, 100, 0], [141, 100, 141, 127],
            [140, 100, 140, 255], [255, 0, 0, 255], [255, 255, 255, 255],
            [0, 0, 0, 0], [20, 23, 26, 255], [21, 24, 27, 255],
            [234, 231, 228, 255], [235, 232, 229, 255], [150, 100, 170, 255]
        ]
        check(random, width: width, height: height)
        for index in 0..<(width * height) {
            random.replaceSubrange(index * 4..<index * 4 + 4, with: palette[index % palette.count])
        }
        check(random, width: width, height: height)
        check(Array(repeating: 255, count: random.count), width: width, height: height)
        check(Array(repeating: 0, count: random.count), width: width, height: height)
        // Distinct adjacent bands, gaps, and separate final row.
        for y in 0..<height {
            let pixel = y == 0 || y == 1 || y == height - 1 ? [UInt8(0), 255, 0, 255] : [255, 255, 255, 255]
            for x in 0..<width {
                let index = (y * width + x) * 4
                random.replaceSubrange(index..<index + 4, with: pixel)
            }
        }
        check(random, width: width, height: height)
    }

    @Test(arguments: [1, 3, 4, 5, 15, 16, 17, 33, 1100], [1, 5])
    func layerComparisonMatchesScalarOracle(width: Int, height: Int) {
        var state: UInt64 = 0xB945D
        let pixelCount = width * height
        let blank = (0..<(pixelCount * 4)).map { _ -> UInt8 in
            state = state &* 6364136223846793005 &+ 1
            return UInt8(truncatingIfNeeded: state >> 32)
        }
        for mode in 0..<6 {
            var dots = blank, ledger = blank, combined = blank
            for i in 0..<pixelCount {
                let x = i % width, y = i / width
                // Include alpha-only changes, touching/disjoint bands, overlap,
                // unchanged images, and a combined image that contains extra ink.
                let channel = (mode + x) % 4
                if mode != 0 && (x + y) % 3 == 0 { dots[i * 4 + channel] ^= 0xFF }
                if mode >= 2 && y % 3 != 1 && (mode == 2 ? (x + y) % 3 == 1 : x % 2 == 0) {
                    ledger[i * 4 + (channel + 1) % 4] ^= 0xFF
                }
                let range = i * 4..<i * 4 + 4
                combined.replaceSubrange(range, with: dots[range] != blank[range] ? dots[range] : ledger[range])
                if mode == 5 && i % 7 == 0 { combined[i * 4 + 3] ^= 1 }
            }
            var dotBounds = CGRect.null, dotCount = 0, ledgerCount = 0, unexpected = 0
            var rows = Set<Int>()
            for i in 0..<pixelCount {
                let range = i * 4..<i * 4 + 4
                let dot = dots[range] != blank[range], line = ledger[range] != blank[range]
                if dot { dotCount += 1; dotBounds = dotBounds.union(CGRect(x: i % width, y: i / width, width: 1, height: 1)) }
                if line { ledgerCount += 1; rows.insert(i / width) }
                if (dot && line) || combined[range] != (dot ? dots[range] : ledger[range]) { unexpected += 1 }
            }
            let result = blank.withUnsafeBufferPointer { a in
                dots.withUnsafeBufferPointer { b in
                    ledger.withUnsafeBufferPointer { c in
                        combined.withUnsafeBufferPointer { d in
                            vector_compare_layers(a.baseAddress, b.baseAddress, c.baseAddress, d.baseAddress, width, height)
                        }
                    }
                }
            }
            #expect(result.dots.count == dotCount)
            #expect((result.dots.bounds ?? .null) == dotBounds)
            #expect(result.ledgerCount == ledgerCount && result.ledgerRows == rows.count)
            #expect(result.ledgerBands == rows.filter { !rows.contains($0 - 1) }.count)
            #expect(result.unexpectedPixels == unexpected)
        }
        for contrast: UInt8 in [0, 8, 20, 255] {
            for (predicate, red) in [(VectorPixelRedDominant, true), (VectorPixelBlue, false)] {
                let expected = (0..<pixelCount).filter { i in
                    let r = Int(blank[i*4]), g = Int(blank[i*4+1]), b = Int(blank[i*4+2])
                    return (red ? r - max(g,b) : b - max(r,g)) > Int(contrast)
                }
                let result = blank.withUnsafeBytes {
                    notationPixelIndices($0, width: width, height: height, predicate: predicate, contrast: contrast)
                }
                #expect(result.indices == expected)
            }
        }
    }

    private func check(_ pixels: [UInt8], width: Int, height: Int) {
        var red = 0, blue = 0, coverage = 0
        var greenCoverage = 0, blueCoverage = 0, blueOverGreen = 0, yellow = 0, cyan = 0, sampled = 0
        var minX = width, minY = height, maxX = -1, maxY = -1
        var greenRows: Set<Int> = [], magentaRows: Set<Int> = []
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
            coverage += max(0, r - max(g, b))
            greenCoverage += max(0, g - max(r, b))
            blueCoverage += max(0, b - max(r, g))
            blueOverGreen += max(0, b - g)
            yellow += max(0, min(r, g) - b)
            cyan += max(0, min(g, b) - r)
            if offset % 64 == 0 && (r < 250 || g < 250 || b < 250) { sampled += 1 }
            if r > g + 20 && r > b + 20 {
                red += 1
                let x = offset / 4 % width, y = offset / 4 / width
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
            if b > r + 20 && b > g + 20 { blue += 1 }
            if g > r + 40 && g > b + 40 { greenRows.insert(offset / (width * 4)) }
            if r > g + 40 && b > g + 40 { magentaRows.insert(offset / (width * 4)) }
        }
        func bands(_ rows: Set<Int>) -> Int {
            rows.filter { !rows.contains($0 - 1) }.count
        }
        // Include a padded source row and test the exact logical coordinate
        // order, not just a count. Adjacent channel deltas intentionally differ
        // from the max-minus-min neutral criterion.
        let predicates: [(VectorPixelPredicate, (Int, Int, Int) -> Bool)] = [
            (VectorPixelRedDominant, { $0 > $1 + 20 && $0 > $2 + 20 }),
            (VectorPixelRedOverGreen, { r, g, _ in r > g + 20 }),
            (VectorPixelBlue, { $2 > $0 + 20 && $2 > $1 + 20 }),
            (VectorPixelGreen, { $1 > $0 + 20 && $1 > $2 + 20 }),
            (VectorPixelYellow, { min($0, $1) > $2 + 20 }),
            (VectorPixelCyan, { min($1, $2) > $0 + 20 }),
            (VectorPixelNeutralLight, { abs($0 - $1) <= 3 && abs($1 - $2) <= 3 && $0 < 235 }),
            (VectorPixelNeutralDark, { abs($0 - $1) <= 3 && abs($1 - $2) <= 3 && $0 > 20 })
        ]
        let stride = width * 4 + 8
        var padded = [UInt8](repeating: 255, count: stride * height)
        for y in 0..<height {
            padded.replaceSubrange(y * stride..<y * stride + width * 4,
                with: pixels[y * width * 4..<(y + 1) * width * 4])
        }
        for (predicate, scalar) in predicates {
            let expected = (0..<(width * height)).filter { index in
                let i = index * 4
                return scalar(Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
            }
            let actual = pixels.withUnsafeBytes {
                notationPixelIndices($0, width: width, height: height, predicate: predicate)
            }
            #expect(actual.indices == expected)
            #expect(actual.matches.count == expected.count)
            let xs = expected.map { $0 % width }, ys = expected.map { $0 / width }
            let bounds = xs.min().map { x in
                CGRect(x: x, y: ys.min()!, width: xs.max()! - x + 1, height: ys.max()! - ys.min()! + 1)
            }
            #expect(actual.matches.bounds == bounds)
            let strided = padded.withUnsafeBytes {
                notationPixelMatches($0, width: width, height: height, bytesPerRow: stride, predicate: predicate)
            }
            #expect(strided.count == expected.count && strided.bounds == bounds)
        }
        pixels.withUnsafeBufferPointer { bytes in
            let canvas = vector_canvas(bytes.baseAddress, width, height)
            let paper = vector_paper(bytes.baseAddress, width, height)
            let chromatic = vector_chromatic(bytes.baseAddress, width * height)
            #expect(chromatic.red == coverage && chromatic.green == greenCoverage && chromatic.blue == blueCoverage)
            #expect(chromatic.blueOverGreen == blueOverGreen && chromatic.yellow == yellow && chromatic.cyan == cyan)
            #expect(vector_sampled_ink(bytes.baseAddress, width * height) == sampled)
            #expect(canvas.red == red)
            #expect(canvas.blue == blue)
            #expect(canvas.redCoverage == coverage)
            #expect(canvas.minX == minX && canvas.minY == minY)
            #expect(canvas.maxX == maxX && canvas.maxY == maxY)
            #expect(paper.red == red)
            #expect(paper.greenBands == bands(greenRows))
            #expect(paper.magentaBands == bands(magentaRows))
        }
    }
}
