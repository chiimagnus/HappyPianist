import CryptoKit
import Foundation
import ImageIO
import MusicCore
import MusicXML
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
private struct PointCoordinatePaperSnapshot {
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let image: CGImage
    let red: CGRect
    let blue: CGRect
    let rows: [Double]
    let hash: String

    init(_ xml: String) async throws {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        plan = makeTestScorePerformancePlan(from: performed)
        projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: performed.measures.map(MusicXMLCoreMapping.measure),
            attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(performed),
            title: "Point coordinates", composer: "", size: .init(width: 1200, height: 1400), maximumPages: 1)
        let renderedImage = try #require(pages.first)
        image = renderedImage
        let bitmap = try #require(CGContext(data: nil, width: renderedImage.width, height: renderedImage.height,
            bitsPerComponent: 8, bytesPerRow: renderedImage.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(renderedImage, in: CGRect(x: 0, y: 0, width: renderedImage.width, height: renderedImage.height))
        let raw = try #require(bitmap.data)
        let pixels = UnsafeRawBufferPointer(start: raw, count: renderedImage.width * renderedImage.height * 4)
        func coloredBounds(red: Bool) -> CGRect? {
            var x0 = renderedImage.width, y0 = renderedImage.height, x1 = -1, y1 = -1
            for i in stride(from: 0, to: pixels.count, by: 4) {
                let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                guard red ? r > g + 20 && r > b + 20 : b > r + 20 && b > g + 20 else { continue }
                let x = i / 4 % renderedImage.width, y = i / 4 / renderedImage.width
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
            return x1 >= x0 ? .init(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1) : nil
        }
        red = try #require(coloredBounds(red: true))
        blue = try #require(coloredBounds(red: false))
        // The single note occupies the middle of the system; sample clear staff
        // pixels to its right so colored note/mark ink cannot hide a line.
        let columns = [0.70, 0.75, 0.80, 0.85].map { Int(Double(renderedImage.width) * $0) }
        var groups: [[Int]] = []
        for y in 0..<renderedImage.height where columns.allSatisfy({ x in
            let i = (y * renderedImage.width + x) * 4
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            return abs(r - g) <= 3 && abs(g - b) <= 3 && r < 235
        }) {
            if groups.last?.last == y - 1 { groups[groups.count - 1].append(y) }
            else { groups.append([y]) }
        }
        rows = groups.map { Double($0.reduce(0, +)) / Double($0.count) }
        hash = SHA256.hash(data: Data(pixels)).map { String(format: "%02x", $0) }.joined()
    }

    func unit(staff: Int) throws -> Double {
        #expect(rows.count == 10, "Find actual paper staff lines before using them as the scale oracle")
        let index = staff == 1 ? 5 : 0 // The other staff is explicitly at the global 100% size.
        let a = try #require(rows.indices.contains(index) ? rows[index] : nil)
        let b = try #require(rows.indices.contains(index + 1) ? rows[index + 1] : nil)
        return b - a
    }

    func save(_ name: String) throws {
        guard let root = ProcessInfo.processInfo.environment["HAPPYPIANIST_POINT_COORDINATE_EVIDENCE"] else { return }
        let folder = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = try #require(CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + ".png") as CFURL,
            "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        #expect(CGImageDestinationFinalize(output))
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath(timewise: Bool, staff: Int) async throws {
    for size in [50, 100, 150] {
        for kind in ["staccato", "breath", "turn", "mordent", "accidental", "auxiliary", "curlew",
                     "fingering", "substitution", "words", "tempo", "dynamics", "pedal", "octave", "doit"] {
            func snapshot(_ shift: Int) async throws -> PointCoordinatePaperSnapshot {
                try await .init(PointCoordinateFixture.xml(kind: kind, timewise: timewise, staff: staff,
                    notationSize: size, attributes: "relative-x=\"\(shift)\" relative-y=\"\(shift)\""))
            }
            let base = try await snapshot(0), moved = try await snapshot(10)
            #expect(base.plan.noteEvents == moved.plan.noteEvents)
            #expect(base.plan.tempoEvents == moved.plan.tempoEvents)
            #expect(base.plan.controllerEvents == moved.plan.controllerEvents)
            #expect(base.projection.sourceNotes.map(\.id) == moved.projection.sourceNotes.map(\.id))
            #expect(base.projection.performedOccurrences.map(\.id) == moved.projection.performedOccurrences.map(\.id))
            let unit = try base.unit(staff: staff)
            let dx = (moved.red.midX - moved.blue.midX) - (base.red.midX - base.blue.midX)
            let dy = (moved.red.midY - moved.blue.midY) - (base.red.midY - base.blue.midY)
            #expect(abs(dx - unit) <= 1.1, "\(kind)/\(size): actual paper dx \(dx), observed global staff space \(unit)")
            #expect(abs(dy + unit) <= 1.1, "\(kind)/\(size): actual paper dy \(dy), observed global staff space \(unit)")
            #expect(moved.red.minY > 0 && moved.red.maxY < CGFloat(moved.image.height))
            if !timewise, staff == 1 {
                try base.save("paper-\(kind)-\(size)-base")
                try moved.save("paper-\(kind)-\(size)-relative10")
            }
        }
    }
}
