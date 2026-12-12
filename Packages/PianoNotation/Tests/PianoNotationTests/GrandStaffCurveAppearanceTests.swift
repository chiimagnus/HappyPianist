import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

@Test func curveAppearanceResolvesValidIndependentWrittenProperties() {
    let curve = GrandStaffCurveAppearance(
        start: .init(line: .init(style: .init(color: 0xFF102030, placement: .above), dashLength: 0),
            isOver: false, controlX: 15),
        end: .init(line: .init(style: .init(position: .init(defaultY: 30, relativeY: -5),
            color: 0xFF405060, placement: .below), lineType: .dashed, dashLength: 8, spaceLength: 4),
            isOver: true, controlY: -12))
    #expect(curve.anchorIsAbove(voice: 2))
    #expect(!curve.curveIsAbove(voice: 2))
    #expect(curve.line.lineType == .dashed)
    #expect(curve.line.argb == 0xFF102030)
    #expect(curve.line.dashLength == 0.8 && curve.line.spaceLength == 0.4)
    #expect(curve.start.controlX == 1.5 && curve.start.controlY == nil)
    #expect(curve.end.controlX == nil && curve.end.controlY == -1.2)
    #expect(curve.end.staffY(automatic: 0) == 6.5)
    for type in ScoreWrittenLineType.allCases {
        #expect(GrandStaffCurveAppearance(start: .init(line: .init(lineType: type)), end: .init()).line.lineType == type)
    }
    let invalid = GrandStaffCurveAppearance(start: .init(line: .init(style: .init(position: .init(defaultY: .infinity))), controlX: .nan), end: .init())
    let plain = GrandStaffCurveAppearance(start: .init(), end: .init())
    #expect(invalid == plain)
    #expect(plain.anchorIsAbove(voice: 1) && !plain.anchorIsAbove(voice: 2))
}

@Test func writtenCurveControlsAndWavyCenterlineKeepExactEndpoints() {
    let start = CGPoint(x: 20, y: 50), end = CGPoint(x: 160, y: 60)
    let plain = GrandStaffCurveGeometry(start: start, end: end,
        startControl: nil, endControl: nil, isAbove: true, height: 1.4, spacing: 10)
    let explicit = GrandStaffCurveGeometry(start: start, end: end,
        startControl: .init(.init(controlX: 20, controlY: 30)),
        endControl: .init(.init(controlX: -25)), isAbove: true, height: 1.4, spacing: 10)
    #expect(!plain.usesCubic && explicit.usesCubic)
    #expect(explicit.control1 == CGPoint(x: 40, y: 20))
    #expect(explicit.control2.x == 135 && explicit.control2.y == plain.control2.y)
    #expect(explicit.point(at: 0) == start && explicit.point(at: 1) == end)
    #expect(explicit.point(at: 0.5) != plain.point(at: 0.5))
    let wave = explicit.wavePoints(spacing: 10)
    #expect(wave.first == start && wave.last == end)
    #expect(wave.count > 100 && wave.count <= 8193)
    var deviation = 0.0
    for (index, point) in wave.enumerated() {
        let center = explicit.point(at: CGFloat(index) / CGFloat(wave.count - 1))
        let distance = hypot(point.x - center.x, point.y - center.y)
        #expect(distance <= 1.200001)
        deviation = max(deviation, distance)
    }
    #expect(deviation > 1)
}
