import NotationRasterTestSupport
import Testing

struct MetronomeRasterOracleTests {
    @Test(arguments: [1, 15, 16, 17, 31, 32, 33, 65], [1, 5])
    func metronomeRasterMatchesScalarOracle(width: Int, height: Int) {
        let palette: [[UInt8]] = [
            [130, 100, 100, 255], [131, 100, 100, 0],
            [100, 100, 130, 255], [100, 100, 131, 255],
            [253, 251, 250, 127], [254, 251, 251, 255],
            [100, 103, 99, 255], [100, 103, 100, 255],
            [255, 0, 0, 255], [255, 255, 255, 255], [0, 0, 0, 0],
        ]
        let count = width * height
        var rng: UInt64 = 0x9d56d12a
        let random = (0..<(count * 4)).map { _ -> UInt8 in
            rng = rng &* 6364136223846793005 &+ 1
            return UInt8(truncatingIfNeeded: rng >> 32)
        }
        check(random, width: width, height: height)
        check((0..<count).flatMap { palette[$0 % palette.count] }, width: width, height: height)
        check((0..<count).flatMap { _ in [UInt8(255), 0, 0, 255] }, width: width, height: height)
        check(Array(repeating: 255, count: count * 4), width: width, height: height)
        // Red runs span vector boundaries but must reset at each row.
        check((0..<count).flatMap { index -> [UInt8] in
            let x = index % width
            return x == 0 || x == width - 1 || (x >= 12 && x < 28)
                ? [255, 0, 0, 255] : [100, 100, 100, 255]
        }, width: width, height: height)
    }

    private func check(_ pixels: [UInt8], width: Int, height: Int) {
        let expected = scalar(pixels, width: width, height: height)
        pixels.withUnsafeBufferPointer { bytes in
            var rows = [Int](repeating: -1, count: height)
            var neutral = [Int](repeating: -1, count: height)
            let actual = rows.withUnsafeMutableBufferPointer { runs in
                neutral.withUnsafeMutableBufferPointer { staff in
                    metronome_raster(bytes.baseAddress, width, height, runs.baseAddress, staff.baseAddress)
                }
            }
            #expect(actual.red == expected.indices.count)
            #expect([actual.redBounds.minX, actual.redBounds.minY, actual.redBounds.maxX, actual.redBounds.maxY] == expected.redBounds)
            #expect([actual.blueBounds.minX, actual.blueBounds.minY, actual.blueBounds.maxX, actual.blueBounds.maxY] == expected.blueBounds)
            #expect(rows == expected.rows)
            #expect(neutral == expected.neutral)
            var indices = [Int](repeating: -1, count: expected.indices.count)
            let count = indices.withUnsafeMutableBufferPointer {
                metronome_red_indices(bytes.baseAddress, width * height, $0.baseAddress, $0.count)
            }
            #expect(count == expected.indices.count)
            #expect(indices == expected.indices)
            // A short buffer reports the full count but never writes beyond capacity.
            var short = [Int](repeating: -1, count: 2)
            let fullCount = short.withUnsafeMutableBufferPointer {
                metronome_red_indices(bytes.baseAddress, width * height, $0.baseAddress, 1)
            }
            #expect(fullCount == expected.indices.count)
            #expect(short[0] == (expected.indices.first ?? -1))
            #expect(short[1] == -1)
        }
    }

    private func scalar(_ pixels: [UInt8], width: Int, height: Int)
        -> (redBounds: [Int], blueBounds: [Int], rows: [Int], neutral: [Int], indices: [Int]) {
        var redBounds = [width, height, -1, -1], blueBounds = redBounds
        var rows = [Int](repeating: 0, count: height), neutral = rows, indices: [Int] = []
        func include(_ x: Int, _ y: Int, in bounds: inout [Int]) {
            bounds[0] = min(bounds[0], x); bounds[1] = min(bounds[1], y)
            bounds[2] = max(bounds[2], x); bounds[3] = max(bounds[3], y)
        }
        for y in 0..<height {
            var run = 0
            for x in 0..<width {
                let index = y * width + x, i = index * 4
                let r = Int(pixels[i]), g = Int(pixels[i+1]), b = Int(pixels[i+2])
                if r > g + 30 && r > b + 30 {
                    include(x, y, in: &redBounds)
                    indices.append(index)
                    run += 1; rows[y] = max(rows[y], run)
                } else { run = 0 }
                let brightest = max(r, max(g, b)), darkest = min(r, min(g, b))
                if brightest < 254 && brightest - darkest <= 3 { neutral[y] += 1 }
                if b > r + 30 && b > g + 30 { include(x, y, in: &blueBounds) }
            }
        }
        return (redBounds, blueBounds, rows, neutral, indices)
    }
}
