import CoreGraphics
import Foundation
import MusicCore
@testable import PianoNotation
import Testing

private let wedgeSpacing = GrandStaffHorizontalSpacingService.Layout(
    rhythmicPositionsByTick: [0: 0, 100: 10, 200: 20, 300: 30],
    barlinePositionsByTick: [200: 19, 400: 40],
    attributePositionsByTick: [:],
    rhythmicAnchors: [
        .init(tick: 0, position: 0), .init(tick: 100, position: 10),
        .init(tick: 200, position: 20), .init(tick: 300, position: 30)
    ]
)

private func wedgeEndpoint(
    _ kind: ScoreWedgeKind, tick: Int, writtenTick: Int? = nil,
    staff: Int = 1, ordinal: Int, appearance: ScoreWedgeAppearance = .init()
) -> ScoreNotationProjection.WedgeEndpoint {
    .init(source: .init(
        sourceID: .init(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", sourceOrdinal: ordinal),
        tick: tick, writtenTick: writtenTick, kind: kind,
        scope: .init(partID: "P1", staff: staff, voice: 1), appearance: appearance
    ), staff: staff)
}

@Test func wedgeGeometryPreservesOpeningContinuationAndCrossStaffPlacement() throws {
    let start = wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0,
        appearance: .init(line: .init(style: .init(position: .init(defaultY: 18, relativeY: -2), placement: .above), lineType: .dashed), niente: true))
    let middle = wedgeEndpoint(.continue, tick: 100, staff: 2, ordinal: 1,
        appearance: .init(line: .init(lineType: .dotted), spread: 8))
    let end = wedgeEndpoint(.stop, tick: 400, staff: 2, ordinal: 2,
        appearance: .init(spread: 20))
    let segments = GrandStaffWedgeLayout.prepare(
        endpoints: [start, middle, end], pairing: .init(spans: [.init(startIndex: 0, continuationIndices: [1], stopIndex: 2)]), measures: [], spacing: wedgeSpacing
    )
    try #require(segments.count == 2)
    #expect(segments[0].startID == start.source.endpointID)
    #expect(segments[0].endID == middle.source.endpointID)
    #expect(segments[1].endID == end.source.endpointID)
    #expect(segments[0].start.spread == 0)
    #expect(segments[0].end.spread == 0.8)
    #expect(segments[1].start == segments[0].end)
    #expect(segments[1].end.spread == 2)
    #expect(segments[0].start.staffAnchor.staffNumbers == [1])
    #expect(segments[0].end.staffAnchor.staffNumbers == [2])
    #expect(abs(segments[0].start.y + 1.6) < 0.0001)
    #expect(segments[0].startNiente)
    #expect(!segments[1].startNiente && !segments[1].endNiente)
    #expect(segments[0].appearance.lineType == .dashed)
    #expect(segments[1].appearance.lineType == .dotted)
    #expect(segments[1].end.x == 40)
}

@Test(arguments: [4.0, 10.0, 20.0, 80.0])
func wedgeViewportClipsBothEdgesWithoutResettingOpening(width: Double) throws {
    let endpoints = [
        wedgeEndpoint(.diminuendoStart, tick: 0, ordinal: 0, appearance: .init(spread: 20)),
        wedgeEndpoint(.stop, tick: 400, ordinal: 1, appearance: .init(niente: true))
    ]
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [], spacing: wedgeSpacing)
    let clipped = try #require(GrandStaffWedgeLayout.visible(
        segments, spacing: wedgeSpacing, scrollPosition: 20, viewportWidth: width, activeTickRange: nil
    ).first)
    let left = max(0, 20 - width / 2)
    let right = min(40, 20 + width / 2)
    #expect(abs(clipped.start.spread - (2 * (1 - left / 40))) < 0.0001)
    #expect(abs(clipped.end.spread - (2 * (1 - right / 40))) < 0.0001)
    #expect(clipped.phase == left)
    #expect(clipped.endNiente == (right == 40))
    #expect(clipped.start.x >= 0 && clipped.end.x <= width)
}

@Test func wedgeUsesWrittenOffsetAndExplicitMeasurePositionRatherThanPlaybackTick() throws {
    let source = wedgeEndpoint(.crescendoStart, tick: 200, writtenTick: 50, ordinal: 0,
        appearance: .init(line: .init(style: .init(position: .init(defaultX: 20, relativeX: 5)))))
    let end = wedgeEndpoint(.stop, tick: 100, writtenTick: 300, ordinal: 1,
        appearance: .init(line: .init(style: .init(position: .init(relativeX: -5)))))
    let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: 400)
    let segment = try #require(GrandStaffWedgeLayout.prepare(
        endpoints: [source, end], pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [measure], spacing: wedgeSpacing
    ).first)
    #expect(segment.startTick == 50 && segment.endTick == 300)
    #expect(segment.start.x == 2.5 && segment.end.x == 29.5)
    let clipped = try #require(GrandStaffWedgeLayout.visible(
        [segment], spacing: wedgeSpacing, scrollPosition: 20, viewportWidth: 80,
        activeTickRange: 100..<200
    ).first)
    #expect(clipped.start.x == 30 && clipped.end.x == 40)
    #expect(clipped.start.spread > 0 && clipped.end.spread < segment.end.spread)
}

@Test func wedgeViewportIncludesExplicitVerticalExtents() throws {
    let endpoints = [
        wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0,
            appearance: .init(line: .init(style: .init(position: .init(defaultY: 120))))),
        wedgeEndpoint(.stop, tick: 200, ordinal: 1,
            appearance: .init(line: .init(style: .init(position: .init(defaultY: 120))), spread: 40))
    ]
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [], spacing: wedgeSpacing)
    let layout = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: 800, height: 320), items: [], wedges: segments,
        context: nil
    )
    let segment = try #require(segments.first)
    let upperY = layout.staffTopLineY(1) + layout.lineSpacing * (segment.end.y - segment.end.spread / 2)
    #expect(upperY + layout.canvasYOffset >= 0)
}

@Test(arguments: [-1.0, .nan, 1e308, 1e48])
func unrenderableSpreadUsesTheDefaultOpening(_ value: Double) throws {
    let endpoints = [
        wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0),
        wedgeEndpoint(.stop, tick: 400, ordinal: 1, appearance: .init(spread: value))
    ]
    let segment = try #require(GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [], spacing: wedgeSpacing).first)
    #expect(segment.end.spread == 1.5)
}

@Test(arguments: [1e308, 1e48, -1e48])
func unrenderableExplicitWedgePositionsDoNotExpandTheCanvasOrLoseTheSpan(_ value: Double) throws {
    let endpoints = [
        wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0, appearance: .init(line: .init(style: .init(position: .init(defaultX: value, defaultY: value, relativeX: value, relativeY: value))))),
        wedgeEndpoint(.stop, tick: 400, ordinal: 1, appearance: .init(line: .init(style: .init(position: .init(relativeY: value)))))
    ]
    let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: 400)
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [measure], spacing: wedgeSpacing)
    let segment = try #require(segments.first)
    #expect(segment.start.x == 0)
    #expect(segment.end.x == 40)
    #expect(segment.start.y == 6.2 && segment.end.y == 6.2)
    let layout = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: 800, height: 320), items: [], wedges: segments, context: nil
    )
    #expect(layout.requiredHeight.isFinite && layout.requiredHeight < 1000)
}

@Test
func reversedExplicitWedgePositionsFallBackToRhythmicAnchorsRatherThanDroppingInk() throws {
    let endpoints = [
        wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0, appearance: .init(line: .init(style: .init(position: .init(relativeX: 450))))),
        wedgeEndpoint(.continue, tick: 100, ordinal: 1, appearance: .init(line: .init(style: .init(position: .init(relativeX: -30))), spread: 10)),
        wedgeEndpoint(.stop, tick: 400, ordinal: 2, appearance: .init(line: .init(style: .init(position: .init(relativeX: -100)))))
    ]
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, continuationIndices: [1], stopIndex: 2)]), measures: [], spacing: wedgeSpacing)
    try #require(segments.count == 2)
    #expect(segments.map(\.start.x) == [0, 10])
    #expect(segments.map(\.end.x) == [10, 40])
    #expect(segments[0].end.spread == 1)
}

@Test
func wedgeZeroSpreadAndExplicitSameTickLengthRemainRepresentable() throws {
    let endpoints = [
        wedgeEndpoint(.crescendoStart, tick: 100, ordinal: 0, appearance: .init(line: .init(style: .init(position: .init(relativeX: -10))), niente: true)),
        wedgeEndpoint(.stop, tick: 100, ordinal: 1, appearance: .init(line: .init(style: .init(position: .init(relativeX: 10))), spread: 0))
    ]
    let segment = try #require(GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [], spacing: wedgeSpacing).first)
    #expect(segment.start.x == 9)
    #expect(segment.end.x == 11)
    #expect(segment.end.spread == 0)
    #expect(segment.startNiente)
}

@Test(arguments: [8.0, 14.0, 22.0], [false, true])
func wedgeVerticalDisplayLimitKeepsExtremeValidGeometryFinite(lineSpacing: Double, above: Bool) throws {
    let y = above ? 640.0 : -640.0
    let endpoints = [
        wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0, appearance: .init(line: .init(style: .init(position: .init(defaultY: y))))),
        wedgeEndpoint(.stop, tick: 400, ordinal: 1, appearance: .init(line: .init(style: .init(position: .init(defaultY: y))), spread: 640))
    ]
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, pairing: .init(spans: [.init(startIndex: 0, stopIndex: 1)]), measures: [], spacing: wedgeSpacing)
    let segment = try #require(segments.first)
    #expect(segment.start.y == (above ? -64 : 64))
    #expect(segment.end.spread == 64)
    let layout = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: 480, height: 320), lineSpacing: lineSpacing, items: [], wedges: segments, context: nil
    )
    let center = layout.staffTopLineY(1) + lineSpacing * segment.end.y + layout.canvasYOffset
    #expect(layout.requiredHeight.isFinite)
    #expect(center - 32 * lineSpacing >= 0)
    #expect(center + 32 * lineSpacing <= layout.requiredHeight)
}
