import CoreGraphics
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
        tick: tick, writtenTick: writtenTick, kind: kind, numberToken: "1",
        scope: .init(partID: "P1", staff: staff, voice: 1), appearance: appearance
    ))
}

@Test func wedgeGeometryPreservesOpeningContinuationAndCrossStaffPlacement() throws {
    let start = wedgeEndpoint(.crescendoStart, tick: 0, ordinal: 0,
        appearance: .init(placementToken: "above", nienteToken: "yes", lineTypeToken: "dashed",
                          defaultYToken: "18", relativeYToken: "-2"))
    let middle = wedgeEndpoint(.continue, tick: 100, staff: 2, ordinal: 1,
        appearance: .init(spreadToken: "8", lineTypeToken: "dotted"))
    let end = wedgeEndpoint(.stop, tick: 400, staff: 2, ordinal: 2,
        appearance: .init(spreadToken: "20"))
    let segments = GrandStaffWedgeLayout.prepare(
        endpoints: [start, middle, end], measures: [], spacing: wedgeSpacing
    )
    try #require(segments.count == 2)
    #expect(segments[0].startID == start.source.endpointID)
    #expect(segments[0].endID == middle.source.endpointID)
    #expect(segments[1].endID == end.source.endpointID)
    #expect(segments[0].start.spread == 0)
    #expect(segments[0].end.spread == 0.8)
    #expect(segments[1].start == segments[0].end)
    #expect(segments[1].end.spread == 2)
    #expect(segments[0].start.staffBlend == 0)
    #expect(segments[0].end.staffBlend == 1)
    #expect(abs(segments[0].start.y + 1.6) < 0.0001)
    #expect(segments[0].startNiente)
    #expect(!segments[1].startNiente && !segments[1].endNiente)
    #expect(segments[0].appearance.lineTypeToken == "dashed")
    #expect(segments[1].appearance.lineTypeToken == "dotted")
    #expect(segments[1].end.x == 40)
}

@Test(arguments: [4.0, 10.0, 20.0, 80.0])
func wedgeViewportClipsBothEdgesWithoutResettingOpening(width: Double) throws {
    let endpoints = [
        wedgeEndpoint(.diminuendoStart, tick: 0, ordinal: 0, appearance: .init(spreadToken: "20")),
        wedgeEndpoint(.stop, tick: 400, ordinal: 1, appearance: .init(nienteToken: "yes"))
    ]
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, measures: [], spacing: wedgeSpacing)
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
        appearance: .init(defaultXToken: "20", relativeXToken: "5"))
    let end = wedgeEndpoint(.stop, tick: 100, writtenTick: 300, ordinal: 1,
        appearance: .init(relativeXToken: "-5"))
    let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: 400)
    let segment = try #require(GrandStaffWedgeLayout.prepare(
        endpoints: [source, end], measures: [measure], spacing: wedgeSpacing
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
            appearance: .init(defaultYToken: "120")),
        wedgeEndpoint(.stop, tick: 200, ordinal: 1,
            appearance: .init(spreadToken: "40", defaultYToken: "120"))
    ]
    let segments = GrandStaffWedgeLayout.prepare(endpoints: endpoints, measures: [], spacing: wedgeSpacing)
    let layout = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: 800, height: 320), items: [], wedges: segments,
        context: nil
    )
    let segment = try #require(segments.first)
    let upperY = layout.trebleTopLineY + layout.lineSpacing * (segment.end.y - segment.end.spread / 2)
    #expect(upperY + layout.canvasYOffset >= 0)
}
