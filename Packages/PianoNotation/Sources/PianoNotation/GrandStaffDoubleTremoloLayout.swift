import MusicCore
import SwiftUI

/// One set of strokes joins the pair. MusicXML does not resolve conflicting
/// declarations, so size follows the existing color rule (first explicit
/// start, then stop). Placement and coordinates belong to each endpoint.
struct GrandStaffDoubleTremoloStyle: Equatable {
    let strokes: Int
    let editorial: GrandStaffEditorialStyle
    let scale: Double
    let height: Double
    let position: GrandStaffWrittenPosition?
    let ownerID: String?
    let placement: ScorePlacement?

    init?(chord: GrandStaffNotationChord, strokes: Int, fontRatio: Double?, editorial: GrandStaffEditorialStyle,
          endpoints: [ScoreDoubleTremoloPairing.Endpoint], occurrence: Int, metrics: GrandStaffEngravingMetrics) {
        let scale = metrics.glyphScale(size: chord.noteSize, musicSizeRatio: fontRatio ?? chord.musicSizeRatio)
            * editorial.scale
        let height = GrandStaffDoubleTremoloLayout.stackHeight(strokes: strokes, metrics: metrics) * scale
        guard scale > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([scale, height]) else { return nil }
        self.strokes = strokes
        self.editorial = editorial
        self.scale = scale
        self.height = height
        let owner = endpoints.first { $0.isVisible && GrandStaffWrittenPosition($0.notation.style) != nil }
        ownerID = owner.map { ScoreNoteOccurrenceID(sourceID: $0.sourceNoteID, occurrenceIndex: occurrence).description }
        position = owner.flatMap { GrandStaffWrittenPosition($0.notation.style) }
        placement = endpoints.lazy.filter(\.isVisible).compactMap { $0.notation.style.placement }.first
    }
}

/// A measured tremolo's detached strokes are prepared in score coordinates,
/// then clipped as a span even when either chord is outside the viewport.
struct GrandStaffDoubleTremoloSegment: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        var x: Double
        let staffAnchor: GrandStaffStaffAnchor
        let y: Double
        let isAbove: Bool
        var position: GrandStaffWrittenPosition?
        var writtenAnchor: GrandStaffStaffAnchor?

        func translated(origin: Double) -> Self {
            .init(x: x - origin, staffAnchor: staffAnchor, y: y, isAbove: isAbove,
                  position: position, writtenAnchor: writtenAnchor)
        }

        func resolvedY(automatic: Double, topY: (GrandStaffStaffAnchor) -> Double) -> Double {
            guard let position else { return automatic }
            return -position.y(automatic: -automatic, origin: -topY(writtenAnchor ?? staffAnchor))
        }
    }

    struct Geometry {
        let segment: GrandStaffDoubleTremoloSegment
        let startY: Double
        let endY: Double
        let startStemExtension: Double
        let endStemExtension: Double

        var slope: Double {
            let width = segment.end.x - segment.start.x
            return width == 0 ? 0 : (endY - startY) / width
        }
        func y(at x: Double) -> Double { startY + (x - segment.start.x) * slope }

        func stroke(offset: Double) -> (start: CGPoint, end: CGPoint)? {
            guard let range = segment.visibleXRange else { return nil }
            let dx = segment.end.x - segment.start.x, dy = endY - startY
            // An authored steep or vertical line needs perpendicular spacing.
            // Offsetting in y alone would merge the detached strokes.
            if segment.transverseExtent > 0 {
                let length = hypot(dx, dy)
                guard length > 0 else { return nil }
                let x = -dy / length * offset, y = dx / length * offset
                guard let clipped = GrandStaffLineBody.clippedCoordinates(
                    start: .init(x: segment.start.x + x, y: startY + y),
                    end: .init(x: segment.end.x + x, y: endY + y),
                    lower: range.lowerBound, upper: range.upperBound) else { return nil }
                return (clipped.start, clipped.end)
            }
            return (.init(x: range.lowerBound, y: y(at: range.lowerBound) + offset),
                    .init(x: range.upperBound, y: y(at: range.upperBound) + offset))
        }
    }

    let occurrence: ScoreDoubleTremoloPairing.Occurrence
    let start: Point
    let end: Point
    let visibleXRange: ClosedRange<Double>?
    let scale: Double
    let hands: Set<ScoreHand>
    let transverseExtent: Double
    var leadingEnclosure: Path = Path()
    var trailingEnclosure: Path = Path()

    var strokes: Int { occurrence.span.strokes }
    var argb: UInt32? {
        (occurrence.span.startEndpoints + occurrence.span.stopEndpoints).lazy.filter(\.isVisible)
            .compactMap { $0.notation.style.color }.first
    }
    var startChordID: String { "chord-\(occurrence.startChordID.description)" }
    var endChordID: String { "chord-\(occurrence.stopChordID.description)" }

    func positioned(lower: Double, upper: Double, origin: Double, retainEndpoints: Bool) -> Self? {
        let a = max(min(start.x, end.x) - transverseExtent, lower)
        let b = min(max(start.x, end.x) + transverseExtent, upper)
        let visible = a < b
        guard visible || retainEndpoints else { return nil }
        // Keep both full anchors so changing the viewport cannot change the slope
        // or stem extensions. Only the visible stroke interval is clipped.
        return .init(occurrence: occurrence, start: start.translated(origin: origin),
            end: end.translated(origin: origin), visibleXRange: visible ? (a - origin)...(b - origin) : nil,
            scale: scale, hands: hands, transverseExtent: transverseExtent,
            leadingEnclosure: a <= start.x && start.x <= b ? leadingEnclosure : Path(),
            trailingEnclosure: a <= end.x && end.x <= b ? trailingEnclosure : Path())
    }

    func geometry(topY: (GrandStaffStaffAnchor) -> Double) -> Geometry {
        let firstY = topY(start.staffAnchor) + start.y
        let lastY = topY(end.staffAnchor) + end.y
        let width = abs(end.x - start.x)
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
        return .init(segment: self, startY: start.resolvedY(automatic: a, topY: topY),
            endY: end.resolvedY(automatic: b, topY: topY),
            startStemExtension: max(0, start.isAbove ? firstY - a : a - firstY),
            endStemExtension: max(0, end.isAbove ? lastY - b : b - lastY))
    }

}

struct GrandStaffDoubleTremoloLayout {
    static func stackHeight(strokes: Int, metrics: GrandStaffEngravingMetrics) -> Double {
        guard strokes > 0 else { return 0 }
        return Double(strokes - 1) * metrics.beamSpacing + metrics.beamThickness
    }

    static func attach(_ pairing: ScoreDoubleTremoloPairing, to chords: inout [GrandStaffNotationChord],
                       metrics: GrandStaffEngravingMetrics) -> [ScoreDoubleTremoloPairing.Occurrence] {
        guard !pairing.occurrences.isEmpty else { return [] }
        let indices = Dictionary(uniqueKeysWithValues: chords.indices.map { (chords[$0].id, $0) })
        return pairing.occurrences.filter { visit in
            let span = visit.span
            guard span.isVisible, span.strokes > 0,
                  let a = indices["chord-\(visit.startChordID.description)"],
                  let b = indices["chord-\(visit.stopChordID.description)"] else { return false }
            let endpoints = span.startEndpoints + span.stopEndpoints
            let ratio = endpoints.lazy.filter(\.isVisible).compactMap { metrics.explicitMusicSizeRatio($0.notation.style.fontSize) }.first
            let editorial = GrandStaffEditorialStyle(endpoints.filter(\.isVisible).map { $0.notation.editorial }, metrics: metrics)
            guard let first = GrandStaffDoubleTremoloStyle(chord: chords[a], strokes: span.strokes, fontRatio: ratio,
                    editorial: editorial, endpoints: span.startEndpoints, occurrence: visit.startChordID.occurrenceIndex, metrics: metrics),
                  let last = GrandStaffDoubleTremoloStyle(chord: chords[b], strokes: span.strokes, fontRatio: ratio,
                    editorial: editorial, endpoints: span.stopEndpoints, occurrence: visit.stopChordID.occurrenceIndex, metrics: metrics)
            else { return false }
            chords[a].doubleTremolo = first
            chords[b].doubleTremolo = last
            return true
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
        func endpoint(_ chord: GrandStaffNotationChord, _ items: [GrandStaffNotationItem])
            -> (point: Point, scale: Double, origin: Double)? {
            guard let first = items.first, let style = chord.doubleTremolo else { return nil }
            let hasStem = chord.stem.isVisible && chord.noteType.grandStaffHasStem
            let isAbove = hasStem ? chord.stem.direction == .up
                : GrandStaffNotationPlacement.vertical(placement: style.placement, voice: first.voice) == .above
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
            let owner = items.first { $0.id == style.ownerID } ?? item
            let ownerDimensions = dimensions(owner)
            let dimensions = dimensions(item)
            guard dimensions.hasStaffCoordinates, dimensions.hasInkCoordinates else { return nil }
            let body = dimensions.globalInk(chord.glyphScale(metrics: metrics))
            let center = spacing.rhythmicPosition(atTick: chord.tick, atSource: item.sourceLocation)
                ?? spacing.position(at: Double(chord.tick), atSource: item.sourceLocation)
            let x = center + (hasStem ? chord.stem.xOffset : 0) * metrics.noteheadColumnWidth * body
            let scale = dimensions.globalInk(style.scale)
            let clearance = 0.85 * body + dimensions.globalInk(style.height) / 2
            let y = dimensions.height - dimensions.baseline(item.staffStep) + (isAbove ? -clearance : clearance)
            let writtenY = style.position?.y(automatic: -y, origin: 0) ?? -y
            guard scale > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([scale, x, y, writtenY]) else { return nil }
            let anchor = GrandStaffStaffAnchor(item.staffNumber, atTick: item.tick, atSource: item.sourceLocation)
            let written = style.position?.defaultY.map { _ in
                GrandStaffStaffAnchor(owner.staffNumber, atTick: owner.tick, atSource: owner.sourceLocation)
            }
            return (.init(x: x, staffAnchor: anchor, y: y, isAbove: isAbove,
                          position: style.position, writtenAnchor: written), scale,
                    center + owner.tremoloOriginX(metrics: metrics, dimensions: ownerDimensions))
        }
        return occurrences.compactMap { visit in
            let startID = "chord-\(visit.startChordID.description)"
            let stopID = "chord-\(visit.stopChordID.description)"
            guard let first = chordsByID[startID], let last = chordsByID[stopID],
                  let a = itemsByChordID[startID], let b = itemsByChordID[stopID],
                  let firstEndpoint = endpoint(first, a), let lastEndpoint = endpoint(last, b),
                  let style = first.doubleTremolo?.editorial else { return nil }
            var start = firstEndpoint.point, end = lastEndpoint.point
            let endStyle = GrandStaffEditorialStyle((visit.span.stopEndpoints + visit.span.startEndpoints).filter(\.isVisible).map { $0.notation.editorial },
                metrics: metrics)
            let scale = min(firstEndpoint.scale, lastEndpoint.scale)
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
            start.x = start.position?.x(automatic: left, origin: firstEndpoint.origin) ?? left
            end.x = end.position?.x(automatic: right, origin: lastEndpoint.origin) ?? right
            guard (start.x < end.x || start.position?.hasHorizontal == true || end.position?.hasHorizontal == true),
                  GrandStaffStaffGeometry.Dimensions.canRepresent([start.x, end.x, end.x - start.x]) else { return nil }
            return .init(occurrence: visit, start: start, end: end,
                visibleXRange: min(start.x, end.x)...max(start.x, end.x), scale: scale,
                hands: Set((a + b).map(\.hand)),
                transverseExtent: start.position != nil || end.position != nil ? height / 2 : 0,
                leadingEnclosure: leading, trailingEnclosure: trailing)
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
