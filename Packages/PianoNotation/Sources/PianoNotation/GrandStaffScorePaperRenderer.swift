import SwiftUI
import CoreGraphics
import MusicCore

/// A bounded opening spread for a physical music desk. The full score layout,
/// page breaking and export remain the responsibility of the notation engine.
@MainActor
public enum GrandStaffScorePaperRenderer {
    public enum Failure: Error {
        case emptyScore
        case invalidPageSize
        case rasterization
    }

    private struct System {
        let presentation: GrandStaffNotationPresentation
        let scale: CGFloat
        let origin: CGPoint
        let measures: [ScoreMeasureSpan]
        let style: ScorePrintLayout.System
        let names: [GrandStaffNameDisplayInk]

        var height: CGFloat { ceil(presentation.viewportLayout.requiredHeight * scale) }
        var unit: CGFloat { presentation.viewportLayout.globalUnit * scale }
        var topLine: CGFloat {
            let layout = presentation.viewportLayout
            return (layout.staffGeometry.header.top + layout.canvasYOffset) * scale
        }
        var bottomLine: CGFloat {
            let layout = presentation.viewportLayout
            let bottom = layout.staffGeometry.header.bottom
            return origin.y + (bottom + layout.canvasYOffset) * scale
        }
    }

    private struct PageFrame {
        let unit: CGFloat
        let content: CGRect
        let bottom: CGFloat

        init(size: CGSize, defaults: ScorePrintLayout.Page,
             override: ScorePrintLayout.Page, number: Int, fallbackStaffSpace: CGFloat) {
            let width = override.width ?? defaults.width
            let height = override.height ?? defaults.height
            let fitted = min(width.map { size.width / $0 } ?? .infinity,
                             height.map { size.height / $0 } ?? .infinity)
            let unit = fitted.isFinite ? max(0.1, fitted) : fallbackStaffSpace
            self.unit = unit
            let pageWidth = min(size.width, width.map { $0 * unit } ?? size.width)
            let pageHeight = min(size.height, height.map { $0 * unit } ?? size.height)
            let margins = defaults.resolvedMargins(pageNumber: number, override: override)
            let left = Self.inset(margins.left, unit: unit, extent: pageWidth)
            let right = Self.inset(margins.right, unit: unit, extent: pageWidth)
            let top = Self.inset(margins.top, unit: unit, extent: pageHeight)
            let lower = Self.inset(margins.bottom, unit: unit, extent: pageHeight)
            content = CGRect(x: (size.width - pageWidth) / 2 + left,
                             y: (size.height - pageHeight) / 2 + top,
                             width: pageWidth - left - right, height: pageHeight - top - lower)
            bottom = content.maxY
        }

        private static func inset(_ value: Double?, unit: CGFloat, extent: CGFloat) -> CGFloat {
            min(extent * 0.35, max(0, value.map { $0 * unit } ?? 48))
        }
    }

    /// Rasterizes written music, using the same Canvas renderer as the score window.
    /// No file is necessary: callers can directly consume these images as textures.
    public static func openingPages(
        projection: ScoreNotationProjection, measureSpans: [ScoreMeasureSpan],
        attributeTimeline: ScoreAttributeTimeline, title: String, composer: String,
        size: CGSize, maximumPages: Int, fallbackStaffSpace: CGFloat = 12
    ) async throws -> [CGImage] {
        guard size.width.isFinite, size.height.isFinite,
              size.width >= 400, size.height >= 400, size.width <= 4096, size.height <= 4096,
              (0.1...size.width).contains(fallbackStaffSpace),
              (1...2).contains(maximumPages) else { throw Failure.invalidPageSize }
        try Task.checkCancellation()
        try PianoNotationFont.register()
        guard !measureSpans.isEmpty, !projection.sourceNotes.isEmpty else { throw Failure.emptyScore }
        let model = GrandStaffNotationPresentationViewModel()
        let prepared = try await model.prepareOffMain(input: .init(projection: projection, measureSpans: measureSpans, usesWrittenPrintLayout: true))
        let writtenMeasures = prepared.input.writtenMeasures
        let hasSourceOwners = !projection.measureOccurrences.isEmpty
        let independent = hasSourceOwners && writtenMeasures.hasIndependentBoundaries
        func groupKey(_ measure: ScoreMeasureSpan) -> Int {
            hasSourceOwners ? writtenMeasures.segment(of: measure.occurrenceID) : measure.startTick
        }
        let sourceMeasures = independent ? prepared.input.notationMeasures : measureSpans
        let groups = Dictionary(grouping: sourceMeasures, by: groupKey)
        let measures = groups.values.compactMap { group in
            let controlling = independent ? group.filter { !writtenMeasures.isIndependent($0.occurrenceID) } : group
            return (controlling.isEmpty ? group : controlling).sorted {
                if $0.endTick != $1.endTick { return $0.endTick > $1.endTick }
                return $0.partID < $1.partID
            }.first
        }.sorted {
            if independent { return groupKey($0) < groupKey($1) }
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            return $0.occurrenceIndex < $1.occurrenceIndex
        }
        guard !measures.isEmpty else { throw Failure.emptyScore }
        func groupStart(_ measure: ScoreMeasureSpan) -> Int {
            independent ? groups[groupKey(measure)]?.map(\.startTick).min() ?? measure.startTick : measure.startTick
        }
        func groupEnd(_ measure: ScoreMeasureSpan) -> Int {
            independent ? groups[groupKey(measure)]?.map(\.endTick).max() ?? measure.endTick : measure.endTick
        }
        func numberedMeasures(_ selected: ArraySlice<ScoreMeasureSpan>) -> [ScoreMeasureSpan] {
            guard independent else { return Array(selected) }
            return selected.flatMap { representative in
                let local = (groups[groupKey(representative)] ?? []).filter { writtenMeasures.isIndependent($0.occurrenceID) }
                    .sorted { a, b in
                        let aa = writtenMeasures.address(at: a.startTick, source: .init(measure: a.occurrenceID))
                        let bb = writtenMeasures.address(at: b.startTick, source: .init(measure: b.occurrenceID))
                        if let aa, let bb {
                            if aa.offset != bb.offset { return aa.offset < bb.offset }
                            if aa.zeroOrder != bb.zeroOrder { return aa.zeroOrder < bb.zeroOrder }
                        }
                        return a.partID < b.partID
                    }
                return [representative] + local.filter { $0.occurrenceID != representative.occurrenceID }
            }
        }
        // Obtain the actual positioned ink anchors, not a guess based on a fixed number of beats.
        // This layout is measured only, never allocated as a bitmap.
        let reference = GrandStaffNotationLayoutService().makeLayout(prepared: prepared,
            viewportWidthStaffSpaces: 1_000_000_000, scrollTick: Double(measures[0].startTick))
        let indivisible = reference.measureStyles.map(\.symbol).filter(\.isMeasureCentered)
        let groupIndices = independent
            ? Dictionary(uniqueKeysWithValues: measures.enumerated().map { (groupKey($0.element), $0.offset) }) : [:]
        let indivisibleGroups: [ClosedRange<Int>] = independent ? indivisible.compactMap { symbol in
            let members = symbol.spans.compactMap { groupIndices[writtenMeasures.segment(of: $0.measure.occurrenceID)] }
            guard let first = members.min(), let last = members.max() else { return nil }
            return first...last
        } : []
        let legalEnds = measures.indices.map { $0 + 1 }.filter { end in
            if independent {
                // A cut is inside an indivisible group only when its actual
                // written owners occupy paper groups on both sides.
                return !indivisibleGroups.contains { $0.lowerBound < end && end <= $0.upperBound }
            }
            let tick = groupEnd(measures[end - 1])
            return !indivisible.contains { $0.startTick < tick && tick < $0.endTick }
        }
        let printLayout = projection.printLayout
        let legalEndSet = Set(legalEnds)
        let gap: CGFloat = 14
        var cursor = 0
        var number = 1
        var systemIndex = 0
        var images: [CGImage] = []
        while cursor < measures.count, images.count < maximumPages {
            try Task.checkCancellation()
            let pageStart = printLayout.measure(measures[cursor].sourceMeasureID)
            let pageLabel = pageStart.newPage == true ? pageStart.pageNumber : nil
            if pageStart.newPage == true {
                for _ in 0..<min(pageStart.blankPages ?? 0, maximumPages - images.count) {
                    images.append(try rasterize(size: size) { _, _ in })
                    number += 1
                }
                if let explicitNumber = pageLabel.flatMap(Int.init), explicitNumber > 0, explicitNumber < Int.max - maximumPages {
                    number = explicitNumber
                }
            }
            guard images.count < maximumPages else { break }
            let firstPage = images.isEmpty
            let frame = PageFrame(size: size, defaults: printLayout.page, override: pageStart.page,
                                  number: number, fallbackStaffSpace: fallbackStaffSpace)
            let headerHeight: CGFloat = firstPage ? 100 : 48
            let headerEnd = frame.content.minY + headerHeight
            var systems: [System] = []
            while cursor < measures.count {
                try Task.checkCancellation()
                let start = printLayout.measure(measures[cursor].sourceMeasureID)
                if !systems.isEmpty, start.newPage == true { break }
                let style = printLayout.system.overriding(start.system)
                let left = min(frame.content.width * 0.35, (style.leftMargin ?? 0) * frame.unit)
                let right = min(frame.content.width * 0.35, (style.rightMargin ?? 0) * frame.unit)
                let names = start.partLabels.compactMap { label in
                    GrandStaffNameDisplayInk.make(systemIndex == 0 ? label.name : label.abbreviation, staffNumbers: label.staffNumbers, metrics: prepared.metrics)
                }
                let nameWidth = (names.map(\.leftExtent).max() ?? 0) * frame.unit
                let x = max(0, frame.content.minX + left, frame.content.minX + min(frame.content.width * 0.25, nameWidth + (nameWidth > 0 ? frame.unit : 0)))
                let contentWidth = max(1, min(size.width, frame.content.maxX - right) - x)
                let lineSpacing = max(8, min(22, frame.unit))
                let preferredScale = frame.unit / lineSpacing
                let availableEnds = legalEnds.filter { $0 > cursor }
                guard let firstEnd = availableEnds.first else { throw Failure.rasterization }
                let nextBreak = ((cursor + 1)..<measures.count).first { index in
                    guard legalEndSet.contains(index) else { return false }
                    let measure = printLayout.measure(measures[index].sourceMeasureID)
                    return measure.newPage == true || measure.newSystem == true
                }
                var desiredEnd = nextBreak ?? min(measures.count, cursor + 4)
                while desiredEnd < measures.count {
                    let next = printLayout.measure(measures[desiredEnd].sourceMeasureID)
                    guard next.newSystem == false, next.newPage != true else { break }
                    desiredEnd += 1
                }
                var count = (availableEnds.last(where: { $0 <= desiredEnd }) ?? firstEnd) - cursor
                var system: System?
                while count > 0 {
                    let lower = groupStart(measures[cursor])
                    let upper = groupEnd(measures[cursor + count - 1])
                    guard upper >= lower else { throw Failure.emptyScore }
                    let range = lower..<upper
                    let visits = Set(measures[cursor..<(cursor + count)].map { writtenMeasures.segment(of: $0.occurrenceID) })
                    let selected = hasSourceOwners ? Set(projection.measureOccurrences.filter {
                        visits.contains(writtenMeasures.segment(of: $0))
                    }) : nil
                    let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range,
                        activeMeasureOccurrences: selected)
                    let expectedItems = Set(reference.items.filter { overlay.contains(tick: $0.tick, source: $0.sourceLocation) }.map(\.id))
                    let expectedRests = Set(reference.rests.filter { overlay.contains(tick: $0.tick, source: $0.sourceLocation) }.map(\.id))
                    let expectedLyrics = Set(reference.lyrics.labels.filter { label in
                        label.point.staffAnchor.weights.keys.contains { overlay.contains(tick: label.tick, source: $0.sourceLocation) }
                    }.map(\.id))
                    let expectedStyles = reference.measureStyles.map(\.symbol).filter {
                        selected?.contains($0.style.measure.occurrenceID)
                            ?? ($0.startTick < range.upperBound && $0.endTick > range.lowerBound)
                    }
                    let context = GrandStaffNotationContext(attributeTimeline: attributeTimeline, atTick: lower)
                    let initialWidth = max(400, contentWidth / preferredScale)
                    var width = initialWidth
                    while true {
                        let presentation = model.makePresentation(
                            size: CGSize(width: width, height: size.height), lineSpacing: lineSpacing,
                            prepared: prepared, overlay: overlay, context: context, focusedHand: nil,
                            scrollTick: Double(lower) + Double(upper - lower) / 2,
                            writtenStaffDistances: style.staffDistances, useAbbreviatedGroupNames: systemIndex > 0
                        )
                        let layout = presentation.notationLayout
                        let anchors = layout.items.map(\.xPosition) + layout.rests.map(\.xPosition)
                            + layout.barlines.map(\.xPosition)
                            + layout.measureStyles.map(\.xPosition)
                        let fits = Set(layout.items.map(\.id)) == expectedItems
                            && Set(layout.rests.map(\.id)) == expectedRests
                            && layout.measureStyles.map(\.symbol) == expectedStyles
                            && Set(layout.lyrics.labels.map(\.id)) == expectedLyrics
                            && layout.lyrics.labels.allSatisfy { label in
                                let viewport = presentation.viewportLayout
                                let x = viewport.contentMinX + label.point.x * viewport.globalUnit
                                return x + label.bounds.minX * viewport.globalUnit >= viewport.contentMinX
                                    && x + label.bounds.maxX * viewport.globalUnit <= viewport.contentMaxX
                            }
                            && anchors.allSatisfy { (0.09...0.91).contains($0) }
                            && layout.measureStyles.allSatisfy { placement in
                                let viewport = presentation.viewportLayout
                                let x = viewport.xPosition(placement.xPosition, clamped: false)
                                let bounds = placement.symbol.bounds
                                return x + bounds.minX * viewport.lineSpacing >= viewport.contentMinX
                                    && x + bounds.maxX * viewport.lineSpacing <= viewport.contentMaxX
                            }
                        if fits {
                            let scale = contentWidth / width
                            let bounded = presentation
                            let layout = bounded.viewportLayout
                            let topLine = (layout.staffGeometry.header.top + layout.canvasYOffset) * scale
                            let y: CGFloat
                            if let previous = systems.last {
                                let safe = previous.origin.y + previous.height + gap
                                y = max(safe, style.distance.map { previous.bottomLine + $0 * frame.unit - topLine } ?? safe)
                            } else {
                                y = max(headerEnd, style.topDistance.map { frame.content.minY + $0 * frame.unit - topLine } ?? headerEnd)
                            }
                            system = System(presentation: bounded, scale: scale, origin: CGPoint(x: x, y: y),
                                measures: numberedMeasures(measures[cursor..<(cursor + count)]), style: style, names: names)
                            break
                        }
                        // Keep indivisible written groups intact; reflow before shrinking a single group.
                        if cursor + count > firstEnd { break }
                        width *= 2
                        if width > initialWidth * 64 { throw Failure.rasterization }
                    }
                    if system != nil { break }
                    count = (availableEnds.last(where: { $0 < cursor + count }) ?? cursor) - cursor
                }
                guard let system else { throw Failure.rasterization }
                let available = frame.bottom - 28 - system.origin.y
                if system.height > available, !systems.isEmpty { break }
                let y = min(system.origin.y, max(headerEnd, frame.bottom - 128))
                let fitted = System(presentation: system.presentation,
                    scale: min(system.scale, system.scale * max(1, frame.bottom - 28 - y) / max(1, system.height)),
                    origin: CGPoint(x: system.origin.x, y: y), measures: system.measures, style: system.style, names: system.names)
                systems.append(fitted)
                cursor += count
                systemIndex += 1
                await Task.yield()
            }
            let pageNumber = pageLabel ?? String(number)
            images.append(try rasterize(size: size) { context, _ in
                let heading = Text(firstPage ? title : title + " · " + pageNumber)
                    .font(.system(size: firstPage ? 32 : 20, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.black)
                context.draw(heading, in: CGRect(x: frame.content.minX, y: frame.content.minY,
                    width: frame.content.width, height: firstPage ? 50 : 32))
                if firstPage {
                    context.draw(Text(composer).font(.system(size: 21, design: .serif)).foregroundStyle(Color.black),
                        in: CGRect(x: frame.content.minX, y: frame.content.minY + 51, width: frame.content.width, height: 30))
                }
                for (index, system) in systems.enumerated() {
                    var row = context
                    row.translateBy(x: system.origin.x, y: system.origin.y)
                    row.scaleBy(x: system.scale, y: system.scale)
                    row.clip(to: Path(CGRect(origin: .zero, size: system.presentation.viewportLayout.size)))
                    GrandStaffNotationRenderer().draw(presentation: system.presentation, in: row,
                        displayScale: max(1, 2 * system.scale))
                    drawPartName(system, frame: frame, in: context)
                    drawMeasureNumbers(system, printLayout: printLayout, in: context)
                    if index > 0 {
                        drawDividers(system, previous: systems[index - 1], frame: frame, in: context)
                    }
                }
                context.draw(Text(pageNumber).font(.system(size: 18)).foregroundStyle(Color.black),
                    at: CGPoint(x: size.width / 2, y: min(size.height - 12, (frame.bottom + size.height) / 2)))
            })
            number += 1
        }
        return images
    }

    private static func rasterize(size: CGSize, draw: @escaping (GraphicsContext, CGSize) -> Void) throws -> CGImage {
        let scale: CGFloat = 2
        let page = Canvas { context, size in draw(context, size) }
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .foregroundStyle(Color.black)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: page)
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        renderer.isOpaque = true
        var image: CGImage?
        // Render the paper directly into its final opaque SDR texture format.
        // The platform-selected ImageRenderer.cgImage backing surface can round
        // otherwise identical native ink differently between draws.
        renderer.render(rasterizationScale: scale) { renderedSize, render in
            let width = Int(ceil(renderedSize.width * scale))
            let height = Int(ceil(renderedSize.height * scale))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return }
            bitmap.scaleBy(x: scale, y: scale)
            bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
            bitmap.fill(CGRect(origin: .zero, size: CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)))
            render(bitmap)
            image = bitmap.makeImage()
        }
        guard let image else { throw Failure.rasterization }
        return image
    }

    private static func drawMeasureNumbers(_ system: System, printLayout: ScorePrintLayout, in context: GraphicsContext) {
        let layout = system.presentation.viewportLayout
        let notation = system.presentation.notationLayout
        for (index, measure) in system.measures.enumerated() {
            let value = printLayout.measure(measure.sourceMeasureID)
            guard !value.isImplicit, let numbering = value.numbering, numbering.frequency != .none else { continue }
            let source = ScoreSourceLocation(measure: measure.occurrenceID)
            let staffFrame = layout.staffGeometry.frame(atTick: measure.startTick, atSource: source)
            let visibleStaffs = staffFrame.staffNumbers.filter { staffFrame.staff($0).prints }
            guard let topStaff = visibleStaffs.first, let bottomStaff = visibleStaffs.last else { continue }
            let staff = switch numbering.systemDisplay {
            case .onlyTop: topStaff
            case .onlyBottom: bottomStaff
            default: numbering.staffNumber
            }
            let multipleRest = notation.measureStyles.map(\.symbol).first {
                guard $0.staffNumber == staff, $0.startTick <= measure.startTick, measure.startTick < $0.endTick else { return false }
                if case .multipleRest = $0.style.kind { return true }
                return false
            }
            if let multipleRest, multipleRest.startTick != measure.startTick { continue }
            guard numbering.frequency == .measure || index == 0
                || (multipleRest != nil && numbering.multipleRestAlways) else { continue }
            var label = value.label ?? String(measure.measureNumber)
            if let multipleRest, numbering.multipleRestRange,
               let end = system.measures.last(where: { $0.endTick <= multipleRest.endTick && $0.startTick >= multipleRest.startTick }),
               end.sourceMeasureID != measure.sourceMeasureID {
                label += "–" + (printLayout.measure(end.sourceMeasureID).label ?? String(end.measureNumber))
            }
            guard layout.prints(atTick: measure.startTick, staffNumber: staff, atSource: source) else { continue }
            let barline = notation.barlines.first { barline in
                barline.staffAnchors.contains {
                    ($0.tick ?? barline.tick) == measure.startTick && $0.sourceLocation?.measure == measure.occurrenceID
                }
            }
            let x = barline.map { layout.xPosition($0.xPosition, clamped: false) } ?? layout.contentMinX
            let scoped = layout.scoped(atTick: measure.startTick, staffNumber: staff, atSource: source)
            let y = scoped.staffTopLineY(staff) + layout.canvasYOffset
            let anchor = CGPoint(x: system.origin.x + x * system.scale,
                                 y: system.origin.y + y * system.scale)
            drawText(label, attributes: numbering.style,
                anchor: anchor, automaticY: 1, unit: system.unit, metrics: layout.engravingMetrics, in: context)
            let extraStaff: Int? = switch numbering.systemDisplay {
            case .alsoTop where staff != topStaff: topStaff
            case .alsoBottom where staff != bottomStaff: bottomStaff
            default: nil
            }
            if let extraStaff, layout.prints(atTick: measure.startTick, staffNumber: extraStaff, atSource: source) {
                let extra = layout.scoped(atTick: measure.startTick, staffNumber: extraStaff, atSource: source)
                let line = extra.staffTopLineY(extraStaff)
                drawText(label, attributes: numbering.style, anchor: CGPoint(x: anchor.x,
                    y: system.origin.y + (line + layout.canvasYOffset) * system.scale),
                    automaticY: 1, unit: system.unit, metrics: layout.engravingMetrics, in: context)
            }
        }
    }

    private static func drawPartName(_ system: System, frame: PageFrame, in context: GraphicsContext) {
        let layout = system.presentation.viewportLayout
        let header = layout.staffGeometry.header
        for name in system.names {
            let visibleStaves = name.staffNumbers.filter { header.staff($0).prints }
            guard let first = visibleStaves.first, let last = visibleStaves.last else { continue }
            let top = header.staff(first).top + layout.canvasYOffset
            let bottom = header.staff(last).bottom + layout.canvasYOffset
            let available = max(1, system.origin.x - frame.content.minX)
            let fit = name.leftExtent > 0 ? min(1, available / (name.leftExtent * system.unit)) : 1
            let unit = system.unit * fit
            let originY = system.origin.y + top * system.scale
            let automaticY = -(bottom - top) * system.scale / (2 * unit)
            for run in name.runs {
                let y = GrandStaffWrittenPosition(run.style)?.y(automatic: automaticY, origin: 0) ?? automaticY
                let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
                    tx: system.origin.x + run.x * unit,
                    ty: originY - y * unit + run.ink.alignmentPoint.y * unit)
                context.fill(Path(run.ink.path).applying(transform), with: .color(color(run.style)))
            }
        }
    }

    private static func drawDividers(_ system: System, previous: System, frame: PageFrame, in context: GraphicsContext) {
        let y = (system.origin.y + system.topLine + previous.bottomLine) / 2
        for (divider, x) in [(system.style.leftDivider, system.origin.x),
                             (system.style.rightDivider, system.origin.x + system.presentation.viewportLayout.size.width * system.scale)] {
            guard let divider, divider.isVisible else { continue }
            var attributes = divider.style
            attributes.horizontalAlignment = attributes.horizontalAlignment ?? .center
            attributes.verticalAlignment = attributes.verticalAlignment ?? .middle
            drawText(GrandStaffGlyphToken.systemDivider.glyph, attributes: attributes,
                     anchor: CGPoint(x: x, y: y), automaticY: 0,
                     unit: frame.unit, musicFont: true,
                     metrics: system.presentation.viewportLayout.engravingMetrics, in: context)
        }
    }

    private static func color(_ attributes: ScoreWrittenStyle) -> Color {
        guard let argb = attributes.color else { return .black }
        return Color(red: Double((argb >> 16) & 255) / 255, green: Double((argb >> 8) & 255) / 255,
                     blue: Double(argb & 255) / 255, opacity: Double(argb >> 24) / 255)
    }

    private static func drawText(_ text: String, attributes: ScoreWrittenStyle, anchor: CGPoint,
                                 automaticY: Double, unit: CGFloat, musicFont: Bool = false,
                                 metrics: GrandStaffEngravingMetrics = .init(), in context: GraphicsContext) {
        var style = attributes
        style.horizontalAlignment = style.horizontalAlignment
            ?? (style.declaredFields.contains(.horizontalAlignment) ? nil : .left)
        style.verticalAlignment = style.verticalAlignment
            ?? (style.declaredFields.contains(.verticalAlignment) ? nil : .bottom)
        let ink = GrandStaffWrittenTextInk.measure(text, attributes: style, musicFont: musicFont, referenceEmStaffSpaces: musicFont ? 4 : 0.72, metrics: metrics)
        let position = GrandStaffWrittenPosition(style)
        let x = anchor.x + (position?.x(automatic: 0, origin: 0) ?? 0) * unit
        let y = anchor.y - (position?.y(automatic: automaticY, origin: 0) ?? automaticY) * unit
        let transform = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit,
            tx: x - ink.alignmentPoint.x * unit, ty: y + ink.alignmentPoint.y * unit)
        context.fill(Path(ink.path).applying(transform), with: .color(color(style)))
    }

}
