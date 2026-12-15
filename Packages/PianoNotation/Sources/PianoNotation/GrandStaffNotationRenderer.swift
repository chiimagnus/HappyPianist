import SwiftUI
import MusicCore

struct GrandStaffNotationRenderer {
    private let displayScale: CGFloat
    private let engravingMetrics: GrandStaffEngravingMetrics
    private let chordLayoutService: GrandStaffChordLayoutService

    init(displayScale: CGFloat = 1, metrics: GrandStaffEngravingMetrics = .init()) {
        self.displayScale = displayScale
        self.engravingMetrics = metrics
        self.chordLayoutService = .init(metrics: metrics)
    }

    /// Returns the translation from notation-content coordinates to the rendered canvas.
    @discardableResult
    func draw(
        presentation: GrandStaffNotationPresentation,
        in context: GraphicsContext,
        displayScale: CGFloat
    ) -> CGPoint? {
        do {
            try PianoNotationFont.register()
        } catch {
            context.draw(Text("乐谱字体不可用"), at: CGPoint(
                x: presentation.viewportLayout.size.width / 2,
                y: presentation.viewportLayout.size.height / 2
            ))
            return nil
        }
        return GrandStaffNotationRenderer(displayScale: displayScale, metrics: presentation.viewportLayout.engravingMetrics)
            .drawInternal(presentation, in: context)
    }

    private func drawInternal(
        _ presentation: GrandStaffNotationPresentation,
        in context: GraphicsContext
    ) -> CGPoint? {
        let layout = presentation.viewportLayout
        let focusedHand = presentation.focusedHand
        var translatedContext = context
        translatedContext.translateBy(x: 0, y: alignedToPixel(layout.canvasYOffset))
        drawGrandStaffLines(in: translatedContext, layout: layout)
        drawContext(in: translatedContext, layout: layout)
        let contentMinX = layout.contentMinX
        guard contentMinX < layout.contentMaxX else { return nil }
        translatedContext.clip(to: Path(CGRect(
            x: contentMinX,
            y: -alignedToPixel(layout.canvasYOffset),
            width: max(0, layout.size.width - contentMinX),
            height: layout.size.height
        )))
        drawBarlines(presentation.notationLayout.barlines, in: translatedContext, layout: layout)
        drawAttributeChanges(
            presentation.notationLayout.attributeChanges,
            in: translatedContext,
            layout: layout
        )
        let doubleTremolos = presentation.notationLayout.doubleTremolos.map { segment in
            segment.geometry { Double(layout.staffGeometry.topY(atNormalizedX: 0, staffAnchor: $0) / layout.globalUnit) }
        }
        var tremoloStemExtensions: [String: Double] = [:]
        for tremolo in doubleTremolos {
            tremoloStemExtensions[tremolo.segment.startChordID] = max(
                tremoloStemExtensions[tremolo.segment.startChordID] ?? 0, tremolo.startStemExtension)
            tremoloStemExtensions[tremolo.segment.endChordID] = max(
                tremoloStemExtensions[tremolo.segment.endChordID] ?? 0, tremolo.endStemExtension)
        }
        drawBeams(
            presentation.notationLayout.beams,
            rests: presentation.notationLayout.rests + presentation.notationLayout.offscreenRests,
            chordsByID: presentation.chordsByID,
            itemsByChordID: presentation.itemsByChordID,
            tremoloStemExtensions: tremoloStemExtensions,
            in: translatedContext,
            focusedHand: focusedHand,
            layout: layout
        )
        drawStems(
            presentation.notationLayout.chords,
            beamedChordIDs: presentation.beamedChordIDs,
            itemsByChordID: presentation.itemsByChordID,
            tremoloStemExtensions: tremoloStemExtensions,
            in: translatedContext,
            focusedHand: focusedHand,
            layout: layout
        )
        drawDoubleTremolos(doubleTremolos, in: translatedContext,
            focusedHand: focusedHand, layout: layout)
        drawLedgerLines(
            presentation.notationLayout.ledgerLines,
            in: translatedContext,
            layout: layout
        )
        for placement in presentation.notationLayout.measureStyles {
            let symbol = placement.symbol
            guard layout.prints(atTick: symbol.anchorTick, staffNumber: symbol.staffNumber) else { continue }
            let layout = layout.scoped(atTick: symbol.anchorTick, staffNumber: symbol.staffNumber)
            let x = layout.xPosition(placement.xPosition, clamped: false)
            let y = layout.yPosition(staffStep: layout.staffCenterStep(symbol.staffNumber), staffNumber: symbol.staffNumber)
            let unit = layout.lineSpacing
            let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: x, ty: y)
            let highlight = placement.isHighlighted
                ? resolvedNotationColor(highlightedHands: placement.highlightedHands) : nil
            translatedContext.fill(symbol.path.applying(transform),
                with: .color(writtenColor(symbol.argb, highlight: highlight)))
        }
        drawRests(
            presentation.notationLayout.rests,
            in: translatedContext,
            layout: layout
        )
        drawItems(
            presentation.notationLayout.items,
            in: translatedContext,
            focusedHand: focusedHand,
            layout: layout
        )
        let itemsByID = Dictionary(uniqueKeysWithValues:
            (presentation.notationLayout.items + presentation.notationLayout.offscreenItems).map { ($0.id, $0) })
        drawCurves(
            ties: presentation.notationLayout.ties,
            slurs: presentation.notationLayout.slurs,
            itemsByID: itemsByID,
            in: translatedContext,
            layout: layout
        )
        drawTuplets(
            presentation.notationLayout.tuplets,
            itemsByID: itemsByID,
            in: translatedContext,
            layout: layout
        )
        drawWedges(presentation.notationLayout.wedges, in: translatedContext, layout: layout)
        drawNoteLines(presentation.notationLayout.noteLines, in: translatedContext, layout: layout)
        drawDirectionLines(presentation.notationLayout.directionLines, in: translatedContext, layout: layout)
        drawEndings(presentation.notationLayout.endings, in: translatedContext, layout: layout)
        drawMarks(presentation.notationLayout.marks, in: translatedContext, layout: layout)
        drawLyrics(presentation.notationLayout.lyrics, in: translatedContext, layout: layout)
        drawFigureExtensions(presentation.notationLayout.figureExtensions, in: translatedContext, layout: layout)
        return CGPoint(x: 0, y: alignedToPixel(layout.canvasYOffset))
    }

    private func drawFigureExtensions(_ figures: GrandStaffFiguredBassLayout, in context: GraphicsContext,
                                      layout: GrandStaffNotationViewportLayoutService.Layout) {
        for line in figures.segments {
            var path = Path()
            path.move(to: layout.staffLinePoint(x: line.body.start.x, staffAnchor: line.body.start.staffAnchor, y: line.body.start.y))
            path.addLine(to: layout.staffLinePoint(x: line.body.end.x, staffAnchor: line.body.end.staffAnchor, y: line.body.end.y))
            context.strokeIfVisible(path, with: .color(writtenColor(line.argb)), lineWidth: strokeWidth(line.width, layout: layout))
        }
    }

    private func drawLyrics(_ lyrics: GrandStaffLyricLayout, in context: GraphicsContext,
                            layout: GrandStaffNotationViewportLayoutService.Layout) {
        let unit = layout.globalUnit
        func draw(_ path: Path, at point: GrandStaffLinePoint, color: UInt32?) {
            let anchor = layout.staffLinePoint(x: point.x, staffAnchor: point.staffAnchor, y: point.y)
            let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: anchor.x, ty: anchor.y)
            drawWrittenMarkInk(color, in: context) { layer, foreground, opacity in
                layer.fill(path.applying(transform), with: .color(foreground.opacity(opacity)))
            }
        }
        for connector in lyrics.connectors {
            let body = connector.body
            switch connector.kind {
            case let .extend(width):
                var line = Path()
                line.move(to: layout.staffLinePoint(x: body.start.x, staffAnchor: body.start.staffAnchor, y: body.start.y))
                line.addLine(to: layout.staffLinePoint(x: body.end.x, staffAnchor: body.end.staffAnchor, y: body.end.y))
                context.strokeIfVisible(line, with: .color(writtenColor(connector.argb)), lineWidth: strokeWidth(width, layout: layout))
            case let .hyphens(path, interval, first):
                let length = body.end.x - body.start.x
                let radius = path.boundingRect.width / 2
                var offset = first + max(0, ceil((body.phase - radius - first) / interval)) * interval - body.phase
                while offset <= length + radius {
                    let point = body.start.interpolated(to: body.end, fraction: offset / length,
                        x: body.start.x + offset)
                    draw(path, at: point, color: connector.argb)
                    offset += interval
                }
            }
        }
        for label in lyrics.labels {
            for run in label.runs { draw(run.path, at: label.point, color: run.argb) }
        }
    }

    private func drawWedges(
        _ wedges: [GrandStaffWedgeSegment],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let spacing = layout.lineSpacing

        func point(_ endpoint: GrandStaffWedgeSegment.Point, side: Double) -> CGPoint {
            layout.staffLinePoint(x: endpoint.x, staffAnchor: endpoint.staffAnchor,
                y: endpoint.y + side * endpoint.spread / 2)
        }

        for wedge in wedges {
            let lineWidth = strokeWidth(engravingMetrics.hairpinThickness * wedge.editorialScale, layout: layout)
            let radius = spacing * 0.35 * wedge.editorialScale
            let color = writtenColor(wedge.appearance.argb)
            let type = wedge.appearance.lineType
            let dashLength = CGFloat(wedge.appearance.dashLength) * spacing
            let gapLength = CGFloat(wedge.appearance.spaceLength) * spacing
            let dash: [CGFloat] = switch type {
            case .dashed: [max(lineWidth, dashLength), max(lineWidth, gapLength)]
            case .dotted: [lineWidth, max(lineWidth, spacing * 0.45)]
            default: []
            }

            for side in [-1.0, 1.0] {
                let a = point(wedge.start, side: side)
                let b = point(wedge.end, side: side)
                let dx = b.x - a.x
                let dy = b.y - a.y
                let length = hypot(dx, dy)
                let trimStart = wedge.startNiente ? radius : 0
                let trimEnd = wedge.endNiente ? radius : 0
                guard length > trimStart + trimEnd, length.isFinite else { continue }
                let start = CGPoint(x: a.x + dx * trimStart / length, y: a.y + dy * trimStart / length)
                let end = CGPoint(x: b.x - dx * trimEnd / length, y: b.y - dy * trimEnd / length)
                let phase = dx > 0 ? CGFloat(wedge.phase) * spacing * length / dx + trimStart : 0
                var path = Path()
                path.move(to: start)
                if type == .wavy {
                    let wavelength = spacing * 0.75
                    let amplitude = spacing * 0.12
                    // Sample only the clipped, visible section.
                    let count = max(1, Int(ceil(abs(end.x - start.x) / wavelength * 8)))
                    let visibleLength = length - trimStart - trimEnd
                    for index in 1...count {
                        let t = CGFloat(index) / CGFloat(count)
                        let wave = sin((phase + visibleLength * t) * 2 * .pi / wavelength) * amplitude
                        path.addLine(to: CGPoint(
                            x: start.x + (end.x - start.x) * t - dy / length * wave,
                            y: start.y + (end.y - start.y) * t + dx / length * wave
                        ))
                    }
                } else {
                    path.addLine(to: end)
                }
                context.strokeIfVisible(path, with: .color(color), style: StrokeStyle(
                    lineWidth: lineWidth, lineCap: type == .dotted ? .round : .butt,
                    dash: dash, dashPhase: phase
                ))
            }
            for (endpoint, enclosure) in [(wedge.start, wedge.leadingEnclosure), (wedge.end, wedge.trailingEnclosure)] where !enclosure.isEmpty {
                let anchor = point(endpoint, side: 0)
                context.fill(enclosure.applying(.init(a: spacing, b: 0, c: 0, d: -spacing, tx: anchor.x, ty: anchor.y)),
                    with: .color(color))
            }
            for endpoint in [wedge.startNiente ? wedge.start : nil, wedge.endNiente ? wedge.end : nil].compactMap({ $0 }) {
                let center = point(endpoint, side: 0)
                var circle = Path()
                circle.addEllipse(in: CGRect(
                    x: center.x - radius, y: center.y - radius,
                    width: radius * 2, height: radius * 2
                ))
                context.strokeIfVisible(circle, with: .color(color), lineWidth: lineWidth)
            }
        }
    }

    private func clippedNativeLine(
        start: CGPoint, end: CGPoint, padding: CGFloat, in context: GraphicsContext
    ) -> (start: CGPoint, end: CGPoint, leadingDistance: CGFloat)? {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length.isFinite, length > 0, padding.isFinite else { return nil }
        let clip = context.clipBoundingRect.insetBy(dx: -padding, dy: -padding)
        let vertical = abs(dy) > abs(dx)
        let a = vertical ? CGPoint(x: start.y, y: start.x) : start
        let b = vertical ? CGPoint(x: end.y, y: end.x) : end
        guard let coordinates = GrandStaffLineBody.clippedCoordinates(start: a, end: b,
            lower: Double(vertical ? clip.minY : clip.minX), upper: Double(vertical ? clip.maxY : clip.maxX))
        else { return nil }
        let first = vertical ? CGPoint(x: coordinates.start.y, y: coordinates.start.x) : coordinates.start
        let last = vertical ? CGPoint(x: coordinates.end.y, y: coordinates.end.x) : coordinates.end
        let leading = CGFloat(coordinates.leadingDistance) * length / abs(vertical ? dy : dx)
        guard leading.isFinite else { return nil }
        return (first, last, leading)
    }

    private func drawNoteLines(
        _ lines: [GrandStaffNoteLineSegment],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let spacing = layout.lineSpacing
        func point(_ endpoint: GrandStaffNoteLineSegment.Point) -> CGPoint {
            layout.staffLinePoint(x: endpoint.x, staffAnchor: endpoint.staffAnchor, y: endpoint.y)
        }

        for line in lines {
            let sourceStart = point(line.start), sourceEnd = point(line.end)
            let sourceDX = sourceEnd.x - sourceStart.x, sourceDY = sourceEnd.y - sourceStart.y
            let sourceNativeLength = hypot(sourceDX, sourceDY)
            guard sourceNativeLength.isFinite, sourceNativeLength > 0 else { continue }
            let lineWidth = strokeWidth(engravingMetrics.hairpinThickness * line.editorialScale, layout: layout)
            let padding = max(spacing, lineWidth / 2,
                (line.wave?.halfHeight(metrics: engravingMetrics) ?? 0) * spacing)
            guard let visible = clippedNativeLine(start: sourceStart, end: sourceEnd, padding: padding, in: context)
            else { continue }
            let a = visible.start, b = visible.end
            let dx = b.x - a.x, dy = b.y - a.y, length = hypot(b.x - a.x, b.y - a.y)
            guard length.isFinite, length > 0 else { continue }
            let slopeScale = sourceDX == 0 ? 1 : sourceNativeLength / abs(sourceDX)
            let phase = (sourceDX == 0 ? 0 : CGFloat(line.phase) * spacing * slopeScale) + visible.leadingDistance
            let sourceLength = sourceDX == 0 ? sourceNativeLength : CGFloat(line.sourceWidth) * spacing * slopeScale
            let color = writtenColor(line.appearance.argb)
            // Work in the line's local horizontal coordinate so a cross-staff
            // slope, a dash and the same SMuFL tile use one physical length.
            var local = context
            local.concatenate(CGAffineTransform(a: dx / length, b: dy / length,
                c: -dy / length, d: dx / length, tx: a.x, ty: a.y))
            if let wave = line.wave, let tile = engravingMetrics.lineGlyphMetrics(for: wave.tile) {
                let leading = wave.leading.flatMap(engravingMetrics.lineGlyphMetrics)
                let trailing = wave.trailing.flatMap(engravingMetrics.lineGlyphMetrics)
                let capAdvance = ((leading?.advance ?? 0) + (trailing?.advance ?? 0)) * spacing
                let scale = capAdvance * wave.fontScale > sourceLength ? sourceLength / capAdvance : wave.fontScale
                let advance = tile.advance * spacing * scale
                let leadWidth = (leading?.advance ?? 0) * spacing * scale
                let trailWidth = (trailing?.advance ?? 0) * spacing * scale
                guard advance > 0 else { continue }
                let baseline = (tile.bounds.minY + tile.bounds.maxY) / 2 * spacing * scale
                let padding = max(spacing, wave.halfHeight(metrics: engravingMetrics) * spacing)
                var clipped = local
                clipped.clip(to: Path(CGRect(x: 0, y: -padding, width: length, height: 2 * padding)))
                func glyph(_ token: GrandStaffGlyphToken, center: CGFloat, in target: GraphicsContext) {
                    drawGlyph(token, baselineAt: CGPoint(x: center, y: baseline),
                        centeredOnAdvance: true, scale: scale, color: color, opacity: 0.82,
                        in: target, layout: layout)
                }
                if let cap = wave.leading, leadWidth > 0, phase < leadWidth {
                    glyph(cap, center: leadWidth / 2 - phase, in: clipped)
                }
                if let cap = wave.trailing, trailWidth > 0, phase + length > sourceLength - trailWidth {
                    glyph(cap, center: sourceLength - trailWidth / 2 - phase, in: clipped)
                }
                let tileStart = max(0, leadWidth - phase)
                let tileEnd = min(length, sourceLength - trailWidth - phase)
                if tileStart < tileEnd, let periodic = GrandStaffLineStyle.periodicPhase(
                    Double(phase - leadWidth), period: Double(advance)) {
                    var tileContext = clipped
                    tileContext.clip(to: Path(CGRect(x: tileStart, y: -padding,
                        width: tileEnd - tileStart, height: 2 * padding)))
                    let clip = local.clipBoundingRect
                    let visibleStart = max(tileStart, clip.minX - padding)
                    let visibleEnd = min(tileEnd, clip.maxX + padding)
                    let tileOrigin = -CGFloat(periodic)
                    if visibleStart < visibleEnd {
                        drawRepeatedGlyph(wave.tile, scale: scale, advance: advance, baseline: baseline,
                            origin: tileOrigin, sourceOrigin: leadWidth - phase,
                            bounds: CGRect(x: visibleStart, y: -padding, width: visibleEnd - visibleStart,
                                height: 2 * padding), color: color, in: tileContext, layout: layout)
                    }
                }
            } else {
                let type = line.appearance.lineType
                let dash: [CGFloat] = switch type {
                case .dashed: [max(lineWidth, line.appearance.dashLength * spacing),
                               max(lineWidth, line.appearance.spaceLength * spacing)]
                case .dotted: [lineWidth, max(lineWidth, spacing * 0.45)]
                default: []
                }
                var path = Path()
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: length, y: 0))
                local.strokeIfVisible(path, with: .color(color.opacity(0.82)), style: StrokeStyle(
                    lineWidth: lineWidth, lineCap: type == .dotted ? .round : .butt,
                    dash: dash, dashPhase: phase))
            }
            for (anchor, enclosure) in [(sourceStart, line.leadingEnclosure), (sourceEnd, line.trailingEnclosure)] where !enclosure.isEmpty {
                context.fill(enclosure.applying(.init(a: spacing, b: 0, c: 0, d: -spacing, tx: anchor.x, ty: anchor.y)),
                             with: .color(color.opacity(0.82)))
            }
            if let label = line.label, let fraction = line.labelFraction {
                let gap = (line.wave?.halfHeight(metrics: engravingMetrics) ?? 0.15) + 0.2
                let bounds = label.bounds
                let labelPoint = CGPoint(x: sourceStart.x.addingProduct(sourceDX, fraction),
                    y: sourceStart.y.addingProduct(sourceDY, fraction))
                let distance = (labelPoint.x - a.x) * dx / length + (labelPoint.y - a.y) * dy / length
                let transform = CGAffineTransform(a: spacing, b: 0, c: 0, d: -spacing,
                    tx: distance - bounds.midX * spacing,
                    ty: (bounds.minY - gap) * spacing)
                local.fill(label.path.applying(transform), with: .color(color))
            }
        }
    }

    private final class GlyphPatternCell {
        let path: CGPath
        let color: CGColor
        init(path: CGPath, color: CGColor) { self.path = path; self.color = color }
    }

    /// Quartz repeats one measured cell in the finite native clip. The work in
    /// Swift does not grow with a remote source origin or an arbitrarily small font.
    private func drawRepeatedGlyph(
        _ token: GrandStaffGlyphToken, scale: Double, advance: CGFloat, baseline: CGFloat,
        origin: CGFloat, sourceOrigin: CGFloat, bounds: CGRect, color: Color,
        in context: GraphicsContext, layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let ink = GrandStaffWrittenTextInk.measure(token.glyph, attributes: .init(), musicFont: true,
            referenceEmStaffSpaces: 4, metrics: engravingMetrics.withMusicSizeRatio(1))
        let unit = layout.smuflFontSize * scale / 4
        let measured = context.resolve(musicGlyphText(token.glyph, scale: scale,
            color: color, opacity: 0.82, layout: layout)).measure(in:
                CGSize(width: max(1, layout.size.width), height: max(1, layout.size.height)))
        var placement = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
            tx: (advance - measured.width) / 2, ty: baseline)
        guard advance.isFinite, advance > 0, let path = ink.path.copy(using: &placement),
              !path.isEmpty else { return }
        drawRepeatedPath(path, advance: advance, origin: origin, sourceOrigin: sourceOrigin,
                         bounds: bounds, color: color, opacity: 0.82, in: context)
    }

    private func drawRepeatedPath(
        _ path: CGPath, advance: CGFloat, origin: CGFloat, sourceOrigin: CGFloat,
        bounds: CGRect, color: Color, opacity: Double, in context: GraphicsContext
    ) {
        let cellBounds = path.boundingBoxOfPath
        guard cellBounds.width > 0, cellBounds.height > 0,
              [cellBounds.minX, cellBounds.minY, cellBounds.maxX, cellBounds.maxY].allSatisfy({ $0.isFinite }) else { return }
        let rowStep = bounds.height + cellBounds.height
        guard rowStep.isFinite, rowStep > 0 else { return }
        let resolved = color.opacity(opacity).resolve(in: context.environment)
        guard resolved.opacity > 0 else { return }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
              let cellColor = CGColor(colorSpace: colorSpace, components: [CGFloat(resolved.linearRed),
                CGFloat(resolved.linearGreen), CGFloat(resolved.linearBlue), CGFloat(resolved.opacity)]) else { return }
        context.withCGContext { native in
            let transform = native.ctm
            let anchor = CGPoint(x: origin, y: 0).applying(transform)
            let matrix = CGAffineTransform(a: transform.a, b: transform.b, c: transform.c, d: transform.d,
                tx: anchor.x, ty: anchor.y)
            // A periodic pattern has cells before the authored start. Only their
            // right overhang can reach the first strip, so draw that finite edge
            // from the real first glyph before filling the periodic interior.
            let overhang = max(0, cellBounds.maxX - advance)
            let edgeEnd = min(bounds.maxX, sourceOrigin + overhang)
            var interiorStart = bounds.minX
            if edgeEnd > bounds.minX,
               let edgeCount = Int(exactly: ceil((overhang - cellBounds.minX) / advance)) {
                native.saveGState()
                native.clip(to: CGRect(x: bounds.minX, y: bounds.minY,
                    width: edgeEnd - bounds.minX, height: bounds.height))
                native.setFillColor(cellColor)
                for index in 0..<max(1, edgeCount) {
                    native.saveGState()
                    native.translateBy(x: sourceOrigin + CGFloat(index) * advance, y: 0)
                    native.addPath(path)
                    native.fillPath()
                    native.restoreGState()
                }
                native.restoreGState()
                interiorStart = edgeEnd
            }
            guard interiorStart < bounds.maxX else { return }
            let cell = Unmanaged.passRetained(GlyphPatternCell(path: path, color: cellColor))
            var callbacks = CGPatternCallbacks(version: 0, drawPattern: { info, target in
                guard let info else { return }
                let cell = Unmanaged<GlyphPatternCell>.fromOpaque(info).takeUnretainedValue()
                target.setFillColor(cell.color)
                target.addPath(cell.path)
                target.fillPath()
            }, releaseInfo: { info in
                if let info { Unmanaged<GlyphPatternCell>.fromOpaque(info).release() }
            })
            guard let pattern = CGPattern(info: cell.toOpaque(), bounds: cellBounds, matrix: matrix,
                xStep: advance, yStep: rowStep, tiling: .constantSpacingMinimalDistortion,
                isColored: true, callbacks: &callbacks) else { cell.release(); return }
            guard let patternSpace = CGColorSpace(patternBaseSpace: nil) else { return }
            native.setFillColorSpace(patternSpace)
            native.setFillPattern(pattern, colorComponents: [1])
            native.fill(CGRect(x: interiorStart, y: bounds.minY,
                width: bounds.maxX - interiorStart, height: bounds.height))
        }
    }

    private func drawDirectionLines(
        _ lines: [GrandStaffDirectionLineSegment], in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let unit = layout.lineSpacing
        func point(_ p: GrandStaffLinePoint) -> CGPoint {
            layout.staffLinePoint(x: p.x, staffAnchor: p.staffAnchor, y: p.y)
        }
        for line in lines {
            let width = strokeWidth(line.lineWidth, layout: layout)
            let color = writtenColor(line.appearance.argb)
            if let body = line.body {
                let a = point(body.start), b = point(body.end)
                let dx = b.x - a.x, dy = b.y - a.y
                let length = hypot(dx, dy)
                if length.isFinite, length > 0 {
                    let phase = dx == 0 ? 0 : body.phase * unit * length / abs(dx)
                    let type = line.appearance.lineType
                    let dash: [CGFloat] = switch type {
                    case .dashed: [max(width, line.appearance.dashLength * unit),
                                   max(width, line.appearance.spaceLength * unit)]
                    case .dotted: [width, max(width, unit * 0.45)]
                    default: []
                    }
                    var path = Path()
                    path.move(to: a)
                    if type == .wavy {
                        let wavelength = unit * 0.75
                        guard let periodic = GrandStaffLineStyle.periodicPhase(Double(phase), period: Double(wavelength)) else { continue }
                        let extent = dx == 0 ? length : abs(dx)
                        let count = Int(max(1, min(8192, ceil(extent / wavelength * 8))))
                        for index in 1...count {
                            let t = CGFloat(index) / CGFloat(count)
                            let wave = sin((CGFloat(periodic) + length * t) * 2 * .pi / wavelength) * unit * 0.12
                            path.addLine(to: CGPoint(x: a.x + dx * t - dy / length * wave,
                                y: a.y + dy * t + dx / length * wave))
                        }
                    } else {
                        path.addLine(to: b)
                    }
                    context.strokeIfVisible(path, with: .color(color), style: .init(
                        lineWidth: width, lineCap: type == .dotted ? .round : .butt,
                        dash: dash, dashPhase: phase))
                }
            }
            for decoration in line.decorations {
                let anchor = point(decoration.anchor)
                func p(_ x: Double, _ y: Double) -> CGPoint {
                    .init(x: anchor.x + x * unit, y: anchor.y + y * unit)
                }
                var path = Path()
                switch decoration.kind {
                case let .jog(offsets):
                    for y in offsets {
                        path.move(to: anchor)
                        path.addLine(to: p(0, y))
                    }
                case let .arrow(direction, length):
                    path.move(to: p(-direction * length, -length * 0.4))
                    path.addLine(to: anchor)
                    path.addLine(to: p(-direction * length, length * 0.4))
                case let .notch(halfWidth, height):
                    path.move(to: p(-halfWidth, 0))
                    path.addLine(to: p(0, height))
                    path.addLine(to: p(halfWidth, 0))
                case let .editorial(enclosure):
                    context.fill(enclosure.applying(.init(a: unit, b: 0, c: 0, d: -unit, tx: anchor.x, ty: anchor.y)),
                        with: .color(writtenColor(decoration.argb)))
                    continue
                }
                context.strokeIfVisible(path, with: .color(writtenColor(decoration.argb)),
                    style: .init(lineWidth: width, lineCap: .butt, lineJoin: .round))
            }
        }
    }

    private func writtenColor(_ value: UInt32?, highlight: Color? = nil) -> Color {
        guard let value else { return highlight ?? .primary }
        let alpha = Double((value >> 24) & 0xff) / 255
        if let highlight { return highlight.opacity(alpha) }
        return Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: alpha
        )
    }

    private func drawGrandStaffLines(
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let geometry = layout.staffGeometry
        let clip = context.clipBoundingRect
        func draw(_ frame: GrandStaffStaffGeometry.Frame, from start: CGFloat, to end: CGFloat, phase: CGFloat) {
            guard end > start, frame.isRepresentable else { return }
            for number in frame.staffNumbers {
                let staff = frame.staff(number)
                guard staff.definition.printsStaff, staff.dimensions.hasStaffCoordinates, staff.lineCount > 0 else { continue }
                let writtenWidth = staff.definition.lineStyles.values.compactMap {
                    guard let width = GrandStaffLineStyle.staffSpaces($0.appearance.width, within: 0...Double.infinity),
                          GrandStaffStaffGeometry.Dimensions.canRepresent([width]) else { return nil }
                    return width
                }.max() ?? 0
                let wave = staff.definition.lineStyles.values.contains { $0.appearance.lineType == .wavy }
                    ? geometry.unit * 0.12 : 0
                let padding = max(writtenWidth * geometry.unit,
                    engravingMetrics.staffLineThickness * staff.spacing) / 2
                    + wave + 1 / max(displayScale, 1)
                let indices = staff.visibleLineIndices(in: clip.minY...clip.maxY, padding: padding,
                    displayScale: displayScale, aligned: alignedToPixel)
                for index in indices {
                    let line = staff.definition.lineStyles[index + 1] ?? .init()
                    guard line.isVisible else { continue }
                    let attributes = line.appearance
                    let y = alignedToPixel(staff.y(Double(index) * 2))
                    let unit = geometry.unit
                    let widthSpaces = GrandStaffLineStyle.staffSpaces(attributes.width, within: 0...Double.infinity)
                    if let widthSpaces, !GrandStaffStaffGeometry.Dimensions.canRepresent([widthSpaces]) { continue }
                    // A positive source width keeps its pixel minimum when staff height collapses.
                    guard (widthSpaces ?? engravingMetrics.staffLineThickness) > 0 else { continue }
                    let requestedWidth = widthSpaces.map { $0 * unit } ?? engravingMetrics.staffLineThickness * staff.spacing
                    guard requestedWidth.isFinite else { continue }
                    let width = max(0.5 / max(displayScale, 1), requestedWidth)
                    let type = attributes.lineType ?? .solid
                    let dash: [CGFloat] = switch type {
                    case .dashed: [unit * 0.75, unit * 0.45]
                    case .dotted: [width, unit * 0.45]
                    default: []
                    }
                    let color = attributes.style.color.map { writtenColor($0) } ?? Color.primary.opacity(0.22)
                    var path = Path()
                    if type == .wavy {
                        let wavelength = unit * 0.75
                        guard let samples = Int(exactly: max(1, ceil((end - start) / wavelength * 8))) else { continue }
                        for i in 0...samples {
                            let distance = (end - start) * CGFloat(i) / CGFloat(samples)
                            let point = CGPoint(x: start + distance,
                                y: y + sin((distance + phase) * 2 * .pi / wavelength) * unit * 0.12)
                            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                    } else {
                        path.move(to: .init(x: start, y: y))
                        let endpoint = type == .solid && end == layout.size.width ? alignedToPixel(end) : end
                        path.addLine(to: .init(x: endpoint, y: y))
                    }
                    context.strokeIfVisible(path, with: .color(color), style: .init(lineWidth: width,
                        lineCap: type == .dotted ? .round : .butt, dash: dash, dashPhase: phase))
                }
            }
        }
        typealias Interval = (frame: GrandStaffStaffGeometry.Frame, start: CGFloat, end: CGFloat, phase: CGFloat)
        let headerStart = layout.header.groups.entries.contains(where: { $0.name != nil }) ? layout.contextMinX : 0
        var intervals: [Interval] = [(geometry.header, headerStart, min(layout.contentMinX, layout.size.width), headerStart)]
        if layout.contentMaxX > layout.contentMinX {
            for region in geometry.regions {
                let originalStart = region.startX.isFinite
                    ? layout.xPosition(region.startX, clamped: false) : layout.contentMinX
                let start = max(layout.contentMinX, originalStart)
                let end = region.endX.isFinite
                    ? min(layout.size.width, layout.xPosition(region.endX, clamped: false)) : layout.size.width
                let frame = GrandStaffStaffGeometry.Frame(state: region.state, origin: geometry.origin,
                    gap: geometry.gap, unit: geometry.unit, gaps: geometry.gaps)
                if start < end {
                    intervals.append((frame, start, end, start - layout.xPosition(region.phaseOriginX, clamped: false)))
                }
            }
            if geometry.regions.isEmpty {
                intervals.append((geometry.header, layout.contentMinX, layout.size.width, layout.contentMinX))
            }
        }
        var pending: Interval?
        for interval in intervals {
            if let previous = pending, previous.end == interval.start, previous.frame == interval.frame,
               interval.frame.state.staves.values.allSatisfy({ definition in
                   definition.lineStyles.values.allSatisfy { ($0.appearance.lineType ?? .solid) == .solid }
               }) {
                // One uninterrupted solid line has one path. Splitting at the
                // header edge blends two antialiased caps at fractional positions.
                pending = (previous.frame, previous.start, interval.end, previous.phase)
            } else {
                if let previous = pending {
                    draw(previous.frame, from: previous.start, to: previous.end, phase: previous.phase)
                }
                pending = interval
            }
        }
        if let pending { draw(pending.frame, from: pending.start, to: pending.end, phase: pending.phase) }
    }

    private func drawContext(
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let frame = layout.staffGeometry.header
        if frame.isRepresentable {
            for entry in layout.header.groups.entries {
                guard entry.drawsSymbol, let symbol = entry.group.symbol else { continue }
                let visible = entry.group.staffNumbers.filter { frame.staff($0).prints }
                guard let first = visible.first, let last = visible.last, first != last else { continue }
                let unit = frame.unit
                let position = GrandStaffWrittenPosition(symbol.style)
                let x = layout.contextMinX + (position?.x(automatic: entry.automaticX, origin: 0) ?? entry.automaticX) * unit
                let dy = -(position?.y(automatic: 0, origin: 0) ?? 0) * unit
                let top = frame.staff(first).top + dy
                let bottom = frame.staff(last).bottom + dy
                let span = bottom - top
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([x / unit, top / unit, bottom / unit, span / unit]) else { continue }
                let argb = symbol.style.color
                let color = argb.map { writtenColor($0) } ?? Color.primary
                if symbol.kind == .brace {
                    drawGlyph(.brace, baselineAt: CGPoint(x: x, y: bottom),
                        centeredOnAdvance: false, scale: Double(span / unit) / 3.988,
                        color: color, opacity: argb == nil ? 0.7 : 1, in: context, layout: layout)
                } else {
                    let thickness = unit * engravingMetrics.lineWidth(.bracket, fallback: symbol.kind == .line ? 0.12 : 0.22)
                    let hook = symbol.kind == .square ? unit * 0.55 : unit * 0.72
                    var path = Path()
                    path.move(to: .init(x: x, y: top))
                    path.addLine(to: .init(x: x, y: bottom))
                    if symbol.kind != .line {
                        path.move(to: .init(x: x, y: top))
                        path.addLine(to: .init(x: x + hook, y: top))
                        path.move(to: .init(x: x, y: bottom))
                        path.addLine(to: .init(x: x + hook, y: bottom))
                    }
                    context.strokeIfVisible(path, with: .color(color), lineWidth: thickness)
                }
            }
        }
        let header = layout.header
        for entry in header.groups.entries {
            for run in entry.name?.placedRuns(in: frame) ?? [] {
                let transform = CGAffineTransform(a: frame.unit, b: 0, c: 0, d: -frame.unit,
                    tx: layout.contextMinX, ty: frame.origin)
                context.fill(Path(run.path).applying(transform), with: .color(writtenColor(run.color)))
            }
        }
        let keyX = layout.contextMinX + layout.lineSpacing * header.keyOrigin
        let meterX = layout.contextMinX + layout.lineSpacing * header.meterOrigin
        for value in header.groupMeters {
            guard let placed = value.placed(in: frame, metrics: engravingMetrics) else { continue }
            drawTimeSignature(ink: placed.ink, originX: meterX,
                centerY: frame.origin + placed.centerY * frame.unit, lineSpacing: frame.unit, in: context)
        }
        for staff in frame.staffNumbers where frame.staff(staff).prints {
            let layout = layout.scoped(to: frame, staffNumber: staff)
            guard layout.lineSpacing > 0 else { continue }
            if let clef = header.clefs[staff] {
                drawClef(clef, originX: layout.contextMinX, staffNumber: staff,
                    opacity: 1, in: context, layout: layout)
            }
            if let run = header.keys[staff] {
                drawKeySignature(run, staffNumber: staff, originX: keyX,
                    scale: 1, in: context, layout: layout)
            }
            drawTimeSignature(ink: header.meters[staff], originX: meterX,
                centerY: layout.yPosition(staffStep: layout.staffCenterStep(staff), staffNumber: staff),
                lineSpacing: layout.globalUnit, in: context)
        }
    }

    private func drawKeySignature(
        _ run: GrandStaffKeyLayout.Run,
        staffNumber: Int,
        originX: CGFloat,
        scale: Double,
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let unit = layout.globalUnit * scale * run.fontScale
        for glyph in run.glyphs {
            let x = originX + layout.globalUnit * (run.x + glyph.originX(scale: scale * run.fontScale))
            let y = layout.yPosition(staffStep: glyph.staffStep, staffNumber: staffNumber)
                - run.verticalOffset * layout.globalUnit
            let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: x, ty: y)
            context.fill(glyph.outline.applying(transform), with: .color(writtenColor(run.argb)))
        }
        let enclosure = run.enclosurePath(scale: scale)
        if !enclosure.isEmpty {
            let unit = layout.globalUnit
            let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
                tx: originX + run.x * unit,
                ty: layout.yPosition(staffStep: 0, staffNumber: staffNumber) - run.verticalOffset * unit)
            context.fill(enclosure.applying(transform), with: .color(writtenColor(run.argb)))
        }
    }

    @discardableResult
    private func drawTimeSignature(
        ink: GrandStaffMeterInk.Placement?, originX: CGFloat, centerY: CGFloat,
        lineSpacing: CGFloat, in context: GraphicsContext
    ) -> CGFloat {
        guard let ink else { return 0 }
        let transform = CGAffineTransform(a: lineSpacing, b: 0, c: 0, d: -lineSpacing,
            tx: originX, ty: centerY)
        let path = ink.path.applying(transform)
        if let argb = ink.argb {
            context.fill(path, with: .color(writtenColor(argb)))
        } else {
            context.fill(path, with: .foreground)
        }
        return originX + ink.bounds.maxX * lineSpacing
    }

    @discardableResult
    private func drawClef(
        _ clef: GrandStaffClefInk.Placement, originX: CGFloat, staffNumber: Int, opacity: Double,
        in context: GraphicsContext, layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGFloat {
        let unit = layout.globalUnit * clef.scale
        let x = originX + layout.globalUnit * clef.x
        let y = layout.yPosition(staffStep: clef.staffStep, staffNumber: staffNumber)
            - clef.verticalOffset * layout.globalUnit
        let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: x, ty: y)
        context.fill(clef.ink.path.applying(transform),
            with: .color(writtenColor(clef.argb).opacity(clef.argb == nil ? opacity : 1)))
        return x + unit * clef.ink.advance
    }

    private func drawAttributeChanges(
        _ changes: [GrandStaffNotationAttributeChange],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for change in changes {
            guard layout.prints(atTick: change.tick, staffNumber: change.staffNumber, atSource: change.sourceLocation) else { continue }
            let layout = layout.scoped(atTick: change.tick, staffNumber: change.staffNumber, atSource: change.sourceLocation)
            let originX = layout.xPosition(change.xPosition, clamped: false)
            for clef in change.clefPlacements {
                drawClef(clef, originX: originX, staffNumber: change.staffNumber,
                    opacity: 0.75, in: context, layout: layout)
            }

            func drawRun(_ run: GrandStaffKeyLayout.Run, origin: CGFloat) {
                drawKeySignature(run, staffNumber: change.staffNumber,
                    originX: origin, scale: 0.82, in: context, layout: layout)
            }
            if let run = change.keyLayout.beforeBarline, let barlineX = change.barlineXPosition {
                drawRun(run, origin: layout.xPosition(barlineX, clamped: false))
            }
            for run in change.keyLayout.inline { drawRun(run, origin: originX) }

            let frame = layout.currentFrame
            for value in change.groupMeters {
                guard let placed = value.placed(in: frame, metrics: engravingMetrics) else { continue }
                drawTimeSignature(ink: placed.ink, originX: originX,
                    centerY: frame.origin + placed.centerY * frame.unit, lineSpacing: frame.unit, in: context)
            }
            drawTimeSignature(
                ink: change.meterInk, originX: originX,
                centerY: layout.yPosition(staffStep: layout.staffCenterStep(change.staffNumber), staffNumber: change.staffNumber),
                lineSpacing: layout.globalUnit, in: context
            )
        }
    }

    private func drawArpeggio(_ ink: GrandStaffArpeggioInk, geometry: GrandStaffArpeggioInk.Geometry,
                              x: CGFloat, unit: CGFloat, in context: GraphicsContext) {
        let run = ink.run
        let size = unit * geometry.scale
        let top = geometry.body.minY * unit
        let bottom = geometry.body.maxY * unit
        let visibleTop = max(top, context.clipBoundingRect.minY)
        let visibleBottom = min(bottom, context.clipBoundingRect.maxY)
        let color = writtenColor(ink.argb)
        if visibleBottom > visibleTop {
            // Anchor at the visible edge. Quartz can lose a complete wave or
            // the whole stroke if given a remote endpoint as its translation.
            let distance = run.down ? bottom - visibleBottom : visibleTop - top
            let start = run.down ? visibleBottom : visibleTop
            var local = context
            local.concatenate(.init(a: 0, b: run.down ? -1 : 1, c: 1, d: 0,
                tx: x + geometry.body.minX * unit, ty: start))
            let visible = CGRect(x: 0, y: 0, width: visibleBottom - visibleTop,
                                 height: geometry.body.width * unit)
            local.clip(to: Path(visible))
            let advance = size * run.period
            let offset = size * run.waveStart - distance
            var transform = CGAffineTransform(scaleX: size, y: size)
            let path = CGMutablePath()
            if let arrow = run.arrow, distance < arrow.boundingRect.maxX * size {
                transform.tx = -distance
                path.addPath(arrow.cgPath, transform: transform)
                transform.tx = 0
            }
            // Include every overhang that can touch the clip. A single nonzero
            // fill preserves opacity where the glyphs join.
            if let phase = GrandStaffLineStyle.periodicPhase(-offset, period: advance) {
                let origin = max(offset, -phase - advance)
                let end = visible.width - run.tile.boundingRect.minX * size
                // Quartz rounds subpixel pattern cells. Keep the exact outline
                // until even the widest part is below one 8-bit coverage step.
                if visible.height * displayScale < 1 / 255, let tile = run.tile.cgPath.copy(using: &transform) {
                    drawRepeatedPath(tile, advance: advance, origin: origin, sourceOrigin: offset,
                        bounds: visible, color: color, opacity: 0.65, in: local)
                } else if end > origin, let count = Int(exactly: ceil((end - origin) / advance)) {
                    for index in 0..<count {
                        transform.tx = origin + Double(index) * advance
                        path.addPath(run.tile.cgPath, transform: transform)
                    }
                }
            }
            local.fill(Path(path), with: .color(color.opacity(0.65)))
        }
        if !geometry.enclosure.isEmpty {
            context.fill(geometry.enclosure.applying(.init(a: unit, b: 0, c: 0, d: unit, tx: x, ty: 0)),
                         with: .color(color.opacity(0.65)))
        }
    }

    private func drawMarks(
        _ marks: [GrandStaffNotationMark],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for mark in marks {
            if let ink = mark.pointInk, let image = ink.imageInk {
                let staff = layout.staffGeometry.frame(atTick: mark.tick, atSource: mark.sourceLocation).staff(mark.staffNumber)
                guard staff.definition.printsStaff, staff.dimensions.hasStaffCoordinates else { continue }
                let point = markPoint(mark, layout: layout)
                let unit = layout.globalUnit
                let bounds = image.bounds
                context.draw(Image(decorative: image.bitmap, scale: 1),
                    in: CGRect(x: point.x + bounds.minX * unit, y: point.y - bounds.maxY * unit,
                               width: bounds.width * unit, height: bounds.height * unit))
                if !ink.path.isEmpty {
                    let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)
                    drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
                        layer.fill(ink.path.applying(transform), with: .color(color.opacity(opacity)))
                    }
                }
                continue
            }
            guard layout.prints(atTick: mark.tick, staffNumber: mark.staffNumber, atSource: mark.sourceLocation) else { continue }
            if let ink = mark.pointInk {
                let point = markPoint(mark, layout: layout)
                let unit = layout.lineSpacing
                let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)
                if ink.coloredRuns.isEmpty {
                    drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
                        layer.fill(ink.path.applying(transform), with: .color(color.opacity(opacity)))
                    }
                } else {
                    for run in ink.coloredRuns {
                        drawWrittenMarkInk(run.argb, in: context) { layer, color, opacity in
                            layer.fill(run.path.applying(transform), with: .color(color.opacity(opacity)))
                        }
                    }
                }
                continue
            }
            switch mark.kind {
            case let .pitchGesture(ink):
                let point = markPoint(mark, layout: layout)
                let unit = layout.globalUnit
                let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)
                drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
                    layer.fill(ink.path.applying(transform), with: .color(color.opacity(opacity)))
                }
            case .repeatForward, .repeatBackward, .endingStart, .endingStop, .endingDiscontinue:
                continue
            case .nonArpeggiate:
                guard let ink = mark.nonArpeggiateInk else { continue }
                let frame = layout.staffGeometry.frame(atTick: mark.tick, atSource: mark.sourceLocation)
                guard let geometry = ink.geometry(staffBottom: { Double(frame.staff($0).bottom / layout.globalUnit) },
                    collisionLevel: mark.collisionLevel) else { continue }
                let x = layout.xPosition(mark.xPosition, clamped: false)
                let y: CGFloat = 0
                func point(_ dx: Double, _ dy: Double) -> CGPoint {
                    CGPoint(x: x + dx * layout.globalUnit, y: y + dy * layout.globalUnit)
                }
                var bracket = Path()
                bracket.move(to: point(geometry.upperX + geometry.hook, geometry.upperY))
                bracket.addLine(to: point(geometry.upperX, geometry.upperY))
                bracket.addLine(to: point(geometry.lowerX, geometry.lowerY))
                bracket.addLine(to: point(geometry.lowerX + geometry.hook, geometry.lowerY))
                context.strokeIfVisible(bracket, with: .color(writtenColor(ink.argb).opacity(0.65)),
                    style: .init(lineWidth: strokeWidth(geometry.lineWidth, layout: layout)))
                if !geometry.enclosure.isEmpty {
                    let unit = layout.globalUnit
                    context.fill(geometry.enclosure.applying(.init(a: unit, b: 0, c: 0, d: unit, tx: x, ty: y)),
                                 with: .color(writtenColor(ink.argb).opacity(0.65)))
                }
            case .arpeggio:
                guard let ink = mark.arpeggioInk else { continue }
                let frame = layout.staffGeometry.frame(atTick: mark.tick, atSource: mark.sourceLocation)
                guard let geometry = ink.geometry(staffBottom: { Double(frame.staff($0).bottom / layout.globalUnit) }) else { continue }
                drawArpeggio(ink, geometry: geometry, x: layout.xPosition(mark.xPosition, clamped: false),
                             unit: layout.globalUnit, in: context)
            case .pedalChange:
                let point = markPoint(mark, layout: layout)
                drawGlyph(
                    .keyboardPedalUp,
                    baselineAt: point,
                    centeredOnAdvance: false,
                    scale: mark.dimensions.globalInk(0.75 * engravingMetrics.musicSizeRatio),
                    color: .primary,
                    opacity: 0.65,
                    in: context,
                    layout: layout
                )
                drawGlyph(
                    .keyboardPedalPed,
                    baselineAt: CGPoint(x: point.x + layout.globalUnit * mark.dimensions.globalInk(1.6 * engravingMetrics.musicSizeRatio), y: point.y),
                    centeredOnAdvance: false,
                    scale: mark.dimensions.globalInk(0.75 * engravingMetrics.musicSizeRatio),
                    color: .primary,
                    opacity: 0.65,
                    in: context,
                    layout: layout
                )
            default:
                drawOrdinaryMark(mark, in: context, layout: layout)
            }
        }
    }

    private func drawOrdinaryMark(
        _ mark: GrandStaffNotationMark,
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        if mark.measuredInkBaselineFromStaffBottom(metrics: engravingMetrics) != nil {
            let point = markPoint(mark, layout: layout)
            if case let .ornament(ornament) = mark.kind {
                drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
                    if !ornament.enclosure.isEmpty {
                        let transform = CGAffineTransform(a: layout.lineSpacing, b: 0, c: 0, d: -layout.lineSpacing, tx: point.x, ty: point.y)
                        layer.fill(ornament.enclosure.applying(transform), with: .color(color.opacity(opacity)))
                    }
                    for glyph in ornament.glyphs {
                        let center = CGPoint(x: point.x + glyph.x * layout.lineSpacing, y: point.y)
                        var glyphContext = layer
                        if glyph.reflectedHorizontally {
                            glyphContext.concatenate(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * center.x, ty: 0))
                        }
                        drawGlyph(glyph.token, baselineAt: center, centeredOnAdvance: true,
                            scale: ornament.scale, color: color, opacity: opacity, in: glyphContext, layout: layout)
                    }
                }
                for component in ornament.accidentals {
                    let ink = component.ink
                    drawWrittenMarkInk(ink.argb, in: context) { layer, color, opacity in
                        drawAccidentalInk(ink.glyphInk,
                            baselineAt: CGPoint(x: point.x + component.x * layout.lineSpacing,
                                y: point.y - component.y * layout.lineSpacing),
                            scale: ink.scale, color: color, opacity: opacity, in: layer, layout: layout)
                    }
                }
                return
            }
            if case let .accidentalMark(ink) = mark.kind {
                drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
                    drawAccidentalInk(ink.glyphInk, baselineAt: point,
                        scale: ink.scale, color: color, opacity: opacity, in: layer, layout: layout)
                }
                return
            }
        }
        let point = markPoint(mark, layout: layout)
        if let token = mark.glyphToken {
            var glyphContext = context
            // SMuFL supplies one curlew glyph; reflect it about its own baseline for inverted use.
            if token == .curlewSign, mark.placement == .below {
                glyphContext.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * point.y))
            }
            drawWrittenMarkInk(mark.writtenARGB, in: glyphContext) { layer, color, opacity in
                let enclosures = GrandStaffGlyphEnclosure.editorial(mark.articulationAppearance?.editorial)
                if !enclosures.isEmpty {
                    drawEnclosedGlyph(token, enclosures: enclosures, baselineAt: point,
                        scale: mark.ordinaryPointScale(metrics: engravingMetrics), color: color,
                        opacity: opacity, in: layer, layout: layout)
                    return
                }
                drawGlyph(
                    token,
                    baselineAt: point,
                    centeredOnAdvance: mark.kind != .pedalStart && mark.kind != .pedalStop,
                    scale: mark.kind == .pedalStart || mark.kind == .pedalStop
                        ? mark.dimensions.globalInk(0.75 * engravingMetrics.musicSizeRatio) : mark.ordinaryPointScale(metrics: engravingMetrics),
                    color: color,
                    opacity: opacity,
                    in: layer,
                    layout: layout
                )
            }
            return
        }
        guard let text = mark.text, text.isEmpty == false else { return }
        let size = layout.globalUnit * mark.dimensions.globalInk(mark.kind == .dynamic ? 1.15 : 0.92)
        var rendered = Text(text).font(.system(size: size))
        if mark.kind == .dynamic {
            rendered = rendered.italic().bold()
        }
        context.draw(
            rendered.foregroundStyle(Color.primary.opacity(0.72)),
            at: point,
            anchor: mark.kind == .tempo || mark.kind == .text ? .leading : .center
        )
    }

    private func drawWrittenMarkInk(
        _ argb: UInt32?, in context: GraphicsContext,
        draw: (GraphicsContext, Color, Double) -> Void
    ) {
        guard let argb else {
            draw(context, .primary, 0.68)
            return
        }
        // Composite each written symbol before applying its alpha, including
        // overlapping strokes and enclosures. Auxiliary symbols own their color.
        var composite = context
        composite.opacity *= Double((argb >> 24) & 0xff) / 255
        composite.drawLayer { layer in
            draw(layer, writtenColor(argb | 0xff000000, highlight: nil), 1)
        }
    }

    private func markPoint(
        _ mark: GrandStaffNotationMark,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGPoint {
        let offset = mark.writtenXOffset == nil ? (mark.rightOffsetStaffSpaces ?? 0) : 0
        let left = mark.placement == .left ? -mark.dimensions.inkScale : 0
        let unit = layout.globalUnit
        let x = layout.xPosition(mark.xPosition, clamped: !mark.hasWrittenPointGeometry(metrics: engravingMetrics)) + (offset + left) * unit
        let staffBottom = layout.staffGeometry.frame(atTick: mark.tick, atSource: mark.sourceLocation).staff(mark.staffNumber).bottom
        return CGPoint(x: x, y: staffBottom
            + mark.pointBaselineFromStaffBottom(metrics: engravingMetrics) * unit)
    }

    private func drawEndings(
        _ endings: [GrandStaffEndingSegment],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let unit = layout.lineSpacing
        func point(_ p: GrandStaffLinePoint) -> CGPoint {
            layout.staffLinePoint(x: p.x, staffAnchor: p.staffAnchor, y: p.y)
        }
        for ending in endings {
            let width = strokeWidth(ending.lineWidth, layout: layout)
            if let body = ending.body {
                var path = Path()
                path.move(to: point(body.start))
                path.addLine(to: point(body.end))
                context.strokeIfVisible(path, with: .color(writtenColor(ending.argb)), lineWidth: width)
            }
            for jog in ending.jogs {
                let a = point(jog.anchor)
                var path = Path()
                path.move(to: a)
                path.addLine(to: CGPoint(x: a.x, y: a.y + jog.length * unit))
                context.strokeIfVisible(path, with: .color(writtenColor(jog.argb)), lineWidth: width)
            }
            if let label = ending.label {
                let p = point(label.anchor)
                let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: p.x, ty: p.y)
                context.fill(label.path.applying(transform), with: .color(writtenColor(label.argb)))
            }
        }
    }

    private func drawBarlines(
        _ barlines: [GrandStaffNotationBarline],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let unit = layout.lineSpacing
        for barline in barlines {
            let x = layout.xPosition(barline.xPosition, clamped: false)
            let anchors = barline.staffAnchors.filter {
                let staff = layout.staffGeometry.frame(atTick: $0.tick ?? barline.tick, atSource: $0.sourceLocation).staff($0.staff)
                return staff.definition.printsStaff && staff.dimensions.hasStaffCoordinates
            }
            let staves = anchors.map(\.staff)
            guard !staves.isEmpty else { continue }
            let frames = Dictionary(uniqueKeysWithValues: anchors.map {
                ($0.staff, layout.staffGeometry.frame(atTick: $0.tick ?? barline.tick, atSource: $0.sourceLocation))
            })
            let appearance = barline.appearance
            let editorialScale = appearance.editorialScale
            func top(_ staff: Int) -> CGFloat {
                frames[staff]!.staff(staff).top
            }
            func bottom(_ staff: Int) -> CGFloat {
                frames[staff]!.staff(staff).bottom
            }

            for layer in appearance.layers {
                let color = layer.argb.map { writtenColor($0) } ?? Color.primary.opacity(0.25)
                for stroke in layer.ink.strokes {
                    let center = alignedToPixel(x + (layer.offset + stroke.offset) * unit * editorialScale)
                    let ranges: [(CGFloat, CGFloat)]
                    switch stroke.range {
                    case .full:
                        switch barline.connection {
                        case .yes: ranges = [(top(staves[0]), bottom(staves[staves.count - 1]))]
                        case .no: ranges = staves.map { (top($0), bottom($0)) }
                        case .mensurstrich: ranges = zip(staves, staves.dropFirst()).map { (bottom($0), top($1)) }
                        }
                    case .tick:
                        ranges = staves.map { (top($0) - unit * 0.5, top($0) + unit * 0.5) }
                    case .short:
                        ranges = staves.map { (top($0) + unit, top($0) + unit * 3) }
                    }
                    let width = strokeWidth(stroke.width * editorialScale, layout: layout)
                    let dash: [CGFloat] = switch stroke.type {
                    case .dashed: [unit * 0.75, unit * 0.45]
                    case .dotted: [width, max(width, unit * 0.45)]
                    default: []
                    }
                    var path = Path()
                    for (first, last) in ranges {
                        let middle = (first + last) / 2
                        path.move(to: .init(x: center, y: alignedToPixel(middle + (first - middle) * editorialScale)))
                        path.addLine(to: .init(x: center, y: alignedToPixel(middle + (last - middle) * editorialScale)))
                    }
                    context.strokeIfVisible(path, with: .color(color), style: .init(
                        lineWidth: width, lineCap: stroke.type == .dotted ? .round : .butt,
                        dash: dash))
                }
            }
            for wing in appearance.wings {
                let center = alignedToPixel(x + wing.offset * unit * editorialScale)
                let width = strokeWidth(wing.width * editorialScale, layout: layout)
                let dx = wing.side * GrandStaffBarlineAppearance.Wing.reach * unit * editorialScale
                let rise = GrandStaffBarlineAppearance.Wing.rise * unit * editorialScale
                let color = wing.argb.map { writtenColor($0) } ?? Color.primary.opacity(0.25)
                for (boundary, sign) in [(top(staves[0]), -1.0), (bottom(staves[staves.count - 1]), 1.0)] {
                    let centerY = (top(staves[0]) + bottom(staves[staves.count - 1])) / 2
                    let y = alignedToPixel(centerY + (boundary - centerY) * editorialScale)
                    let tip = CGPoint(x: center + dx, y: y + sign * rise)
                    var path = Path()
                    if wing.curved {
                        // A curved wing tapers from the actual stroke to the outer tip.
                        path.move(to: .init(x: center - wing.side * width / 2, y: y))
                        path.addQuadCurve(to: tip, control: .init(x: tip.x, y: y))
                        path.addQuadCurve(to: .init(x: center + wing.side * width / 2, y: y),
                            control: .init(x: center + dx * 0.7, y: y + sign * rise * 0.12))
                        path.closeSubpath()
                        context.fill(path, with: .color(color))
                    } else {
                        path.move(to: .init(x: center, y: y))
                        path.addLine(to: tip)
                        context.strokeIfVisible(path, with: .color(color), lineWidth: width)
                    }
                }
            }
            // Repeat dots belong to the boundary and sit beyond its complete
            // stroke extent, including the shared center of opposing repeats.
            let dotOffset = appearance.repeatDotOffset * unit
            for direction in [-1.0, 1.0] where direction < 0 ? appearance.backward : appearance.forward {
                for staff in staves {
                    let layout = layout.scoped(to: frames[staff]!, staffNumber: staff)
                    let center = layout.staffCenterStep(staff)
                    for step in [center - 1, center + 1] {
                        drawGlyph(.repeatDot,
                            baselineAt: CGPoint(x: x + direction * dotOffset,
                                y: layout.yPosition(staffStep: center, staffNumber: staff)
                                    + (layout.yPosition(staffStep: step, staffNumber: staff) - layout.yPosition(staffStep: center, staffNumber: staff)) * editorialScale),
                            centeredOnAdvance: true, scale: 0.9 * appearance.repeatDotFontRatio, color: .primary,
                            opacity: 0.6, in: context, layout: layout)
                    }
                }
            }
            if !appearance.enclosure.isEmpty {
                for staff in staves {
                    let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
                        tx: x, ty: (top(staff) + bottom(staff)) / 2)
                    context.fill(appearance.enclosure.applying(transform), with: .color(.primary))
                }
            }
        }
    }

    private func drawItems(
        _ items: [GrandStaffNotationItem],
        in context: GraphicsContext,
        focusedHand: ScoreHand?,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        guard items.isEmpty == false else { return }

        var clusterPresentation: [String: (hands: Set<ScoreHand>, fade: Double)] = [:]
        for item in items {
            guard let span = item.noteheadInk?.clusterSpan else { continue }
            let previous = clusterPresentation[span.ownerID]
            clusterPresentation[span.ownerID] = (
                (previous?.hands ?? []).union(item.highlightedHands),
                max(previous?.fade ?? 0, handFadeScale(for: item.hand, focusedHand: focusedHand))
            )
        }
        for item in items {
            guard layout.prints(atTick: item.tick, staffNumber: item.staffNumber, atSource: item.sourceLocation) else { continue }
            let layout = layout.scoped(atTick: item.tick, staffNumber: item.staffNumber, atSource: item.sourceLocation)
            let glyphScale = item.glyphScale(metrics: engravingMetrics)
            let x = layout.xPosition(item.xPosition, clamped: engravingMetrics.musicSizeRatio == 1
                && item.musicSize.headOverride == nil)
                + item.noteheadXOffset * layout.noteheadColumnWidth * glyphScale
            let y = layout.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber)
            let fadeScale = handFadeScale(for: item.hand, focusedHand: focusedHand)

            drawNoteHead(
                item: item,
                x: x,
                y: y,
                in: context,
                fadeScale: fadeScale,
                clusterPresentation: item.noteheadInk?.clusterSpan.flatMap { clusterPresentation[$0.ownerID] },
                layout: layout
            )
        }
    }

    private func drawCurves(
        ties: [GrandStaffNotationTie],
        slurs: [GrandStaffNotationSlur],
        itemsByID: [String: GrandStaffNotationItem],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for tie in ties {
            drawCurve(
                startOccurrenceID: tie.startOccurrenceID,
                endOccurrenceID: tie.endOccurrenceID,
                startXPosition: tie.startXPosition,
                endXPosition: tie.endXPosition,
                staffNumber: tie.staffNumber,
                voice: tie.voice,
                appearance: tie.appearance,
                height: 0.65,
                widthFamily: .tie,
                clipLeading: tie.continuesFromPrevious, clipTrailing: tie.continuesToNext,
                leadingContinuation: tie.startOccurrenceID == nil, trailingContinuation: tie.endOccurrenceID == nil,
                localTie: tie.startOccurrenceID != nil && tie.startOccurrenceID == tie.endOccurrenceID,
                itemsByID: itemsByID,
                in: context,
                layout: layout
            )
        }
        for slur in slurs {
            drawCurve(
                startOccurrenceID: slur.startOccurrenceID,
                endOccurrenceID: slur.endOccurrenceID,
                startXPosition: slur.startXPosition,
                endXPosition: slur.endXPosition,
                staffNumber: slur.staffNumber,
                voice: slur.voice,
                appearance: slur.appearance,
                height: 1.4,
                widthFamily: .slur,
                clipLeading: slur.continuesFromPrevious, clipTrailing: slur.continuesToNext,
                leadingContinuation: slur.startOccurrenceID == nil, trailingContinuation: slur.endOccurrenceID == nil,
                itemsByID: itemsByID,
                in: context,
                layout: layout
            )
        }
    }

    private func drawCurve(
        startOccurrenceID: String?,
        endOccurrenceID: String?,
        startXPosition: Double,
        endXPosition: Double,
        staffNumber: Int,
        voice: Int,
        appearance: GrandStaffCurveAppearance,
        height: CGFloat,
        widthFamily: ScoreCurvePairing.Kind,
        clipLeading: Bool, clipTrailing: Bool,
        leadingContinuation: Bool, trailingContinuation: Bool,
        localTie: Bool = false,
        itemsByID: [String: GrandStaffNotationItem],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        var context = context
        if clipLeading || clipTrailing {
            let lower = clipLeading ? layout.xPosition(startXPosition, clamped: false) : 0
            let upper = clipTrailing ? layout.xPosition(endXPosition, clamped: false) : layout.size.width
            guard lower < upper else { return }
            context.clip(to: Path(CGRect(x: lower, y: -alignedToPixel(layout.canvasYOffset),
                width: upper - lower, height: layout.size.height)))
        }
        let isAbove = appearance.anchorIsAbove(voice: voice)
        var start = curveEndpoint(
            occurrenceID: startOccurrenceID,
            xPosition: startXPosition,
            staffNumber: staffNumber,
            isAbove: isAbove,
            itemsByID: itemsByID,
            layout: layout
        )
        var end = curveEndpoint(
            occurrenceID: endOccurrenceID,
            xPosition: endXPosition,
            staffNumber: staffNumber,
            isAbove: isAbove,
            itemsByID: itemsByID,
            layout: layout
        )
        func positioned(_ automatic: CGPoint, occurrenceID: String?,
                        endpoint: GrandStaffCurveAppearance.Endpoint) -> CGPoint {
            guard let occurrenceID, let item = itemsByID[occurrenceID],
                  let position = endpoint.position else { return automatic }
            let layout = layout.scoped(atTick: item.tick, staffNumber: item.staffNumber, atSource: item.sourceLocation)
            let scale = item.glyphScale(metrics: engravingMetrics)
            let head = item.noteheadBounds(metrics: engravingMetrics) ?? engravingMetrics.noteheadViewportBounds
            let headCenter = layout.xPosition(item.xPosition, clamped: false) + item.noteheadXOffset * layout.noteheadColumnWidth * scale
            let headLeft = headCenter + head.minX * scale * layout.lineSpacing
            let bottom = layout.staffBottomLineY(item.staffNumber)
            return CGPoint(
                x: position.x(automatic: automatic.x / layout.globalUnit,
                              origin: headLeft / layout.globalUnit) * layout.globalUnit,
                y: bottom - position.y(automatic: (bottom - automatic.y) / layout.globalUnit,
                    origin: (bottom - layout.yPosition(staffStep: layout.staffTopStep(item.staffNumber),
                        staffNumber: item.staffNumber)) / layout.globalUnit) * layout.globalUnit
            )
        }
        if localTie, let id = startOccurrenceID, let item = itemsByID[id] {
            let head = item.noteheadBounds(metrics: engravingMetrics) ?? engravingMetrics.noteheadViewportBounds
            start.x += head.maxX * item.glyphScale(metrics: engravingMetrics) * layout.lineSpacing
                + layout.lineSpacing * 0.08
        }
        start = positioned(start, occurrenceID: startOccurrenceID, endpoint: appearance.start)
        if localTie {
            end.x = start.x + layout.lineSpacing * 1.5
        }
        end = positioned(end, occurrenceID: endOccurrenceID, endpoint: appearance.end)
        if startOccurrenceID == nil { start.y = end.y }
        if endOccurrenceID == nil { end.y = start.y }
        let curve = GrandStaffCurveGeometry(start: start, end: end,
            startControl: startOccurrenceID == nil ? nil : appearance.start,
            endControl: endOccurrenceID == nil ? nil : appearance.end,
            isAbove: appearance.curveIsAbove(voice: voice), height: height * appearance.editorialScale, spacing: layout.lineSpacing)
        guard GrandStaffStaffGeometry.Dimensions.canRepresent(
            [curve.start, curve.end, curve.control1, curve.control2, curve.quadraticControl]
                .flatMap { [Double($0.x / layout.globalUnit), Double($0.y / layout.globalUnit)] }) else { return }
        for (point, enclosure, continuation) in [(start, appearance.leadingEnclosure, leadingContinuation),
            (end, appearance.trailingEnclosure, trailingContinuation)] where !continuation && !enclosure.isEmpty {
            let unit = layout.lineSpacing
            context.fill(enclosure.applying(.init(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)),
                         with: .color(writtenColor(appearance.line.argb).opacity(0.42)))
        }
        var path = Path()
        path.move(to: start)
        if appearance.line.lineType == .wavy {
            for point in curve.wavePoints(spacing: layout.lineSpacing).dropFirst() { path.addLine(to: point) }
        } else if curve.usesCubic {
            path.addCurve(to: end, control1: curve.control1, control2: curve.control2)
        } else {
            path.addQuadCurve(to: end, control: curve.quadraticControl)
        }
        let middleKey: ScoreEngravingDefaults.LineRole = widthFamily == .tie ? .tieMiddle : .slurMiddle
        let tipKey: ScoreEngravingDefaults.LineRole = widthFamily == .tie ? .tieTip : .slurTip
        let middle = engravingMetrics.lineWidth(middleKey, fallback: 0.10) * appearance.editorialScale
        let tip = engravingMetrics.lineWidth(tipKey, fallback: 0.10) * appearance.editorialScale
        if engravingMetrics.defaults.lineWidths[middleKey] != nil || engravingMetrics.defaults.lineWidths[tipKey] != nil {
            if appearance.line.lineType == .solid || appearance.line.lineType == .wavy {
                let points = appearance.line.lineType == .wavy ? curve.wavePoints(spacing: layout.lineSpacing)
                    : (0...64).map { curve.point(at: CGFloat($0) / 64) }
                let ink = curve.outline(points: points, tip: tip * layout.globalUnit, middle: middle * layout.globalUnit,
                    leadingContinuation: leadingContinuation, trailingContinuation: trailingContinuation)
                context.fill(Path(ink), with: .color(writtenColor(appearance.line.argb).opacity(0.42)))
                return
            }
        }
        let lineWidth = strokeWidth(middle, layout: layout)
        let dash: [CGFloat] = switch appearance.line.lineType {
        case .dashed: [max(lineWidth, appearance.line.dashLength * layout.lineSpacing),
                       max(lineWidth, appearance.line.spaceLength * layout.lineSpacing)]
        case .dotted: [lineWidth, max(lineWidth, layout.lineSpacing * 0.45)]
        default: []
        }
        context.strokeIfVisible(
            path,
            with: .color(writtenColor(appearance.line.argb).opacity(0.42)),
            style: .init(lineWidth: lineWidth, lineCap: .round, dash: dash)
        )
    }

    private func curveEndpoint(
        occurrenceID: String?,
        xPosition: Double,
        staffNumber: Int,
        isAbove: Bool,
        itemsByID: [String: GrandStaffNotationItem],
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGPoint {
        guard let occurrenceID, let item = itemsByID[occurrenceID] else {
            let layout = layout.scoped(at: xPosition, staffNumber: staffNumber)
            return CGPoint(
                x: layout.xPosition(xPosition),
                y: layout.yPosition(staffStep: isAbove ? layout.staffTopStep(staffNumber) : 0, staffNumber: staffNumber)
            )
        }
        let layout = layout.scoped(atTick: item.tick, staffNumber: item.staffNumber, atSource: item.sourceLocation)
        let scale = item.glyphScale(metrics: engravingMetrics)
        return CGPoint(
            x: layout.xPosition(item.xPosition, clamped: false) + item.noteheadXOffset * layout.noteheadColumnWidth * scale,
            y: layout.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber)
                + (isAbove ? -0.45 : 0.45) * layout.lineSpacing
        )
    }

    private func drawTuplets(
        _ tuplets: [GrandStaffNotationTuplet],
        itemsByID: [String: GrandStaffNotationItem],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for tuplet in tuplets {
            let isAbove = resolvedIsAbove(placement: tuplet.placement, voice: tuplet.voice)
            let start = curveEndpoint(
                occurrenceID: tuplet.startOccurrenceID,
                xPosition: tuplet.startXPosition,
                staffNumber: tuplet.staffNumber,
                isAbove: isAbove,
                itemsByID: itemsByID,
                layout: layout
            )
            let end = curveEndpoint(
                occurrenceID: tuplet.endOccurrenceID,
                xPosition: tuplet.endXPosition,
                staffNumber: tuplet.staffNumber,
                isAbove: isAbove,
                itemsByID: itemsByID,
                layout: layout
            )
            guard end.x > start.x else { continue }
            let outwardY = (isAbove ? min(start.y, end.y) : max(start.y, end.y))
                + (isAbove ? -1 : 1) * layout.lineSpacing * Double(1 + tuplet.nestingLevel) * tuplet.display.editorial.scale
            let centerX = (start.x + end.x) / 2
            let label = tuplet.display.label
            let labelSize = label.map { CGSize(width: $0.bounds.width * layout.lineSpacing,
                height: $0.bounds.height * layout.lineSpacing) } ?? .zero
            let desiredGap = label == nil ? 0 : labelSize.width / 2 + layout.lineSpacing * 0.25
            let hasBracket = tuplet.bracket != false
            // If the label cannot leave a legible arm at both ends, keep the full
            // bracket and place the label outside it instead of collapsing it.
            let outsideBracket = hasBracket && label != nil
                && desiredGap + layout.lineSpacing * 0.25 > (end.x - start.x) / 2
            let numberGap = outsideBracket ? 0 : desiredGap
            let labelY = outsideBracket
                ? outwardY + (isAbove ? -1 : 1) * (labelSize.height / 2 + layout.lineSpacing * 0.25)
                : outwardY

            if hasBracket {
                var bracket = Path()
                let hook = (isAbove ? 0.45 : -0.45) * layout.lineSpacing * tuplet.display.editorial.scale
                let left = CGPoint(x: start.x, y: outwardY)
                let right = CGPoint(x: end.x, y: outwardY)
                let leftGap = CGPoint(x: centerX - numberGap, y: outwardY)
                let rightGap = CGPoint(x: centerX + numberGap, y: outwardY)
                if tuplet.display.lineShape == .curved {
                    bracket.move(to: CGPoint(x: left.x, y: left.y + (tuplet.continuesFromPrevious ? 0 : hook)))
                    bracket.addQuadCurve(to: leftGap, control: CGPoint(x: (left.x + leftGap.x) / 2, y: outwardY))
                    bracket.move(to: rightGap)
                    bracket.addQuadCurve(to: CGPoint(x: right.x, y: right.y + (tuplet.continuesToNext ? 0 : hook)),
                                         control: CGPoint(x: (right.x + rightGap.x) / 2, y: outwardY))
                } else {
                    bracket.move(to: left)
                    bracket.addLine(to: leftGap)
                    bracket.move(to: rightGap)
                    bracket.addLine(to: right)
                    if !tuplet.continuesFromPrevious {
                        bracket.move(to: left)
                        bracket.addLine(to: CGPoint(x: left.x, y: left.y + hook))
                    }
                    if !tuplet.continuesToNext {
                        bracket.move(to: right)
                        bracket.addLine(to: CGPoint(x: right.x, y: right.y + hook))
                    }
                }
                context.strokeIfVisible(
                    bracket,
                    with: .color(Color.primary.opacity(0.42)),
                    style: .init(lineWidth: strokeWidth(engravingMetrics.lineWidth(.tupletBracket, fallback: 0.10)
                        * tuplet.display.editorial.scale, layout: layout))
                )
                for (point, enclosure, continuation) in [(left, tuplet.display.leadingEnclosure, tuplet.continuesFromPrevious),
                    (right, tuplet.display.trailingEnclosure, tuplet.continuesToNext)] where !continuation && !enclosure.isEmpty {
                    let unit = layout.lineSpacing
                    context.fill(enclosure.applying(.init(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)),
                        with: .color(Color.primary.opacity(0.42)))
                }
            }

            if let label {
                let unit = layout.lineSpacing
                let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
                    tx: centerX - label.bounds.midX * unit, ty: labelY + label.bounds.midY * unit)
                for run in label.runs {
                    drawWrittenMarkInk(run.argb, in: context) { layer, color, opacity in
                        layer.fill(run.path.applying(transform), with: .color(color.opacity(opacity)))
                    }
                }
            }
        }
    }

    private func resolvedIsAbove(placement: ScorePlacement?, voice: Int) -> Bool {
        GrandStaffNotationPlacement.vertical(placement: placement, voice: voice) == .above
    }

    private func drawLedgerLines(
        _ ledgerLines: [GrandStaffNotationLedgerLine],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for ledgerLine in ledgerLines {
            guard layout.prints(atTick: ledgerLine.tick, staffNumber: ledgerLine.staffNumber, atSource: ledgerLine.sourceLocation) else { continue }
            let layout = layout.scoped(atTick: ledgerLine.tick, staffNumber: ledgerLine.staffNumber, atSource: ledgerLine.sourceLocation)
            let baseX = layout.xPosition(ledgerLine.xPosition)
            let y = alignedToPixel(layout.yPosition(
                staffStep: ledgerLine.staffStep,
                staffNumber: ledgerLine.staffNumber
            ))
            var path = Path()
            path.move(to: CGPoint(
                x: baseX + ledgerLine.minXOffsetStaffSpaces * layout.lineSpacing,
                y: y
            ))
            path.addLine(to: CGPoint(
                x: baseX + ledgerLine.maxXOffsetStaffSpaces * layout.lineSpacing,
                y: y
            ))
            context.strokeIfVisible(
                path,
                with: .color(Color.primary.opacity(0.22)),
                style: .init(lineWidth: strokeWidth(engravingMetrics.ledgerLineThickness, layout: layout))
            )
        }
    }

    private func drawRests(
        _ rests: [GrandStaffNotationRest],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for rest in rests {
            guard layout.prints(atTick: rest.tick, staffNumber: rest.staffNumber, atSource: rest.sourceLocation) else { continue }
            let layout = layout.scoped(atTick: rest.tick, staffNumber: rest.staffNumber, atSource: rest.sourceLocation)
            let baseToken = rest.anchorGlyphToken
            let token = engravingMetrics.glyph(for: baseToken)
            let color = resolvedNotationColor(highlightedHands: rest.isHighlighted ? [.unknown] : [])
            let scale = rest.glyphScale(metrics: engravingMetrics)
            let x = layout.xPosition(rest.xPosition, clamped: engravingMetrics.musicSizeRatio == 1 && rest.musicSizeRatio == nil)
            if rest.isBodyVisible {
                for stemlet in rest.stemlets where stemlet.beamID == nil && scale > 0 {
                    let geometry = stemlet.standaloneGeometry(
                        center: CGPoint(x: x,
                                        y: layout.yPosition(staffStep: rest.staffStep, staffNumber: rest.staffNumber)),
                        staffTopY: layout.yPosition(staffStep: layout.staffTopStep(rest.staffNumber), staffNumber: rest.staffNumber),
                        lineSpacing: layout.lineSpacing, metrics: engravingMetrics)
                    guard GrandStaffStaffGeometry.Dimensions.canRepresent(
                        [geometry.start, geometry.end].flatMap {
                            [Double($0.x / layout.globalUnit), Double($0.y / layout.globalUnit)]
                        }) else { continue }
                    var path = Path()
                    path.move(to: geometry.start)
                    path.addLine(to: geometry.end)
                    context.strokeIfVisible(path, with: .color(writtenColor(stemlet.written?.argb).opacity(0.45)),
                        style: StrokeStyle(lineWidth: strokeWidth(engravingMetrics.stemThickness, layout: layout), lineCap: .round))
                }
                drawEnclosedGlyph(
                    token, enclosures: rest.enclosures,
                    baselineAt: CGPoint(
                        x: x,
                        y: layout.yPosition(staffStep: rest.staffStep, staffNumber: rest.staffNumber)
                    ),
                    scale: scale,
                    color: writtenColor(rest.argb, highlight: rest.isHighlighted ? color : nil),
                    opacity: rest.isHighlighted ? 1 : 0.55,
                    in: context,
                    layout: layout
                )
            }
            drawAugmentationDots(rest.augmentationDots, xPosition: rest.xPosition,
                staffNumber: rest.staffNumber, isHighlighted: rest.isHighlighted,
                color: color, opacity: rest.isHighlighted ? 1 : 0.55, in: context, layout: layout)
        }
    }

    private func drawStems(
        _ chords: [GrandStaffNotationChord],
        beamedChordIDs: Set<String>,
        itemsByChordID: [String: [GrandStaffNotationItem]],
        tremoloStemExtensions: [String: Double],
        in context: GraphicsContext,
        focusedHand: ScoreHand?,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let stemStroke = StrokeStyle(
            lineWidth: strokeWidth(engravingMetrics.stemThickness, layout: layout),
            lineCap: .round
        )

        for chord in chords {
            guard let chordItems = itemsByChordID[chord.id], let first = chordItems.first else { continue }
            let owner = chordItems.first { $0.id == chord.stem.startItemID } ?? first
            guard layout.prints(atTick: chord.tick, staffNumber: owner.staffNumber, atSource: owner.sourceLocation) else { continue }
            let centers = noteCenters(for: chordItems, layout: layout)
            let layout = layout.scoped(atTick: chord.tick, staffNumber: owner.staffNumber, atSource: owner.sourceLocation)
            guard chord.glyphScale(metrics: engravingMetrics) > 0 else {
                drawStemlessTremolos(chord: chord, items: chordItems, in: context,
                    fadeScale: chordFadeScale(for: chordItems, focusedHand: focusedHand), layout: layout)
                continue
            }
            if let opposite = chord.oppositeStem {
                let scale = chord.glyphScale(metrics: engravingMetrics)
                let fade = chordFadeScale(for: chordItems, focusedHand: focusedHand)
                if let geometry = chordLayoutService.stemGeometry(
                    stem: opposite, chordX: layout.xPosition(chord.xPosition),
                    noteheadWidth: layout.noteheadColumnWidth * scale,
                    stemLength: layout.lineSpacing * engravingMetrics.defaultStemLength * scale,
                    lineSpacing: layout.lineSpacing,
                    staffTopY: { layout.yPosition(staffStep: layout.staffTopStep($0), staffNumber: $0) },
                    noteCentersByID: centers
                ) {
                    var path = Path()
                    path.move(to: geometry.start)
                    path.addLine(to: geometry.end)
                    context.strokeIfVisible(path, with: .color(writtenColor(opposite.written?.argb).opacity(0.45 * fade)), style: stemStroke)
                    if let token = chord.noteType.grandStaffFlagGlyphToken(stemDirection: opposite.direction) {
                        drawFlag(token: token, stemEnd: geometry.end, scale: scale,
                            argb: opposite.written?.noteARGB, in: context, fadeScale: fade, layout: layout)
                    }
                }
            }
            if beamedChordIDs.contains(chord.id) { continue }
            guard chord.noteType.grandStaffHasStem, chord.stem.isVisible else {
                drawStemlessTremolos(chord: chord, items: chordItems, in: context,
                    fadeScale: chordFadeScale(for: chordItems, focusedHand: focusedHand), layout: layout)
                continue
            }

            let fadeScale = chordFadeScale(for: chordItems, focusedHand: focusedHand)
            let glyphScale = chord.glyphScale(metrics: engravingMetrics)
            guard let stem = chordLayoutService.stemGeometry(
                stem: chord.stem,
                chordX: layout.xPosition(chord.xPosition,
                    clamped: chord.stem.written?.position?.hasHorizontal != true && chord.singleTremoloBounds == nil),
                noteheadWidth: layout.noteheadColumnWidth * glyphScale,
                stemLength: layout.lineSpacing * (chord.tremoloStemLength(beamed: false, metrics: engravingMetrics) * glyphScale
                    + (tremoloStemExtensions[chord.id] ?? 0)),
                lineSpacing: layout.lineSpacing,
                staffTopY: { layout.yPosition(staffStep: layout.staffTopStep($0), staffNumber: $0) },
                noteCentersByID: centers
            ) else { continue }

            var path = Path()
            path.move(to: stem.start)
            path.addLine(to: stem.end)
            context.strokeIfVisible(path, with: .color(writtenColor(chord.stem.written?.argb).opacity(0.45 * fadeScale)), style: stemStroke)

            drawGraceSlash(chord: chord, stemEnd: stem.end, scale: glyphScale,
                in: context, fadeScale: fadeScale, layout: layout)
            drawStemTremolos(chord: chord, stemEnd: stem.end, items: chordItems, beamed: false,
                stemExtension: tremoloStemExtensions[chord.id] ?? 0, in: context, fadeScale: fadeScale, layout: layout)
            if let flagToken = chord.noteType.grandStaffFlagGlyphToken(stemDirection: chord.stem.direction) {
                drawFlag(
                    token: flagToken,
                    stemEnd: stem.end,
                    scale: glyphScale,
                    argb: chord.stem.written?.noteARGB,
                    in: context,
                    fadeScale: fadeScale,
                    layout: layout
                )
            }
        }
    }

    private func drawBeams(
        _ beams: [GrandStaffNotationBeam],
        rests: [GrandStaffNotationRest],
        chordsByID: [String: GrandStaffNotationChord],
        itemsByChordID: [String: [GrandStaffNotationItem]],
        tremoloStemExtensions: [String: Double],
        in context: GraphicsContext,
        focusedHand: ScoreHand?,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        guard beams.isEmpty == false else { return }

        let stemStroke = StrokeStyle(
            lineWidth: strokeWidth(engravingMetrics.stemThickness, layout: layout),
            lineCap: .round
        )
        let beamStroke = StrokeStyle(
            lineWidth: strokeWidth(engravingMetrics.beamThickness, layout: layout),
            lineCap: .butt
        )
        let beamStackStride = layout.lineSpacing * engravingMetrics.beamSpacing
        let minStemLength = layout.lineSpacing * 2.6
        let connectedRestStems = Dictionary(grouping: rests.flatMap { rest in
            rest.stemlets.compactMap { stemlet -> (String, GrandStaffNotationRest, GrandStaffRestStemlet)? in
                stemlet.beamID.map { ($0, rest, stemlet) }
            }
        }, by: { $0.0 })

        for beam in beams {
            let chords = beam.chordIDs.compactMap { chordsByID[$0] }.sorted { $0.xPosition < $1.xPosition }
            guard chords.count >= 2 else { continue }

            let fadeScale = chords
                .compactMap { chord -> Double? in
                    guard let chordItems = itemsByChordID[chord.id], chordItems.isEmpty == false else { return nil }
                    return chordFadeScale(for: chordItems, focusedHand: focusedHand)
                }
                .max() ?? 1.0

            let direction = chords.first?.stem.direction ?? .up
            let fanSpacing = beam.fanSpacingByChordID
            let fanIndices = fanSpacing.isEmpty ? [:] : Dictionary(uniqueKeysWithValues:
                beam.chordIDs.enumerated().map { ($0.element, $0.offset) })
            var fanLevels: [String: Int] = [:]
            if !fanSpacing.isEmpty {
                for segment in beam.segments {
                    guard let start = fanIndices[segment.startChordID],
                          let end = fanIndices[segment.endChordID] else { continue }
                    for chordID in beam.chordIDs[min(start, end)...max(start, end)] {
                        fanLevels[chordID] = max(fanLevels[chordID] ?? 1, segment.level)
                    }
                }
            }
            var stemByChordID: [String: (start: CGPoint, end: CGPoint)] = [:]
            stemByChordID.reserveCapacity(chords.count)

            for chord in chords {
                guard chord.stem.isVisible, chord.noteType.grandStaffHasStem,
                      chord.glyphScale(metrics: engravingMetrics) > 0,
                      let chordItems = itemsByChordID[chord.id], chordItems.isEmpty == false
                else { continue }
                let owner = chordItems.first { $0.id == chord.stem.startItemID } ?? chordItems[0]
                guard layout.prints(atTick: chord.tick, staffNumber: owner.staffNumber, atSource: owner.sourceLocation) else { continue }
                let centers = noteCenters(for: chordItems, layout: layout)
                let layout = layout.scoped(atTick: chord.tick, staffNumber: owner.staffNumber, atSource: owner.sourceLocation)
                let glyphScale = chord.glyphScale(metrics: engravingMetrics)
                guard let stem = chordLayoutService.stemGeometry(
                    stem: chord.stem,
                    chordX: layout.xPosition(chord.xPosition, clamped: false),
                    noteheadWidth: layout.noteheadColumnWidth * glyphScale,
                    stemLength: layout.lineSpacing * (chord.tremoloStemLength(beamed: true, metrics: engravingMetrics) * glyphScale
                    + (tremoloStemExtensions[chord.id] ?? 0)),
                    lineSpacing: layout.lineSpacing,
                    staffTopY: { layout.yPosition(staffStep: layout.staffTopStep($0), staffNumber: $0) },
                    noteCentersByID: centers
                ) else { continue }
                stemByChordID[chord.id] = (start: stem.start, end: stem.end)
            }

            // A zero-size endpoint has no shaft. Retain the other members'
            // stems and attached signs without drawing a beam to missing ink.
            let stems = chords.compactMap { stemByChordID[$0.id] }
            guard let firstStem = stems.first, let lastStem = stems.last else { continue }

            let x1 = firstStem.end.x
            let xN = lastStem.end.x
            let span = max(1, abs(xN - x1))
            let rawDeltaY = lastStem.end.y - firstStem.end.y
            let maxDeltaY = layout.lineSpacing * 1.5
            let clampedDeltaY = max(-maxDeltaY, min(maxDeltaY, rawDeltaY))
            let slope = clampedDeltaY / span

            func yOnBeam(at x: CGFloat, offset: CGFloat) -> CGFloat {
                firstStem.end.y + slope * (x - x1) + offset
            }

            let noteheadClearance = layout.lineSpacing * 0.8
            var requiredOffset: CGFloat = 0

            for chord in chords {
                guard let stem = stemByChordID[chord.id] else { continue }
                let chordBeamY = yOnBeam(at: stem.end.x, offset: 0)
                if !chord.singleTremolos.isEmpty || chord.doubleTremoloStrokes > 0 || chord.stem.written?.position != nil {
                    // The group's common beam line must leave the complete tremolo stack clear.
                    if direction == .up {
                        requiredOffset = min(requiredOffset, stem.end.y - chordBeamY)
                    } else {
                        requiredOffset = max(requiredOffset, stem.end.y - chordBeamY)
                    }
                }

                if let factor = fanSpacing[chord.id], let chordItems = itemsByChordID[chord.id] {
                    let centers = chordItems.map { item in
                        layout.scoped(atTick: item.tick, staffNumber: item.staffNumber, atSource: item.sourceLocation)
                            .yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber)
                    }
                    let stack = CGFloat((fanLevels[chord.id] ?? 1) - 1) * beamStackStride * CGFloat(factor)
                    let clearance = stack + noteheadClearance + beamStroke.lineWidth / 2
                    if direction == .up, let nearest = centers.min() {
                        requiredOffset = min(requiredOffset, nearest - clearance - chordBeamY)
                    } else if direction == .down, let nearest = centers.max() {
                        requiredOffset = max(requiredOffset, nearest + clearance - chordBeamY)
                    }
                }

                if direction == .up {
                    let allowedMaxY = stem.start.y - minStemLength
                    if chordBeamY > allowedMaxY {
                        requiredOffset = min(requiredOffset, allowedMaxY - chordBeamY)
                    }
                    let clearanceMaxY = stem.start.y - noteheadClearance
                    if chordBeamY > clearanceMaxY {
                        requiredOffset = min(requiredOffset, clearanceMaxY - chordBeamY)
                    }
                } else {
                    let allowedMinY = stem.start.y + minStemLength
                    if chordBeamY < allowedMinY {
                        requiredOffset = max(requiredOffset, allowedMinY - chordBeamY)
                    }
                    let clearanceMinY = stem.start.y + noteheadClearance
                    if chordBeamY < clearanceMinY {
                        requiredOffset = max(requiredOffset, clearanceMinY - chordBeamY)
                    }
                }
            }

            // Rest shafts use the common beam line, never a synthetic pitched member.
            // Reserve enough space for the complete stack at the rest's horizontal position.
            let restStems = (connectedRestStems[beam.id] ?? []).compactMap { _, rest, stemlet
                -> (GrandStaffRestStemlet, CGFloat, CGFloat)? in
                let layout = layout.scoped(atTick: rest.tick, staffNumber: rest.staffNumber, atSource: rest.sourceLocation)
                let centerX = layout.xPosition(rest.xPosition, clamped: false)
                let centerY = layout.yPosition(staffStep: rest.staffStep, staffNumber: rest.staffNumber)
                guard centerX >= min(x1, xN), centerX <= max(x1, xN) else { return nil }
                let x = min(max(centerX + stemlet.xOffset * layout.lineSpacing, min(x1, xN)), max(x1, xN))
                let covering = beam.segments.filter { segment in
                    guard segment.hookDirection == nil,
                          let a = stemByChordID[segment.startChordID]?.end.x,
                          let b = stemByChordID[segment.endChordID]?.end.x else { return false }
                    return x >= min(a, b) && x <= max(a, b)
                }
                guard covering.contains(where: { $0.level == 1 }) else { return nil }
                let level = covering.map(\.level).max() ?? 1
                var factor = 1.0
                if !fanSpacing.isEmpty, let left = chords.last(where: { (stemByChordID[$0.id]?.end.x ?? .infinity) <= x }),
                   let right = chords.first(where: { (stemByChordID[$0.id]?.end.x ?? -.infinity) >= x }),
                   let a = stemByChordID[left.id]?.end.x, let b = stemByChordID[right.id]?.end.x {
                    let t = Double(min(1, max(0, (x - a) / max(1, b - a))))
                    factor = (fanSpacing[left.id] ?? 1) * (1 - t) + (fanSpacing[right.id] ?? 1) * t
                }
                let length = CGFloat(level - 1) * beamStackStride * factor + beamStroke.lineWidth / 2
                    + stemlet.length(metrics: engravingMetrics) * layout.lineSpacing
                let base = yOnBeam(at: x, offset: 0)
                let requested = stemlet.requestedTipY(automatic: base, centerY: centerY,
                    staffTopY: layout.yPosition(staffStep: layout.staffTopStep(rest.staffNumber), staffNumber: rest.staffNumber), lineSpacing: layout.lineSpacing)
                let minimum = stemlet.restEdge(centerY: centerY, lineSpacing: layout.lineSpacing)
                    + stemlet.outwardSign * (length + layout.lineSpacing * 0.25)
                if direction == .up {
                    requiredOffset = min(requiredOffset, requested - base, minimum - base)
                } else {
                    requiredOffset = max(requiredOffset, requested - base, minimum - base)
                }
                return (stemlet, x, length)
            }

            for segment in beam.segments {
                guard let startStem = stemByChordID[segment.startChordID] else { continue }
                let stride = CGFloat(segment.level - 1) * beamStackStride
                let segmentOffset = direction == .up ? requiredOffset + stride : requiredOffset - stride
                let startX = startStem.end.x
                let endX: CGFloat
                if let hookDirection = segment.hookDirection {
                    let hookLength = min(layout.lineSpacing * 1.5, span / CGFloat(max(2, chords.count)))
                    endX = startX + (hookDirection == .forward ? hookLength : -hookLength)
                } else if let endStem = stemByChordID[segment.endChordID] {
                    endX = endStem.end.x
                } else {
                    continue
                }
                var path = Path()
                if fanSpacing.isEmpty || segment.level == 1 {
                    path.move(to: CGPoint(x: startX, y: yOnBeam(at: startX, offset: segmentOffset)))
                    path.addLine(to: CGPoint(x: endX, y: yOnBeam(at: endX, offset: segmentOffset)))
                } else {
                    func fanY(_ x: CGFloat, _ factor: Double) -> CGFloat {
                        let separation = stride * CGFloat(factor)
                        return yOnBeam(at: x, offset: direction == .up
                            ? requiredOffset + separation : requiredOffset - separation)
                    }
                    let startFactor = fanSpacing[segment.startChordID] ?? 1
                    path.move(to: CGPoint(x: startX, y: fanY(startX, startFactor)))
                    if let hook = segment.hookDirection, let index = fanIndices[segment.startChordID] {
                        var endFactor = startFactor
                        let neighborIndex = index + (hook == .forward ? 1 : -1)
                        if beam.chordIDs.indices.contains(neighborIndex) {
                            let neighborID = beam.chordIDs[neighborIndex]
                            if let neighbor = stemByChordID[neighborID], let factor = fanSpacing[neighborID] {
                                let progress = min(1, abs(endX - startX) / max(1, abs(neighbor.end.x - startX)))
                                endFactor += (factor - startFactor) * Double(progress)
                            }
                        }
                        path.addLine(to: CGPoint(x: endX, y: fanY(endX, endFactor)))
                    } else if let start = fanIndices[segment.startChordID],
                              let end = fanIndices[segment.endChordID], start < end {
                        for chordID in beam.chordIDs[(start + 1)...end] {
                            guard let stem = stemByChordID[chordID], let factor = fanSpacing[chordID] else { continue }
                            path.addLine(to: CGPoint(x: stem.end.x, y: fanY(stem.end.x, factor)))
                        }
                    }
                }
                context.strokeIfVisible(path, with: .color(writtenColor(segment.argb).opacity(0.42 * fadeScale)), style: beamStroke)
            }

            for (stemlet, x, length) in restStems {
                let tip = yOnBeam(at: x, offset: requiredOffset)
                var path = Path()
                path.move(to: CGPoint(x: x, y: tip))
                path.addLine(to: CGPoint(x: x, y: tip - stemlet.outwardSign * length))
                context.strokeIfVisible(path, with: .color(writtenColor(stemlet.written?.argb).opacity(0.45 * fadeScale)), style: stemStroke)
            }
            for chord in chords {
                guard let stem = stemByChordID[chord.id] else { continue }
                let adjustedEnd = CGPoint(x: stem.end.x, y: yOnBeam(at: stem.end.x, offset: requiredOffset))
                var path = Path()
                path.move(to: stem.start)
                path.addLine(to: adjustedEnd)
                let chordScale = itemsByChordID[chord.id].map { chordFadeScale(for: $0, focusedHand: focusedHand) } ?? 1.0
                context.strokeIfVisible(path, with: .color(writtenColor(chord.stem.written?.argb).opacity(0.45 * chordScale)), style: stemStroke)
                if chord.graceSlashGlyphToken != nil {
                    drawGraceSlash(chord: chord, stemEnd: adjustedEnd,
                        scale: chord.glyphScale(metrics: engravingMetrics), in: context,
                        fadeScale: chordScale, layout: layout)
                }
                if !chord.singleTremolos.isEmpty, let items = itemsByChordID[chord.id],
                   let owner = items.first(where: { $0.id == chord.stem.startItemID }) ?? items.first {
                    drawStemTremolos(chord: chord, stemEnd: adjustedEnd, items: items,
                        beamed: true, stemExtension: tremoloStemExtensions[chord.id] ?? 0,
                        in: context, fadeScale: chordScale,
                        layout: layout.scoped(atTick: chord.tick, staffNumber: owner.staffNumber, atSource: owner.sourceLocation))
                }
            }
        }
    }

    private func drawDoubleTremolos(
        _ tremolos: [GrandStaffDoubleTremoloSegment.Geometry], in context: GraphicsContext,
        focusedHand: ScoreHand?, layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for geometry in tremolos {
            let tremolo = geometry.segment
            guard tremolo.visibleXRange != nil else { continue }
            let fade = tremolo.hands.map { handFadeScale(for: $0, focusedHand: focusedHand) }.max() ?? 1
            let style = StrokeStyle(lineWidth: engravingMetrics.beamThickness * tremolo.scale * layout.lineSpacing,
                lineCap: .butt)
            func point(_ p: CGPoint) -> CGPoint {
                .init(x: layout.contentMinX + p.x * layout.lineSpacing, y: p.y * layout.globalUnit)
            }
            for index in 0..<tremolo.strokes {
                let offset = (Double(index) - Double(tremolo.strokes - 1) / 2)
                    * engravingMetrics.beamSpacing * tremolo.scale
                guard let stroke = geometry.stroke(offset: offset) else { continue }
                var path = Path()
                path.move(to: point(stroke.start))
                path.addLine(to: point(stroke.end))
                context.strokeIfVisible(path, with: .color(writtenColor(tremolo.argb).opacity(0.42 * fade)), style: style)
            }
            for (x, y, enclosure) in [(tremolo.start.x, geometry.startY, tremolo.leadingEnclosure),
                (tremolo.end.x, geometry.endY, tremolo.trailingEnclosure)] where !enclosure.isEmpty {
                let anchor = point(.init(x: x, y: y))
                let unit = layout.lineSpacing
                context.fill(enclosure.applying(.init(a: unit, b: 0, c: 0, d: -unit, tx: anchor.x, ty: anchor.y)),
                             with: .color(writtenColor(tremolo.argb).opacity(0.42 * fade)))
            }
        }
    }

    private func drawStemTremolos(
        chord: GrandStaffNotationChord,
        stemEnd: CGPoint,
        items: [GrandStaffNotationItem],
        beamed: Bool,
        stemExtension: Double,
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        guard !chord.singleTremolos.isEmpty,
              let endItem = items.first(where: { $0.occurrenceID == chord.stem.endItemID })
        else { return }
        let scale = chord.glyphScale(metrics: engravingMetrics)
        let space = layout.lineSpacing * scale
        let towardTip: Double = chord.stem.direction == .up ? -1 : 1
        let headY = layout.yPosition(staffStep: endItem.staffStep, staffNumber: endItem.staffNumber)
        let inner = headY + towardTip * (space * (0.85 + chord.doubleTremoloClearance(metrics: engravingMetrics))
            + stemExtension * layout.lineSpacing)
        let outer = stemEnd.y - towardTip * space * chord.tremoloOccupiedTip(beamed: beamed, metrics: engravingMetrics)
        let ink = GrandStaffSingleTremoloEngraving(signs: chord.singleTremolos, metrics: engravingMetrics, inheritedMusicRatio: chord.musicSizeRatio)
        drawTremoloInk(ink, center: CGPoint(x: stemEnd.x, y: (inner + outer) / 2), scale: scale,
            items: items, in: context, fadeScale: fadeScale, layout: layout)
    }

    private func drawStemlessTremolos(
        chord: GrandStaffNotationChord,
        items: [GrandStaffNotationItem],
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        guard !chord.singleTremolos.isEmpty, let first = items.first else { return }
        let scale = chord.tremoloReferenceScale(metrics: engravingMetrics)
        let ys = items.map { layout.yPosition(staffStep: $0.staffStep, staffNumber: $0.staffNumber) }
        for side in [GrandStaffNotationPlacement.above, .below] {
            let signs = chord.singleTremolos.filter {
                GrandStaffNotationPlacement.vertical(placement: $0.placement, voice: first.voice) == side
            }
            let ink = GrandStaffSingleTremoloEngraving(signs: signs, metrics: engravingMetrics, inheritedMusicRatio: chord.musicSizeRatio)
            guard !ink.glyphs.isEmpty, let edge = side == .above ? ys.min() : ys.max() else { continue }
            let y = edge + (side == .above ? -1 : 1) * layout.lineSpacing * scale * (0.85 + ink.height / 2)
            let x = layout.xPosition(chord.xPosition, clamped: chord.singleTremoloBounds == nil)
            drawTremoloInk(ink, center: CGPoint(x: x, y: y), scale: scale,
                items: items, in: context, fadeScale: fadeScale, layout: layout)
        }
    }

    private func drawTremoloInk(
        _ ink: GrandStaffSingleTremoloEngraving,
        center: CGPoint,
        scale: Double,
        items: [GrandStaffNotationItem],
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let space = layout.lineSpacing * scale
        for run in ink.runs {
            var center = center
            if let position = run.sign.position, let owner = items.first(where: { $0.id == run.sign.ownerID }) ?? items.first {
                let unit = layout.globalUnit
                let staff = layout.currentFrame.staff(owner.staffNumber)
                let origin = layout.xPosition(owner.xPosition, clamped: false) / unit
                    + owner.tremoloOriginX(metrics: engravingMetrics, dimensions: staff.dimensions)
                let x = position.x(automatic: center.x / unit, origin: origin)
                let offset = run.centerY * space
                let y = -position.y(automatic: -(center.y + offset) / unit, origin: -staff.top / unit)
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([x, y]) else { continue }
                center = CGPoint(x: x * unit, y: y * unit - offset)
            }
            func draw(_ layer: GraphicsContext, _ color: Color, _ opacity: Double) {
                for glyph in run.glyphs {
                    drawGlyph(glyph.token, baselineAt: CGPoint(
                        x: center.x - (glyph.bounds.minX + glyph.bounds.maxX) / 2 * space * glyph.scale,
                        y: center.y + (glyph.centerY + (glyph.bounds.minY + glyph.bounds.maxY) / 2 * glyph.scale) * space
                    ), centeredOnAdvance: true, scale: scale * glyph.scale, color: color,
                        opacity: opacity * fadeScale, in: layer, layout: layout)
                }
                if !run.enclosure.isEmpty {
                    layer.fill(run.enclosure.applying(.init(a: space, b: 0, c: 0, d: -space, tx: center.x, ty: center.y)),
                               with: .color(color.opacity(opacity * fadeScale)))
                }
            }
            if let argb = run.argb { drawWrittenMarkInk(argb, in: context, draw: draw) }
            else { draw(context, .primary, 0.45) }
        }
    }

    private func drawGraceSlash(
        chord: GrandStaffNotationChord,
        stemEnd: CGPoint,
        scale: Double,
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        guard let token = chord.graceSlashGlyphToken,
              let bounds = engravingMetrics.bounds(for: token) else { return }
        // Center the ink across the free stem, not across the chord's pitch span.
        // The final stem endpoint is shared with the actual flag or beam.
        let direction: Double = chord.stem.direction == .up ? 1 : -1
        let baselineOffset = direction * engravingMetrics.defaultStemLength / 2
            + (bounds.minY + bounds.maxY) / 2
        drawGlyph(token, baselineAt: CGPoint(
            x: stemEnd.x, y: stemEnd.y + baselineOffset * scale * layout.lineSpacing
        ), centeredOnAdvance: true, scale: scale, color: writtenColor(chord.stem.written?.noteARGB),
            opacity: 0.45 * fadeScale, in: context, layout: layout)
    }

    private func drawFlag(
        token: GrandStaffGlyphToken,
        stemEnd: CGPoint,
        scale: Double,
        argb: UInt32?,
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        drawGlyph(
            token,
            baselineAt: stemEnd,
            centeredOnAdvance: false,
            scale: scale,
            color: writtenColor(argb),
            opacity: 0.45 * fadeScale,
            in: context,
            layout: layout
        )
    }

    private func noteCenters(
        for items: [GrandStaffNotationItem],
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> [String: CGPoint] {
        Dictionary(uniqueKeysWithValues: items.map { item in
            let layout = layout.scoped(atTick: item.tick, staffNumber: item.staffNumber, atSource: item.sourceLocation)
            let scale = item.glyphScale(metrics: engravingMetrics)
            return (item.id, CGPoint(
                x: layout.xPosition(item.xPosition, clamped: false) + item.noteheadXOffset * layout.noteheadColumnWidth * scale,
                y: layout.yPosition(staffStep: item.staffStep, staffNumber: item.staffNumber)
            ))
        })
    }

    private func drawNoteHead(
        item: GrandStaffNotationItem,
        x: CGFloat,
        y: CGFloat,
        in context: GraphicsContext,
        fadeScale: Double,
        clusterPresentation: (hands: Set<ScoreHand>, fade: Double)?,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let baseOpacity: Double = item.isHighlighted ? 1.0 : 0.55
        let noteColor = resolvedNoteColor(for: item)
        if let ink = item.noteheadInk, ink.glyphToken != .noteheadNull,
           ink.clusterSpan == nil || ink.clusterSpan?.ownerID == item.occurrenceID {
            let hands = clusterPresentation?.hands ?? item.highlightedHands
            let highlighted = !hands.isEmpty
            let highlight = highlighted ? resolvedNotationColor(highlightedHands: hands) : nil
            let opacity = (highlighted ? 1.0 : 0.55) * (clusterPresentation?.fade ?? fadeScale)
            if case let .text(textInk) = ink {
                drawTextHeadInk(textInk, item: item, at: CGPoint(x: x, y: y),
                    highlight: highlight, opacity: opacity, in: context, layout: layout)
            } else if ink.isCompositeCluster {
                // Overlapping segments form one ink body. Apply alpha once,
                // not once per glyph, so transparent clusters have no seams.
                let alpha = item.noteheadARGB.map { Double(($0 >> 24) & 0xff) / 255 } ?? 1
                var composite = context
                composite.opacity *= alpha * opacity
                composite.drawLayer { layer in
                    drawHeadInk(ink, item: item, at: CGPoint(x: x, y: y),
                        color: writtenColor(item.noteheadARGB.map { $0 | 0xff000000 }, highlight: highlight),
                        opacity: 1, in: layer, layout: layout)
                }
            } else {
                drawHeadInk(ink, item: item, at: CGPoint(x: x, y: y),
                    color: writtenColor(item.noteheadARGB, highlight: highlight),
                    opacity: opacity, in: context, layout: layout)
            }
        }
        if let accidental = item.displayedAccidental,
           let placement = item.accidentalLayout
        {
            let accidentalOpacity = min(1.0, 0.85 * fadeScale)
            drawAccidentalInk(
                accidental.ink,
                baselineAt: CGPoint(
                    x: layout.xPosition(item.xPosition, clamped: !placement.hasWrittenGeometry) + placement.xOffsetStaffSpaces * layout.lineSpacing,
                    y: layout.yPosition(staffStep: 0, staffNumber: item.staffNumber) - placement.staffStep * layout.lineSpacing / 2
                ),
                scale: placement.scale,
                color: writtenColor(accidental.argb, highlight: item.isHighlighted ? noteColor : nil),
                opacity: accidentalOpacity,
                in: context,
                layout: layout
            )
        }

        drawAugmentationDots(item.augmentationDots, xPosition: item.xPosition,
            staffNumber: item.staffNumber, isHighlighted: item.isHighlighted,
            color: noteColor, opacity: baseOpacity * fadeScale, in: context, layout: layout)
    }

    private func drawAugmentationDots(
        _ dots: [GrandStaffAugmentationDot], xPosition: Double, staffNumber: Int,
        isHighlighted: Bool, color: Color, opacity: Double,
        in context: GraphicsContext, layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for dot in dots {
            let dotColor = dot.argb.map { writtenColor($0, highlight: isHighlighted ? color : nil) } ?? color
            drawGlyph(.augmentationDot,
                baselineAt: CGPoint(
                    x: layout.xPosition(xPosition, clamped: false) + dot.xOffsetStaffSpaces * layout.lineSpacing,
                    y: layout.yPosition(staffStep: 0, staffNumber: staffNumber) - dot.staffStep * layout.lineSpacing / 2
                ),
                centeredOnAdvance: true, scale: dot.scale, color: dotColor, opacity: opacity,
                in: context, layout: layout)
        }
    }

    private func drawTextHeadInk(
        _ ink: GrandStaffTextNoteheadInk, item: GrandStaffNotationItem, at point: CGPoint,
        highlight: Color?, opacity: Double, in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let scale = item.glyphScale(metrics: engravingMetrics)
        let unit = scale * layout.lineSpacing
        let alpha = item.noteheadARGB.map { Double(($0 >> 24) & 0xff) / 255 } ?? 1
        let bodyColor = writtenColor(item.noteheadARGB.map { $0 | 0xff000000 }, highlight: highlight)
        let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)
        var composite = context
        composite.opacity *= alpha * opacity
        composite.drawLayer { layer in
            layer.fill(ink.body.applying(transform), with: .color(bodyColor), style: FillStyle(eoFill: true))
            for run in ink.runs {
                let path = run.path.applying(transform)
                var label = layer
                if run.argb == nil || highlight != nil {
                    // Invert the body's ink where a label intersects it, so
                    // solid and hollow heads retain readable lettering.
                    label.blendMode = .xor
                    let runAlpha = run.argb.map { Double(($0 >> 24) & 0xff) / 255 } ?? 1
                    label.fill(path, with: .color(bodyColor.opacity(runAlpha)))
                } else {
                    label.fill(path, with: .color(writtenColor(run.argb, highlight: nil)))
                }
            }
        }
        let enclosure = engravingMetrics.enclosing(ink.bounds, with: item.noteheadEnclosures)
        drawEnclosureComponents(enclosure.components, at: point, scale: scale,
            color: bodyColor, opacity: opacity * alpha, in: context, layout: layout)
    }

    private func drawHeadInk(
        _ ink: GrandStaffNoteheadInk, item: GrandStaffNotationItem, at point: CGPoint,
        color: Color, opacity: Double, in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let scale = item.glyphScale(metrics: engravingMetrics)
        if case let .measuredGlyph(_, path) = ink {
            let unit = scale * layout.lineSpacing
            let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)
            context.fill(path.applying(transform), with: .color(color.opacity(opacity)))
            return
        }
        if case let .glyph(token) = ink {
            drawEnclosedGlyph(token, enclosures: item.noteheadEnclosures, baselineAt: point,
                scale: scale, color: color, opacity: opacity, in: context, layout: layout)
            return
        }
        if case let .namedCluster(name, span) = ink, ink.primitive == nil {
            guard let glyph = name.assembly(span: span, staffStep: item.staffStep,
                noteSize: item.noteSize, metrics: engravingMetrics.withMusicSizeRatio(item.musicSize.headOverride)) else { return }
            let enclosure = engravingMetrics.enclosing(glyph.bounds, with: item.noteheadEnclosures)
            drawEnclosureComponents(glyph.components + enclosure.components, at: point, scale: scale,
                color: color, opacity: opacity, in: context, layout: layout)
            return
        }
        guard let bounds = ink.baseBounds(metrics: engravingMetrics.withMusicSizeRatio(item.musicSize.headOverride), staffStep: item.staffStep,
            noteSize: item.noteSize), let (filled, rounded) = ink.primitive else { return }
        let unit = scale * layout.lineSpacing
        let rect = CGRect(x: point.x + bounds.minX * unit, y: point.y - bounds.maxY * unit,
            width: bounds.width * unit, height: bounds.height * unit)
        func body(_ rect: CGRect) -> Path {
            rounded ? Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2) : Path(rect)
        }
        var path = body(rect)
        if !filled {
            let inset = engravingMetrics.stemThickness * unit
            path.addPath(body(rect.insetBy(dx: inset, dy: inset)))
        }
        context.fill(path, with: .color(color.opacity(opacity)), style: FillStyle(eoFill: true))
        let enclosure = engravingMetrics.enclosing(bounds, with: item.noteheadEnclosures)
        drawEnclosureComponents(enclosure.components, at: point, scale: scale, color: color,
            opacity: opacity, in: context, layout: layout)
    }

    private func drawEnclosedGlyph(
        _ token: GrandStaffGlyphToken,
        enclosures: [GrandStaffGlyphEnclosure],
        baselineAt point: CGPoint,
        scale: Double,
        color: Color,
        opacity: Double,
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        if enclosures.isEmpty {
            drawGlyph(token, baselineAt: point, centeredOnAdvance: true, scale: scale,
                      color: color, opacity: opacity, in: context, layout: layout)
            return
        }
        guard let glyph = engravingMetrics.enclosedGlyph(token, enclosures: enclosures) else { return }
        drawEnclosureComponents(glyph.components, at: point, scale: scale, color: color,
            opacity: opacity, in: context, layout: layout)
    }

    private func drawAccidentalInk(
        _ ink: GrandStaffAccidentalInk, baselineAt point: CGPoint, scale: Double,
        color: Color, opacity: Double, in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        drawMusicGlyph(ink.glyph, baselineAt: point, centeredOnAdvance: true,
            scale: scale, color: color, opacity: opacity, in: context, layout: layout)
        drawEnclosureComponents(ink.enclosed.components, at: point, scale: scale, color: color,
            opacity: opacity, in: context, layout: layout)
    }

    private func drawEnclosureComponents(
        _ components: [GrandStaffEnclosedGlyph.Component], at point: CGPoint, scale: Double,
        color: Color, opacity: Double, in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for component in components {
            drawGlyph(
                component.token,
                baselineAt: CGPoint(
                    x: point.x + component.x * scale * layout.lineSpacing,
                    y: point.y - component.y * scale * layout.lineSpacing
                ),
                centeredOnAdvance: true,
                scale: scale * component.scale,
                color: color,
                opacity: opacity,
                in: context,
                layout: layout
            )
        }
    }

    private func drawGlyph(
        _ token: GrandStaffGlyphToken,
        baselineAt point: CGPoint,
        centeredOnAdvance: Bool,
        scale: Double,
        color: Color,
        opacity: Double,
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        drawMusicGlyph(token.glyph, baselineAt: point, centeredOnAdvance: centeredOnAdvance,
            scale: scale, color: color, opacity: opacity, in: context, layout: layout)
    }

    private func musicGlyphText(_ glyph: String, scale: Double, color: Color, opacity: Double,
                                layout: GrandStaffNotationViewportLayoutService.Layout) -> Text {
        Text(glyph)
            .font(.custom(engravingMetrics.musicFontResolution.postScriptName, fixedSize: layout.smuflFontSize * scale))
            .foregroundStyle(color.opacity(opacity))
    }

    @discardableResult
    private func drawMusicGlyph(
        _ glyph: String, baselineAt point: CGPoint, centeredOnAdvance: Bool, scale: Double,
        color: Color, opacity: Double, in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGFloat {
        guard scale > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([
            Double(point.x / layout.globalUnit), Double(point.y / layout.globalUnit),
            Double(layout.smuflFontSize * scale / layout.globalUnit)]) else { return point.x }
        let resolved = context.resolve(musicGlyphText(glyph, scale: scale,
            color: color, opacity: opacity, layout: layout))
        let proposal = CGSize(
            width: max(1, layout.size.width),
            height: max(1, layout.size.height)
        )
        let size = resolved.measure(in: proposal)
        let x = centeredOnAdvance ? point.x - size.width / 2 : point.x
        context.draw(
            resolved,
            at: CGPoint(x: x, y: point.y - resolved.firstBaseline(in: proposal)),
            anchor: .topLeading
        )
        return x + size.width
    }

    private func resolvedNoteColor(for item: GrandStaffNotationItem) -> Color {
        resolvedNotationColor(highlightedHands: item.highlightedHands)
    }

    private func resolvedNotationColor(highlightedHands: Set<ScoreHand>) -> Color {
        guard !highlightedHands.isEmpty else { return .primary }
        if highlightedHands == [.right] { return .yellow }
        if highlightedHands == [.left] { return .cyan }
        return .accentColor
    }

    private func handFadeScale(for hand: ScoreHand, focusedHand: ScoreHand?) -> Double {
        guard let focusedHand else { return 1.0 }
        return hand == focusedHand ? 1.0 : 0.45
    }

    private func chordFadeScale(for chordItems: [GrandStaffNotationItem], focusedHand: ScoreHand?) -> Double {
        chordItems.map { handFadeScale(for: $0.hand, focusedHand: focusedHand) }.max() ?? 1.0
    }

    private func alignedToPixel(_ value: CGFloat) -> CGFloat {
        guard displayScale.isFinite, displayScale > 0 else { return value }
        return (value * displayScale).rounded() / displayScale
    }

    private func strokeWidth(_ staffSpaces: Double, layout: GrandStaffNotationViewportLayoutService.Layout) -> CGFloat {
        guard staffSpaces > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([staffSpaces]) else { return 0 }
        return max(1 / max(displayScale, 1), layout.lineSpacing * staffSpaces)
    }
}

// Native zero-width strokes can become hairlines. Suppress them at the shared
// Canvas outlet while allowing labels and other components to remain visible.
extension GraphicsContext {
    fileprivate func strokeIfVisible(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {
        guard lineWidth.isFinite, lineWidth > 0, lineWidth < CGFloat(Int.max) else { return }
        stroke(path, with: shading, lineWidth: lineWidth)
    }

    func strokeIfVisible(_ path: Path, with shading: Shading, style: StrokeStyle) {
        guard style.lineWidth.isFinite, style.lineWidth > 0, style.lineWidth < CGFloat(Int.max),
              style.dashPhase.isFinite, style.dash.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return }
        var resolved = style
        if style.dash.isEmpty { resolved.dashPhase = 0 }
        else {
            let period = style.dash.reduce(0, +)
            // Authored line styles supply one painted segment and one gap.
            // Bound only the native parameters, after locating the original phase.
            let limit = path.strokeLengthLimit(padding: style.lineWidth)
            if style.dash.count == 2, limit.isFinite, limit > 0,
               style.dash.contains(where: { $0 > limit }) {
                let painted = style.dash[0], gap = style.dash[1]
                var phase = style.dashPhase, tail: CGFloat = 0
                if period.isFinite {
                    guard period > 0 else { return }
                    let recoveredGap = period - painted
                    let periodTail = (painted - (period - recoveredGap)) + (gap - recoveredGap)
                    if periodTail == 0 {
                        phase = phase.truncatingRemainder(dividingBy: period)
                    } else {
                        // Keep the short segment when a finite sum absorbs it:
                        // [10, H] and [H, 10] at phase H both begin with a 10pt gap.
                        func add(_ value: CGFloat) {
                            let sum = phase + value
                            let recovered = sum - phase
                            let error = (phase - (sum - recovered)) + (value - recovered)
                            let low = tail + error
                            phase = sum + low
                            tail = low - (phase - sum)
                        }
                        while abs(phase) >= period {
                            let quotient = (phase / period).rounded(.towardZero)
                            guard quotient.isFinite else { return }
                            phase = phase.addingProduct(-quotient, period)
                            let correction = -quotient * periodTail
                            let correctionTail = (-correction).addingProduct(-quotient, periodTail)
                            add(correction)
                            add(correctionTail)
                        }
                    }
                }
                let startsPainted: Bool
                let remaining: CGFloat
                if phase >= 0 {
                    startsPainted = phase < painted || (phase == painted && tail < 0)
                    remaining = startsPainted ? (painted - phase) - tail
                        : ((max(painted, gap) - phase) + min(painted, gap)) - tail
                } else {
                    startsPainted = -phase > gap || (-phase == gap && tail < 0)
                    remaining = startsPainted ? (-phase - gap) - tail : -phase - tail
                }
                let boundedPaint = min(painted, limit), boundedGap = min(gap, limit)
                resolved.dash = [boundedPaint, boundedGap]
                resolved.dashPhase = startsPainted ? max(0, boundedPaint - remaining)
                    : boundedPaint + max(0, boundedGap - remaining)
                guard resolved.dashPhase.isFinite, resolved.dash.reduce(0, +).isFinite else { return }
            } else {
                guard let phase = GrandStaffLineStyle.periodicPhase(Double(style.dashPhase),
                    period: Double(period)) else { return }
                resolved.dashPhase = CGFloat(phase)
            }
        }
        stroke(path, with: shading, style: resolved)
    }
}

private extension Path {
    // A Bezier's control polygon bounds its arc length. This does not flatten or
    // redraw the path; native stroke still owns curves, caps, joins and subpaths.
    func strokeLengthLimit(padding: CGFloat) -> CGFloat {
        var length: CGFloat = 0
        var current = CGPoint.zero, start = CGPoint.zero
        func advance(to point: CGPoint) {
            length = (length + hypot(point.x - current.x, point.y - current.y)).nextUp
            current = point
        }
        forEach { element in
            switch element {
            case let .move(to: point): current = point; start = point
            case let .line(to: point): advance(to: point)
            case let .quadCurve(to: point, control: control):
                advance(to: control); advance(to: point)
            case let .curve(to: point, control1: first, control2: second):
                advance(to: first); advance(to: second); advance(to: point)
            case .closeSubpath: advance(to: start)
            }
        }
        return (length + padding).nextUp
    }
}
