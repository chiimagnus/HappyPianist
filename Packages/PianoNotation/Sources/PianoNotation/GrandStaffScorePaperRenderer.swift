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
        var height: CGFloat { ceil(presentation.viewportLayout.requiredHeight * scale) }
    }

    /// Rasterizes written music, using the same Canvas renderer as the score window.
    /// No file is necessary: callers can directly consume these images as textures.
    public static func openingPages(
        projection: ScoreNotationProjection, measureSpans: [ScoreMeasureSpan],
        attributeTimeline: ScoreAttributeTimeline, title: String, composer: String,
        size: CGSize, maximumPages: Int
    ) async throws -> [CGImage] {
        guard size.width.isFinite, size.height.isFinite,
              size.width >= 400, size.height >= 400, size.width <= 4096, size.height <= 4096,
              (1...2).contains(maximumPages) else { throw Failure.invalidPageSize }
        try Task.checkCancellation()
        try PianoNotationFont.register()
        let measures = measureSpans.sorted { $0.startTick < $1.startTick }
        guard !measures.isEmpty, !projection.sourceNotes.isEmpty else { throw Failure.emptyScore }
        let model = GrandStaffNotationPresentationViewModel()
        let prepared = try await model.prepareOffMain(input: .init(projection: projection, measureSpans: measures))
        // Obtain the actual positioned ink anchors, not a guess based on a fixed number of beats.
        // This layout is measured only, never allocated as a bitmap.
        let reference = GrandStaffNotationLayoutService().makeLayout(prepared: prepared,
            viewportWidthStaffSpaces: 1_000_000_000, scrollTick: Double(measures[0].startTick))
        let indivisible = reference.measureStyles.map(\.symbol).filter(\.isMeasureCentered)
        let legalEnds = measures.indices.map { $0 + 1 }.filter { end in
            let tick = measures[end - 1].endTick
            return !indivisible.contains { $0.startTick < tick && tick < $0.endTick }
        }
        let margin: CGFloat = 48
        let contentWidth = size.width - 2 * margin
        let lineSpacing: CGFloat = 12
        let gap: CGFloat = 14
        var cursor = 0
        var images: [CGImage] = []
        while cursor < measures.count, images.count < maximumPages {
            try Task.checkCancellation()
            let firstPage = images.isEmpty
            let headerHeight: CGFloat = firstPage ? 100 : 48
            var y = margin + headerHeight
            var systems: [System] = []
            while cursor < measures.count {
                try Task.checkCancellation()
                let available = size.height - margin - 28 - y
                if available < 100, !systems.isEmpty { break }
                let availableEnds = legalEnds.filter { $0 > cursor }
                guard let firstEnd = availableEnds.first else { throw Failure.rasterization }
                var count = (availableEnds.last(where: { $0 <= cursor + 4 }) ?? firstEnd) - cursor
                var system: System?
                while count > 0 {
                    let lower = measures[cursor].startTick
                    let upper = measures[cursor + count - 1].endTick
                    guard upper > lower else { throw Failure.emptyScore }
                    let range = lower..<upper
                    let expectedItems = Set(reference.items.filter { range.contains($0.tick) }.map(\.id))
                    let expectedRests = Set(reference.rests.filter { range.contains($0.tick) }.map(\.id))
                    let expectedStyles = reference.measureStyles.map(\.symbol).filter {
                        $0.startTick < range.upperBound && $0.endTick > range.lowerBound
                    }
                    let overlay = ScoreNotationProjection.Overlay(activeEventIDs: [], activeTickRange: range)
                    let context = GrandStaffNotationContext(attributeTimeline: attributeTimeline, atTick: lower)
                    var width = contentWidth
                    while true {
                        let presentation = model.makePresentation(
                            size: CGSize(width: width, height: size.height), lineSpacing: lineSpacing,
                            prepared: prepared, overlay: overlay, context: context, focusedHand: nil,
                            scrollTick: Double(lower) + Double(upper - lower) / 2
                        )
                        let layout = presentation.notationLayout
                        let anchors = layout.items.map(\.xPosition) + layout.rests.map(\.xPosition)
                            + layout.barlines.filter { lower...upper ~= $0.tick }.map(\.xPosition)
                            + layout.measureStyles.map(\.xPosition)
                        let fits = Set(layout.items.map(\.id)) == expectedItems
                            && Set(layout.rests.map(\.id)) == expectedRests
                            && layout.measureStyles.map(\.symbol) == expectedStyles
                            && anchors.allSatisfy { (0.09...0.91).contains($0) }
                            && layout.measureStyles.allSatisfy { placement in
                                let viewport = presentation.viewportLayout
                                let x = viewport.xPosition(placement.xPosition, clamped: false)
                                let bounds = placement.symbol.bounds
                                return x + bounds.minX * viewport.lineSpacing >= viewport.contentMinX
                                    && x + bounds.maxX * viewport.lineSpacing <= viewport.contentMaxX
                            }
                        if fits {
                            system = System(presentation: within(presentation, range: range),
                                scale: contentWidth / width)
                            break
                        }
                        // Break at a real measure boundary. An unusually wide single measure
                        // is rendered wider and fitted to the sheet, rather than dropping its notes.
                        if cursor + count > firstEnd { break }
                        width *= 2
                        if width > contentWidth * 64 { throw Failure.rasterization }
                    }
                    if system != nil { break }
                    count = (availableEnds.last(where: { $0 < cursor + count }) ?? cursor) - cursor
                }
                guard let system else { throw Failure.rasterization }
                if system.height > available, !systems.isEmpty { break }
                let fitted = System(presentation: system.presentation,
                    scale: min(system.scale, system.scale * max(1, available) / max(1, system.height)))
                systems.append(fitted)
                y += fitted.height + gap
                cursor += count
                await Task.yield()
            }
            let number = images.count + 1
            let page = Canvas { context, _ in
                let heading = Text(firstPage ? title : title + " · " + String(number))
                    .font(.system(size: firstPage ? 32 : 20, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.black)
                context.draw(heading, in: CGRect(x: margin, y: margin,
                    width: contentWidth, height: firstPage ? 50 : 32))
                if firstPage {
                    context.draw(Text(composer).font(.system(size: 21, design: .serif)).foregroundStyle(Color.black),
                        in: CGRect(x: margin, y: margin + 51, width: contentWidth, height: 30))
                }
                var top = margin + headerHeight
                for system in systems {
                    var row = context
                    row.translateBy(x: margin, y: top)
                    row.scaleBy(x: system.scale, y: system.scale)
                    row.clip(to: Path(CGRect(origin: .zero, size: system.presentation.viewportLayout.size)))
                    GrandStaffNotationRenderer().draw(presentation: system.presentation, in: row,
                        displayScale: max(1, 2 * system.scale))
                    top += system.height + gap
                }
                context.draw(Text(String(number)).font(.system(size: 18)).foregroundStyle(Color.black),
                    at: CGPoint(x: size.width / 2, y: size.height - margin / 2))
            }
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .foregroundStyle(Color.black)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.displayScale, 2)
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
            renderer.scale = 2
            renderer.isOpaque = true
            guard let image = renderer.cgImage else { throw Failure.rasterization }
            images.append(image)
        }
        return images
    }

    private static func within(_ value: GrandStaffNotationPresentation, range: Range<Int>) -> GrandStaffNotationPresentation {
        let layout = value.notationLayout
        // The scrolling renderer intentionally overscans nearby content. A printed
        // system must not show orphan ledger lines or adjacent-system attributes.
        let bounded = GrandStaffNotationLayout(items: layout.items, chords: layout.chords,
            rests: layout.rests, ties: layout.ties, slurs: layout.slurs, tuplets: layout.tuplets,
            barlines: layout.barlines.filter { range.lowerBound...range.upperBound ~= $0.tick },
            beams: layout.beams, ledgerLines: layout.ledgerLines.filter { range.contains($0.tick) },
            marks: layout.marks, wedges: layout.wedges,
            attributeChanges: layout.attributeChanges.filter { range.contains($0.tick) },
            context: layout.context, doubleTremolos: layout.doubleTremolos, noteLines: layout.noteLines,
            directionLines: layout.directionLines, endings: layout.endings, measureStyles: layout.measureStyles,
            staffRegions: layout.staffRegions)
        return GrandStaffNotationPresentation(notationLayout: bounded, viewportLayout: value.viewportLayout,
            focusedHand: value.focusedHand, chordsByID: value.chordsByID, itemsByChordID: value.itemsByChordID,
            beamedChordIDs: value.beamedChordIDs, defaultScrollAnchorY: value.defaultScrollAnchorY)
    }
}
