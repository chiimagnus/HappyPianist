import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

@Test func curveAppearanceResolvesValidIndependentWrittenProperties() {
    let curve = GrandStaffCurveAppearance(
        start: ["placement": "above", "orientation": "under", "line-type": "invalid",
                "color": "#FF102030", "dash-length": "0", "bezier-x": "15"],
        end: ["placement": "below", "orientation": "over", "line-type": "dashed",
              "color": "#FF405060", "dash-length": "8", "space-length": "4",
              "bezier-y": "-12", "default-y": "30", "relative-y": "-5"])
    #expect(curve.anchorIsAbove(voice: 2))
    #expect(!curve.curveIsAbove(voice: 2))
    #expect(curve.line.lineType == .dashed)
    #expect(curve.line.argb == 0xFF102030)
    #expect(curve.line.dashLength == 0.8 && curve.line.spaceLength == 0.4)
    #expect(curve.start.controlX == 1.5 && curve.start.controlY == nil)
    #expect(curve.end.controlX == nil && curve.end.controlY == -1.2)
    #expect(curve.end.staffY(automatic: 0) == 6.5)
    for type in ScoreWrittenLineType.allCases {
        #expect(GrandStaffCurveAppearance(start: ["line-type": type.rawValue], end: [:]).line.lineType == type)
    }
    let invalid = GrandStaffCurveAppearance(start: ["color": "#invalid", "bezier-x": "nan",
        "default-y": "inf", "orientation": "invalid"], end: [:])
    let plain = GrandStaffCurveAppearance(start: [:], end: [:])
    #expect(invalid == plain)
    #expect(plain.anchorIsAbove(voice: 1) && !plain.anchorIsAbove(voice: 2))
}

@Test func writtenCurveControlsAndWavyCenterlineKeepExactEndpoints() {
    let start = CGPoint(x: 20, y: 50), end = CGPoint(x: 160, y: 60)
    let plain = GrandStaffCurveGeometry(start: start, end: end,
        startControl: nil, endControl: nil, isAbove: true, height: 1.4, spacing: 10)
    let explicit = GrandStaffCurveGeometry(start: start, end: end,
        startControl: .init(["bezier-x": "20", "bezier-y": "30"]),
        endControl: .init(["bezier-x": "-25"]), isAbove: true, height: 1.4, spacing: 10)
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
