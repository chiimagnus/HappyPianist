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

private func endingEndpoint(_ role: ScoreWrittenEndingEndpoint.Role, tick: Int, staff: Int = 1,
                            label: String = "1", style: ScoreWrittenStyle = .init(),
                            isPrinted: Bool = true, systemDisplay: ScoreSystemDisplay? = nil,
                            endLength: Double? = nil, textX: Double? = nil, textY: Double? = nil) -> ScoreWrittenEndingEndpoint {
    .init(measureOccurrenceID: endingMeasure.occurrenceID,
          barlineOrdinal: tick == 0 ? 0 : 1, elementOrdinal: 0, tick: tick,
          displayStaff: staff, role: role, label: label, style: style, isPrinted: isPrinted,
          systemDisplay: systemDisplay, endLength: endLength, textX: textX, textY: textY)
}

private func endingSegments(_ endpoints: [ScoreWrittenEndingEndpoint]) -> [GrandStaffEndingSegment] {
    precondition(endpoints.count == 2)
    return GrandStaffEndingLayout.prepare(
        pairing: .init(performedSpans: [.init(start: endpoints[0], end: endpoints[1])]),
        marks: [], spacing: endingSpacing)
}

@Test
func endingLineUsesWrittenBarlineCoordinatesAndClipsOriginalDecorations() throws {
    let start = endingEndpoint(.start, tick: 0, label: "Prima", style: .init(
        position: .init(defaultX: 10, defaultY: 40, relativeX: 5, relativeY: 5),
        color: 0x80FF0000, fontSize: .relative(.large), fontStyle: .italic),
        endLength: 10, textX: 3, textY: -2)
    let stop = endingEndpoint(.stop, tick: 400, style: .init(
        position: .init(relativeX: -2.5, relativeY: 5), color: 0xFF0000FF), endLength: 15)
    let segment = try #require(endingSegments([start, stop]).first)
    let body = try #require(segment.body)
    let label = try #require(segment.label)
    #expect(segment.span.start == start && segment.span.end == stop)
    #expect(body.start == .init(x: 1.5, staffAnchor: .init(1, atTick: 0,
        atSource: .init(measure: endingMeasure.occurrenceID)), y: -4.5))
    #expect(body.end == .init(x: 39.75, staffAnchor: .init(1, atTick: 400,
        atSource: .init(measure: endingMeasure.occurrenceID)), y: -5))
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
    for system: ScoreSystemDisplay? in [nil, .onlyTop, .alsoTop] {
        let start = endingEndpoint(.start, tick: 0, staff: 2, systemDisplay: system)
        let stop = endingEndpoint(.stop, tick: 400, staff: 2)
        let segments = endingSegments([start, stop])
        let expected: [Set<Int>] = system == nil ? [[2]] : system == .onlyTop ? [[1]] : [[1], [2]]
        #expect(segments.compactMap { $0.body?.start.staffAnchor.staffNumbers } == expected)
        #expect(segments.allSatisfy { $0.jogs.count == 2 })
    }
    for endType: ScoreWrittenEndingEndpoint.Role in [.stop, .discontinue] {
        for startPrinted in [true, false] {
            for stopPrinted in [true, false] {
                let start = endingEndpoint(.start, tick: 0, isPrinted: startPrinted)
                let stop = endingEndpoint(endType, tick: 400, isPrinted: stopPrinted)
                let segments = endingSegments([start, stop])
                if !startPrinted {
                    #expect(segments.isEmpty)
                } else {
                    let segment = try #require(segments.first)
                    #expect(segment.body != nil && segment.label != nil)
                    #expect(segment.jogs.count == (endType == .stop && stopPrinted ? 2 : 1))
                }
            }
        }
    }
    let unknown = endingSegments([
        endingEndpoint(.start, tick: 0, label: ""),
        endingEndpoint(.discontinue, tick: 400, label: "")])
    #expect(unknown.count == 1 && unknown.first?.label == nil)
}

@Test func endingLabelDefaultsRespectExplicitFontWeightReset() throws {
    func label(_ style: ScoreWrittenStyle) throws -> GrandStaffEndingSegment.Label {
        try #require(endingSegments([
            endingEndpoint(.start, tick: 0, label: "Prima", style: style),
            endingEndpoint(.stop, tick: 400)
        ]).first?.label)
    }
    let absent = try label(.init())
    let bold = try label(.init(fontWeight: .bold))
    let normal = try label(.init(fontWeight: .normal))
    let reset = try label(.init(declaredFields: [.fontWeight]))
    #expect(absent.path == bold.path)
    #expect(reset.path == normal.path)
    #expect(reset.path != bold.path)
}
