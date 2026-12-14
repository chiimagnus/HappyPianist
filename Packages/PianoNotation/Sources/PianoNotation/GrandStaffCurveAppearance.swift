import Foundation
import CoreGraphics
import SwiftUI
import MusicCore

/// Resolve the written endpoint appearance once from the declarations.
/// Position and control coordinates are global staff spaces, not glyph sizes.
struct GrandStaffCurveAppearance: Equatable, Sendable {
    struct Endpoint: Equatable, Sendable {
        let position: GrandStaffWrittenPosition?
        let controlX: Double?
        let controlY: Double?

        init(_ appearance: ScoreCurveAppearance) {
            position = GrandStaffWrittenPosition(appearance.line.style)
            controlX = GrandStaffLineStyle.staffSpaces(appearance.controlX, within: -256...256)
            controlY = GrandStaffLineStyle.staffSpaces(appearance.controlY, within: -64...64)
        }

        var hasControl: Bool { controlX != nil || controlY != nil }
        var hasWrittenVerticalGeometry: Bool {
            position?.defaultY != nil || position?.relativeY != nil || controlY != nil
        }

        func staffY(automatic: Double) -> Double {
            position?.y(automatic: automatic, origin: 4) ?? automatic
        }
    }

    let start: Endpoint
    let end: Endpoint
    let placement: ScorePlacement?
    let isOver: Bool?
    let line: GrandStaffLineStyle
    let editorialScale: Double
    let leadingEnclosure: Path
    let trailingEnclosure: Path

    init(start: ScoreCurveAppearance, end: ScoreCurveAppearance, inherited: [ScoreCurveAppearance] = [],
         editorial: GrandStaffEditorialStyle = .init(), leadingEnclosure: Path = Path(),
         trailingEnclosure: Path = Path()) {
        self.editorialScale = editorial.scale
        self.leadingEnclosure = leadingEnclosure
        self.trailingEnclosure = trailingEnclosure
        self.start = Endpoint(start)
        self.end = Endpoint(end)
        let declarations = [start, end] + inherited
        placement = declarations.compactMap { $0.line.style.placement }.first
        isOver = declarations.compactMap(\.isOver).first
        line = GrandStaffLineStyle(
            lineType: declarations.compactMap { $0.line.lineType }.first ?? .solid,
            dashLength: declarations.compactMap { GrandStaffLineStyle.dashLength($0.line.dashLength) }.first ?? 0.65,
            spaceLength: declarations.compactMap { GrandStaffLineStyle.dashLength($0.line.spaceLength) }.first ?? 0.45,
            argb: declarations.compactMap { $0.line.style.color }.first
        )
    }

    func anchorIsAbove(voice: Int) -> Bool {
        if let placement { return placement == .above }
        return isOver ?? !voice.isMultiple(of: 2)
    }

    func curveIsAbove(voice: Int) -> Bool { isOver ?? anchorIsAbove(voice: voice) }
}

/// Cubic controls use the source offsets when supplied. Missing coordinates
/// inherit the equivalent controls of the ordinary quadratic curve.
struct GrandStaffCurveGeometry {
    let start: CGPoint
    let end: CGPoint
    let quadraticControl: CGPoint
    let control1: CGPoint
    let control2: CGPoint
    let usesCubic: Bool

    init(start: CGPoint, end: CGPoint, startControl: GrandStaffCurveAppearance.Endpoint?,
         endControl: GrandStaffCurveAppearance.Endpoint?, isAbove: Bool, height: CGFloat, spacing: CGFloat) {
        self.start = start
        self.end = end
        let q = CGPoint(x: (start.x + end.x) / 2,
            y: (isAbove ? min(start.y, end.y) : max(start.y, end.y)) + (isAbove ? -1 : 1) * spacing * height)
        quadraticControl = q
        let a = CGPoint(x: start.x + (q.x - start.x) * 2 / 3,
                        y: start.y + (q.y - start.y) * 2 / 3)
        let b = CGPoint(x: end.x + (q.x - end.x) * 2 / 3,
                        y: end.y + (q.y - end.y) * 2 / 3)
        control1 = CGPoint(x: startControl?.controlX.map { start.x + $0 * spacing } ?? a.x,
                          y: startControl?.controlY.map { start.y - $0 * spacing } ?? a.y)
        control2 = CGPoint(x: endControl?.controlX.map { end.x + $0 * spacing } ?? b.x,
                          y: endControl?.controlY.map { end.y - $0 * spacing } ?? b.y)
        usesCubic = startControl?.hasControl == true || endControl?.hasControl == true
    }

    init(start: CGPoint, end: CGPoint, quadraticControl: CGPoint) {
        self.start = start
        self.end = end
        self.quadraticControl = quadraticControl
        self.control1 = CGPoint(x: start.x + (quadraticControl.x - start.x) * 2 / 3,
                                y: start.y + (quadraticControl.y - start.y) * 2 / 3)
        self.control2 = CGPoint(x: end.x + (quadraticControl.x - end.x) * 2 / 3,
                                y: end.y + (quadraticControl.y - end.y) * 2 / 3)
        self.usesCubic = false
    }

    func point(at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(x: a * start.x + b * control1.x + c * control2.x + d * end.x,
                       y: a * start.y + b * control1.y + c * control2.y + d * end.y)
    }

    /// Follow the curved centerline at staff-space wavelength, rather than
    /// substituting a dashed curve or repeatedly drawing a horizontal glyph.
    func wavePoints(spacing: CGFloat) -> [CGPoint] {
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }
        let length = distance(start, control1) + distance(control1, control2) + distance(control2, end)
        guard spacing.isFinite, spacing > 0, length.isFinite else { return [] }
        // Bound the existing sampling budget before conversion to native Int.
        // Finite authored endpoints can exceed Int even though a clipped path is usable.
        let count = Int(max(8, min(8192, ceil(length / (spacing * 0.08)))))
        var result = [start]
        result.reserveCapacity(count + 1)
        var previous = start
        var travelled: CGFloat = 0
        for i in 1..<count {
            let t = CGFloat(i) / CGFloat(count)
            let p = point(at: t)
            travelled += distance(previous, p)
            let next = point(at: CGFloat(i + 1) / CGFloat(count))
            let dx = next.x - previous.x, dy = next.y - previous.y
            let tangentLength = hypot(dx, dy)
            if tangentLength > 0 {
                let envelope = min(1, min(travelled, distance(p, end)) / (spacing * 0.3))
                let wave = sin(travelled * 2 * .pi / (spacing * 0.8)) * spacing * 0.12 * envelope
                result.append(CGPoint(x: p.x - dy / tangentLength * wave,
                                      y: p.y + dx / tangentLength * wave))
            } else {
                result.append(p)
            }
            previous = p
        }
        result.append(end)
        return result
    }
}

extension GrandStaffCurveGeometry {
    func outline(points: [CGPoint], tip: CGFloat, middle: CGFloat,
                 leadingContinuation: Bool, trailingContinuation: Bool) -> CGPath {
        let result = CGMutablePath()
        guard points.count > 1 else { return result }
        var upper: [CGPoint] = [], lower: [CGPoint] = []
        for (index, point) in points.enumerated() {
            let t = CGFloat(index) / CGFloat(points.count - 1)
            let position = (leadingContinuation ? 0.5 : 0) +
                t * ((trailingContinuation ? 0.5 : 1) - (leadingContinuation ? 0.5 : 0))
            let half = (tip + (middle - tip) * sin(.pi * position)) / 2
            let a = points[max(0, index - 1)], b = points[min(points.count - 1, index + 1)]
            let length = hypot(b.x - a.x, b.y - a.y)
            guard length > 0 else { continue }
            let dx = -(b.y - a.y) / length * half
            let dy = (b.x - a.x) / length * half
            upper.append(CGPoint(x: point.x + dx, y: point.y + dy))
            lower.append(CGPoint(x: point.x - dx, y: point.y - dy))
        }
        if let first = upper.first {
            result.move(to: first)
            for point in upper.dropFirst() { result.addLine(to: point) }
            for point in lower.reversed() { result.addLine(to: point) }
            result.closeSubpath()
        }
        return result
    }
}
