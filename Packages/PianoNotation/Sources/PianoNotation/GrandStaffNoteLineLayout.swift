import Foundation
import MusicCore
import SwiftUI

/// The source span is prepared once; scrolling clips that geometry, not its identity.
struct GrandStaffNoteLineSegment: Equatable, Sendable {
    typealias Point = GrandStaffLinePoint

    struct Wave: Equatable, Sendable {
        let tile: GrandStaffGlyphToken
        let leading: GrandStaffGlyphToken?
        let trailing: GrandStaffGlyphToken?
        var fontScale: Double = 1

        func halfHeight(metrics: GrandStaffEngravingMetrics) -> Double {
            guard let bounds = metrics.lineGlyphMetrics(for: tile)?.bounds else { return 0 }
            let baseline = (bounds.minY + bounds.maxY) / 2
            return [tile, leading, trailing].compactMap { $0 }.compactMap {
                metrics.lineGlyphMetrics(for: $0)?.bounds
            }.map { max(abs($0.minY - baseline), abs($0.maxY - baseline)) * fontScale }.max() ?? 0
        }
    }

    struct Label: Equatable, Sendable {
        let text: String
        let path: Path
        var bounds: CGRect { path.boundingRect }
    }

    enum EndpointIdentity: Equatable, Sendable {
        case note(source: ScoreNotationSourceID, visit: ScoreNoteOccurrenceID)
        case barline(ScoreBarlineLineContinuation.OccurrenceID)
    }

    let kind: ScoreNoteLinePairing.Kind
    let startIdentity: EndpointIdentity
    let endIdentity: EndpointIdentity
    let startTick: Int
    let endTick: Int
    let start: Point
    let end: Point
    let appearance: GrandStaffLineStyle
    let wave: Wave?
    let label: Label?
    var editorialScale: Double = 1
    var leadingEnclosure: Path = Path()
    var trailingEnclosure: Path = Path()
    /// Source horizontal length and clipped distance, in staff spaces.
    let sourceWidth: Double
    let phase: Double

    var labelFraction: Double? {
        guard label != nil, sourceWidth > 0 else { return nil }
        let fraction = (sourceWidth / 2 - phase) / (end.x - start.x)
        return (0..<1).contains(fraction) ? fraction : nil
    }

    func translated(origin: Double) -> Self {
        .init(kind: kind, startIdentity: startIdentity, endIdentity: endIdentity,
            startTick: startTick, endTick: endTick,
            start: .init(x: start.x - origin, staffAnchor: start.staffAnchor, y: start.y),
            end: .init(x: end.x - origin, staffAnchor: end.staffAnchor, y: end.y),
            appearance: appearance, wave: wave, label: label, editorialScale: editorialScale,
            leadingEnclosure: leadingEnclosure, trailingEnclosure: trailingEnclosure,
            sourceWidth: sourceWidth, phase: phase)
    }

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        let a = max(start.x, lower), b = min(end.x, upper)
        guard a < b, start.x < end.x else { return nil }
        let width = end.x - start.x
        return .init(kind: kind, startIdentity: startIdentity, endIdentity: endIdentity,
            startTick: startTick, endTick: endTick,
            start: start.interpolated(to: end, fraction: (a - start.x) / width, x: a - origin),
            end: start.interpolated(to: end, fraction: (b - start.x) / width, x: b - origin),
            appearance: appearance, wave: wave, label: label,
            editorialScale: editorialScale,
            leadingEnclosure: a == start.x ? leadingEnclosure : Path(),
            trailingEnclosure: b == end.x ? trailingEnclosure : Path(),
            sourceWidth: sourceWidth, phase: phase + a - start.x)
    }
}

struct GrandStaffNoteLineLayout {
    struct Anchor {
        let tick: Int
        let staff: Int
        let staffStep: Int
        var sourceLocation: ScoreSourceLocation? = nil
    }

    private enum WrittenEndpoint {
        case note(ScoreNoteLinePairing.Endpoint, ScoreNoteLinePairing.Visit)
        case barline(ScoreBarlineLineContinuation)

        var tick: Int {
            switch self {
            case .note(_, let visit): visit.tick
            case .barline(let boundary): boundary.tick
            }
        }

        var appearance: ScoreLineAppearance {
            switch self {
            case .note(let endpoint, _): endpoint.notation.lineAppearance
            case .barline(let boundary): boundary.appearance
            }
        }

        var editorial: ScoreEditorial? {
            switch self {
            case .note(let endpoint, _): endpoint.notation.editorial
            case .barline(let boundary): boundary.editorial
            }
        }

        var style: ScoreWrittenStyle { appearance.style }

        var placement: ScorePlacement? {
            switch self {
            case .note(let endpoint, _): endpoint.notation.style.placement
            case .barline(let boundary): boundary.appearance.style.placement
            }
        }

        var identity: GrandStaffNoteLineSegment.EndpointIdentity? {
            switch self {
            case .note(let endpoint, let visit):
                endpoint.notation.sourceID.map { .note(source: $0, visit: visit.noteID) }
            case .barline(let boundary):
                .barline(boundary.occurrenceID)
            }
        }

        var text: String? {
            if case .note(let endpoint, _) = self { return endpoint.notation.text }
            return nil
        }
    }

    static func prepare(
        pairing: ScoreNoteLinePairing,
        anchors: [ScoreNoteOccurrenceID: Anchor],
        items: [GrandStaffNotationItem],
        marks: [GrandStaffNotationMark],
        spacing: GrandStaffHorizontalSpacingService.Layout,
        writtenBarlines: [ScoreWrittenBarline] = [],
        staffLayout: ScoreStaffLayout = .init(), metrics: GrandStaffEngravingMetrics = .init()
    ) -> [GrandStaffNoteLineSegment] {
        guard !pairing.occurrences.isEmpty else { return [] }
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let barlinesByMeasure = Dictionary(grouping: writtenBarlines, by: \.measureOccurrenceID)
        let marksByItem = Dictionary(grouping: marks.filter { $0.measuredInkBounds != nil }) {
            $0.attachedItemID
        }
        let horizontalLimit = max(256, spacing.rhythmicPositionsByTick.values.max() ?? 0) + 256
        let horizontalRange = -horizontalLimit...horizontalLimit
        let verticalRange = -64.0...64.0

        func position(at tick: Int, source: ScoreSourceLocation? = nil) -> Double {
            spacing.rhythmicPosition(atTick: tick, atSource: source)
                ?? spacing.position(at: Double(tick), atSource: source)
        }

        func point(
            endpoint: ScoreNoteLinePairing.Endpoint, visit: ScoreNoteLinePairing.Visit,
            kind: ScoreNoteLinePairing.Kind, ordinal: Int, count: Int,
            inheritedPlacement: ScorePlacement?, waveHalfHeight: Double, explicit: Bool
        ) -> GrandStaffNoteLineSegment.Point? {
            guard let anchor = anchors[visit.noteID] else { return nil }
            let item = itemsByID[visit.noteID.description]
            let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: anchor.staff, atTick: anchor.tick, atSource: anchor.sourceLocation))
            let scale = (item.map { $0.glyphScale(metrics: metrics) } ?? 1) * dimensions.inkScale
            let noteBounds = item?.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
            let center = item.map { $0.noteheadXOffset * metrics.noteheadColumnWidth * scale } ?? 0
            let noteLeft = center + noteBounds.minX * scale
            let localExtents = item?.horizontalInkExtents(metrics: metrics) ?? (left: 0, right: 0)
            let extents = (left: localExtents.left * dimensions.inkScale, right: localExtents.right * dimensions.inkScale)
            let attributes = endpoint.notation.style
            let below = (endpoint.notation.style.placement ?? inheritedPlacement) == .below
            let noteY = dimensions.height - dimensions.baseline(anchor.staffStep)
            var x = position(at: anchor.tick, source: anchor.sourceLocation)
            var y = noteY
            if kind == .wavyLine {
                // Use the actual owning ornament's ink edge when present;
                // otherwise clear the outermost staff and notehead.
                let clearance = waveHalfHeight + metrics.accidentalNoteheadGap
                let innerEdge = below ? max(dimensions.height, noteY - noteBounds.minY * scale)
                    : min(0, noteY - noteBounds.maxY * scale)
                y = below ? max(dimensions.height + 1.5, noteY + 1.5, innerEdge + clearance)
                    : min(-1.5, noteY - 1.5, innerEdge - clearance)
                let attached = (marksByItem[visit.noteID.description] ?? []).filter {
                    $0.placement == (below ? .below : .above)
                }
                for mark in attached {
                    guard let ink = mark.measuredInkBounds,
                          let baseline = mark.measuredInkBaselineFromStaffBottom(metrics: metrics)
                    else { continue }
                    let centerY = mark.dimensions.height + baseline - (ink.minY + ink.maxY) / 2
                    if mark.ornamentInk != nil, ordinal == 0 {
                        let ornamentX = mark.writtenXOffset.map { position(at: mark.tick, source: mark.sourceLocation) + $0 } ?? position(at: anchor.tick, source: anchor.sourceLocation)
                        x = max(x, ornamentX + ink.maxX + 0.25)
                        y = below ? max(y, centerY) : min(y, centerY)
                    } else {
                        let outer = mark.dimensions.height + baseline - (below ? ink.minY : ink.maxY)
                        y = below ? max(y, outer + clearance) : min(y, outer - clearance)
                    }
                }
                if ordinal == count - 1 { x += extents.right }
            } else {
                x += ordinal == 0 ? extents.right + 0.25 : -extents.left - 0.25
            }

            if explicit {
                if let defaultX = GrandStaffLineStyle.staffSpaces(attributes.position.defaultX, within: horizontalRange) {
                    x = position(at: anchor.tick, source: anchor.sourceLocation) + noteLeft + defaultX
                }
                x += GrandStaffLineStyle.staffSpaces(attributes.position.relativeX, within: horizontalRange) ?? 0
                y = GrandStaffLineStyle.staffSpaces(attributes.position.defaultY, within: verticalRange).map { -$0 } ?? y
                let adjustedY = y - (GrandStaffLineStyle.staffSpaces(attributes.position.relativeY, within: verticalRange) ?? 0)
                if verticalRange.contains(adjustedY) { y = adjustedY }
            }
            return .init(x: x, staffAnchor: .init(anchor.staff, atTick: anchor.tick, atSource: anchor.sourceLocation), y: y)
        }

        func lineGlyph(_ name: ScoreNoteLineGlyph) -> GrandStaffGlyphToken? {
            GrandStaffGlyphToken(rawValue: name.rawValue)
        }

        func capTile(_ glyph: ScoreNoteLineGlyph) -> ScoreNoteLineGlyph {
            switch glyph {
            case .wiggleCircularStart, .wiggleCircularEnd: .wiggleCircular
            case .wiggleVibratoStart: .wiggleVibrato
            case .wiggleArpeggiatoUpSwash, .wiggleArpeggiatoUpArrow: .wiggleArpeggiatoUp
            case .wiggleArpeggiatoDownSwash, .wiggleArpeggiatoDownArrow: .wiggleArpeggiatoDown
            default: glyph
            }
        }

        func label(_ endpoint: WrittenEndpoint, style: GrandStaffEditorialStyle) -> GrandStaffNoteLineSegment.Label? {
            guard let text = endpoint.text, !text.isEmpty else { return nil }
            let ink = GrandStaffWrittenTextInk.measure(text, attributes: endpoint.style,
                referenceEmStaffSpaces: 0.85, metrics: metrics)
            guard !ink.path.isEmpty else { return nil }
            return .init(text: text, path: Path(ink.path).applying(.init(scaleX: style.scale, y: style.scale)))
        }

        return pairing.occurrences.flatMap { occurrence -> [GrandStaffNoteLineSegment] in
            let span = occurrence.span
            guard span.isVisible, span.endpoints.count == occurrence.visits.count else { return [] }
            let notes = zip(span.endpoints, occurrence.visits).map { WrittenEndpoint.note($0, $1) }
            func source(_ endpoint: WrittenEndpoint) -> ScoreSourceLocation? {
                switch endpoint {
                case .note(_, let visit): anchors[visit.noteID]?.sourceLocation
                case .barline(let boundary): boundary.sourceLocation
                }
            }
            // Coincident-time endpoints retain their real measure and source order.
            let endpoints = (notes + occurrence.barlineVisits.map(WrittenEndpoint.barline))
                .enumerated().sorted {
                    if $0.element.tick != $1.element.tick { return $0.element.tick < $1.element.tick }
                    if let a = source($0.element), let b = source($1.element) {
                        if a.isAfter(b) { return false }
                        if b.isAfter(a) { return true }
                    }
                    if case .barline = $0.element, case .note = $1.element { return true }
                    if case .note = $0.element, case .barline = $1.element { return false }
                    return $0.offset < $1.offset
                }.map(\.element)
            guard let first = endpoints.first else { return [] }
            // An explicitly unknown glyph cannot masquerade as a regular trill.
            // Keep its source fallback, but do not fabricate its line.
            guard span.endpoints.allSatisfy({ $0.notation.hasSupportedNoteLineAppearance }) else { return [] }
            var inheritedAppearance: ScoreLineAppearance = .init()
            let editorials = (0..<(endpoints.count - 1)).map { i in
                GrandStaffEditorialStyle([endpoints[i].editorial, endpoints[i + 1].editorial]
                    + endpoints[..<i].reversed().map(\.editorial), metrics: metrics)
            }
            let styles = (0..<(endpoints.count - 1)).compactMap { i -> (GrandStaffLineStyle, GrandStaffNoteLineSegment.Wave?)? in
                let start = endpoints[i], end = endpoints[i + 1]
                inheritedAppearance = inheritedAppearance.merging(start.appearance)
                let resolved = end.appearance.merging(inheritedAppearance)
                let type = resolved.lineType
                    ?? (span.kind == .slide ? .solid : .wavy)
                let appearance = GrandStaffLineStyle(lineType: type,
                    dashLength: GrandStaffLineStyle.dashLength(resolved.dashLength) ?? 0.65,
                    spaceLength: GrandStaffLineStyle.dashLength(resolved.spaceLength) ?? 0.45,
                    argb: resolved.style.color)
                let wave: GrandStaffNoteLineSegment.Wave?
                if type == .wavy {
                    let explicitName = resolved.style.smuflName.flatMap(ScoreNoteLineGlyph.init(rawValue:))
                    let tileName = explicitName.map(capTile) ?? (span.kind == .wavyLine ? .wiggleTrill : .wiggleGlissando)
                    guard let tile = lineGlyph(tileName) else { return nil }
                    let startName = start.style.smuflName.flatMap(ScoreNoteLineGlyph.init(rawValue:))
                    let endName = end.style.smuflName.flatMap(ScoreNoteLineGlyph.init(rawValue:))
                    wave = .init(tile: tile,
                        leading: startName.flatMap { $0.isCap ? lineGlyph($0) : nil },
                        trailing: i == endpoints.count - 2
                            ? endName.flatMap { $0.isCap || capTile($0) != tileName ? lineGlyph($0) : nil } : nil,
                        fontScale: metrics.musicFontRatio(resolved.style.fontSize) * editorials[i].scale)
                } else { wave = nil }
                return (appearance, wave)
            }
            guard styles.count == endpoints.count - 1 else { return [] }
            let waveHeights = styles.map { $0.1?.halfHeight(metrics: metrics) ?? 0 }
            func points(explicit: Bool) -> [GrandStaffNoteLineSegment.Point] {
                var inheritedStaff = 1
                var inheritedPlacement = first.placement
                var result: [GrandStaffNoteLineSegment.Point] = []
                for (ordinal, endpoint) in endpoints.enumerated() {
                    let waveHeight = max(ordinal > 0 ? waveHeights[ordinal - 1] : 0,
                        ordinal < waveHeights.count ? waveHeights[ordinal] : 0)
                    let resolved: GrandStaffNoteLineSegment.Point
                    switch endpoint {
                    case .note(let note, let visit):
                        guard let anchor = anchors[visit.noteID],
                              let notePoint = point(endpoint: note, visit: visit, kind: span.kind, ordinal: ordinal,
                                count: endpoints.count, inheritedPlacement: inheritedPlacement,
                                waveHalfHeight: waveHeight, explicit: explicit) else { return [] }
                        inheritedStaff = anchor.staff
                        resolved = notePoint
                    case .barline(let boundary):
                        let location = barlinesByMeasure[boundary.measureOccurrenceID]?.first {
                            $0.sourceOrdinal == boundary.barlineOrdinal
                        }?.location ?? boundary.location
                        guard let origin = spacing.barlinePosition(atTick: boundary.tick,
                            atSource: boundary.sourceLocation, location: location) else { return [] }
                        let staff = boundary.displayStaff ?? inheritedStaff
                        let below = (endpoint.placement ?? inheritedPlacement) == .below
                        let clearance = waveHeight + metrics.accidentalNoteheadGap
                        let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(
                            staffNumber: staff, atTick: boundary.tick, atSource: boundary.sourceLocation))
                        var x = origin
                        var y = below ? dimensions.height + max(1.5, clearance) : min(-1.5, -clearance)
                        if explicit {
                            x += GrandStaffLineStyle.staffSpaces(endpoint.style.position.defaultX, within: horizontalRange) ?? 0
                            x += GrandStaffLineStyle.staffSpaces(endpoint.style.position.relativeX, within: horizontalRange) ?? 0
                            y = GrandStaffLineStyle.staffSpaces(endpoint.style.position.defaultY, within: verticalRange).map { -$0 } ?? y
                            let adjustedY = y - (GrandStaffLineStyle.staffSpaces(endpoint.style.position.relativeY, within: verticalRange) ?? 0)
                            if verticalRange.contains(adjustedY) { y = adjustedY }
                        }
                        inheritedStaff = staff
                        resolved = .init(x: x, staffAnchor: .init(staff, atTick: boundary.tick, atSource: boundary.sourceLocation), y: y)
                    }
                    inheritedPlacement = endpoint.placement ?? inheritedPlacement
                    result.append(resolved)
                }
                return result
            }
            let explicit = points(explicit: true)
            let positions = zip(explicit, explicit.dropFirst()).allSatisfy { $0.x < $1.x }
                ? explicit : points(explicit: false)
            guard positions.count == endpoints.count else { return [] }

            // An ordinary same-staff extension stays at one level. Explicit
            // positions and cross-staff/placement changes remain distinct.
            let resolvedPoints: [GrandStaffNoteLineSegment.Point]
            if span.kind == .wavyLine,
               Set(positions.map { $0.staffAnchor.staffNumbers }).count == 1,
               endpoints.allSatisfy({
                   !$0.style.declaredFields.contains(.defaultY) && !$0.style.declaredFields.contains(.relativeY)
                       && ($0.placement ?? first.placement ?? .above) == (first.placement ?? .above)
               }) {
                let below = first.placement == .below
                let y = below ? positions.map(\.y).max() : positions.map(\.y).min()
                resolvedPoints = positions.map { .init(x: $0.x, staffAnchor: $0.staffAnchor, y: y ?? $0.y) }
            } else { resolvedPoints = positions }

            return (0..<(endpoints.count - 1)).compactMap { i in
                let start = endpoints[i], end = endpoints[i + 1]
                let a = resolvedPoints[i], b = resolvedPoints[i + 1]
                guard a.x < b.x, let startIdentity = start.identity, let endIdentity = end.identity else { return nil }
                let (appearance, wave) = styles[i]
                let style = editorials[i]
                let endStyle = GrandStaffEditorialStyle([end.editorial, start.editorial], metrics: metrics)
                let height = max(style.scale, 2 * (wave?.halfHeight(metrics: metrics) ?? 0))
                return .init(kind: span.kind, startIdentity: startIdentity, endIdentity: endIdentity,
                    startTick: start.tick, endTick: end.tick,
                    start: a, end: b, appearance: appearance, wave: wave,
                    label: label(start, style: style) ?? (i == endpoints.count - 2 ? label(end, style: endStyle) : nil),
                    editorialScale: style.scale,
                    leadingEnclosure: i == 0 ? style.endpointEnclosure(height: height, side: .left, metrics: metrics) : Path(),
                    trailingEnclosure: i == endpoints.count - 2
                        ? endStyle.endpointEnclosure(height: height, side: .right, metrics: metrics) : Path(),
                    sourceWidth: b.x - a.x, phase: 0)
            }
        }
    }

    static func visible(
        _ lines: [GrandStaffNoteLineSegment], spacing: GrandStaffHorizontalSpacingService.Layout,
        scrollPosition: Double, viewportWidth: Double, activeTickRange: Range<Int>?, activePositionRange: ClosedRange<Double>? = nil
    ) -> [GrandStaffNoteLineSegment] {
        let origin = scrollPosition - viewportWidth / 2
        let lower = max(origin, activePositionRange?.lowerBound ?? activeTickRange.map { spacing.position(at: Double($0.lowerBound)) } ?? origin)
        let upper = min(origin + viewportWidth,
            activePositionRange?.upperBound ?? activeTickRange.map { spacing.position(at: Double($0.upperBound)) } ?? origin + viewportWidth)
        guard lower < upper else { return [] }
        return lines.compactMap { line in
            guard line.start.x < upper, line.end.x > lower else { return nil }
            let source: GrandStaffNoteLineSegment
            if let activePositionRange {
                guard let clipped = line.clipped(lower: activePositionRange.lowerBound,
                    upper: activePositionRange.upperBound, origin: 0) else { return nil }
                source = clipped
            } else if let activeTickRange {
                guard let clipped = line.clipped(
                    lower: spacing.position(at: Double(activeTickRange.lowerBound)),
                    upper: spacing.position(at: Double(activeTickRange.upperBound)), origin: 0) else { return nil }
                source = clipped
            } else { source = line }
            // Screen clipping belongs to the Canvas rectangle. Replacing the
            // endpoints would cut a sloped stroke perpendicular to itself.
            return source.translated(origin: origin)
        }
    }
}
