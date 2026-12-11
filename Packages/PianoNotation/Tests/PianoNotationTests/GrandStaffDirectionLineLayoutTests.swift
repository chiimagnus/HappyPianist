import MusicCore
@testable import PianoNotation
import Testing

private typealias Endpoint = ScoreDirectionLineEndpoint
private typealias Segment = GrandStaffDirectionLineSegment

private func endpoint(_ family: Endpoint.Family, _ type: String, tick: Int,
                      ordinal: Int, staff: Int = 1, attributes: [String: String] = [:]) -> Endpoint {
    .init(occurrenceID: .init(sourceID: .init(partID: "P1", sourceMeasureIndex: 1,
        sourceMeasureNumberToken: "1", sourceOrdinal: ordinal), occurrenceIndex: 0),
        elementOrdinal: 0, family: family, tick: tick, measureStartTick: 0,
        scope: .init(partID: "P1", staff: staff, voice: 1), displayStaff: staff,
        placementToken: family == .pedal ? "below" : "above",
        attributes: attributes.merging(["type": type]) { _, type in type })
}

private func segments(_ endpoints: [Endpoint]) -> [Segment] {
    let measures = [ScoreMeasureSpan(partID: "P1", measureNumber: 1, sourceMeasureIndex: 1,
        sourceMeasureNumberToken: "1", occurrenceIndex: 0, startTick: 0, endTick: 400)]
    let pairing = ScoreDirectionLinePairing(source: endpoints, performed: endpoints, measures: measures)
    let anchors = (0...4).map { GrandStaffHorizontalSpacingService.Anchor(tick: $0 * 100, position: Double($0) * 10) }
    let spacing = GrandStaffHorizontalSpacingService.Layout(
        rhythmicPositionsByTick: Dictionary(uniqueKeysWithValues: anchors.map { ($0.tick, $0.position) }),
        barlinePositionsByTick: [0: 0, 400: 40], attributePositionsByTick: [:], rhythmicAnchors: anchors)
    return GrandStaffDirectionLineLayout.prepare(pairing: pairing, marks: [], spacing: spacing)
}

@Test
func directionPedalLineNotchAndDiscontinuousEndsAreDistinctFromSigns() throws {
    let source = [
        endpoint(.pedal, "start", tick: 0, ordinal: 0, staff: 2, attributes: ["line": "yes", "color": "#FF0000"]),
        endpoint(.pedal, "change", tick: 100, ordinal: 1, staff: 2),
        endpoint(.pedal, "continue", tick: 200, ordinal: 2, staff: 2),
        endpoint(.pedal, "discontinue", tick: 300, ordinal: 3, staff: 2),
        endpoint(.pedal, "resume", tick: 350, ordinal: 4, staff: 2, attributes: ["line": "yes"]),
        endpoint(.pedal, "stop", tick: 400, ordinal: 5, staff: 2)
    ]
    let result = segments(source)
    try #require(result.count == 4)
    let first = try #require(result[0].body)
    let next = try #require(result[1].body)
    #expect(result[0].decorations.map(\.kind) == [.jog([-0.8])])
    #expect(result[1].decorations.map(\.kind) == [.notch(halfWidth: 0.45, height: -0.8)])
    #expect(result[2].decorations.isEmpty)
    #expect(result[3].decorations.map(\.kind) == [.jog([-0.8])])
    #expect(abs(first.end.x - 9.55) < 1e-8)
    #expect(abs(next.start.x - 10.45) < 1e-8)
    #expect(first.start.staffBlend == 1 && first.start.y == 6.2)
    #expect(result[0].appearance.argb == 0xFFFF0000 && result[2].appearance.argb == 0xFFFF0000)
    #expect(segments([
        endpoint(.pedal, "start", tick: 0, ordinal: 0, attributes: ["line": "no", "sign": "yes"]),
        endpoint(.pedal, "stop", tick: 200, ordinal: 1)
    ]).isEmpty)
}

@Test(arguments: ["solid", "dashed", "dotted", "wavy"])
func directionBracketStyleAndExplicitEndpointGeometry(lineType: String) throws {
    let result = segments([
        endpoint(.bracket, "start", tick: 0, ordinal: 0,
            attributes: ["line-type": lineType, "line-end": "both", "end-length": "10",
                "default-x": "20", "default-y": "30", "color": "#FF0000", "dash-length": "10", "space-length": "4"]),
        endpoint(.bracket, "continue", tick: 100, ordinal: 1,
            attributes: ["line-end": "none", "relative-y": "5"]),
        endpoint(.bracket, "stop", tick: 300, ordinal: 2, staff: 2,
            attributes: ["line-end": "arrow", "end-length": "12", "color": "#0000FF", "relative-x": "5"])
    ])
    try #require(result.count == 2)
    let a = try #require(result[0].body)
    let b = try #require(result[1].body)
    #expect(a.start.x == 2 && a.start.y == -3)
    #expect(a.end.x == 10 && a.end.y == -3.5)
    #expect(b.end.x == 30.5 && b.end.staffBlend == 1)
    #expect(result[0].appearance.lineType.rawValue == lineType)
    #expect(result[0].appearance.dashLength == 1 && result[0].appearance.spaceLength == 0.4)
    #expect(result[0].decorations.map(\.kind) == [.jog([-1, 1])])
    #expect(result[1].decorations.map(\.kind) == [.arrow(direction: 1, length: 1.2)])
    #expect(result[1].decorations.first?.argb == 0xFF0000FF)
    #expect(b.phase == 8)
    let clipped = try #require(result[1].clipped(lower: 15, upper: 20, origin: 14))
    let body = try #require(clipped.body)
    #expect(body.start.x == 1 && body.end.x == 6)
    #expect(body.phase == b.phase + 5)
    #expect(clipped.decorations.isEmpty)
    #expect(clipped.startEndpoint == result[1].startEndpoint)
    #expect(clipped.endEndpoint == result[1].endEndpoint)
}

@Test
func directionOctavesAndDashesUseContinuousDashedBodiesAndOriginalCaps() throws {
    for family in [Endpoint.Family.octaveShift, .dashes] {
        let result = segments([
            endpoint(family, family == .octaveShift ? "down" : "start", tick: 0, ordinal: 0),
            endpoint(family, "continue", tick: 100, ordinal: 1),
            endpoint(family, "stop", tick: 300, ordinal: 2)
        ])
        try #require(result.count == 2)
        #expect(result.allSatisfy { $0.appearance.lineType == .dashed })
        #expect(result[0].decorations.isEmpty)
        #expect(result[1].body?.phase == 10)
        #expect(result[1].decorations.map(\.kind) == (family == .octaveShift ? [.jog([0.8])] : []))
    }
}
