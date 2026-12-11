import MusicCore

/// A measured tremolo's detached strokes are prepared in score coordinates,
/// then clipped as a span even when either chord is outside the viewport.
struct GrandStaffDoubleTremoloSegment: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let x: Double
        let staffBlend: Double
        let y: Double
        let isAbove: Bool

        func translated(origin: Double) -> Self {
            .init(x: x - origin, staffBlend: staffBlend, y: y, isAbove: isAbove)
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

    var strokes: Int { occurrence.span.strokes }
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
            scale: scale, hands: hands)
    }

    func geometry(staffDistance: Double) -> Geometry {
        let firstY = start.staffBlend * staffDistance + start.y
        let lastY = end.staffBlend * staffDistance + end.y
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
                        metrics: GrandStaffEngravingMetrics = .init())
        -> [GrandStaffDoubleTremoloSegment] {
        guard !occurrences.isEmpty else { return [] }
        let chordsByID = Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) })
        let itemsByChordID = Dictionary(grouping: items, by: { $0.chordID ?? "" })
        typealias Point = GrandStaffDoubleTremoloSegment.Point
        func endpoint(_ chord: GrandStaffNotationChord, _ items: [GrandStaffNotationItem],
                      placement: String?, strokes: Int) -> Point? {
            guard let first = items.first else { return nil }
            let hasStem = chord.stem.isVisible && chord.noteType.grandStaffHasStem
            let isAbove = hasStem ? chord.stem.direction == .up
                : GrandStaffNotationPlacement.vertical(sourceToken: placement, voice: first.voice) == .above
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
            let scale = metrics.glyphScale(size: chord.noteSize)
            let x = (spacing.rhythmicPositionsByTick[chord.tick] ?? spacing.position(at: Double(chord.tick)))
                + (hasStem ? chord.stem.xOffset : 0) * metrics.noteheadColumnWidth * scale
            let height = stackHeight(strokes: strokes, metrics: metrics) * scale
            let clearance = 0.85 * scale + height / 2
            return .init(x: x, staffBlend: item.staffNumber >= 2 ? 1 : 0,
                y: 4 - Double(item.staffStep) / 2 + (isAbove ? -clearance : clearance), isAbove: isAbove)
        }
        return occurrences.compactMap { visit in
            let startID = "chord-\(visit.startChordID.description)"
            let stopID = "chord-\(visit.stopChordID.description)"
            guard let first = chordsByID[startID], let last = chordsByID[stopID],
                  let a = itemsByChordID[startID], let b = itemsByChordID[stopID],
                  let start = endpoint(first, a, placement: visit.span.startEndpoints.first?.notation.placementToken,
                    strokes: visit.span.strokes),
                  let end = endpoint(last, b, placement: visit.span.stopEndpoints.first?.notation.placementToken,
                    strokes: visit.span.strokes), end.x > start.x else { return nil }
            let scale = min(metrics.glyphScale(size: first.noteSize), metrics.glyphScale(size: last.noteSize))
            // Detach the strokes from both entire chord ink boxes, not just the
            // stems. Interpolating y during this horizontal trim would move the
            // stroke stack toward the higher/lower notehead and cause collisions.
            let firstCenter = spacing.rhythmicPositionsByTick[first.tick] ?? spacing.position(at: Double(first.tick))
            let lastCenter = spacing.rhythmicPositionsByTick[last.tick] ?? spacing.position(at: Double(last.tick))
            let rightExtent = a.map { $0.horizontalInkExtents(metrics: metrics).right }.max() ?? 0
            let leftExtent = b.map { $0.horizontalInkExtents(metrics: metrics).left }.max() ?? 0
            let clearance = (metrics.beamThickness / 2 + 0.12) * scale
            let left = max(start.x + clearance, firstCenter + rightExtent + clearance)
            let right = min(end.x - clearance, lastCenter - leftExtent - clearance)
            guard left < right else { return nil }
            return .init(occurrence: visit,
                start: .init(x: left, staffBlend: start.staffBlend, y: start.y, isAbove: start.isAbove),
                end: .init(x: right, staffBlend: end.staffBlend, y: end.y, isAbove: end.isAbove),
                visibleXRange: left...right, scale: scale,
                hands: Set((a + b).map(\.hand)))
        }
    }

    static func visible(_ segments: [GrandStaffDoubleTremoloSegment], spacing: GrandStaffHorizontalSpacingService.Layout,
                        scrollPosition: Double, viewportWidth: Double, activeTickRange: Range<Int>?, visibleChordIDs: Set<String>)
        -> [GrandStaffDoubleTremoloSegment] {
        let origin = scrollPosition - viewportWidth / 2
        let lower = max(origin, activeTickRange.map { spacing.position(at: Double($0.lowerBound)) } ?? origin)
        let right = origin + viewportWidth
        let upper = min(right, activeTickRange.map { spacing.position(at: Double($0.upperBound)) } ?? right)
        return segments.compactMap { segment in
            segment.positioned(lower: lower, upper: upper, origin: origin,
                retainEndpoints: visibleChordIDs.contains(segment.startChordID) || visibleChordIDs.contains(segment.endChordID))
        }
    }
}
