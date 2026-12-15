import CoreGraphics
import MusicCore
import SwiftUI

/// A complete written ending in staff-space coordinates. Only the geometry,
/// not the pairing or the original endpoint decorations, is clipped.
struct GrandStaffEndingSegment: Equatable, Sendable {
    struct Jog: Equatable, Sendable {
        let anchor: GrandStaffLinePoint
        let length: Double
        let argb: UInt32?

        func translated(origin: Double) -> Self {
            .init(anchor: .init(x: anchor.x - origin, staffAnchor: anchor.staffAnchor, y: anchor.y),
                  length: length, argb: argb)
        }
    }

    struct Label: Equatable, Sendable {
        let anchor: GrandStaffLinePoint
        let path: Path
        let argb: UInt32?

        func translated(origin: Double) -> Self {
            .init(anchor: .init(x: anchor.x - origin, staffAnchor: anchor.staffAnchor, y: anchor.y),
                  path: path, argb: argb)
        }
    }

    let span: ScoreEndingPairing.Span
    let body: GrandStaffLineBody?
    let argb: UInt32?
    let jogs: [Jog]
    let label: Label?
    var lineWidth: Double = 0.10

    var verticalExtents: [(point: GrandStaffLinePoint, range: ClosedRange<Double>)] {
        let margin = max(0.1, lineWidth / 2)
        let line = body.map { [$0.start, $0.end].map { ($0, -margin...margin) } } ?? []
        let caps = jogs.map { ($0.anchor, -margin...($0.length + margin)) }
        let text = label.map {
            [($0.anchor, (-Double($0.path.boundingRect.maxY))...(-Double($0.path.boundingRect.minY)))]
        } ?? []
        return line + caps + text
    }

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        let visibleBody = body?.clipped(lower: lower, upper: upper, origin: origin)
        let visibleJogs = jogs.filter {
            $0.anchor.x + max(0.1, lineWidth / 2) >= lower && $0.anchor.x - max(0.1, lineWidth / 2) <= upper
        }.map { $0.translated(origin: origin) }
        let visibleLabel = label.flatMap { label -> Label? in
            let bounds = label.path.boundingRect
            guard label.anchor.x + bounds.maxX >= lower,
                  label.anchor.x + bounds.minX <= upper else { return nil }
            return label.translated(origin: origin)
        }
        guard visibleBody != nil || !visibleJogs.isEmpty || visibleLabel != nil else { return nil }
        return .init(span: span, body: visibleBody, argb: argb, jogs: visibleJogs, label: visibleLabel, lineWidth: lineWidth)
    }
}

enum GrandStaffEndingLayout {
    private typealias Endpoint = ScoreWrittenEndingEndpoint

    static func prepare(pairing: ScoreEndingPairing, marks: [GrandStaffNotationMark],
                        spacing: GrandStaffHorizontalSpacingService.Layout,
                        writtenBarlines: [ScoreWrittenBarline] = [],
                        metrics: GrandStaffEngravingMetrics = .init()) -> [GrandStaffEndingSegment] {
        let marksByID = Dictionary(grouping: marks, by: \.id)
        let barlinesByMeasure = Dictionary(grouping: writtenBarlines, by: \.measureOccurrenceID)
        func boundary(_ endpoint: Endpoint) -> (x: Double, source: ScoreSourceLocation) {
            let barline = barlinesByMeasure[endpoint.measureOccurrenceID]?.first {
                $0.sourceOrdinal == endpoint.barlineOrdinal
            }
            let source = barline?.sourceLocation ?? .init(measure: endpoint.measureOccurrenceID)
            let side = barline?.location ?? (endpoint.role == .start ? .left : .right)
            let x = spacing.barlinePosition(atTick: endpoint.tick, atSource: source, location: side)
                ?? spacing.position(at: Double(endpoint.tick))
            return (x, source)
        }
        func staffNumbers(_ endpoint: Endpoint) -> [Int] {
            switch endpoint.systemDisplay {
            case .onlyTop: [1]
            case .alsoTop where endpoint.displayStaff >= 2: [1, endpoint.displayStaff]
            default: [endpoint.displayStaff]
            }
        }
        func jogLength(_ endpoint: Endpoint) -> Double {
            GrandStaffLineStyle.staffSpaces(endpoint.endLength, within: 0...64) ?? 0.8
        }

        return pairing.performedSpans.flatMap { span -> [GrandStaffEndingSegment] in
            // A hidden start suppresses the written line and label; a hidden
            // end still terminates the span, but contributes no terminal jog.
            guard span.start.isPrinted else { return [] }
            let start = span.start, end = span.end
            let startPosition = GrandStaffWrittenPosition(start.style)
            let endPosition = GrandStaffWrittenPosition(end.style)
            let startBoundary = boundary(start), endBoundary = boundary(end)
            let startX = startBoundary.x, endX = endBoundary.x
            let x1 = startPosition?.x(automatic: startX, origin: startX) ?? startX
            let x2 = endPosition?.x(automatic: endX, origin: endX) ?? endX
            let color = start.style.color
            let endColor = end.style.color ?? color
            let collision = max(marksByID[start.markID]?.first?.collisionLevel ?? 0,
                                marksByID[end.markID]?.first?.collisionLevel ?? 0)
            let automaticY = 4.5 + Double(collision) * 1.35
            let y1 = -(startPosition?.y(automatic: automaticY, origin: 0) ?? automaticY)
            let y2 = -(endPosition?.y(automatic: -y1, origin: 0) ?? -y1)
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([x1, x2, y1, y2, x2 - x1, y2 - y1]) else { return [] }

            var attributes = metrics.wordAttributes(start.style)
            if !attributes.declaredFields.contains(.fontWeight) { attributes.fontWeight = .bold }
            let textInk = GrandStaffWrittenTextInk.measure(start.label, attributes: attributes,
                                                          referenceEmStaffSpaces: 0.92, metrics: metrics)
            let editorialScale = metrics.editorialScale(start.editorial)
            var labelPath = Path(textInk.path)
            if !labelPath.isEmpty {
                let enclosure = metrics.editorialEnclosurePath(bounds: labelPath.boundingRect, editorial: start.editorial)
                if !enclosure.isEmpty { labelPath.addPath(enclosure) }
                labelPath = labelPath.applying(.init(scaleX: editorialScale, y: editorialScale))
            }
            let textX = GrandStaffLineStyle.staffSpaces(start.textX, within: -256...256) ?? 0.35
            let textY = GrandStaffLineStyle.staffSpaces(start.textY, within: -64...64) ?? -0.85

            return staffNumbers(start).compactMap { staff in
                // Explicit coordinates cannot reverse the source interval in
                // a rolling score. Retain its original barline anchors then.
                let a = GrandStaffLinePoint(x: x1 <= x2 ? x1 : startX,
                    staffAnchor: .init(staff, atTick: start.tick, atSource: startBoundary.source), y: y1)
                let b = GrandStaffLinePoint(x: x1 <= x2 ? x2 : endX,
                    staffAnchor: .init(staff, atTick: end.tick, atSource: endBoundary.source), y: y2)
                guard a.x <= b.x else { return nil }
                let body = GrandStaffLineBody(start: a, end: b, phase: 0)
                var jogs = [GrandStaffEndingSegment.Jog(anchor: a, length: jogLength(start) * editorialScale, argb: color)]
                if end.isPrinted, end.role == .stop {
                    jogs.append(.init(anchor: b, length: jogLength(end) * metrics.editorialScale(end.editorial), argb: endColor))
                }
                let label: GrandStaffEndingSegment.Label? = labelPath.isEmpty ? nil : .init(
                    anchor: .init(x: a.x + textX, staffAnchor: a.staffAnchor, y: a.y - textY),
                    path: labelPath, argb: color)
                return .init(span: span, body: body, argb: color, jogs: jogs, label: label, lineWidth: metrics.lineWidth(.ending, fallback: 0.10) * editorialScale)
            }
        }
    }

    static func visible(_ segments: [GrandStaffEndingSegment],
                        spacing: GrandStaffHorizontalSpacingService.Layout,
                        scrollPosition: Double, viewportWidth: Double,
                        activeTickRange: Range<Int>?, activePositionRange: ClosedRange<Double>? = nil) -> [GrandStaffEndingSegment] {
        let origin = scrollPosition - viewportWidth / 2
        func position(_ tick: Int) -> Double {
            spacing.barlinePosition(atTick: tick) ?? spacing.position(at: Double(tick))
        }
        let lower = max(origin, activePositionRange?.lowerBound ?? activeTickRange.map { position($0.lowerBound) } ?? origin)
        let upper = min(origin + viewportWidth, activePositionRange?.upperBound ?? activeTickRange.map { position($0.upperBound) } ?? origin + viewportWidth)
        guard lower < upper else { return [] }
        return segments.compactMap { $0.clipped(lower: lower, upper: upper, origin: origin) }
    }
}
