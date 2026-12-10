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
    let appearance: ScoreWedgeAppearance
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

        func xPosition(_ event: ScoreWedgeEvent) -> Double {
            let appearance = event.appearance
            var x = position(at: event.writtenTick, spacing: spacing)
            if let defaultX = staffSpaces(appearance.defaultXToken), let source = event.sourceID {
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
            return x + (staffSpaces(appearance.relativeXToken) ?? 0)
        }

        return pairing.spans.flatMap { span -> [GrandStaffWedgeSegment] in
            let indices = [span.startIndex] + span.continuationIndices + [span.stopIndex]
            let first = events[span.startIndex]
            let last = events[span.stopIndex]
            let crescendo = first.kind == .crescendoStart
            let openSpread = max(0, staffSpaces(
                (crescendo ? last : first).appearance.spreadToken
            ) ?? 1.5)
            let firstX = xPosition(first)
            let lastX = xPosition(last)
            guard firstX < lastX else { return [] }
            let points = indices.enumerated().map { ordinal, index -> GrandStaffWedgeSegment.Point in
                let endpoint = endpoints[index]
                let event = endpoint.source
                let appearance = event.appearance
                let x = xPosition(event)
                let fraction = min(1, max(0, (x - firstX) / (lastX - firstX)))
                let spread: Double
                if ordinal == 0 {
                    spread = crescendo ? 0 : openSpread
                } else if ordinal == indices.count - 1 {
                    spread = crescendo ? openSpread : 0
                } else {
                    spread = max(0, staffSpaces(appearance.spreadToken)
                        ?? openSpread * (crescendo ? fraction : 1 - fraction))
                }
                let placement = appearance.placementToken ?? first.appearance.placementToken
                let staffBlend = endpoint.staff >= 2 ? 1.0 : 0.0
                let defaultY = placement == "above" ? -1.5 : 6.2
                let y = staffSpaces(appearance.defaultYToken).map { -$0 }
                    ?? staffSpaces(first.appearance.defaultYToken).map { -$0 }
                    ?? defaultY
                return .init(
                    x: x, staffBlend: staffBlend,
                    y: y - (staffSpaces(appearance.relativeYToken) ?? 0), spread: spread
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
                let style = ScoreWedgeAppearance(
                    lineTypeToken: appearance.lineTypeToken ?? first.appearance.lineTypeToken ?? end.appearance.lineTypeToken,
                    dashLengthToken: appearance.dashLengthToken ?? first.appearance.dashLengthToken ?? end.appearance.dashLengthToken,
                    spaceLengthToken: appearance.spaceLengthToken ?? first.appearance.spaceLengthToken ?? end.appearance.spaceLengthToken,
                    colorToken: appearance.colorToken ?? first.appearance.colorToken ?? end.appearance.colorToken
                )
                return GrandStaffWedgeSegment(
                    startID: start.endpointID, endID: end.endpointID,
                    startTick: start.writtenTick, endTick: end.writtenTick,
                    start: a, end: b,
                    startNiente: ordinal == 0 && crescendo && first.appearance.nienteToken == "yes",
                    endNiente: ordinal == points.count - 2 && !crescendo && last.appearance.nienteToken == "yes",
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

    static func staffSpaces(_ token: String?) -> Double? {
        guard let token, let tenths = Double(token), tenths.isFinite else { return nil }
        return tenths / 10
    }
}
