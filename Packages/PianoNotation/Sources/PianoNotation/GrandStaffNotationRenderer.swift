import SwiftUI
import MusicCore

struct GrandStaffNotationRenderer {
    private let displayScale: CGFloat
    private let engravingMetrics = GrandStaffEngravingMetrics()
    private let chordLayoutService = GrandStaffChordLayoutService()

    init(displayScale: CGFloat = 1) {
        self.displayScale = displayScale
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
        return GrandStaffNotationRenderer(displayScale: displayScale)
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
        let contextMaximumX = drawContext(in: translatedContext, layout: layout)
        let contentMinX = max(layout.contentMinX, contextMaximumX + layout.lineSpacing * 0.8)
        guard contentMinX < layout.contentMaxX else { return nil }
        let contentOffsetX = (contentMinX - layout.contentMinX) / 2
        translatedContext.translateBy(x: contentOffsetX, y: 0)
        translatedContext.clip(to: Path(CGRect(
            x: contentMinX - contentOffsetX,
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
        let staffDistance = (layout.bassTopLineY - layout.trebleTopLineY) / layout.lineSpacing
        let doubleTremolos = presentation.notationLayout.doubleTremolos.map { $0.geometry(staffDistance: staffDistance) }
        var tremoloStemExtensions: [String: Double] = [:]
        for tremolo in doubleTremolos {
            tremoloStemExtensions[tremolo.segment.startChordID] = max(
                tremoloStemExtensions[tremolo.segment.startChordID] ?? 0, tremolo.startStemExtension)
            tremoloStemExtensions[tremolo.segment.endChordID] = max(
                tremoloStemExtensions[tremolo.segment.endChordID] ?? 0, tremolo.endStemExtension)
        }
        drawBeams(
            presentation.notationLayout.beams,
            rests: presentation.notationLayout.rests,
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
        let itemsByID = Dictionary(uniqueKeysWithValues: presentation.notationLayout.items.map { ($0.id, $0) })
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
        return CGPoint(x: contentOffsetX, y: alignedToPixel(layout.canvasYOffset))
    }

    private func drawWedges(
        _ wedges: [GrandStaffWedgeSegment],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let spacing = layout.lineSpacing
        let lineWidth = strokeWidth(engravingMetrics.hairpinThickness, layout: layout)
        let radius = spacing * 0.35

        func point(_ endpoint: GrandStaffWedgeSegment.Point, side: Double) -> CGPoint {
            CGPoint(
                x: layout.contentMinX + endpoint.x * spacing,
                y: layout.trebleTopLineY + (layout.bassTopLineY - layout.trebleTopLineY) * endpoint.staffBlend
                    + spacing * (endpoint.y + side * endpoint.spread / 2)
            )
        }

        for wedge in wedges {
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
                context.stroke(path, with: .color(color), style: StrokeStyle(
                    lineWidth: lineWidth, lineCap: type == .dotted ? .round : .butt,
                    dash: dash, dashPhase: phase
                ))
            }
            for endpoint in [wedge.startNiente ? wedge.start : nil, wedge.endNiente ? wedge.end : nil].compactMap({ $0 }) {
                let center = point(endpoint, side: 0)
                var circle = Path()
                circle.addEllipse(in: CGRect(
                    x: center.x - radius, y: center.y - radius,
                    width: radius * 2, height: radius * 2
                ))
                context.stroke(circle, with: .color(color), lineWidth: lineWidth)
            }
        }
    }

    private func drawNoteLines(
        _ lines: [GrandStaffNoteLineSegment],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let spacing = layout.lineSpacing
        func point(_ endpoint: GrandStaffNoteLineSegment.Point) -> CGPoint {
            .init(x: layout.contentMinX + endpoint.x * spacing,
                y: layout.trebleTopLineY + (layout.bassTopLineY - layout.trebleTopLineY) * endpoint.staffBlend
                    + spacing * endpoint.y)
        }

        for line in lines {
            let a = point(line.start), b = point(line.end)
            let dx = b.x - a.x, dy = b.y - a.y
            let length = hypot(dx, dy)
            guard dx > 0, length.isFinite, length > 0 else { continue }
            let phase = CGFloat(line.phase) * spacing * length / dx
            let sourceLength = CGFloat(line.sourceWidth) * spacing * length / dx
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
                let scale = capAdvance > sourceLength ? sourceLength / capAdvance : 1
                let advance = tile.advance * spacing * scale
                let leadWidth = (leading?.advance ?? 0) * spacing * scale
                let trailWidth = (trailing?.advance ?? 0) * spacing * scale
                guard advance > 0 else { continue }
                let baseline = (tile.bounds.minY + tile.bounds.maxY) / 2 * spacing * scale
                let padding = max(spacing, wave.halfHeight(metrics: engravingMetrics) * spacing)
                var clipped = local
                clipped.clip(to: Path(CGRect(x: 0, y: -padding, width: length, height: 2 * padding)))
                func glyph(_ token: GrandStaffGlyphToken, center: CGFloat, in target: GraphicsContext) {
                    drawGlyph(token, baselineAt: CGPoint(x: center - phase, y: baseline),
                        centeredOnAdvance: true, scale: scale, color: color, opacity: 0.82,
                        in: target, layout: layout)
                }
                if let cap = wave.leading, leadWidth > 0, phase < leadWidth {
                    glyph(cap, center: leadWidth / 2, in: clipped)
                }
                if let cap = wave.trailing, trailWidth > 0, phase + length > sourceLength - trailWidth {
                    glyph(cap, center: sourceLength - trailWidth / 2, in: clipped)
                }
                let tileStart = max(leadWidth, phase)
                let tileEnd = min(sourceLength - trailWidth, phase + length)
                if tileStart < tileEnd {
                    var tileContext = clipped
                    tileContext.clip(to: Path(CGRect(x: tileStart - phase, y: -padding,
                        width: tileEnd - tileStart, height: 2 * padding)))
                    // Keep the pen's original phase; only visible tiles are drawn.
                    let first = max(0, Int(floor((tileStart - leadWidth) / advance)) - 1)
                    let last = Int(ceil((tileEnd - leadWidth) / advance))
                    for index in first...last {
                        glyph(wave.tile, center: leadWidth + (CGFloat(index) + 0.5) * advance, in: tileContext)
                    }
                }
            } else {
                let lineWidth = strokeWidth(engravingMetrics.hairpinThickness, layout: layout)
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
                local.stroke(path, with: .color(color.opacity(0.82)), style: StrokeStyle(
                    lineWidth: lineWidth, lineCap: type == .dotted ? .round : .butt,
                    dash: dash, dashPhase: phase))
            }
            if let label = line.label, let fraction = line.labelFraction {
                let size = label.fontSize * spacing
                let font = label.fontFamily.map { Font.custom($0, fixedSize: size) } ?? .system(size: size)
                var text = Text(label.text).font(font)
                if label.italic { text = text.italic() }
                if label.bold { text = text.bold() }
                let gap = (line.wave?.halfHeight(metrics: engravingMetrics) ?? 0.15) * spacing
                local.draw(text.foregroundStyle(color), at: CGPoint(x: length * fraction,
                    y: -gap - size * 0.65), anchor: .center)
            }
        }
    }

    private func drawDirectionLines(
        _ lines: [GrandStaffDirectionLineSegment], in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let unit = layout.lineSpacing
        let width = strokeWidth(engravingMetrics.hairpinThickness, layout: layout)
        func point(_ p: GrandStaffLinePoint) -> CGPoint {
            .init(x: layout.contentMinX + p.x * unit,
                y: layout.trebleTopLineY + (layout.bassTopLineY - layout.trebleTopLineY) * p.staffBlend
                    + p.y * unit)
        }
        for line in lines {
            let color = writtenColor(line.appearance.argb)
            if let body = line.body {
                let a = point(body.start), b = point(body.end)
                let dx = b.x - a.x, dy = b.y - a.y
                let length = hypot(dx, dy)
                if dx > 0, length.isFinite, length > 0 {
                    let phase = body.phase * unit * length / dx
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
                        let count = max(1, Int(ceil(dx / wavelength * 8)))
                        for index in 1...count {
                            let t = CGFloat(index) / CGFloat(count)
                            let wave = sin((phase + length * t) * 2 * .pi / wavelength) * unit * 0.12
                            path.addLine(to: CGPoint(x: a.x + dx * t - dy / length * wave,
                                y: a.y + dy * t + dx / length * wave))
                        }
                    } else {
                        path.addLine(to: b)
                    }
                    context.stroke(path, with: .color(color), style: .init(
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
                }
                context.stroke(path, with: .color(writtenColor(decoration.argb)),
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
        let lineColor = Color.primary.opacity(0.22)
        let stroke = StrokeStyle(lineWidth: strokeWidth(engravingMetrics.staffLineThickness, layout: layout))

        func drawStaff(topLineY: CGFloat) {
            for i in 0 ..< 5 {
                let y = alignedToPixel(topLineY + CGFloat(i) * layout.lineSpacing)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: alignedToPixel(layout.size.width), y: y))
                context.stroke(path, with: .color(lineColor), style: stroke)
            }
        }

        drawStaff(topLineY: layout.trebleTopLineY)
        drawStaff(topLineY: layout.bassTopLineY)
    }

    private func drawContext(
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGFloat {
        let staffSpan = layout.bassBottomLineY - layout.trebleTopLineY
        drawGlyph(
            .brace,
            baselineAt: CGPoint(x: layout.contextMinX, y: layout.bassBottomLineY),
            centeredOnAdvance: false,
            scale: Double(staffSpan / layout.lineSpacing) / 3.988,
            color: .primary,
            opacity: 0.7,
            in: context,
            layout: layout
        )
        guard let staffContext = layout.context else { return 0 }

        let trebleKeyCenterY = layout.yPosition(staffStep: 4, staffNumber: 1)
        let bassKeyCenterY = layout.yPosition(staffStep: 4, staffNumber: 2)
        let trebleClefFont = Font.custom(PianoNotationFont.postScriptName, size: layout.trebleClefFontSize)
        let bassClefFont = Font.custom(PianoNotationFont.postScriptName, size: layout.bassClefFontSize)
        let keySignatureFont = Font.custom(PianoNotationFont.postScriptName, size: layout.keySignatureFontSize)
        let timeSignatureFont = Font.custom(PianoNotationFont.postScriptName, size: layout.timeSignatureFontSize)

        var maximumX = max(
            drawLeadingText(
                Text(staffContext.trebleClefSymbol).font(trebleClefFont),
                at: CGPoint(x: layout.contextMinX + layout.lineSpacing * 0.6, y: layout.trebleClefY),
                in: context
            ),
            drawLeadingText(
                Text(staffContext.bassClefSymbol).font(bassClefFont),
                at: CGPoint(x: layout.contextMinX + layout.lineSpacing * 0.6, y: layout.bassClefY),
                in: context
            )
        )
        let keyMinX = layout.contextMinX + layout.lineSpacing * 3.1
        let timeMinXBase = layout.contextMinX + layout.lineSpacing * 5.8
        var timeMinX = timeMinXBase

        if let fifths = staffContext.keySignatureFifths, fifths != 0 {
            let trebleKey = drawKeySignature(
                fifths: fifths, staffNumber: 1, xStart: keyMinX, font: keySignatureFont,
                in: context, layout: layout
            )
            let bassKey = drawKeySignature(
                fifths: fifths, staffNumber: 2, xStart: keyMinX, font: keySignatureFont,
                in: context, layout: layout
            )
            maximumX = max(maximumX, trebleKey.maximumX, bassKey.maximumX)
            timeMinX = max(timeMinXBase, keyMinX + trebleKey.advance + layout.lineSpacing * 0.8)
        }

        return max(
            maximumX,
            drawTimeSignature(
                text: staffContext.timeSignatureText, xStart: timeMinX, centerY: trebleKeyCenterY,
                font: timeSignatureFont, verticalOffset: layout.lineSpacing * 0.78, in: context
            ),
            drawTimeSignature(
                text: staffContext.timeSignatureText, xStart: timeMinX, centerY: bassKeyCenterY,
                font: timeSignatureFont, verticalOffset: layout.lineSpacing * 0.78, in: context
            )
        )
    }

    private func drawKeySignature(
        fifths: Int,
        staffNumber: Int,
        xStart: CGFloat,
        font: Font,
        glyphOverride: GrandStaffGlyphToken? = nil,
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> (advance: CGFloat, maximumX: CGFloat) {
        let clamped = max(-7, min(7, fifths))
        guard clamped != 0 else { return (0, xStart) }

        let stepsTrebleSharps: [Int] = [8, 5, 2, 6, 3, 7, 4]
        let stepsTrebleFlats: [Int] = [4, 7, 3, 6, 2, 5, 8]
        let stepsBassSharps: [Int] = [6, 3, 7, 4, 8, 5, 9]
        let stepsBassFlats: [Int] = [2, 5, 1, 4, 0, 3, -1]

        let isSharp = clamped > 0
        let count = abs(clamped)
        let glyph = (glyphOverride ?? (isSharp ? .accidentalSharp : .accidentalFlat)).glyph
        let steps: [Int] = if staffNumber >= 2 {
            isSharp ? stepsBassSharps : stepsBassFlats
        } else {
            isSharp ? stepsTrebleSharps : stepsTrebleFlats
        }

        let xStride = layout.lineSpacing * 0.78
        var maximumX = xStart
        for i in 0 ..< min(count, steps.count) {
            let y = layout.yPosition(staffStep: steps[i], staffNumber: staffNumber)
            maximumX = max(maximumX, drawLeadingText(
                Text(glyph).font(font),
                at: CGPoint(x: xStart + CGFloat(i) * xStride, y: y),
                in: context
            ))
        }
        return (CGFloat(min(count, steps.count)) * xStride, maximumX)
    }

    @discardableResult
    private func drawTimeSignature(
        text: String?,
        xStart: CGFloat,
        centerY: CGFloat,
        font: Font,
        verticalOffset: CGFloat,
        in context: GraphicsContext
    ) -> CGFloat {
        guard let text, text.isEmpty == false else { return 0 }

        let parts = text.split(separator: "/")
        guard parts.count == 2, let top = Int(parts[0]), let bottom = Int(parts[1]) else {
            return drawLeadingText(Text(text).font(font), at: CGPoint(x: xStart, y: centerY), in: context)
        }

        func digitGlyph(_ digit: Int) -> String? {
            GrandStaffGlyphToken.timeSignatureDigit(digit)?.glyph
        }

        func glyphString(for number: Int) -> String? {
            let digits = String(number).compactMap { Int(String($0)) }
            guard digits.isEmpty == false else { return nil }
            let glyphs = digits.compactMap(digitGlyph)
            guard glyphs.count == digits.count else { return nil }
            return glyphs.joined()
        }

        guard let topGlyphs = glyphString(for: top), let bottomGlyphs = glyphString(for: bottom) else {
            return drawLeadingText(Text(text).font(font), at: CGPoint(x: xStart, y: centerY), in: context)
        }

        return max(
            drawLeadingText(Text(topGlyphs).font(font),
                at: CGPoint(x: xStart, y: centerY - verticalOffset), in: context),
            drawLeadingText(Text(bottomGlyphs).font(font),
                at: CGPoint(x: xStart, y: centerY + verticalOffset), in: context)
        )
    }

    private func drawLeadingText(_ text: Text, at point: CGPoint, in context: GraphicsContext) -> CGFloat {
        let resolved = context.resolve(text)
        let size = resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        context.draw(resolved, at: point, anchor: .leading)
        return point.x + size.width
    }

    private func drawAttributeChanges(
        _ changes: [GrandStaffNotationAttributeChange],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for change in changes {
            var x = layout.xPosition(change.xPosition) - layout.lineSpacing
            if let clef = change.clefGlyphToken {
                let line = min(5, max(1, change.clefLine ?? defaultClefLine(clef)))
                drawGlyph(
                    clef,
                    baselineAt: CGPoint(
                        x: x,
                        y: layout.yPosition(staffStep: (line - 1) * 2, staffNumber: change.staffNumber)
                    ),
                    centeredOnAdvance: false,
                    scale: 0.78,
                    color: .primary,
                    opacity: 0.75,
                    in: context,
                    layout: layout
                )
                x += layout.lineSpacing * 1.7
            }

            if let fifths = change.keySignatureFifths {
                let font = Font.custom(PianoNotationFont.postScriptName, size: layout.keySignatureFontSize * 0.82)
                if let previous = change.previousKeySignatureFifths, previous != 0, previous != fifths {
                    x += drawKeySignature(
                        fifths: previous,
                        staffNumber: change.staffNumber,
                        xStart: x,
                        font: font,
                        glyphOverride: .accidentalNatural,
                        in: context,
                        layout: layout
                    ).advance + layout.lineSpacing * 0.3
                }
                x += drawKeySignature(
                    fifths: fifths,
                    staffNumber: change.staffNumber,
                    xStart: x,
                    font: font,
                    in: context,
                    layout: layout
                ).advance + layout.lineSpacing * 0.4
            }

            if let timeSignatureText = change.timeSignatureText {
                drawTimeSignature(
                    text: timeSignatureText,
                    xStart: x,
                    centerY: layout.yPosition(staffStep: 4, staffNumber: change.staffNumber),
                    font: .custom(PianoNotationFont.postScriptName, size: layout.timeSignatureFontSize * 0.82),
                    verticalOffset: layout.lineSpacing * 0.78,
                    in: context
                )
            }
        }
    }

    private func defaultClefLine(_ token: GrandStaffGlyphToken) -> Int {
        switch token {
        case .gClef: 2
        case .fClef: 4
        case .cClef: 3
        default: 3
        }
    }

    private func drawMarks(
        _ marks: [GrandStaffNotationMark],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for mark in marks {
            if let ink = mark.directionInk {
                let point = markPoint(mark, layout: layout)
                let unit = layout.lineSpacing
                let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: point.x, ty: point.y)
                drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
                    layer.fill(ink.path.applying(transform), with: .color(color.opacity(opacity)))
                }
                continue
            }
            switch mark.kind {
            case .repeatForward, .repeatBackward, .endingStart, .endingStop, .endingDiscontinue:
                continue
            case .nonArpeggiate:
                guard let ink = mark.nonArpeggiateInk else { continue }
                let geometry = ink.geometry(staffBottomDistance:
                    Double((layout.bassBottomLineY - layout.trebleBottomLineY) / layout.lineSpacing),
                    collisionLevel: mark.collisionLevel)
                let x = layout.xPosition(mark.xPosition, clamped: false)
                let y = layout.trebleBottomLineY
                func point(_ dx: Double, _ dy: Double) -> CGPoint {
                    CGPoint(x: x + dx * layout.lineSpacing, y: y + dy * layout.lineSpacing)
                }
                var bracket = Path()
                bracket.move(to: point(geometry.upperX + GrandStaffNonArpeggiateInk.hook, geometry.upperY))
                bracket.addLine(to: point(geometry.upperX, geometry.upperY))
                bracket.addLine(to: point(geometry.lowerX, geometry.lowerY))
                bracket.addLine(to: point(geometry.lowerX + GrandStaffNonArpeggiateInk.hook, geometry.lowerY))
                context.stroke(bracket, with: .color(writtenColor(ink.argb).opacity(0.65)),
                    style: .init(lineWidth: strokeWidth(GrandStaffNonArpeggiateInk.lineWidth, layout: layout)))
            case let .arpeggio(token):
                guard let ink = mark.arpeggioInk else { continue }
                let geometry = ink.geometry(staffBottomDistance:
                    Double((layout.bassBottomLineY - layout.trebleBottomLineY) / layout.lineSpacing))
                drawGlyph(token, baselineAt: CGPoint(
                    x: layout.xPosition(mark.xPosition, clamped: false) + geometry.x * layout.lineSpacing,
                    y: layout.trebleBottomLineY + geometry.baselineY * layout.lineSpacing),
                    centeredOnAdvance: false, scale: geometry.scale,
                    color: writtenColor(ink.argb), opacity: 0.65, in: context, layout: layout)
            case .pedalChange:
                let point = markPoint(mark, layout: layout)
                drawGlyph(
                    .keyboardPedalUp,
                    baselineAt: point,
                    centeredOnAdvance: false,
                    scale: 0.75,
                    color: .primary,
                    opacity: 0.65,
                    in: context,
                    layout: layout
                )
                drawGlyph(
                    .keyboardPedalPed,
                    baselineAt: CGPoint(x: point.x + layout.lineSpacing * 1.6, y: point.y),
                    centeredOnAdvance: false,
                    scale: 0.75,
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
        if let baseline = mark.measuredInkBaselineFromStaffBottom(metrics: engravingMetrics) {
            let staffBottom = mark.staffNumber >= 2 ? layout.bassBottomLineY : layout.trebleBottomLineY
            let point = CGPoint(x: layout.xPosition(mark.xPosition, clamped: !mark.hasWrittenPointGeometry),
                y: staffBottom + baseline * layout.lineSpacing)
            if case let .ornament(ornament) = mark.kind {
                drawWrittenMarkInk(mark.writtenARGB, in: context) { layer, color, opacity in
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
                drawGlyph(
                    token,
                    baselineAt: point,
                    centeredOnAdvance: mark.kind != .pedalStart && mark.kind != .pedalStop,
                    scale: mark.kind == .pedalStart || mark.kind == .pedalStop ? 0.75 : mark.ordinaryPointScale(metrics: engravingMetrics),
                    color: color,
                    opacity: opacity,
                    in: layer,
                    layout: layout
                )
            }
            return
        }
        guard let text = mark.text, text.isEmpty == false else { return }
        let size = layout.lineSpacing * (mark.kind == .dynamic ? 1.15 : 0.92)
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
        let left = mark.placement == .left ? -1.0 : 0
        let x = layout.xPosition(mark.xPosition, clamped: !mark.hasWrittenPointGeometry) + (offset + left) * layout.lineSpacing
        let staffBottom = mark.staffNumber >= 2 ? layout.bassBottomLineY : layout.trebleBottomLineY
        return CGPoint(x: x, y: staffBottom
            + mark.ordinaryBaselineFromStaffBottom(metrics: engravingMetrics) * layout.lineSpacing)
    }

    private func drawEndings(
        _ endings: [GrandStaffEndingSegment],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let unit = layout.lineSpacing
        let width = strokeWidth(0.10, layout: layout)
        func point(_ p: GrandStaffLinePoint) -> CGPoint {
            .init(x: layout.contentMinX + p.x * unit,
                  y: layout.trebleTopLineY + (layout.bassTopLineY - layout.trebleTopLineY) * p.staffBlend + p.y * unit)
        }
        for ending in endings {
            if let body = ending.body {
                var path = Path()
                path.move(to: point(body.start))
                path.addLine(to: point(body.end))
                context.stroke(path, with: .color(writtenColor(ending.argb)), lineWidth: width)
            }
            for jog in ending.jogs {
                let a = point(jog.anchor)
                var path = Path()
                path.move(to: a)
                path.addLine(to: CGPoint(x: a.x, y: a.y + jog.length * unit))
                context.stroke(path, with: .color(writtenColor(jog.argb)), lineWidth: width)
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
            let staves = barline.staffNumber.map { [$0] } ?? [1, 2]
            let appearance = barline.appearance
            func top(_ staff: Int) -> CGFloat {
                staff == 1 ? layout.trebleTopLineY : layout.bassTopLineY
            }
            func bottom(_ staff: Int) -> CGFloat {
                staff == 1 ? layout.trebleBottomLineY : layout.bassBottomLineY
            }

            for layer in appearance.layers {
                let color = layer.argb.map { writtenColor($0) } ?? Color.primary.opacity(0.25)
                for stroke in layer.ink.strokes {
                    let center = alignedToPixel(x + (layer.offset + stroke.offset) * unit)
                    let ranges: [(CGFloat, CGFloat)]
                    switch stroke.range {
                    case .full:
                        ranges = [(top(staves[0]), bottom(staves[staves.count - 1]))]
                    case .tick:
                        ranges = staves.map { (top($0) - unit * 0.5, top($0) + unit * 0.5) }
                    case .short:
                        ranges = staves.map { (top($0) + unit, top($0) + unit * 3) }
                    }
                    let width = strokeWidth(stroke.width, layout: layout)
                    let dash: [CGFloat] = switch stroke.type {
                    case .dashed: [unit * 0.75, unit * 0.45]
                    case .dotted: [width, max(width, unit * 0.45)]
                    default: []
                    }
                    var path = Path()
                    for (first, last) in ranges {
                        path.move(to: .init(x: center, y: alignedToPixel(first)))
                        path.addLine(to: .init(x: center, y: alignedToPixel(last)))
                    }
                    context.stroke(path, with: .color(color), style: .init(
                        lineWidth: width, lineCap: stroke.type == .dotted ? .round : .butt,
                        dash: dash))
                }
            }
            for wing in appearance.wings {
                let center = alignedToPixel(x + wing.offset * unit)
                let width = strokeWidth(wing.width, layout: layout)
                let dx = wing.side * GrandStaffBarlineAppearance.Wing.reach * unit
                let rise = GrandStaffBarlineAppearance.Wing.rise * unit
                let color = wing.argb.map { writtenColor($0) } ?? Color.primary.opacity(0.25)
                for (boundary, sign) in [(top(staves[0]), -1.0), (bottom(staves[staves.count - 1]), 1.0)] {
                    let y = alignedToPixel(boundary)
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
                        context.stroke(path, with: .color(color), lineWidth: width)
                    }
                }
            }
            // Repeat dots belong to the boundary and sit beyond its complete
            // stroke extent, including the shared center of opposing repeats.
            let dotOffset = (appearance.strokeExtent + 0.35) * unit
            for direction in [-1.0, 1.0] where direction < 0 ? appearance.backward : appearance.forward {
                for staff in staves {
                    for step in [3, 5] {
                        drawGlyph(.repeatDot,
                            baselineAt: CGPoint(x: x + direction * dotOffset,
                                y: layout.yPosition(staffStep: step, staffNumber: staff)),
                            centeredOnAdvance: true, scale: 0.9, color: .primary,
                            opacity: 0.6, in: context, layout: layout)
                    }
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

        var clusterPresentation: [String: (highlighted: Bool, fade: Double)] = [:]
        for item in items {
            guard let span = item.noteheadInk?.clusterSpan else { continue }
            let previous = clusterPresentation[span.ownerID]
            clusterPresentation[span.ownerID] = (
                (previous?.highlighted ?? false) || item.isHighlighted,
                max(previous?.fade ?? 0, handFadeScale(for: item.hand, focusedHand: focusedHand))
            )
        }
        for item in items {
            let glyphScale = engravingMetrics.glyphScale(size: item.noteSize)
            let x = layout.xPosition(item.xPosition)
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
        localTie: Bool = false,
        itemsByID: [String: GrandStaffNotationItem],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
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
            let scale = engravingMetrics.glyphScale(size: item.noteSize)
            let head = item.noteheadBounds(metrics: engravingMetrics) ?? engravingMetrics.noteheadViewportBounds
            let headCenter = layout.xPosition(item.xPosition) + item.noteheadXOffset * layout.noteheadColumnWidth * scale
            let headLeft = headCenter + head.minX * scale * layout.lineSpacing
            let bottom = item.staffNumber >= 2 ? layout.bassBottomLineY : layout.trebleBottomLineY
            return CGPoint(
                x: position.x(automatic: automatic.x / layout.lineSpacing,
                              origin: headLeft / layout.lineSpacing) * layout.lineSpacing,
                y: bottom - endpoint.staffY(automatic: (bottom - automatic.y) / layout.lineSpacing) * layout.lineSpacing
            )
        }
        if localTie, let id = startOccurrenceID, let item = itemsByID[id] {
            let head = item.noteheadBounds(metrics: engravingMetrics) ?? engravingMetrics.noteheadViewportBounds
            start.x += head.maxX * engravingMetrics.glyphScale(size: item.noteSize) * layout.lineSpacing
                + layout.lineSpacing * 0.08
        }
        start = positioned(start, occurrenceID: startOccurrenceID, endpoint: appearance.start)
        if localTie {
            end.x = start.x + layout.lineSpacing * 1.5
        }
        end = positioned(end, occurrenceID: endOccurrenceID, endpoint: appearance.end)
        if startOccurrenceID == nil { start.y = end.y }
        if endOccurrenceID == nil { end.y = start.y }
        guard end.x > start.x else { return }
        let curve = GrandStaffCurveGeometry(start: start, end: end,
            startControl: startOccurrenceID == nil ? nil : appearance.start,
            endControl: endOccurrenceID == nil ? nil : appearance.end,
            isAbove: appearance.curveIsAbove(voice: voice), height: height, spacing: layout.lineSpacing)
        var path = Path()
        path.move(to: start)
        if appearance.line.lineType == .wavy {
            for point in curve.wavePoints(spacing: layout.lineSpacing).dropFirst() { path.addLine(to: point) }
        } else if curve.usesCubic {
            path.addCurve(to: end, control1: curve.control1, control2: curve.control2)
        } else {
            path.addQuadCurve(to: end, control: curve.quadraticControl)
        }
        let lineWidth = strokeWidth(0.10, layout: layout)
        let dash: [CGFloat] = switch appearance.line.lineType {
        case .dashed: [max(lineWidth, appearance.line.dashLength * layout.lineSpacing),
                       max(lineWidth, appearance.line.spaceLength * layout.lineSpacing)]
        case .dotted: [lineWidth, max(lineWidth, layout.lineSpacing * 0.45)]
        default: []
        }
        context.stroke(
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
            return CGPoint(
                x: layout.xPosition(xPosition),
                y: layout.yPosition(staffStep: isAbove ? 8 : 0, staffNumber: staffNumber)
            )
        }
        let scale = engravingMetrics.glyphScale(size: item.noteSize)
        return CGPoint(
            x: layout.xPosition(item.xPosition) + item.noteheadXOffset * layout.noteheadColumnWidth * scale,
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
            let isAbove = resolvedIsAbove(placementToken: tuplet.placementToken, voice: tuplet.voice)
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
                + (isAbove ? -1 : 1) * layout.lineSpacing * Double(1 + tuplet.nestingLevel)
            let centerX = (start.x + end.x) / 2
            let label = tupletLabel(tuplet.display, layout: layout).map { context.resolve($0) }
            let labelSize = label?.measure(in: layout.size) ?? .zero
            let desiredGap = tuplet.display.isSingleNumber ? layout.lineSpacing * 0.8
                : (label == nil ? 0 : labelSize.width / 2 + layout.lineSpacing * 0.25)
            let hasBracket = tuplet.bracketToken?.lowercased() != "no"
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
                let hook = (isAbove ? 0.45 : -0.45) * layout.lineSpacing
                let left = CGPoint(x: start.x, y: outwardY)
                let right = CGPoint(x: end.x, y: outwardY)
                let leftGap = CGPoint(x: centerX - numberGap, y: outwardY)
                let rightGap = CGPoint(x: centerX + numberGap, y: outwardY)
                if tuplet.display.lineShapeToken == "curved" {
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
                context.stroke(
                    bracket,
                    with: .color(Color.primary.opacity(0.42)),
                    style: .init(lineWidth: strokeWidth(0.10, layout: layout))
                )
            }

            if let label {
                context.draw(label, at: CGPoint(x: centerX, y: labelY), anchor: .center)
            }
        }
    }

    private func tupletLabel(_ display: GrandStaffTupletDisplay,
                             layout: GrandStaffNotationViewportLayoutService.Layout) -> Text? {
        func text(_ portion: GrandStaffTupletDisplay.Portion) -> Text? {
            let number = portion.number.map { Text($0, format: .number).font(.system(size: layout.lineSpacing * 1.1)).bold() }
            let unit = portion.noteType.map { type in
                Text(type.tupletUnitGlyph.glyph + String(repeating: GrandStaffGlyphToken.metAugmentationDot.glyph, count: portion.dotCount))
                    .font(.custom(PianoNotationFont.postScriptName, fixedSize: layout.smuflFontSize * 0.55))
            }
            switch (number, unit) {
            case let (number?, unit?): return Text("\(number) \(unit)")
            case let (number?, nil): return number
            case let (nil, unit?): return unit
            default: return nil
            }
        }
        let label: Text?
        switch (text(display.actual), text(display.normal)) {
        case let (actual?, normal?):
            let colon = Text(":").font(.system(size: layout.lineSpacing * 1.1)).bold()
            label = Text("\(actual)\(colon)\(normal)")
        case let (actual?, nil): label = actual
        case let (nil, normal?): label = normal
        default: label = nil
        }
        return label?.foregroundStyle(Color.primary.opacity(0.7))
    }

    private func resolvedIsAbove(placementToken: String?, voice: Int) -> Bool {
        GrandStaffNotationPlacement.vertical(sourceToken: placementToken, voice: voice) == .above
    }

    private func drawLedgerLines(
        _ ledgerLines: [GrandStaffNotationLedgerLine],
        in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for ledgerLine in ledgerLines {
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
            context.stroke(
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
            guard let token = rest.anchorGlyphToken else { continue }
            let color = resolvedNotationColor(isHighlighted: rest.isHighlighted, staffNumber: rest.staffNumber)
            let scale = engravingMetrics.glyphScale(size: rest.noteSize)
            if rest.isBodyVisible {
                for stemlet in rest.stemlets where stemlet.beamID == nil {
                    let geometry = stemlet.standaloneGeometry(
                        center: CGPoint(x: layout.xPosition(rest.xPosition),
                                        y: layout.yPosition(staffStep: rest.staffStep, staffNumber: rest.staffNumber)),
                        staffTopY: layout.yPosition(staffStep: 8, staffNumber: rest.staffNumber),
                        lineSpacing: layout.lineSpacing, metrics: engravingMetrics)
                    var path = Path()
                    path.move(to: geometry.start)
                    path.addLine(to: geometry.end)
                    context.stroke(path, with: .color(writtenColor(stemlet.written?.argb).opacity(0.45)),
                        style: StrokeStyle(lineWidth: strokeWidth(engravingMetrics.stemThickness, layout: layout), lineCap: .round))
                }
                drawGlyph(
                    token,
                    baselineAt: CGPoint(
                        x: layout.xPosition(rest.xPosition),
                        y: layout.yPosition(staffStep: rest.staffStep, staffNumber: rest.staffNumber)
                    ),
                    centeredOnAdvance: true,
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
            guard let chordItems = itemsByChordID[chord.id], chordItems.isEmpty == false else { continue }
            if let opposite = chord.oppositeStem {
                let scale = engravingMetrics.glyphScale(size: chord.noteSize)
                let fade = chordFadeScale(for: chordItems, focusedHand: focusedHand)
                if let geometry = chordLayoutService.stemGeometry(
                    stem: opposite, chordX: layout.xPosition(chord.xPosition),
                    noteheadWidth: layout.noteheadColumnWidth * scale,
                    stemLength: layout.lineSpacing * engravingMetrics.defaultStemLength * scale,
                    lineSpacing: layout.lineSpacing,
                    staffTopY: { layout.yPosition(staffStep: 8, staffNumber: $0) },
                    noteCentersByID: noteCenters(for: chordItems, layout: layout)
                ) {
                    var path = Path()
                    path.move(to: geometry.start)
                    path.addLine(to: geometry.end)
                    context.stroke(path, with: .color(writtenColor(opposite.written?.argb).opacity(0.45 * fade)), style: stemStroke)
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
            let glyphScale = engravingMetrics.glyphScale(size: chord.noteSize)
            guard let stem = chordLayoutService.stemGeometry(
                stem: chord.stem,
                chordX: layout.xPosition(chord.xPosition, clamped: chord.stem.written?.position?.hasHorizontal != true),
                noteheadWidth: layout.noteheadColumnWidth * glyphScale,
                stemLength: layout.lineSpacing * (chord.tremoloStemLength(beamed: false, metrics: engravingMetrics) * glyphScale
                    + (tremoloStemExtensions[chord.id] ?? 0)),
                lineSpacing: layout.lineSpacing,
                staffTopY: { layout.yPosition(staffStep: 8, staffNumber: $0) },
                noteCentersByID: noteCenters(for: chordItems, layout: layout)
            ) else { continue }

            var path = Path()
            path.move(to: stem.start)
            path.addLine(to: stem.end)
            context.stroke(path, with: .color(writtenColor(chord.stem.written?.argb).opacity(0.45 * fadeScale)), style: stemStroke)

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
                      let chordItems = itemsByChordID[chord.id], chordItems.isEmpty == false
                else { continue }
                let glyphScale = engravingMetrics.glyphScale(size: chord.noteSize)
                guard let stem = chordLayoutService.stemGeometry(
                    stem: chord.stem,
                    chordX: layout.xPosition(chord.xPosition, clamped: chord.stem.written?.position?.hasHorizontal != true),
                    noteheadWidth: layout.noteheadColumnWidth * glyphScale,
                    stemLength: layout.lineSpacing * (chord.tremoloStemLength(beamed: true, metrics: engravingMetrics) * glyphScale
                    + (tremoloStemExtensions[chord.id] ?? 0)),
                    lineSpacing: layout.lineSpacing,
                    staffTopY: { layout.yPosition(staffStep: 8, staffNumber: $0) },
                    noteCentersByID: noteCenters(for: chordItems, layout: layout)
                ) else { continue }
                stemByChordID[chord.id] = (start: stem.start, end: stem.end)
            }

            guard let firstChord = chords.first, let lastChord = chords.last else { continue }
            guard let firstStem = stemByChordID[firstChord.id],
                  let lastStem = stemByChordID[lastChord.id] else { continue }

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
                    let centers = chordItems.map { layout.yPosition(staffStep: $0.staffStep, staffNumber: $0.staffNumber) }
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
                let centerX = layout.xPosition(rest.xPosition)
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
                    staffTopY: layout.yPosition(staffStep: 8, staffNumber: rest.staffNumber), lineSpacing: layout.lineSpacing)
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
                context.stroke(path, with: .color(writtenColor(segment.argb).opacity(0.42 * fadeScale)), style: beamStroke)
            }

            for (stemlet, x, length) in restStems {
                let tip = yOnBeam(at: x, offset: requiredOffset)
                var path = Path()
                path.move(to: CGPoint(x: x, y: tip))
                path.addLine(to: CGPoint(x: x, y: tip - stemlet.outwardSign * length))
                context.stroke(path, with: .color(writtenColor(stemlet.written?.argb).opacity(0.45 * fadeScale)), style: stemStroke)
            }
            for chord in chords {
                guard let stem = stemByChordID[chord.id] else { continue }
                let adjustedEnd = CGPoint(x: stem.end.x, y: yOnBeam(at: stem.end.x, offset: requiredOffset))
                var path = Path()
                path.move(to: stem.start)
                path.addLine(to: adjustedEnd)
                let chordScale = itemsByChordID[chord.id].map { chordFadeScale(for: $0, focusedHand: focusedHand) } ?? 1.0
                context.stroke(path, with: .color(writtenColor(chord.stem.written?.argb).opacity(0.45 * chordScale)), style: stemStroke)
                if chord.graceSlashGlyphToken != nil {
                    drawGraceSlash(chord: chord, stemEnd: adjustedEnd,
                        scale: engravingMetrics.glyphScale(size: chord.noteSize), in: context,
                        fadeScale: chordScale, layout: layout)
                }
                drawStemTremolos(chord: chord, stemEnd: adjustedEnd, items: itemsByChordID[chord.id] ?? [],
                    beamed: true, stemExtension: tremoloStemExtensions[chord.id] ?? 0,
                    in: context, fadeScale: chordScale, layout: layout)
            }
        }
    }

    private func drawDoubleTremolos(
        _ tremolos: [GrandStaffDoubleTremoloSegment.Geometry], in context: GraphicsContext,
        focusedHand: ScoreHand?, layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        for geometry in tremolos {
            let tremolo = geometry.segment
            guard let range = tremolo.visibleXRange else { continue }
            let fade = tremolo.hands.map { handFadeScale(for: $0, focusedHand: focusedHand) }.max() ?? 1
            let style = StrokeStyle(lineWidth: engravingMetrics.beamThickness * tremolo.scale * layout.lineSpacing,
                lineCap: .butt)
            func point(at x: Double, offset: Double) -> CGPoint {
                .init(x: layout.contentMinX + x * layout.lineSpacing,
                    y: layout.trebleTopLineY + (geometry.y(at: x) + offset) * layout.lineSpacing)
            }
            for index in 0..<tremolo.strokes {
                let offset = (Double(index) - Double(tremolo.strokes - 1) / 2)
                    * engravingMetrics.beamSpacing * tremolo.scale
                var path = Path()
                path.move(to: point(at: range.lowerBound, offset: offset))
                path.addLine(to: point(at: range.upperBound, offset: offset))
                context.stroke(path, with: .color(Color.primary.opacity(0.42 * fade)), style: style)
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
        let scale = engravingMetrics.glyphScale(size: chord.noteSize)
        let space = layout.lineSpacing * scale
        let towardTip: Double = chord.stem.direction == .up ? -1 : 1
        let headY = layout.yPosition(staffStep: endItem.staffStep, staffNumber: endItem.staffNumber)
        let inner = headY + towardTip * (space * (0.85 + chord.doubleTremoloClearance(metrics: engravingMetrics))
            + stemExtension * layout.lineSpacing)
        let outer = stemEnd.y - towardTip * space * chord.tremoloOccupiedTip(beamed: beamed, metrics: engravingMetrics)
        let ink = GrandStaffSingleTremoloEngraving(signs: chord.singleTremolos, metrics: engravingMetrics)
        drawTremoloInk(ink, center: CGPoint(x: stemEnd.x, y: (inner + outer) / 2), scale: scale,
            in: context, fadeScale: fadeScale, layout: layout)
    }

    private func drawStemlessTremolos(
        chord: GrandStaffNotationChord,
        items: [GrandStaffNotationItem],
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        guard !chord.singleTremolos.isEmpty, let first = items.first else { return }
        let scale = engravingMetrics.glyphScale(size: chord.noteSize)
        let ys = items.map { layout.yPosition(staffStep: $0.staffStep, staffNumber: $0.staffNumber) }
        for side in [GrandStaffNotationPlacement.above, .below] {
            let signs = chord.singleTremolos.filter {
                GrandStaffNotationPlacement.vertical(sourceToken: $0.placementToken, voice: first.voice) == side
            }
            let ink = GrandStaffSingleTremoloEngraving(signs: signs, metrics: engravingMetrics)
            guard !ink.glyphs.isEmpty, let edge = side == .above ? ys.min() : ys.max() else { continue }
            let y = edge + (side == .above ? -1 : 1) * layout.lineSpacing * scale * (0.85 + ink.height / 2)
            drawTremoloInk(ink, center: CGPoint(x: layout.xPosition(chord.xPosition), y: y), scale: scale,
                in: context, fadeScale: fadeScale, layout: layout)
        }
    }

    private func drawTremoloInk(
        _ ink: GrandStaffSingleTremoloEngraving,
        center: CGPoint,
        scale: Double,
        in context: GraphicsContext,
        fadeScale: Double,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let space = layout.lineSpacing * scale
        for glyph in ink.glyphs {
            drawGlyph(glyph.token, baselineAt: CGPoint(
                x: center.x - (glyph.bounds.minX + glyph.bounds.maxX) / 2 * space,
                y: center.y + (glyph.centerY + (glyph.bounds.minY + glyph.bounds.maxY) / 2) * space
            ), centeredOnAdvance: true, scale: scale, color: .primary,
                opacity: 0.45 * fadeScale, in: context, layout: layout)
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
            let scale = engravingMetrics.glyphScale(size: item.noteSize)
            return (item.id, CGPoint(
                x: layout.xPosition(item.xPosition) + item.noteheadXOffset * layout.noteheadColumnWidth * scale,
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
        clusterPresentation: (highlighted: Bool, fade: Double)?,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let baseOpacity: Double = item.isHighlighted ? 1.0 : 0.55
        let noteColor = resolvedNoteColor(for: item)
        if let ink = item.noteheadInk, ink.glyphToken != .noteheadNull,
           ink.clusterSpan == nil || ink.clusterSpan?.ownerID == item.occurrenceID {
            let highlighted = clusterPresentation?.highlighted ?? item.isHighlighted
            let highlight = highlighted ? resolvedNotationColor(isHighlighted: true, staffNumber: item.staffNumber) : nil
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
        let scale = engravingMetrics.glyphScale(size: item.noteSize)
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
        let scale = engravingMetrics.glyphScale(size: item.noteSize)
        if case let .glyph(token) = ink {
            drawEnclosedGlyph(token, enclosures: item.noteheadEnclosures, baselineAt: point,
                scale: scale, color: color, opacity: opacity, in: context, layout: layout)
            return
        }
        if case let .namedCluster(name, span) = ink, ink.primitive == nil {
            guard let glyph = name.assembly(span: span, staffStep: item.staffStep,
                noteSize: item.noteSize, metrics: engravingMetrics) else { return }
            let enclosure = engravingMetrics.enclosing(glyph.bounds, with: item.noteheadEnclosures)
            drawEnclosureComponents(glyph.components + enclosure.components, at: point, scale: scale,
                color: color, opacity: opacity, in: context, layout: layout)
            return
        }
        guard let bounds = ink.baseBounds(metrics: engravingMetrics, staffStep: item.staffStep,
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

    private func drawMusicGlyph(
        _ glyph: String, baselineAt point: CGPoint, centeredOnAdvance: Bool, scale: Double,
        color: Color, opacity: Double, in context: GraphicsContext,
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) {
        let text = Text(glyph)
            .font(.custom(PianoNotationFont.postScriptName, fixedSize: layout.smuflFontSize * scale))
            .foregroundStyle(color.opacity(opacity))
        let resolved = context.resolve(text)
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
    }

    private func resolvedNoteColor(for item: GrandStaffNotationItem) -> Color {
        resolvedNotationColor(isHighlighted: item.isHighlighted, staffNumber: item.staffNumber)
    }

    private func resolvedNotationColor(isHighlighted: Bool, staffNumber: Int) -> Color {
        guard isHighlighted else { return .primary }
        return staffNumber >= 2 ? .cyan : .yellow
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
        max(1 / max(displayScale, 1), layout.lineSpacing * staffSpaces)
    }
}
