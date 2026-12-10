import Foundation
import MusicCore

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
    struct Style: Equatable, Sendable {
        enum LineType: String, Sendable {
            case solid, dashed, dotted, wavy
        }

        let lineType: LineType
        let dashLength: Double
        let spaceLength: Double
        let argb: UInt32?
    }

    let appearance: Style
    /// Distance already clipped from the beginning of the segment, in staff spaces.
    let phase: Double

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
            appearance: appearance, phase: phase + a - start.x
        )
    }
}

struct GrandStaffWedgeLayout {
    static func prepare(
        endpoints: [ScoreNotationProjection.WedgeEndpoint],
        measures: [ScoreMeasureSpan],
        spacing: GrandStaffHorizontalSpacingService.Layout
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
            if let defaultX = staffSpaces(appearance.defaultXToken, within: -horizontalLimit...horizontalLimit),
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
            return x + (staffSpaces(appearance.relativeXToken, within: -horizontalLimit...horizontalLimit) ?? 0)
        }

        return pairing.spans.flatMap { span -> [GrandStaffWedgeSegment] in
            let indices = [span.startIndex] + span.continuationIndices + [span.stopIndex]
            let first = events[span.startIndex]
            let last = events[span.stopIndex]
            let crescendo = first.kind == .crescendoStart
            let openSpread = staffSpaces(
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
                    spread = staffSpaces(appearance.spreadToken, within: 0...verticalLimit)
                        ?? openSpread * (crescendo ? fraction : 1 - fraction)
                }
                let placement = [appearance.placementToken, first.appearance.placementToken]
                    .compactMap { token($0) }.first { $0 == "above" || $0 == "below" }
                let staffBlend = endpoint.staff >= 2 ? 1.0 : 0.0
                let defaultY = placement == "above" ? -1.5 : 6.2
                let verticalRange = -verticalLimit...verticalLimit
                let y = staffSpaces(appearance.defaultYToken, within: verticalRange).map { -$0 }
                    ?? staffSpaces(first.appearance.defaultYToken, within: verticalRange).map { -$0 }
                    ?? defaultY
                let adjustedY = y - (staffSpaces(appearance.relativeYToken, within: verticalRange) ?? 0)
                return .init(
                    x: x, staffBlend: staffBlend,
                    y: verticalRange.contains(adjustedY) ? adjustedY : y, spread: spread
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
                let style = GrandStaffWedgeSegment.Style(
                    lineType: styles.lazy.compactMap { token($0.lineTypeToken).flatMap(GrandStaffWedgeSegment.Style.LineType.init(rawValue:)) }.first ?? .solid,
                    dashLength: styles.lazy.compactMap { dashLength($0.dashLengthToken) }.first ?? 0.65,
                    spaceLength: styles.lazy.compactMap { dashLength($0.spaceLengthToken) }.first ?? 0.45,
                    argb: styles.lazy.compactMap { argb($0.colorToken) }.first
                )
                return GrandStaffWedgeSegment(
                    startID: start.endpointID, endID: end.endpointID,
                    startTick: start.writtenTick, endTick: end.writtenTick,
                    start: a, end: b,
                    startNiente: ordinal == 0 && crescendo && token(first.appearance.nienteToken) == "yes",
                    endNiente: ordinal == points.count - 2 && !crescendo && token(last.appearance.nienteToken) == "yes",
                    appearance: style, phase: 0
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

    private static func token(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func staffSpaces(
        _ value: String?, within range: ClosedRange<Double> = -Double.infinity...Double.infinity
    ) -> Double? {
        guard let value = token(value), !value.isEmpty,
              value.utf8.allSatisfy({ (48...57).contains($0) || $0 == 43 || $0 == 45 || $0 == 46 }),
              let tenths = Double(value), tenths.isFinite else { return nil }
        let spaces = tenths / 10
        return range.contains(spaces) ? spaces : nil
    }

    private static func dashLength(_ value: String?) -> Double? {
        guard let length = staffSpaces(value, within: 0...verticalLimit), length > 0 else { return nil }
        return length
    }

    private static func argb(_ value: String?) -> UInt32? {
        guard let value = token(value), value.first == "#", [7, 9].contains(value.utf8.count),
              value.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
              let color = UInt32(value.dropFirst(), radix: 16) else { return nil }
        return value.utf8.count == 7 ? 0xff000000 | color : color
    }
}
