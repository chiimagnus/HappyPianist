import MusicCore
@testable import PianoNotation
import Testing

private let endingMeasure = ScoreMeasureSpan(partID: "P1", measureNumber: 1,
    sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", occurrenceIndex: 0,
    startTick: 0, endTick: 400)

private let endingSpacing = GrandStaffHorizontalSpacingService.Layout(
    rhythmicPositionsByTick: [0: 1, 100: 11, 200: 21, 300: 31, 400: 41],
    barlinePositionsByTick: [0: 0, 400: 40], attributePositionsByTick: [:],
    rhythmicAnchors: (0...4).map { .init(tick: $0 * 100, position: Double($0) * 10 + 1) })

private func endingEndpoint(_ type: String, tick: Int, staff: Int = 1,
                            text: String = "", attributes: [String: String] = [:]) -> ScoreWrittenEndingEndpoint {
    .init(measureOccurrenceID: endingMeasure.occurrenceID,
          barlineOrdinal: tick == 0 ? 0 : 1, elementOrdinal: 0, tick: tick,
          displayStaff: staff, text: text,
          attributes: ["type": type, "number": "1"].merging(attributes) { _, new in new })
}

private func endingSegments(_ endpoints: [ScoreWrittenEndingEndpoint]) -> [GrandStaffEndingSegment] {
    GrandStaffEndingLayout.prepare(
        pairing: .init(source: endpoints, performed: endpoints, measures: [endingMeasure]),
        marks: [], spacing: endingSpacing)
}

@Test
func endingLineUsesWrittenBarlineCoordinatesAndClipsOriginalDecorations() throws {
    let start = endingEndpoint("start", tick: 0, text: "Prima", attributes: [
        "default-x": "10", "relative-x": "5", "default-y": "40", "relative-y": "5",
        "end-length": "10", "text-x": "3", "text-y": "-2", "color": "#80FF0000",
        "font-size": "large", "font-style": "italic"])
    let stop = endingEndpoint("stop", tick: 400, attributes: [
        "relative-x": "-2.5", "relative-y": "5", "end-length": "15", "color": "#0000FF"])
    let segment = try #require(endingSegments([start, stop]).first)
    let body = try #require(segment.body)
    let label = try #require(segment.label)
    #expect(segment.span.start == start && segment.span.end == stop)
    #expect(body.start == .init(x: 1.5, staffBlend: 0, y: -4.5))
    #expect(body.end == .init(x: 39.75, staffBlend: 0, y: -5))
    #expect(segment.argb == 0x80FF0000)
    #expect(segment.jogs.map(\.length) == [1, 1.5])
    #expect(segment.jogs.map(\.argb) == [0x80FF0000, 0xFF0000FF])
    #expect(label.anchor.x == 1.8)
    #expect(label.anchor.y == -4.3)
    #expect(!label.path.isEmpty)

    let middle = try #require(segment.clipped(lower: 10, upper: 20, origin: 10))
    #expect(middle.body?.start.x == 0 && middle.body?.end.x == 10)
    #expect(middle.span == segment.span)
    #expect(middle.jogs.isEmpty && middle.label == nil)
    let left = try #require(segment.clipped(lower: 0, upper: 10, origin: 0))
    #expect(left.jogs.count == 1 && left.label == label)
    let right = try #require(segment.clipped(lower: 30, upper: 40, origin: 30))
    #expect(right.jogs.map(\.argb) == [0xFF0000FF] && right.label == nil)
    #expect(segment.clipped(lower: 50, upper: 60, origin: 50) == nil)

    let active = GrandStaffEndingLayout.visible([segment], spacing: endingSpacing,
        scrollPosition: 20, viewportWidth: 40, activeTickRange: 100..<300)
    let activeBody = try #require(active.first?.body)
    #expect(activeBody.start.x == 11 && activeBody.end.x == 31)
    #expect(active.first?.jogs.isEmpty == true && active.first?.label == nil)
}

@Test
func endingVisibilityAndSystemRelationAffectOnlyTheirOwnInk() throws {
    for system in ["none", "only-top", "also-top"] {
        let start = endingEndpoint("start", tick: 0, staff: 2, attributes: ["system": system])
        let stop = endingEndpoint("stop", tick: 400, staff: 2)
        let segments = endingSegments([start, stop])
        let expected: [Double] = system == "none" ? [1] : system == "only-top" ? [0] : [0, 1]
        #expect(segments.compactMap { $0.body?.start.staffBlend } == expected)
        #expect(segments.allSatisfy { $0.jogs.count == 2 })
    }
    for endType in ["stop", "discontinue"] {
        for startPrinted in ["yes", "no"] {
            for stopPrinted in ["yes", "no"] {
                let start = endingEndpoint("start", tick: 0, attributes: ["print-object": startPrinted])
                let stop = endingEndpoint(endType, tick: 400, attributes: ["print-object": stopPrinted])
                let segments = endingSegments([start, stop])
                if startPrinted == "no" {
                    #expect(segments.isEmpty)
                } else {
                    let segment = try #require(segments.first)
                    #expect(segment.body != nil && segment.label != nil)
                    #expect(segment.jogs.count == (endType == "stop" && stopPrinted == "yes" ? 2 : 1))
                }
            }
        }
    }
    #expect(endingSegments([endingEndpoint("start", tick: 0)]).isEmpty)
    let unknown = endingSegments([
        endingEndpoint("start", tick: 0, attributes: ["number": " "]),
        endingEndpoint("discontinue", tick: 400, attributes: ["number": ""])])
    #expect(unknown.count == 1 && unknown.first?.label == nil)
}
