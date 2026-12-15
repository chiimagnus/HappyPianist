import MusicCore
import SwiftUI

/// A measured tremolo's detached strokes are prepared in score coordinates,
/// then clipped as a span even when either chord is outside the viewport.
struct GrandStaffDoubleTremoloSegment: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let x: Double
        let staffAnchor: GrandStaffStaffAnchor
        let y: Double
        let isAbove: Bool

        func translated(origin: Double) -> Self {
            .init(x: x - origin, staffAnchor: staffAnchor, y: y, isAbove: isAbove)
        }
    }

    struct Geometry {
        let segment: GrandStaffDoubleTremoloSegment
        let startY: Double
        let endY: Double
        let startStemExtension: Double
        let endStemExtension: Double

        var slope: Double { (endY - startY) / (segment.end.x - segment.start.x) }
        func y(at x: Double) -> Double { startY + (x - segment.start.x) * slope }
    }

    let occurrence: ScoreDoubleTremoloPairing.Occurrence
    let start: Point
    let end: Point
    let visibleXRange: ClosedRange<Double>?
    let scale: Double
    let hands: Set<ScoreHand>
    var leadingEnclosure: Path = Path()
    var trailingEnclosure: Path = Path()

    var strokes: Int { occurrence.span.strokes }
    var argb: UInt32? {
        (occurrence.span.startEndpoints + occurrence.span.stopEndpoints).lazy.compactMap { $0.notation.style.color }.first
    }
    var startChordID: String { "chord-\(occurrence.startChordID.description)" }
    var endChordID: String { "chord-\(occurrence.stopChordID.description)" }

    func positioned(lower: Double, upper: Double, origin: Double, retainEndpoints: Bool) -> Self? {
        let a = max(start.x, lower)
        let b = min(end.x, upper)
        guard a < b || retainEndpoints else { return nil }
        // Keep both full anchors so changing the viewport cannot change the slope
        // or stem extensions. Only the visible stroke interval is clipped.
        return .init(occurrence: occurrence, start: start.translated(origin: origin),
            end: end.translated(origin: origin), visibleXRange: a < b ? (a - origin)...(b - origin) : nil,
            scale: scale, hands: hands,
            leadingEnclosure: a <= start.x ? leadingEnclosure : Path(),
            trailingEnclosure: b >= end.x ? trailingEnclosure : Path())
    }

    func geometry(topY: (GrandStaffStaffAnchor) -> Double) -> Geometry {
        let firstY = topY(start.staffAnchor) + start.y
        let lastY = topY(end.staffAnchor) + end.y
        let width = end.x - start.x
        // Detached strokes must remain distinct, including cross-staff leaps.
        // A shallow slant keeps their perpendicular ink separation positive.
        let maximumDelta = width * 0.35
        let delta = min(maximumDelta, max(-maximumDelta, lastY - firstY))
        let center = (firstY + lastY) / 2
        var a = center - delta / 2
        var b = center + delta / 2
        if start.isAbove == end.isAbove {
            let shift = start.isAbove ? min(0, firstY - a, lastY - b)
                : max(0, firstY - a, lastY - b)
            a += shift
            b += shift
        }
        return .init(segment: self, startY: a, endY: b,
            startStemExtension: max(0, start.isAbove ? firstY - a : a - firstY),
            endStemExtension: max(0, end.isAbove ? lastY - b : b - lastY))
    }

}

struct GrandStaffDoubleTremoloLayout {
    static func stackHeight(strokes: Int, metrics: GrandStaffEngravingMetrics) -> Double {
        guard strokes > 0 else { return 0 }
        return Double(strokes - 1) * metrics.beamSpacing + metrics.beamThickness
    }

    static func visibleOccurrences(_ pairing: ScoreDoubleTremoloPairing, chords: [GrandStaffNotationChord])
        -> [ScoreDoubleTremoloPairing.Occurrence] {
        let ids = Set(chords.map(\.id))
        return pairing.occurrences.filter {
            $0.span.isVisible && $0.span.strokes > 0 && ids.contains("chord-\($0.startChordID.description)")
                && ids.contains("chord-\($0.stopChordID.description)")
        }
    }

    static func prepare(occurrences: [ScoreDoubleTremoloPairing.Occurrence], chords: [GrandStaffNotationChord],
                        items: [GrandStaffNotationItem], spacing: GrandStaffHorizontalSpacingService.Layout,
                        staffLayout: ScoreStaffLayout = .init(), metrics: GrandStaffEngravingMetrics = .init())
        -> [GrandStaffDoubleTremoloSegment] {
        guard !occurrences.isEmpty else { return [] }
        let chordsByID = Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) })
        let itemsByChordID = Dictionary(grouping: items, by: { $0.chordID ?? "" })
        typealias Point = GrandStaffDoubleTremoloSegment.Point
        func dimensions(_ item: GrandStaffNotationItem) -> GrandStaffStaffGeometry.Dimensions {
            .init(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick, atSource: item.sourceLocation))
        }
        func endpoint(_ chord: GrandStaffNotationChord, _ items: [GrandStaffNotationItem],
                      placement: ScorePlacement?, strokes: Int) -> (point: Point, scale: Double)? {
            guard let first = items.first else { return nil }
            let hasStem = chord.stem.isVisible && chord.noteType.grandStaffHasStem
            let isAbove = hasStem ? chord.stem.direction == .up
                : GrandStaffNotationPlacement.vertical(placement: placement, voice: first.voice) == .above
            let item: GrandStaffNotationItem
            if hasStem, let stemItem = items.first(where: { $0.occurrenceID == chord.stem.endItemID }) {
                item = stemItem
            } else {
                // The outermost member determines the stemless sign's anchor.
                item = items.sorted { a, b in
                    if a.staffNumber != b.staffNumber { return a.staffNumber < b.staffNumber }
                    return a.staffStep > b.staffStep
                }[isAbove ? 0 : items.count - 1]
            }
            let dimensions = dimensions(item)
            guard dimensions.hasStaffCoordinates, dimensions.hasInkCoordinates else { return nil }
            let scale = chord.glyphScale(metrics: metrics) * dimensions.inkScale
            let x = (spacing.rhythmicPosition(atTick: chord.tick, atSource: item.sourceLocation)
                ?? spacing.position(at: Double(chord.tick), atSource: item.sourceLocation))
                + (hasStem ? chord.stem.xOffset : 0) * metrics.noteheadColumnWidth * scale
            let height = stackHeight(strokes: strokes, metrics: metrics) * scale * chord.doubleTremoloEditorial.scale
            let clearance = 0.85 * scale + height / 2
            return (.init(x: x, staffAnchor: .init(item.staffNumber, atTick: item.tick, atSource: item.sourceLocation),
                y: dimensions.height - dimensions.baseline(item.staffStep) + (isAbove ? -clearance : clearance),
                isAbove: isAbove), scale)
        }
        return occurrences.compactMap { visit in
            let startID = "chord-\(visit.startChordID.description)"
            let stopID = "chord-\(visit.stopChordID.description)"
            guard let first = chordsByID[startID], let last = chordsByID[stopID],
                  let a = itemsByChordID[startID], let b = itemsByChordID[stopID],
                  let firstEndpoint = endpoint(first, a, placement: visit.span.startEndpoints.first?.notation.style.placement,
                    strokes: visit.span.strokes),
                  let lastEndpoint = endpoint(last, b, placement: visit.span.stopEndpoints.first?.notation.style.placement,
                    strokes: visit.span.strokes), lastEndpoint.point.x > firstEndpoint.point.x else { return nil }
            let start = firstEndpoint.point, end = lastEndpoint.point
            let style = GrandStaffEditorialStyle((visit.span.startEndpoints + visit.span.stopEndpoints).map { $0.notation.editorial },
                metrics: metrics)
            let endStyle = GrandStaffEditorialStyle((visit.span.stopEndpoints + visit.span.startEndpoints).map { $0.notation.editorial },
                metrics: metrics)
            let scale = min(firstEndpoint.scale, lastEndpoint.scale) * style.scale
            let height = stackHeight(strokes: visit.span.strokes, metrics: metrics) * scale
            let leading = style.endpointEnclosure(height: height, side: .left, metrics: metrics)
            let trailing = endStyle.endpointEnclosure(height: height, side: .right, metrics: metrics)
            // Detach the strokes from both entire chord ink boxes, not just the
            // stems. Interpolating y during this horizontal trim would move the
            // stroke stack toward the higher/lower notehead and cause collisions.
            let firstSource = a.first?.sourceLocation, lastSource = b.first?.sourceLocation
            let firstCenter = spacing.rhythmicPosition(atTick: first.tick, atSource: firstSource)
                ?? spacing.position(at: Double(first.tick), atSource: firstSource)
            let lastCenter = spacing.rhythmicPosition(atTick: last.tick, atSource: lastSource)
                ?? spacing.position(at: Double(last.tick), atSource: lastSource)
            let rightExtent = a.map { $0.horizontalInkExtents(metrics: metrics).right * dimensions($0).inkScale }.max() ?? 0
            let leftExtent = b.map { $0.horizontalInkExtents(metrics: metrics).left * dimensions($0).inkScale }.max() ?? 0
            let clearance = (metrics.beamThickness / 2 + 0.12) * scale
            let leftPadding = leading.isEmpty ? 0 : max(0, -leading.boundingRect.minX)
            let rightPadding = trailing.isEmpty ? 0 : max(0, trailing.boundingRect.maxX)
            let left = max(start.x + clearance, firstCenter + rightExtent + clearance) + leftPadding
            let right = min(end.x - clearance, lastCenter - leftExtent - clearance) - rightPadding
            guard left < right else { return nil }
            return .init(occurrence: visit,
                start: .init(x: left, staffAnchor: start.staffAnchor, y: start.y, isAbove: start.isAbove),
                end: .init(x: right, staffAnchor: end.staffAnchor, y: end.y, isAbove: end.isAbove),
                visibleXRange: left...right, scale: scale,
                hands: Set((a + b).map(\.hand)), leadingEnclosure: leading, trailingEnclosure: trailing)
        }
    }

    static func visible(_ segments: [GrandStaffDoubleTremoloSegment], spacing: GrandStaffHorizontalSpacingService.Layout,
                        scrollPosition: Double, viewportWidth: Double, activeTickRange: Range<Int>?, activePositionRange: ClosedRange<Double>? = nil, visibleChordIDs: Set<String>)
        -> [GrandStaffDoubleTremoloSegment] {
        let origin = scrollPosition - viewportWidth / 2
        let lower = max(origin, activePositionRange?.lowerBound ?? activeTickRange.map { spacing.position(at: Double($0.lowerBound)) } ?? origin)
        let right = origin + viewportWidth
        let upper = min(right, activePositionRange?.upperBound ?? activeTickRange.map { spacing.position(at: Double($0.upperBound)) } ?? right)
        return segments.compactMap { segment in
            segment.positioned(lower: lower, upper: upper, origin: origin,
                retainEndpoints: visibleChordIDs.contains(segment.startChordID) || visibleChordIDs.contains(segment.endChordID))
        }
    }
}
