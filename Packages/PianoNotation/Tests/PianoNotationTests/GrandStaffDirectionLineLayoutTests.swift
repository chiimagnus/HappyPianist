import MusicCore
@testable import PianoNotation
import Testing

private typealias Endpoint = ScoreDirectionLineEndpoint
private typealias Segment = GrandStaffDirectionLineSegment

private func endpoint(_ family: Endpoint.Family, _ role: Endpoint.Role, tick: Int,
                      ordinal: Int, elementOrdinal: Int = 0, staff: Int = 1, appearance: ScoreLineAppearance = .init(),
                      pedalAction: Endpoint.PedalAction? = nil, printsLine: Bool? = nil,
                      lineEnd: Endpoint.LineEnd? = nil, endLength: Double? = nil,
                      octaveDirection: ScoreWrittenPointMark.OctaveDirection? = nil) -> Endpoint {
    let inherited = ScoreWrittenStyle(placement: family == .pedal ? .below : .above)
    return .init(occurrenceID: .init(sourceID: .init(partID: "P1", sourceMeasureIndex: 1,
        sourceMeasureNumberToken: "1", sourceOrdinal: ordinal), occurrenceIndex: 0),
        elementOrdinal: elementOrdinal, family: family, role: role, tick: tick, measureStartTick: 0,
        scope: .init(partID: "P1", staff: staff, voice: 1), displayStaff: staff,
        appearance: .init(style: inherited.merging(appearance.style), lineType: appearance.lineType,
            dashLength: appearance.dashLength, spaceLength: appearance.spaceLength,
            declaredFields: appearance.declaredFields),
        pedalAction: pedalAction, octaveDirection: octaveDirection, printsLine: printsLine,
        lineEnd: lineEnd, endLength: endLength)
}

private func segments(_ endpoints: [Endpoint], marks: [GrandStaffNotationMark] = [], ranges: [Range<Int>]? = nil) -> [Segment] {
    let spans = (ranges ?? [endpoints.startIndex..<endpoints.endIndex]).map {
        ScoreDirectionLinePairing.Span(endpoints: Array(endpoints[$0]))
    }
    let pairing = ScoreDirectionLinePairing(performedSpans: spans)
    let anchors = (0...4).map { GrandStaffHorizontalSpacingService.Anchor(tick: $0 * 100, position: Double($0) * 10) }
    let spacing = GrandStaffHorizontalSpacingService.Layout(
        rhythmicPositionsByTick: Dictionary(uniqueKeysWithValues: anchors.map { ($0.tick, $0.position) }),
        barlinePositionsByTick: [0: 0, 400: 40], attributePositionsByTick: [:], rhythmicAnchors: anchors)
    return GrandStaffDirectionLineLayout.prepare(pairing: pairing, marks: marks, spacing: spacing)
}

@Test
func directionPedalLineNotchAndDiscontinuousEndsAreDistinctFromSigns() throws {
    let source = [
        endpoint(.pedal, .start, tick: 0, ordinal: 0, staff: 2,
            appearance: .init(style: .init(color: 0xFFFF0000)), pedalAction: .start, printsLine: true),
        endpoint(.pedal, .continuation, tick: 100, ordinal: 1, staff: 2, pedalAction: .change),
        endpoint(.pedal, .continuation, tick: 200, ordinal: 2, staff: 2, pedalAction: .continuation),
        endpoint(.pedal, .stop, tick: 300, ordinal: 3, staff: 2, pedalAction: .discontinue),
        endpoint(.pedal, .start, tick: 350, ordinal: 4, staff: 2, pedalAction: .resume, printsLine: true),
        endpoint(.pedal, .stop, tick: 400, ordinal: 5, staff: 2, pedalAction: .stop)
    ]
    let result = segments(source, ranges: [0..<4, 4..<6])
    try #require(result.count == 4)
    let first = try #require(result[0].body)
    let next = try #require(result[1].body)
    #expect(result[0].decorations.map(\.kind) == [.jog([-0.8])])
    #expect(result[1].decorations.map(\.kind) == [.notch(halfWidth: 0.45, height: -0.8)])
    #expect(result[2].decorations.isEmpty)
    #expect(result[3].decorations.map(\.kind) == [.jog([-0.8])])
    #expect(abs(first.end.x - 9.55) < 1e-8)
    #expect(abs(next.start.x - 10.45) < 1e-8)
    #expect(first.start.staffAnchor.staffNumbers == [2] && first.start.y == 6.2)
    #expect(result[0].appearance.argb == 0xFFFF0000 && result[2].appearance.argb == 0xFFFF0000)
    #expect(segments([
        endpoint(.pedal, .start, tick: 0, ordinal: 0, pedalAction: .start, printsLine: false),
        endpoint(.pedal, .stop, tick: 200, ordinal: 1, pedalAction: .stop)
    ]).isEmpty)
}

@Test(arguments: ScoreWrittenLineType.allCases)
func directionBracketStyleAndExplicitEndpointGeometry(lineType: ScoreWrittenLineType) throws {
    let result = segments([
        endpoint(.bracket, .start, tick: 0, ordinal: 0,
            appearance: .init(style: .init(position: .init(defaultX: 20, defaultY: 30), color: 0xFFFF0000),
                lineType: lineType, dashLength: 10, spaceLength: 4), lineEnd: .both, endLength: 10),
        endpoint(.bracket, .continuation, tick: 100, ordinal: 1,
            appearance: .init(style: .init(position: .init(relativeY: 5))), lineEnd: Endpoint.LineEnd.none),
        endpoint(.bracket, .stop, tick: 300, ordinal: 2, staff: 2,
            appearance: .init(style: .init(position: .init(relativeX: 5), color: 0xFF0000FF)),
            lineEnd: .arrow, endLength: 12)
    ])
    try #require(result.count == 2)
    let a = try #require(result[0].body)
    let b = try #require(result[1].body)
    #expect(a.start.x == 2 && a.start.y == -3)
    #expect(a.end.x == 10 && a.end.y == -3.5)
    #expect(b.end.x == 30.5 && b.end.staffAnchor.staffNumbers == [2])
    #expect(result[0].appearance.lineType == lineType)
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
            endpoint(family, .start, tick: 0, ordinal: 0,
                octaveDirection: family == .octaveShift ? .down : nil),
            endpoint(family, .continuation, tick: 100, ordinal: 1),
            endpoint(family, .stop, tick: 300, ordinal: 2)
        ])
        try #require(result.count == 2)
        #expect(result.allSatisfy { $0.appearance.lineType == .dashed })
        #expect(result[0].decorations.isEmpty)
        #expect(result[1].body?.phase == 10)
        #expect(result[1].decorations.map(\.kind) == (family == .octaveShift ? [.jog([0.8])] : []))
    }
}

private func measuredMark(_ endpoint: Endpoint, elementOrdinal: Int? = nil,
                          tick: Int? = nil, staff: Int? = nil,
                          kind: GrandStaffNotationMark.Kind, runs: [ScoreWrittenPointMark.Run],
                          style: ScoreWrittenStyle = .init(),
                          rightOffset: Double = 0, referenceLeft: Double = 0) throws -> GrandStaffNotationMark {
    let source = ScoreWrittenPointMark(owner: .direction(endpoint.occurrenceID),
        sourceElementOrdinal: elementOrdinal ?? endpoint.elementOrdinal,
        horizontalOriginTick: 0, style: style, runs: runs)
    let ink = try #require(GrandStaffPointInk.make(source: source, kind: kind))
    return .init(id: "measured-\(source.sourceElementOrdinal)", tick: tick ?? endpoint.tick,
        xPosition: 0, staffNumber: staff ?? endpoint.displayStaff, voice: 1, kind: kind, text: nil,
        placement: .above, collisionLevel: 0, minimumStaffStep: nil, maximumStaffStep: nil,
        rightOffsetStaffSpaces: rightOffset, pointReferenceLeft: referenceLeft, pointInk: ink)
}

@Test(arguments: [Endpoint.Family.bracket, .dashes])
func directionLinesLinkTheLastMeasuredWordInTheirActualStaffAndTick(family: ScoreDirectionLineEndpoint.Family) throws {
    let first = endpoint(family, .start, tick: 100, ordinal: 0, elementOrdinal: 2)
    let last = endpoint(family, .stop, tick: 300, ordinal: 1, staff: 2)
    let earlier = try measuredMark(first, elementOrdinal: 0, kind: .text, runs: [.text("poco")])
    let chosen = try measuredMark(first, elementOrdinal: 1, kind: .rehearsal, runs: [.text("dolce")],
        style: .init(position: .init(defaultY: 30, relativeX: 10)), rightOffset: 0.5)
    let later = try measuredMark(first, elementOrdinal: 3, kind: .text, runs: [.text("later")])
    let otherStaff = try measuredMark(first, elementOrdinal: 1, staff: 2, kind: .text, runs: [.text("lower staff")])
    let otherTick = try measuredMark(first, elementOrdinal: 1, tick: 200, kind: .text, runs: [.text("later tick")])
    let result = segments([first, last], marks: [earlier, chosen, later, otherStaff, otherTick])
    let segment = try #require(result.first)
    let body = try #require(segment.body)
    let chosenInk = try #require(chosen.pointInk)
    #expect(result.count == 1)
    #expect(abs(body.start.x - (11.5 + chosenInk.bounds.maxX + 0.25)) < 1e-8)
    #expect(body.start.y == -3 && body.end.y == -3)
    #expect(body.start.staffAnchor.staffNumbers == [1] && body.end.staffAnchor.staffNumbers == [2])
    #expect(body.end.x == 30)
    #expect(segment.startEndpoint == first && segment.endEndpoint == last)
    #expect(segment.decorations.isEmpty)
}

@Test(arguments: [Endpoint.Family.octaveShift, .pedal])
func directionLinesUseMeasuredPointBoundsAndCrossStaffEndpoints(family: ScoreDirectionLineEndpoint.Family) throws {
    let first = endpoint(family, .start, tick: 100, ordinal: 0,
        pedalAction: family == .pedal ? .start : nil, printsLine: true,
        octaveDirection: family == .octaveShift ? .down : nil)
    let last = endpoint(family, .stop, tick: 300, ordinal: 1, staff: 2,
        pedalAction: family == .pedal ? .stop : nil)
    let startRun: ScoreWrittenPointMark.Run = family == .pedal ? .symbol("keyboardPedalPed")
        : .octaveShift(size: 8, direction: .down, continuation: false)
    let stopRun: ScoreWrittenPointMark.Run = family == .pedal ? .symbol("keyboardPedalUp")
        : .octaveShift(size: 8, direction: .down, continuation: true)
    let start = try measuredMark(first, kind: family == .pedal ? .pedalStart : .symbol, runs: [startRun],
        style: .init(position: .init(defaultX: 20, defaultY: 40, relativeX: 5, relativeY: 5)),
        referenceLeft: 0.3)
    let stop = try measuredMark(last, kind: family == .pedal ? .pedalStop : .symbol, runs: [stopRun],
        style: .init(position: .init(defaultY: 20, relativeX: -5)))
    let result = segments([first, last], marks: [start, stop])
    let segment = try #require(result.first)
    let body = try #require(segment.body)
    let startInk = try #require(start.pointInk)
    let stopInk = try #require(stop.pointInk)
    let left = 2.8 + max(0, startInk.bounds.maxX) + 0.25
    let right = 29.5 + min(0, stopInk.bounds.minX) - 0.25
    #expect(result.count == 1)
    #expect(abs(body.start.x - left) < 1e-8 && abs(body.end.x - right) < 1e-8)
    #expect(abs(Double(body.start.staffAnchor.y { $0.staff == 1 ? 0 : 1 }) - (left - 2.8) / 26.7) < 1e-8)
    #expect(abs(Double(body.end.staffAnchor.y { $0.staff == 1 ? 0 : 1 }) - (right - 2.8) / 26.7) < 1e-8)
    #expect(abs(body.start.y - (-4.5 + 2.5 * Double(body.start.staffAnchor.y { $0.staff == 1 ? 0 : 1 }))) < 1e-8)
    #expect(abs(body.end.y - (-4.5 + 2.5 * Double(body.end.staffAnchor.y { $0.staff == 1 ? 0 : 1 }))) < 1e-8)
    #expect(segment.startEndpoint == first && segment.endEndpoint == last)
    if family == .pedal {
        #expect(segment.decorations.isEmpty)
    } else {
        #expect(segment.decorations.map(\.kind) == [.jog([0.8])])
        #expect(segment.decorations.first?.anchor == .init(x: 29.5, staffAnchor: .init(2, atTick: 300), y: -2))
    }
}
