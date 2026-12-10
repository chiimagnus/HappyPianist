import Foundation
import MusicCore

/// The source span is prepared once; scrolling clips that geometry, not its identity.
struct GrandStaffNoteLineSegment: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let x: Double
        let staffBlend: Double
        /// Positive down from the corresponding top staff line.
        let y: Double

        func interpolated(to other: Self, fraction: Double, x: Double) -> Self {
            .init(x: x, staffBlend: staffBlend + (other.staffBlend - staffBlend) * fraction,
                y: y + (other.y - y) * fraction)
        }
    }

    struct Wave: Equatable, Sendable {
        let tile: GrandStaffGlyphToken
        let leading: GrandStaffGlyphToken?
        let trailing: GrandStaffGlyphToken?

        func halfHeight(metrics: GrandStaffEngravingMetrics) -> Double {
            guard let bounds = metrics.lineGlyphMetrics(for: tile)?.bounds else { return 0 }
            let baseline = (bounds.minY + bounds.maxY) / 2
            return [tile, leading, trailing].compactMap { $0 }.compactMap {
                metrics.lineGlyphMetrics(for: $0)?.bounds
            }.map { max(abs($0.minY - baseline), abs($0.maxY - baseline)) }.max() ?? 0
        }
    }

    struct Label: Equatable, Sendable {
        let text: String
        let fontFamily: String?
        let fontSize: Double
        let italic: Bool
        let bold: Bool
    }

    let kind: ScoreNoteLinePairing.Kind
    let startID: ScoreNotationSourceID
    let endID: ScoreNotationSourceID
    let startVisit: ScoreNoteOccurrenceID
    let endVisit: ScoreNoteOccurrenceID
    let startTick: Int
    let endTick: Int
    let start: Point
    let end: Point
    let appearance: GrandStaffLineStyle
    let wave: Wave?
    let label: Label?
    /// Source horizontal length and clipped distance, in staff spaces.
    let sourceWidth: Double
    let phase: Double

    var labelFraction: Double? {
        guard label != nil, sourceWidth > 0 else { return nil }
        let fraction = (sourceWidth / 2 - phase) / (end.x - start.x)
        return (0..<1).contains(fraction) ? fraction : nil
    }

    func clipped(lower: Double, upper: Double, origin: Double) -> Self? {
        let a = max(start.x, lower), b = min(end.x, upper)
        guard a < b, start.x < end.x else { return nil }
        let width = end.x - start.x
        return .init(kind: kind, startID: startID, endID: endID, startVisit: startVisit, endVisit: endVisit,
            startTick: startTick, endTick: endTick,
            start: start.interpolated(to: end, fraction: (a - start.x) / width, x: a - origin),
            end: start.interpolated(to: end, fraction: (b - start.x) / width, x: b - origin),
            appearance: appearance, wave: wave, label: label, sourceWidth: sourceWidth, phase: phase + a - start.x)
    }
}

struct GrandStaffNoteLineLayout {
    struct Anchor {
        let tick: Int
        let staff: Int
        let staffStep: Int
    }

    static func prepare(
        pairing: ScoreNoteLinePairing,
        anchors: [ScoreNoteOccurrenceID: Anchor],
        items: [GrandStaffNotationItem],
        marks: [GrandStaffNotationMark],
        spacing: GrandStaffHorizontalSpacingService.Layout
    ) -> [GrandStaffNoteLineSegment] {
        guard !pairing.occurrences.isEmpty else { return [] }
        let metrics = GrandStaffEngravingMetrics()
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let marksByItem = Dictionary(grouping: marks.filter { $0.measuredInkBounds != nil }) {
            $0.attachedItemID
        }
        let horizontalLimit = max(256, spacing.rhythmicPositionsByTick.values.max() ?? 0) + 256
        let horizontalRange = -horizontalLimit...horizontalLimit
        let verticalRange = -64.0...64.0

        func position(at tick: Int) -> Double {
            spacing.rhythmicPositionsByTick[tick] ?? spacing.position(at: Double(tick))
        }

        func point(
            endpoint: ScoreNoteLinePairing.Endpoint, visit: ScoreNoteLinePairing.Visit,
            kind: ScoreNoteLinePairing.Kind, ordinal: Int, count: Int,
            inheritedPlacement: String?, waveHalfHeight: Double, explicit: Bool
        ) -> GrandStaffNoteLineSegment.Point? {
            guard let anchor = anchors[visit.noteID] else { return nil }
            let item = itemsByID[visit.noteID.description]
            let scale = item.map { metrics.glyphScale(size: $0.noteSize) } ?? 1
            let noteBounds = item?.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
            let center = item.map { $0.noteheadXOffset * metrics.noteheadColumnWidth * scale } ?? 0
            let noteLeft = center + noteBounds.minX * scale
            let extents = item?.horizontalInkExtents(metrics: metrics) ?? (left: 0, right: 0)
            let attributes = endpoint.notation.attributes
            let below = (endpoint.notation.placementToken ?? inheritedPlacement) == "below"
            let noteY = 4 - Double(anchor.staffStep) / 2
            var x = position(at: anchor.tick)
            var y = noteY
            if kind == .wavyLine {
                // Use the actual owning ornament's ink edge when present;
                // otherwise clear the outermost staff and notehead.
                let clearance = waveHalfHeight + metrics.accidentalNoteheadGap
                let innerEdge = below ? max(4, noteY - noteBounds.minY * scale)
                    : min(0, noteY - noteBounds.maxY * scale)
                y = below ? max(5.5, noteY + 1.5, innerEdge + clearance)
                    : min(-1.5, noteY - 1.5, innerEdge - clearance)
                let attached = (marksByItem[visit.noteID.description] ?? []).filter {
                    $0.placement == (below ? .below : .above)
                }
                for mark in attached {
                    guard let ink = mark.measuredInkBounds,
                          let baseline = mark.measuredInkBaselineFromStaffBottom(metrics: metrics)
                    else { continue }
                    let centerY = 4 + baseline - (ink.minY + ink.maxY) / 2
                    if mark.ornamentInk != nil, ordinal == 0 {
                        let ornamentX = mark.writtenXOffset.map { position(at: mark.tick) + $0 } ?? position(at: anchor.tick)
                        x = max(x, ornamentX + ink.maxX + 0.25)
                        y = below ? max(y, centerY) : min(y, centerY)
                    } else {
                        let outer = 4 + baseline - (below ? ink.minY : ink.maxY)
                        y = below ? max(y, outer + clearance) : min(y, outer - clearance)
                    }
                }
                if ordinal == count - 1 { x += extents.right }
            } else {
                x += ordinal == 0 ? extents.right + 0.25 : -extents.left - 0.25
            }

            if explicit {
                if let defaultX = GrandStaffLineStyle.staffSpaces(attributes["default-x"], within: horizontalRange) {
                    x = position(at: anchor.tick) + noteLeft + defaultX
                }
                x += GrandStaffLineStyle.staffSpaces(attributes["relative-x"], within: horizontalRange) ?? 0
                y = GrandStaffLineStyle.staffSpaces(attributes["default-y"], within: verticalRange).map { -$0 } ?? y
                let adjustedY = y - (GrandStaffLineStyle.staffSpaces(attributes["relative-y"], within: verticalRange) ?? 0)
                if verticalRange.contains(adjustedY) { y = adjustedY }
            }
            return .init(x: x, staffBlend: anchor.staff >= 2 ? 1 : 0, y: y)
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

        func label(_ notation: ScorePerformanceNotation) -> GrandStaffNoteLineSegment.Label? {
            guard let text = notation.textToken, !text.isEmpty else { return nil }
            let attributes = notation.attributes
            let fontSize: Double
            switch attributes["font-size"] {
            case "xx-small": fontSize = 0.55
            case "x-small": fontSize = 0.65
            case "small": fontSize = 0.75
            case "medium", nil: fontSize = 0.85
            case "large": fontSize = 1.0
            case "x-large": fontSize = 1.2
            case "xx-large": fontSize = 1.45
            case let token?:
                // A numeric MusicXML size is in points. Scale with the score's
                // ordinary 14 pt staff space rather than with device pixels.
                fontSize = Double(token).flatMap { (1...96).contains($0) ? $0 / 14 : nil } ?? 0.85
            }
            let family = attributes["font-family"]?.split(separator: ",").first.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return .init(text: text, fontFamily: family, fontSize: fontSize,
                italic: attributes["font-style"] == "italic", bold: attributes["font-weight"] == "bold")
        }

        return pairing.occurrences.flatMap { occurrence -> [GrandStaffNoteLineSegment] in
            let span = occurrence.span
            guard span.isVisible, span.endpoints.count == occurrence.visits.count,
                  let first = span.endpoints.first else { return [] }
            // An explicitly unknown glyph cannot masquerade as a regular trill.
            // Keep its source fallback, but do not fabricate its line.
            guard span.endpoints.allSatisfy({ $0.notation.hasSupportedNoteLineAppearance }) else { return [] }
            let styles = (0..<(span.endpoints.count - 1)).compactMap { i -> (GrandStaffLineStyle, GrandStaffNoteLineSegment.Wave?)? in
                let start = span.endpoints[i], end = span.endpoints[i + 1]
                let attributes = [start.notation.attributes, first.notation.attributes, end.notation.attributes]
                func styleToken(_ name: String) -> String? { attributes.lazy.compactMap { $0[name] }.first }
                let type = styleToken("line-type").flatMap(ScoreWrittenLineType.init(rawValue:))
                    ?? (span.kind == .slide ? .solid : .wavy)
                let appearance = GrandStaffLineStyle(lineType: type,
                    dashLength: GrandStaffLineStyle.dashLength(styleToken("dash-length")) ?? 0.65,
                    spaceLength: GrandStaffLineStyle.dashLength(styleToken("space-length")) ?? 0.45,
                    argb: GrandStaffWrittenColor.argb(styleToken("color")))
                let wave: GrandStaffNoteLineSegment.Wave?
                if type == .wavy {
                    let explicitName = styleToken("smufl").flatMap(ScoreNoteLineGlyph.init(rawValue:))
                    let tileName = explicitName.map(capTile) ?? (span.kind == .wavyLine ? .wiggleTrill : .wiggleGlissando)
                    guard let tile = lineGlyph(tileName) else { return nil }
                    let startName = start.notation.attributes["smufl"].flatMap(ScoreNoteLineGlyph.init(rawValue:))
                    let endName = end.notation.attributes["smufl"].flatMap(ScoreNoteLineGlyph.init(rawValue:))
                    wave = .init(tile: tile,
                        leading: startName.flatMap { $0.isCap ? lineGlyph($0) : nil },
                        trailing: i == span.endpoints.count - 2
                            ? endName.flatMap { $0.isCap || capTile($0) != tileName ? lineGlyph($0) : nil } : nil)
                } else { wave = nil }
                return (appearance, wave)
            }
            guard styles.count == span.endpoints.count - 1 else { return [] }
            let waveHeights = styles.map { $0.1?.halfHeight(metrics: metrics) ?? 0 }
            func points(explicit: Bool) -> [GrandStaffNoteLineSegment.Point] {
                zip(span.endpoints, occurrence.visits).enumerated().compactMap { ordinal, pair in
                    point(endpoint: pair.0, visit: pair.1, kind: span.kind, ordinal: ordinal,
                        count: span.endpoints.count, inheritedPlacement: first.notation.placementToken,
                        waveHalfHeight: max(ordinal > 0 ? waveHeights[ordinal - 1] : 0,
                            ordinal < waveHeights.count ? waveHeights[ordinal] : 0), explicit: explicit)
                }
            }
            let explicit = points(explicit: true)
            let positions = zip(explicit, explicit.dropFirst()).allSatisfy { $0.x < $1.x }
                ? explicit : points(explicit: false)
            guard positions.count == span.endpoints.count else { return [] }

            // An ordinary same-staff extension stays at one level. Explicit
            // positions and cross-staff/placement changes remain distinct.
            let resolvedPoints: [GrandStaffNoteLineSegment.Point]
            if span.kind == .wavyLine,
               Set(positions.map(\.staffBlend)).count == 1,
               span.endpoints.allSatisfy({
                   $0.notation.attributes["default-y"] == nil && $0.notation.attributes["relative-y"] == nil
                       && ($0.notation.placementToken ?? first.notation.placementToken ?? "above")
                           == (first.notation.placementToken ?? "above")
               }) {
                let below = first.notation.placementToken == "below"
                let y = below ? positions.map(\.y).max() : positions.map(\.y).min()
                resolvedPoints = positions.map { .init(x: $0.x, staffBlend: $0.staffBlend, y: y ?? $0.y) }
            } else { resolvedPoints = positions }

            return (0..<(span.endpoints.count - 1)).compactMap { i in
                let start = span.endpoints[i], end = span.endpoints[i + 1]
                let a = resolvedPoints[i], b = resolvedPoints[i + 1]
                guard a.x < b.x, let startID = start.notation.sourceID, let endID = end.notation.sourceID else { return nil }
                let (appearance, wave) = styles[i]
                return .init(kind: span.kind, startID: startID, endID: endID,
                    startVisit: occurrence.visits[i].noteID, endVisit: occurrence.visits[i + 1].noteID,
                    startTick: occurrence.visits[i].tick, endTick: occurrence.visits[i + 1].tick,
                    start: a, end: b, appearance: appearance, wave: wave,
                    label: label(start.notation) ?? (i == span.endpoints.count - 2 ? label(end.notation) : nil),
                    sourceWidth: b.x - a.x, phase: 0)
            }
        }
    }

    static func visible(
        _ lines: [GrandStaffNoteLineSegment], spacing: GrandStaffHorizontalSpacingService.Layout,
        scrollPosition: Double, viewportWidth: Double, activeTickRange: Range<Int>?
    ) -> [GrandStaffNoteLineSegment] {
        let origin = scrollPosition - viewportWidth / 2
        let lower = max(origin, activeTickRange.map { spacing.position(at: Double($0.lowerBound)) } ?? origin)
        let upper = min(origin + viewportWidth,
            activeTickRange.map { spacing.position(at: Double($0.upperBound)) } ?? origin + viewportWidth)
        guard lower < upper else { return [] }
        return lines.compactMap { $0.clipped(lower: lower, upper: upper, origin: origin) }
    }
}
