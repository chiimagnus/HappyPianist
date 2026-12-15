import MusicCore

/// Geometry for the SDK-resolved figure spans. Pairing and format rules do not live here.
struct GrandStaffFiguredBassLayout: Equatable, Sendable {
    struct Segment: Equatable, Sendable {
        let startOwner: ScoreWrittenPointMark.Owner
        let endOwner: ScoreWrittenPointMark.Owner?
        let row: Int
        let ticks: ClosedRange<Int>
        let staff: Int
        let body: GrandStaffLineBody
        let width: Double
        let argb: UInt32?
    }
    private struct Key: Hashable {
        let measure: ScoreMeasureOccurrenceID
        let ordinal: Int
    }
    private struct Endpoint {
        let mark: GrandStaffNotationMark
        let row: GrandStaffHarmonicInk.Row
        let position: GrandStaffWrittenPosition?
        let hasText: Bool
        let y: Double

        func point() -> GrandStaffLinePoint? {
            guard let anchor = mark.pointInk?.harmonicAnchor else { return nil }
            let automaticX = hasText ? anchor.originX + row.bounds.maxX + 0.15 : anchor.noteRightX
            let x = position?.x(automatic: automaticX, origin: anchor.musicalX) ?? automaticX
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([x, y]) else { return nil }
            return .init(x: x, staffAnchor: .init(mark.staffNumber, atTick: mark.tick, atSource: mark.sourceLocation), y: y)
        }
    }
    private struct MeasuredSegment {
        let start: Endpoint
        let end: Endpoint?
        let endTick: Int
        let width: Double
        let argb: UInt32?
    }
    let segments: [Segment]
    static let empty = Self(segments: [])

    private static func measure(_ marks: [GrandStaffNotationMark],
                                metrics: GrandStaffEngravingMetrics) -> [MeasuredSegment] {
        let keyed = marks.compactMap { mark -> (Key, GrandStaffNotationMark)? in
            guard let ink = mark.pointInk, case let .measure(measure, ordinal) = ink.source.owner,
                  ink.harmonicGeometry != nil, ink.source.runs.contains(where: {
                      if case .figuredBass = $0 { return true }; return false
                  }) else { return nil }
            return (Key(measure: measure, ordinal: ordinal), mark)
        }
        let byOwner = Dictionary(uniqueKeysWithValues: keyed)
        func value(_ mark: GrandStaffNotationMark) -> ScoreFiguredBass? {
            guard let run = mark.pointInk?.source.runs.first, case let .figuredBass(value) = run,
                  value.isPrintObjectVisible != false, !value.hasUnsupportedVisibility else { return nil }
            return value
        }
        func endpoint(_ mark: GrandStaffNotationMark, row index: Int, emptyY: Double? = nil) -> Endpoint? {
            guard let ink = mark.pointInk, let figures = value(mark), figures.figures.indices.contains(index),
                  let row = ink.harmonicRows.first(where: { $0.index == index }) else { return nil }
            let figure = figures.figures[index]
            let hasText = figure.prefix != nil || figure.number != nil || figure.suffix != nil
            let position = figure.extensionLine.flatMap { GrandStaffWrittenPosition($0.style) }
            let rowY = mark.dimensions.height + mark.pointBaselineFromStaffBottom(metrics: metrics) - row.baseline + 0.12
            let automaticY = hasText ? rowY : (emptyY ?? rowY)
            let y = mark.dimensions.height
                - (position?.y(automatic: mark.dimensions.height - automaticY, origin: mark.dimensions.height)
                    ?? (mark.dimensions.height - automaticY))
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([y]) else { return nil }
            return .init(mark: mark, row: row, position: position, hasText: hasText, y: y)
        }
        var result: [MeasuredSegment] = []
        for (_, mark) in keyed {
            guard let ink = mark.pointInk, let figures = value(mark) else { continue }
            for span in figures.extensionSpans {
                guard figures.figures.indices.contains(span.figureIndex),
                      let start = endpoint(mark, row: span.figureIndex), mark.tick <= span.endTick else { continue }
                let end: Endpoint?
                if let sourceEnd = span.end {
                    guard let other = byOwner[.init(measure: sourceEnd.measure, ordinal: sourceEnd.declarationOrdinal)],
                          let resolved = endpoint(other, row: sourceEnd.figureIndex, emptyY: start.y) else { continue }
                    end = resolved
                } else { end = nil }
                let figure = figures.figures[span.figureIndex]
                let style = figure.extensionLine?.style
                let color = style?.declaredFields.contains(.color) == true ? style?.color : ink.source.style.color
                let scale = mark.dimensions.inkScale * metrics.editorialScale(ink.source.editorial)
                    * metrics.editorialScale(figure.editorial)
                result.append(.init(start: start, end: end, endTick: span.endTick,
                    width: metrics.lineWidth(.lyricExtension, fallback: 0.10) * scale, argb: color))
            }
        }
        return result
    }

    static func prepare(marks: [GrandStaffNotationMark], spacing: GrandStaffHorizontalSpacingService.Layout,
                        metrics: GrandStaffEngravingMetrics) -> Self {
        .init(segments: measure(marks, metrics: metrics).compactMap { line in
            guard let start = line.start.point(), let source = line.start.mark.pointInk?.source else { return nil }
            let end: GrandStaffLinePoint
            if let endpoint = line.end {
                guard let point = endpoint.point() else { return nil }
                end = point
            } else {
                end = .init(x: spacing.rhythmicPosition(atTick: line.endTick, atSource: line.start.mark.sourceLocation)
                    ?? spacing.position(at: Double(line.endTick), atSource: line.start.mark.sourceLocation),
                    staffAnchor: .init(line.start.mark.staffNumber, atTick: line.endTick,
                        atSource: line.start.mark.sourceLocation), y: start.y)
            }
            guard start.x < end.x,
                  GrandStaffStaffGeometry.Dimensions.canRepresent([end.x, end.y, end.x - start.x, line.width]) else { return nil }
            return .init(startOwner: source.owner, endOwner: line.end?.mark.pointInk?.source.owner,
                row: line.start.row.index, ticks: line.start.mark.tick...line.endTick, staff: line.start.mark.staffNumber,
                body: .init(start: start, end: end, phase: 0), width: line.width, argb: line.argb)
        })
    }

    /// Resolve the same vertical endpoints before horizontal spacing, so the
    /// shared staff gaps and the vertical marks use one conservative envelope.
    static func measuredExtentSteps(marks: [GrandStaffNotationMark], staffLayout: ScoreStaffLayout,
                                    metrics: GrandStaffEngravingMetrics) -> [GrandStaffStaffGeometry.Extent] {
        measure(marks, metrics: metrics).flatMap { line in
            let endStaff = line.end?.mark.staffNumber ?? line.start.mark.staffNumber
            let endpoints = [(line.start.mark.tick, line.start.mark.staffNumber, line.start.y, line.start.mark.sourceLocation),
                             (line.endTick, endStaff, line.end?.y ?? line.start.y,
                              line.end?.mark.sourceLocation ?? line.start.mark.sourceLocation)]
            return endpoints.flatMap { tick, staff, y, source in
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(
                    staffNumber: staff, atTick: tick, atSource: source))
                return dimensions.staffSteps(lower: dimensions.height - y - line.width / 2,
                    upper: dimensions.height - y + line.width / 2).map {
                        GrandStaffStaffGeometry.Extent(tick: tick, staffNumber: staff, step: $0, sourceLocation: source)
                    }
            }
        }
    }

    func visible(spacing: GrandStaffHorizontalSpacingService.Layout, scrollPosition: Double,
                 viewportWidth: Double, overlay: ScoreNotationProjection.Overlay,
                 activePositionRange: ClosedRange<Double>?) -> Self {
        let activeRange = overlay.activeTickRange
        let origin = scrollPosition - viewportWidth / 2
        let lower = origin - viewportWidth * 0.18, upper = origin + viewportWidth * 1.18
        let clipLower = max(lower, activePositionRange?.lowerBound ?? activeRange.map {
            spacing.barlinePosition(atTick: $0.lowerBound) ?? spacing.position(at: Double($0.lowerBound))
        } ?? lower)
        let clipUpper = min(upper, activePositionRange?.upperBound ?? activeRange.map {
            spacing.barlinePosition(atTick: $0.upperBound) ?? spacing.position(at: Double($0.upperBound))
        } ?? upper)
        return .init(segments: segments.compactMap { line in
            if overlay.activeMeasureOccurrences == nil, let range = activeRange,
               line.ticks.lowerBound >= range.upperBound || line.ticks.upperBound < range.lowerBound { return nil }
            guard let body = line.body.clipped(lower: clipLower, upper: clipUpper, origin: origin) else { return nil }
            return .init(startOwner: line.startOwner, endOwner: line.endOwner, row: line.row, ticks: line.ticks,
                staff: line.staff, body: body, width: line.width, argb: line.argb)
        })
    }
}
