import Foundation
import ImageIO
import MusicCore
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test(arguments: ["none", "up", "down"])
func arpeggioWaveKeepsItsPeriodAndArrowOnPaperAndCanvas(direction: String) async throws {
    try PianoNotationFont.register()
    let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_STAFF_LAYOUT_EVIDENCE"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
    var arrowProfile: [Int]?
    for span in ["short", "long", "cross", "wide"] {
        let name = "wave-\(span)-\(direction)"
        let cross = span == "cross" || span == "wide"
        let spacing = span == "wide" ? 210 : 75
        let attribute = direction == "none" ? "" : " direction=\"\(direction)\""
        func note(_ pitch: String, octave: Int, upper: Bool) -> String {
            let staff = cross && !upper ? 2 : 1
            return """
            <note color="#0000FF">\(upper && !cross ? "<chord/>" : "")<pitch><step>\(pitch)</step><octave>\(octave)</octave></pitch>
            <duration>4</duration><voice>\(staff)</voice><type>whole</type><staff>\(staff)</staff>
            <notations><arpeggiate number="1" color="#FF0000"\(attribute)/></notations></note>
            """
        }
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <print><staff-layout number="2"><staff-distance>\(spacing)</staff-distance></staff-layout></print>
        <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        \(note("C", octave: cross ? 3 : 4, upper: false))
        \(cross ? "<backup><duration>4</duration></backup>" : "")
        \(note("E", octave: span == "short" ? 4 : 6, upper: true))
        </measure></part></score-partwise>
        """
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: source)
        let measures = source.measures.map(MusicXMLCoreMapping.measure)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
        let natural = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection,
            measureSpans: measures, usesWrittenPrintLayout: true))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 720, height: 600), lineSpacing: 14, prepared: natural, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0,
            writtenStaffDistances: [2: Double(spacing) / 10])
        let layout = presentation.viewportLayout
        let sign = try #require(presentation.notationLayout.marks.compactMap(\.arpeggioInk).first)
        let geometry = try #require(sign.geometry(staffBottom: {
            Double(layout.staffGeometry.header.staff($0).bottom / layout.globalUnit)
        }))
        let canvas = try notationRasterInk(presentation, exportURL: directory?.appending(path: name + "-canvas.png"))
        let bounds = try #require(canvas.redBounds)
        #expect(abs(bounds.width - geometry.bounds.width * layout.globalUnit) < 2)
        #expect(abs(bounds.height - geometry.bounds.height * layout.globalUnit) < 2)

        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: measures, attributeTimeline: timeline, title: "Arpeggio", composer: "",
            size: .init(width: 900, height: 1000), maximumPages: 1)
        let image = try #require(pages.first)
        if let directory {
            try Data(xml.utf8).write(to: directory.appending(path: name + ".musicxml"))
            let file = directory.appending(path: name + "-paper.png")
            let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
        let bitmap = try #require(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(image, in: .init(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = UnsafeRawBufferPointer(start: try #require(bitmap.data), count: image.width * image.height * 4)
        let red = notationPixelIndices(bytes, width: image.width, height: image.height, predicate: VectorPixelRedDominant)
        let extent = try #require(red.matches.bounds)
        let rows = Dictionary(grouping: red.indices) { $0 / image.width }
        #expect(rows.count == Int(extent.height), "No gaps between tiles or at the arrow")
        // Read the two five-line staves clear of the chord, including the page raster scale.
        let staffRows = (0..<image.height).filter { bytes[($0 * image.width + image.width * 3 / 4) * 4] < 210 }
        let lines = staffRows.indices.filter { $0 == 0 || staffRows[$0] > staffRows[$0 - 1] + 1 }
        try #require(lines.count == 10)
        let unit = Double(staffRows[lines[4]] - staffRows[lines[0]]) / 4
        let expectedWidth = (direction == "none" ? 0.476 : 0.940) * unit
        #expect(abs(extent.width - expectedWidth) < 2)
        let wide = rows.filter { Double($0.value.count) > 0.61 * unit }
        if direction == "none" {
            #expect(wide.isEmpty)
        } else {
            // At each depth, compare actual row widths against the same
            // direction on the shortest chord, allowing antialiasing at both edges.
            let profile = (0..<Int(unit * 1.5)).map { depth in
                let y = direction == "up" ? Int(extent.minY) + depth : Int(extent.maxY) - 1 - depth
                return rows[y]?.count ?? 0
            }
            let maximum = try #require(profile.max())
            let shoulder = try #require(profile.firstIndex(of: maximum))
            #expect(Double(shoulder) > 0.80 * unit && Double(shoulder) < 1.12 * unit)
            if let arrowProfile {
                #expect(zip(profile, arrowProfile).allSatisfy { abs($0 - $1) <= 2 })
            } else { arrowProfile = profile }
            #expect(wide.keys.allSatisfy {
                direction == "up" ? Double($0) < extent.minY + 1.3 * unit : Double($0) > extent.maxY - 1.3 * unit
            })
        }
        if span == "short" { continue }
        let centers = rows.keys.sorted().compactMap { row -> Double? in
            guard Double(row) > extent.minY + 2.3 * unit, Double(row) < extent.maxY - 2.3 * unit,
                  let points = rows[row] else { return nil }
            return Double(points.map { $0 % image.width }.reduce(0, +)) / Double(points.count)
        }
        let center = try #require(centers.max()) / 2 + (try #require(centers.min())) / 2
        let crossings = centers.indices.dropFirst().filter { centers[$0 - 1] <= center && centers[$0] > center }
        #expect(crossings.count >= 3)
        guard crossings.count >= 3, let last = crossings.last, let first = crossings.first else { continue }
        let period = Double(last - first) / Double(crossings.count - 1)
        #expect(abs(period - 1.02 * unit) < 0.8, "Measured wave period in \(name)")
    }
}
