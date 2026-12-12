import Foundation
import MusicCore
import SwiftUI

/// Coordinates are expressed in staff spaces. Y is relative to the interpolated
/// top staff line, and spread is the full opening, not a half-width.
struct GrandStaffWedgeSegment: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let x: Double
        let staffBlend: Double
        let y: Double
        let spread: Double

        func interpolated(to other: Self, fraction: Double, x: Double) -> Self {
            Self(
                x: x,
                staffBlend: staffBlend + (other.staffBlend - staffBlend) * fraction,
                y: y + (other.y - y) * fraction,
                spread: spread + (other.spread - spread) * fraction
            )
        }
    }

    let startID: ScoreWedgeEndpointID?
    let endID: ScoreWedgeEndpointID?
    let startTick: Int
    let endTick: Int
    let start: Point
    let end: Point
    let startNiente: Bool
    let endNiente: Bool
    let appearance: GrandStaffLineStyle
    /// Distance already clipped from the beginning of the segment, in staff spaces.
    let phase: Double
    var editorialScale: Double = 1
    var leadingEnclosure: Path = .init()
    var trailingEnclosure: Path = .init()

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        let a = max(start.x, lower)
        let b = min(end.x, upper)
        guard a < b, end.x > start.x else { return nil }
        let length = end.x - start.x
        return Self(
            startID: startID, endID: endID, startTick: startTick, endTick: endTick,
            start: start.interpolated(to: end, fraction: (a - start.x) / length, x: a - origin),
            end: start.interpolated(to: end, fraction: (b - start.x) / length, x: b - origin),
            startNiente: startNiente && a == start.x,
            endNiente: endNiente && b == end.x,
            appearance: appearance, phase: phase + a - start.x,
            editorialScale: editorialScale,
            leadingEnclosure: a == start.x ? leadingEnclosure : Path(),
            trailingEnclosure: b == end.x ? trailingEnclosure : Path()
        )
    }
}

struct GrandStaffWedgeLayout {
    static func prepare(
        endpoints: [ScoreNotationProjection.WedgeEndpoint],
        measures: [ScoreMeasureSpan],
        spacing: GrandStaffHorizontalSpacingService.Layout,
        staffLayout: ScoreStaffLayout = .init(), metrics: GrandStaffEngravingMetrics = .init()
    ) -> [GrandStaffWedgeSegment] {
        let events = endpoints.map(\.source)
        let pairing = ScoreWedgePairing(events: events)
        let measuresBySource = Dictionary(grouping: measures, by: \.sourceMeasureID)
        let horizontalLimit = 256 + max(
            spacing.rhythmicPositionsByTick.values.max() ?? 0,
            spacing.barlinePositionsByTick.values.max() ?? 0
        )

        func xPosition(_ event: ScoreWedgeEvent) -> Double {
            let appearance = event.appearance
            var x = position(at: event.writtenTick, spacing: spacing)
            if let defaultX = GrandStaffLineStyle.staffSpaces(appearance.defaultXToken, within: -horizontalLimit...horizontalLimit),
               let source = event.sourceID {
                let id = ScoreSourceMeasureID(
                    partID: source.partID, sourceMeasureIndex: source.sourceMeasureIndex,
                    sourceNumberToken: source.sourceMeasureNumberToken
                )
                if let candidates = measuresBySource[id],
                   let measure = candidates.first(where: { $0.occurrenceIndex == event.performedOccurrenceIndex })
                    ?? (candidates.count == 1 ? candidates.first : nil) {
                    x = spacing.barlinePositionsByTick[measure.startTick]
                        ?? position(at: measure.startTick, spacing: spacing)
                    x += defaultX
                }
            }
            return x + (GrandStaffLineStyle.staffSpaces(appearance.relativeXToken, within: -horizontalLimit...horizontalLimit) ?? 0)
        }

        return pairing.spans.flatMap { span -> [GrandStaffWedgeSegment] in
            let indices = [span.startIndex] + span.continuationIndices + [span.stopIndex]
            let first = events[span.startIndex]
            let last = events[span.stopIndex]
            let crescendo = first.kind == .crescendoStart
            let openSpread = GrandStaffLineStyle.staffSpaces(
                (crescendo ? last : first).appearance.spreadToken, within: 0...verticalLimit
            ) ?? 1.5
            let rhythmicPositions = indices.map { position(at: events[$0].writtenTick, spacing: spacing) }
            let explicitPositions = indices.map { xPosition(events[$0]) }
            // Page-relative overrides must not reverse a continuous rolling
            // span or collapse a nonzero rhythmic segment.
            let usableExplicitPositions = zip(explicitPositions.indices, explicitPositions.indices.dropFirst()).allSatisfy { a, b in
                explicitPositions[a] < explicitPositions[b]
                    || (explicitPositions[a] == explicitPositions[b] && rhythmicPositions[a] == rhythmicPositions[b])
            }
            let positions = usableExplicitPositions ? explicitPositions : rhythmicPositions
            guard let firstX = positions.first, let lastX = positions.last, firstX < lastX else { return [] }
            let points = indices.enumerated().map { ordinal, index -> GrandStaffWedgeSegment.Point in
                let endpoint = endpoints[index]
                let event = endpoint.source
                let appearance = event.appearance
                let x = positions[ordinal]
                let fraction = min(1, max(0, (x - firstX) / (lastX - firstX)))
                let spread: Double
                if ordinal == 0 {
                    spread = crescendo ? 0 : openSpread
                } else if ordinal == indices.count - 1 {
                    spread = crescendo ? openSpread : 0
                } else {
                    spread = GrandStaffLineStyle.staffSpaces(appearance.spreadToken, within: 0...verticalLimit)
                        ?? openSpread * (crescendo ? fraction : 1 - fraction)
                }
                let placement = [appearance.placementToken, first.appearance.placementToken]
                    .compactMap { GrandStaffLineStyle.token($0) }.first { $0 == "above" || $0 == "below" }
                let staffBlend = endpoint.staff >= 2 ? 1.0 : 0.0
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.definition(staffNumber: endpoint.staff, atTick: event.writtenTick))
                let defaultY = placement == "above" ? -1.5 : dimensions.height + 2.2
                let verticalRange = -verticalLimit...verticalLimit
                let y = GrandStaffLineStyle.staffSpaces(appearance.defaultYToken, within: verticalRange).map { -$0 }
                    ?? GrandStaffLineStyle.staffSpaces(first.appearance.defaultYToken, within: verticalRange).map { -$0 }
                    ?? defaultY
                let adjustedY = y - (GrandStaffLineStyle.staffSpaces(appearance.relativeYToken, within: verticalRange) ?? 0)
                return .init(
                    x: x, staffBlend: staffBlend,
                    y: verticalRange.contains(adjustedY) ? adjustedY : y,
                    spread: spread * metrics.editorialScale(event.editorial ?? first.editorial)
                )
            }
            return (0..<(points.count - 1)).compactMap { ordinal in
                let a = points[ordinal]
                let b = points[ordinal + 1]
                guard a.x < b.x else { return nil }
                let start = events[indices[ordinal]]
                let end = events[indices[ordinal + 1]]
                let appearance = start.appearance
                // A continuation can provide a new appearance; absent fields
                // retain the opening event's style.
                let styles = [appearance, first.appearance, end.appearance]
                let style = GrandStaffLineStyle(
                    lineType: styles.lazy.compactMap { GrandStaffLineStyle.token($0.lineTypeToken).flatMap(ScoreWrittenLineType.init(rawValue:)) }.first ?? .solid,
                    dashLength: styles.lazy.compactMap { GrandStaffLineStyle.dashLength($0.dashLengthToken) }.first ?? 0.65,
                    spaceLength: styles.lazy.compactMap { GrandStaffLineStyle.dashLength($0.spaceLengthToken) }.first ?? 0.45,
                    argb: styles.lazy.compactMap { GrandStaffWrittenColor.argb($0.colorToken) }.first
                )
                let scale = metrics.editorialScale(start.editorial ?? first.editorial)
                let height = max(1, points.map(\.spread).max() ?? 0)
                let enclosureBounds = CGRect(x: -0.15, y: -height / 2, width: 0.3, height: height)
                let leading = ordinal == 0 ? metrics.editorialEnclosurePath(
                    bounds: enclosureBounds, editorial: first.editorial, side: .left) : Path()
                let trailing = ordinal == points.count - 2 ? metrics.editorialEnclosurePath(
                    bounds: enclosureBounds, editorial: last.editorial ?? first.editorial, side: .right) : Path()
                return GrandStaffWedgeSegment(
                    startID: start.endpointID, endID: end.endpointID,
                    startTick: start.writtenTick, endTick: end.writtenTick,
                    start: a, end: b,
                    startNiente: ordinal == 0 && crescendo && GrandStaffLineStyle.token(first.appearance.nienteToken) == "yes",
                    endNiente: ordinal == points.count - 2 && !crescendo && GrandStaffLineStyle.token(last.appearance.nienteToken) == "yes",
                    appearance: style, phase: 0, editorialScale: scale,
                    leadingEnclosure: leading, trailingEnclosure: trailing
                )
            }
        }
    }

    static func visible(
        _ segments: [GrandStaffWedgeSegment],
        spacing: GrandStaffHorizontalSpacingService.Layout,
        scrollPosition: Double, viewportWidth: Double, activeTickRange: Range<Int>?
    ) -> [GrandStaffWedgeSegment] {
        let origin = scrollPosition - viewportWidth / 2
        let lower = max(origin, activeTickRange.map {
            position(at: $0.lowerBound, spacing: spacing)
        } ?? origin)
        let right = origin + viewportWidth
        let upper = min(right, activeTickRange.map {
            position(at: $0.upperBound, spacing: spacing)
        } ?? right)
        guard lower < upper else { return [] }
        return segments.compactMap { $0.clipped(lower: lower, upper: upper, origin: origin) }
    }

    private static func position(at tick: Int, spacing: GrandStaffHorizontalSpacingService.Layout) -> Double {
        spacing.rhythmicPositionsByTick[tick] ?? spacing.barlinePositionsByTick[tick]
            ?? spacing.position(at: Double(tick))
    }

    // ponytail: 连续滚动大谱表不是任意尺寸的页面坐标画布。64 个谱线间距已超过
    // 88 键音域的纵向跨度；更大的导入装饰会撑大整个滚动画布。
    // 保留 MusicCore 原值，超出范围时使用正常位置；分页模式有独立页面边界后再扩展。
    private static let verticalLimit = 64.0

}
