import Foundation
import MusicCore
import SwiftUI

/// A direction line retains its original endpoints even when its ink is clipped.
struct GrandStaffDirectionLineSegment: Equatable, Sendable {
    typealias Point = GrandStaffLinePoint

    struct Decoration: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case jog([Double])
            case arrow(direction: Double, length: Double)
            case notch(halfWidth: Double, height: Double)
            case editorial(Path)
        }
        let anchor: Point
        let kind: Kind
        let argb: UInt32?

        var horizontalExtent: Double {
            switch kind {
            case .jog: 0
            case let .arrow(_, length): length
            case let .notch(halfWidth, _): halfWidth
            case let .editorial(path): max(abs(path.boundingRect.minX), abs(path.boundingRect.maxX))
            }
        }

        var verticalBounds: ClosedRange<Double> {
            switch kind {
            case let .jog(offsets): min(0, offsets.min() ?? 0)...max(0, offsets.max() ?? 0)
            case let .arrow(_, length): (-length * 0.4)...(length * 0.4)
            case let .notch(_, height): min(0, height)...max(0, height)
            case let .editorial(path): (-path.boundingRect.maxY)...(-path.boundingRect.minY)
            }
        }

        func translated(origin: Double) -> Self {
            .init(anchor: .init(x: anchor.x - origin, staffAnchor: anchor.staffAnchor, y: anchor.y),
                kind: kind, argb: argb)
        }
    }

    let startEndpoint: ScoreDirectionLineEndpoint
    let endEndpoint: ScoreDirectionLineEndpoint
    let appearance: GrandStaffLineStyle
    let body: GrandStaffLineBody?
    let decorations: [Decoration]
    var lineWidth: Double = 0.16

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        let visibleBody = body?.clipped(lower: lower, upper: upper, origin: origin)
        let visibleDecorations = decorations.filter {
            $0.anchor.x + $0.horizontalExtent + lineWidth / 2 >= lower &&
                $0.anchor.x - $0.horizontalExtent - lineWidth / 2 <= upper
        }.map { $0.translated(origin: origin) }
        guard visibleBody != nil || !visibleDecorations.isEmpty else { return nil }
        return .init(startEndpoint: startEndpoint, endEndpoint: endEndpoint,
            appearance: appearance, body: visibleBody, decorations: visibleDecorations, lineWidth: lineWidth)
    }

    var verticalExtents: [(point: Point, range: ClosedRange<Double>)] {
        let margin = max(appearance.lineType == .wavy ? 0.3 : 0.1, lineWidth / 2)
        let lineBounds = body.map { [$0.start, $0.end].map { ($0, (-margin)...margin) } } ?? []
        return lineBounds + decorations.map { ($0.anchor, ($0.verticalBounds.lowerBound - lineWidth / 2)...($0.verticalBounds.upperBound + lineWidth / 2)) }
    }
}

struct GrandStaffDirectionLineLayout {
    private typealias Endpoint = ScoreDirectionLineEndpoint
    private typealias Segment = GrandStaffDirectionLineSegment
    private typealias Point = Segment.Point
    private typealias Decoration = Segment.Decoration

    static func prepare(pairing: ScoreDirectionLinePairing, marks: [GrandStaffNotationMark],
                        spacing: GrandStaffHorizontalSpacingService.Layout,
                        staffLayout: ScoreStaffLayout = .init(),
                        metrics: GrandStaffEngravingMetrics = .init()) -> [GrandStaffDirectionLineSegment] {
        func position(_ endpoint: Endpoint) -> Double {
            spacing.rhythmicPosition(atTick: endpoint.tick, atSource: endpoint.sourceLocation)
                ?? spacing.barlinePosition(atTick: endpoint.tick, atSource: endpoint.sourceLocation)
                ?? spacing.position(at: Double(endpoint.tick), atSource: endpoint.sourceLocation)
        }
        let marksBySource = Dictionary(grouping: marks.compactMap {
            markAnchor($0, spacing: spacing, metrics: metrics)
        }, by: \.sourceID)
        func sameDirection(_ endpoint: Endpoint) -> [MarkAnchor] {
            (marksBySource[endpoint.occurrenceID.sourceID] ?? []).filter {
                $0.tick == endpoint.tick && $0.staffNumber == endpoint.displayStaff
                    && $0.sourceLocation?.measure == endpoint.sourceLocation?.measure
            }
        }
        func endpointMark(_ endpoint: Endpoint) -> MarkAnchor? {
            sameDirection(endpoint).first { $0.sourceElementOrdinal == endpoint.elementOrdinal }
        }

        var segments: [Segment] = []
        for span in pairing.performedSpans {
            let endpoints = span.endpoints
            guard let first = endpoints.first, endpoints.count > 1 else { continue }
            let family = first.family
            guard family != .pedal || first.printsLine == true else { continue }
            let placement = first.appearance.style.placement
                ?? (first.appearance.style.declaredFields.contains(.placement) ? nil
                    : (family == .pedal || first.octaveDirection == .up ? .below : .above))
            let below = placement == .below
            let linkedWord = (family == .bracket || family == .dashes) ? sameDirection(first).last {
                $0.isWord && $0.sourceElementOrdinal < first.elementOrdinal
            } : nil
            let firstMark = endpointMark(first) ?? linkedWord
            let inheritedY = GrandStaffWrittenPosition(first.appearance.style)?.defaultY.map { -$0 }
                ?? firstMark?.point.y
            func anchor(_ endpoint: Endpoint) -> Point {
                if let mark = endpointMark(endpoint) { return mark.point }
                let explicit = GrandStaffWrittenPosition(endpoint.appearance.style)
                let x = explicit?.x(automatic: position(endpoint),
                    origin: spacing.barlinePosition(atTick: endpoint.measureStartTick, atSource: endpoint.sourceLocation)
                        ?? spacing.position(at: Double(endpoint.measureStartTick), atSource: endpoint.sourceLocation))
                    ?? position(endpoint)
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(
                    staffNumber: endpoint.displayStaff, atTick: endpoint.tick, atSource: endpoint.sourceLocation))
                let automaticY = inheritedY ?? (below ? dimensions.height + 2.2 : -4.2)
                let y = -(explicit?.y(automatic: -automaticY, origin: 0) ?? -automaticY)
                return .init(x: x, staffAnchor: .init(endpoint.displayStaff, atTick: endpoint.tick, atSource: endpoint.sourceLocation), y: y)
            }
            var points = endpoints.map(anchor)
            guard points.allSatisfy({ GrandStaffStaffGeometry.Dimensions.canRepresent([$0.x, $0.y]) }) else { continue }
            if let linkedWord,
               GrandStaffWrittenPosition(first.appearance.style)?.defaultX == nil {
                let p = linkedWord.point
                let bounds = linkedWord.bounds
                points[0] = .init(x: max(points[0].x, p.x + bounds.maxX + 0.25),
                    staffAnchor: points[0].staffAnchor, y: points[0].y)
            }
            func bracketCap(_ endpoint: Endpoint, point: Point, start: Bool, direction: Double, color: UInt32?) -> Decoration? {
                let length = (GrandStaffLineStyle.staffSpaces(endpoint.endLength, within: 0...Double.infinity) ?? 0.8)
                    * metrics.editorialScale(endpoint.editorial)
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([length, point.x + length, point.x - length,
                    point.y + length, point.y - length]) else { return nil }
                let kind: Decoration.Kind
                switch endpoint.lineEnd {
                case .up: kind = .jog([-length])
                case .down: kind = .jog([length])
                case .both: kind = .jog([-length, length])
                case .arrow: kind = .arrow(direction: (start ? -1 : 1) * direction, length: length)
                default: return nil
                }
                return .init(anchor: point, kind: kind, argb: endpoint.appearance.style.color ?? color)
            }
            var activeStyle = first.appearance
            var printsLine = first.printsLine
            var phase = 0.0
            var priorStyle: GrandStaffLineStyle?
            func notchWidth(_ i: Int) -> Double {
                guard i > 0, i + 1 < points.count else { return 0 }
                return min(0.45, abs(points[i].x - points[i-1].x) / 3,
                    abs(points[i+1].x - points[i].x) / 3)
            }
            for i in 0..<(points.count - 1) {
                let a = points[i], b = points[i+1]
                let start = endpoints[i], end = endpoints[i+1]
                activeStyle = activeStyle.merging(start.appearance)
                printsLine = start.printsLine ?? printsLine
                if family == .pedal && printsLine == false { continue }
                let isFirst = i == 0, isLast = i == points.count - 2
                let defaultLineType: ScoreWrittenLineType = family == .octaveShift || family == .dashes ? .dashed : .solid
                let style = GrandStaffLineStyle(
                    lineType: activeStyle.lineType ?? defaultLineType,
                    dashLength: GrandStaffLineStyle.dashLength(activeStyle.dashLength) ?? 0.65,
                    spaceLength: GrandStaffLineStyle.dashLength(activeStyle.spaceLength) ?? 0.45,
                    argb: activeStyle.style.color)
                if priorStyle != style { phase = 0 }
                priorStyle = style
                var decorations: [Decoration] = []
                var left = a.x, right = b.x
                let direction = b.x >= a.x ? 1.0 : -1.0
                let color = style.argb
                let endColor = end.appearance.style.color ?? color
                let editorialScale = metrics.editorialScale(start.editorial ?? first.editorial)
                let hook: [Double] = [(below ? -0.8 : 0.8) * editorialScale]
                if isFirst || family == .octaveShift, let bounds = endpointMark(start)?.bounds {
                    left += direction > 0 ? max(0, bounds.maxX) + 0.25 : min(0, bounds.minX) - 0.25
                }
                if family == .octaveShift || (isLast && family == .pedal),
                   let bounds = endpointMark(end)?.bounds {
                    right += direction > 0 ? min(0, bounds.minX) - 0.25 : max(0, bounds.maxX) + 0.25
                }
                switch family {
                case .pedal:
                    if isFirst, start.pedalAction != .resume, endpointMark(start) == nil {
                        decorations.append(.init(anchor: a, kind: .jog(hook), argb: color))
                    }
                    if start.pedalAction == .change, notchWidth(i) > 0 {
                        let w = notchWidth(i)
                        decorations.append(.init(anchor: a, kind: .notch(halfWidth: w, height: hook[0]), argb: color))
                        left += direction * w
                    }
                    if end.pedalAction == .change { right -= direction * notchWidth(i+1) }
                    if isLast, end.pedalAction == .stop, endpointMark(end) == nil {
                        decorations.append(.init(anchor: b, kind: .jog(hook), argb: endColor))
                    }
                case .octaveShift:
                    if isLast { decorations.append(.init(anchor: b, kind: .jog(hook), argb: endColor)) }
                case .bracket:
                    if isFirst, let d = bracketCap(start, point: a, start: true, direction: direction, color: color) { decorations.append(d) }
                    if isLast, let d = bracketCap(end, point: b, start: false, direction: direction, color: endColor) { decorations.append(d) }
                case .dashes: break
                }
                // A visible point label already carries its own enclosure.
                // For a bare span, put the corresponding side at its actual
                // endpoint; the decoration survives clipping only there.
                let enclosureBounds = CGRect(x: -0.15, y: -0.5, width: 0.3, height: 1)
                if isFirst, endpointMark(start) == nil && linkedWord == nil {
                    let path = metrics.editorialEnclosurePath(bounds: enclosureBounds, editorial: start.editorial, side: .left)
                    if !path.isEmpty { decorations.append(.init(anchor: a, kind: .editorial(path), argb: color)) }
                }
                if isLast, endpointMark(end) == nil {
                    let path = metrics.editorialEnclosurePath(bounds: enclosureBounds, editorial: end.editorial ?? first.editorial, side: .right)
                    if !path.isEmpty { decorations.append(.init(anchor: b, kind: .editorial(path), argb: endColor)) }
                }
                let width = b.x - a.x
                let widthRole: ScoreEngravingDefaults.LineRole = switch family {
                case .octaveShift: .octaveShift
                case .pedal: .pedal
                case .bracket: .bracket
                case .dashes: .dashes
                }
                let body: GrandStaffLineBody?
                if width != 0, (right - left) * direction > 0,
                   GrandStaffStaffGeometry.Dimensions.canRepresent([left, right]), width.isFinite, (b.y - a.y).isFinite {
                    body = .init(start: a.interpolated(to: b, fraction: (left-a.x)/width, x: left),
                        end: a.interpolated(to: b, fraction: (right-a.x)/width, x: right), phase: phase)
                    phase += abs(right-left)
                } else if width == 0 {
                    body = .init(start: a, end: b, phase: phase)
                } else { body = nil }
                if body != nil || !decorations.isEmpty {
                    segments.append(.init(startEndpoint: start, endEndpoint: end, appearance: style,
                        body: body, decorations: decorations, lineWidth: metrics.lineWidth(widthRole, fallback: 0.16) * editorialScale))
                }
            }
        }
        return segments
    }

    /// The line renderer only needs measured point-mark anchors, not the
    /// note ornaments and other presentation values carried by the full mark.
    private struct MarkAnchor {
        let sourceID: ScoreDirectionSourceID
        let sourceLocation: ScoreSourceLocation?
        let sourceElementOrdinal: Int
        let tick: Int
        let staffNumber: Int
        let isWord: Bool
        let point: Point
        let bounds: GrandStaffGlyphBounds
    }

    private static func markAnchor(_ mark: GrandStaffNotationMark,
                                   spacing: GrandStaffHorizontalSpacingService.Layout,
                                   metrics: GrandStaffEngravingMetrics) -> MarkAnchor? {
        guard let ink = mark.pointInk, case let .direction(occurrence) = ink.source.owner else { return nil }
        func position(_ tick: Int) -> Double {
            spacing.rhythmicPosition(atTick: tick, atSource: mark.sourceLocation)
                ?? spacing.barlinePosition(atTick: tick, atSource: mark.sourceLocation)
                ?? spacing.position(at: Double(tick), atSource: mark.sourceLocation)
        }
        let origin: Double
        if mark.writtenPosition?.defaultX != nil {
            switch ink.source.horizontalOrigin {
            case .measureBoundary:
                origin = spacing.barlinePosition(atTick: ink.source.horizontalOriginTick, atSource: mark.sourceLocation)
                    ?? position(ink.source.horizontalOriginTick)
            case .musicalPosition:
                origin = spacing.rhythmicPosition(atTick: ink.source.horizontalOriginTick, atSource: mark.sourceLocation)
                    ?? position(ink.source.horizontalOriginTick)
            }
        } else {
            origin = spacing.rhythmicPosition(atTick: mark.tick, atSource: mark.sourceLocation) ?? position(mark.tick)
        }
        let point = Point(x: origin + (mark.writtenXOffset ?? mark.rightOffsetStaffSpaces ?? 0),
            staffAnchor: .init(mark.staffNumber, atTick: mark.tick, atSource: mark.sourceLocation),
            y: mark.dimensions.height + mark.pointBaselineFromStaffBottom(metrics: metrics))
        return .init(sourceID: occurrence.sourceID, sourceLocation: mark.sourceLocation,
            sourceElementOrdinal: ink.source.sourceElementOrdinal,
            tick: mark.tick, staffNumber: mark.staffNumber, isWord: mark.kind == .text || mark.kind == .rehearsal,
            point: point, bounds: ink.bounds)
    }

    static func visible(_ segments: [GrandStaffDirectionLineSegment],
                        spacing: GrandStaffHorizontalSpacingService.Layout,
                        scrollPosition: Double, viewportWidth: Double,
                        activeTickRange: Range<Int>?, activePositionRange: ClosedRange<Double>? = nil) -> [GrandStaffDirectionLineSegment] {
        let origin = scrollPosition - viewportWidth / 2
        func position(_ tick: Int) -> Double {
            spacing.rhythmicPosition(atTick: tick) ?? spacing.barlinePosition(atTick: tick)
                ?? spacing.position(at: Double(tick))
        }
        let lower = max(origin, activePositionRange?.lowerBound ?? activeTickRange.map { position($0.lowerBound) } ?? origin)
        let upper = min(origin + viewportWidth, activePositionRange?.upperBound ?? activeTickRange.map { position($0.upperBound) } ?? origin + viewportWidth)
        guard lower < upper else { return [] }
        return segments.compactMap { $0.clipped(lower: lower, upper: upper, origin: origin) }
    }
}
