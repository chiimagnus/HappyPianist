import CoreGraphics
import MusicCore
@testable import PianoNotation
import SwiftUI
import Testing

@MainActor
@Test(arguments: [80, 160, 240, 800, 1224], [8, 14, 22])
func fixedNotationHeaderIsUnaffectedByMovingContent(width: Int, lineSpacing: Int) throws {
    try PianoNotationFont.register()
    let contexts: [GrandStaffNotationContext?] = [
        nil,
        .init(keySignatures: [1: .init(fifths: 2), 2: .init(fifths: 2)], meters: [1: .init(beats: 3, beatType: 4), 2: .init(beats: 3, beatType: 4)]),
        .init(keySignatures: [1: .init(fifths: 7), 2: .init(fifths: 7)], meters: [1: .init(beats: 12, beatType: 8), 2: .init(beats: 12, beatType: 8)]),
        .init(keySignatures: [1: .init(fifths: -7), 2: .init(fifths: -7)], meters: [1: .init(beats: 16, beatType: 16), 2: .init(beats: 16, beatType: 16)]),
        .init(trebleClefSymbol: GrandStaffGlyphToken.cClef.glyph,
            bassClefSymbol: GrandStaffGlyphToken.gClef.glyph,
            trebleClefSignToken: "C", trebleClefLine: 3,
            bassClefSignToken: "G", bassClefLine: 2,
            keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(components: [.init(beatGroups: [3, 2], beatType: 8)], symbolToken: nil, isSenzaMisura: false, approximation: nil), 2: .init(components: [.init(beatGroups: [3, 2], beatType: 8)], symbolToken: nil, isSenzaMisura: false, approximation: nil)]),
        .init(keySignatures: [1: .init(fifths: -2), 2: .init(fifths: -2)], meters: [1: .init(components: [], symbolToken: nil, isSenzaMisura: true, approximation: nil), 2: .init(components: [], symbolToken: nil, isSenzaMisura: true, approximation: nil)])
    ]
    for (index, context) in contexts.enumerated() {
        for largeType in [false, true] {
            let fixed = headerPresentation(width: width, lineSpacing: lineSpacing, context: context, content: 0)
            let plain = headerPresentation(width: width, lineSpacing: lineSpacing, context: nil, content: 0)
            let moving = headerPresentation(width: width, lineSpacing: lineSpacing, context: context, content: 1)
            let active = headerPresentation(width: width, lineSpacing: lineSpacing, context: context, content: 2)
            let a = try headerPixels(fixed, largeType: largeType, opaque: false)
            let b = try headerPixels(plain, largeType: largeType, opaque: false)
            let c = try headerPixels(moving, largeType: largeType, opaque: false)
            let d = try headerPixels(active, largeType: largeType, opaque: false)
            #expect(a.count == b.count && a.count == c.count && a.count == d.count)
            var headerEnd = min(width, Int(ceil(fixed.viewportLayout.contentMinX)))
            for p in stride(from: 0, to: a.count, by: 4) where a[p..<p+4] != b[p..<p+4] {
                headerEnd = max(headerEnd, (p / 4) % width + 1)
            }
            let layout = fixed.viewportLayout
            let offsetY = (layout.canvasYOffset * 2).rounded() / 2
            let upperY = offsetY + layout.yPosition(staffStep: 32, staffNumber: 1)
            let lowerY = offsetY + layout.yPosition(staffStep: -26, staffNumber: 2)
            #expect(upperY < lowerY)
            var movingHeaderDifferences = 0, activeHeaderDifferences = 0, activeBodyDifferences = 0
            var upperBodyDifferences = 0, lowerBodyDifferences = 0
            for p in stride(from: 0, to: a.count, by: 4) {
                let isHeader = (p / 4) % width < headerEnd
                if isHeader && a[p..<p+4] != c[p..<p+4] { movingHeaderDifferences += 1 }
                if isHeader && a[p..<p+4] != d[p..<p+4] { activeHeaderDifferences += 1 }
                if !isHeader && a[p..<p+4] != d[p..<p+4] {
                    activeBodyDifferences += 1
                    let y = CGFloat((p / 4) / width)
                    if abs(y - upperY) <= layout.lineSpacing * 2 { upperBodyDifferences += 1 }
                    if abs(y - lowerY) <= layout.lineSpacing * 2 { lowerBodyDifferences += 1 }
                }
            }
            let detail = "width=\(width) spacing=\(lineSpacing) context=\(index) largeType=\(largeType)"
            #expect(movingHeaderDifferences == 0, "\(detail): moving symbols changed static header pixels")
            #expect(activeHeaderDifferences == 0, "\(detail): current note entered static header")
            if width - headerEnd >= lineSpacing * 4 {
                #expect(activeBodyDifferences > 0, "\(detail): current notes vanished despite available body")
                #expect(upperBodyDifferences > 0, "\(detail): upper extreme note was clipped")
                #expect(lowerBodyDifferences > 0, "\(detail): lower extreme note was clipped")
            }
            if headerEnd == width {
                #expect(a == c && a == d, "\(detail): no body area may draw over the fixed header")
            }
        }
    }
}

private func headerPresentation(
    width: Int, lineSpacing: Int, context: GrandStaffNotationContext?, content: Int
) -> GrandStaffNotationPresentation {
    let middle = [
        headerNote("upper", x: 0.5, staff: 1, step: 32, highlighted: true),
        headerNote("lower", x: 0.5, staff: 2, step: -26, highlighted: true)
    ]
    let items: [GrandStaffNotationItem] = content == 0 ? [] : content == 2 ? middle : middle + [
        headerNote("before", x: -0.18, staff: 1, step: 4, highlighted: false),
        headerNote("edge", x: 0, staff: 2, step: 4, highlighted: false),
        headerNote("after", x: 1.18, staff: 2, step: 4, highlighted: false)
    ]
    let all = content == 1
    let chords = all ? [
        GrandStaffNotationChord(id: "before", tick: 0, xPosition: -0.18, itemIDs: ["before"],
            stem: .init(direction: .up, isVisible: true, startItemID: "before", endItemID: "before", xOffset: 0.5),
            noteType: .eighth, noteSize: .full),
        GrandStaffNotationChord(id: "upper", tick: 480, xPosition: 0.5, itemIDs: ["upper"],
            stem: .init(direction: .up, isVisible: true, startItemID: "upper", endItemID: "upper", xOffset: 0.5),
            noteType: .eighth, noteSize: .full)
    ] : []
    let notation = GrandStaffNotationLayout(items: items, chords: chords,
        rests: all ? [.init(id: "rest", staffNumber: 2, voice: 2, tick: 0, xPosition: 0,
            noteType: .quarter, durationTicks: 480, augmentationDots: GrandStaffAugmentationDot.layout(
                count: 1, attributes: [], staffStep: 4, automaticStep: 5,
                referenceLeft: GrandStaffEngravingMetrics().bounds(for: .restQuarter)!.minX,
                referenceRight: GrandStaffEngravingMetrics().bounds(for: .restQuarter)!.maxX,
                noteScale: 1, metrics: GrandStaffEngravingMetrics()),
            isMeasureRest: false, isHighlighted: true, staffStep: 4, noteSize: .full)] : [],
        ties: all ? [.init(id: "tie", staffNumber: 1, voice: 1, numberToken: nil, appearance: .init(start: ["placement": "above"], end: [:]),
            startOccurrenceID: "before", endOccurrenceID: "upper", startXPosition: -0.18, endXPosition: 0.5,
            continuesFromPrevious: false, continuesToNext: false)] : [],
        slurs: all ? [.init(id: "slur", staffNumber: 1, voice: 1, numberToken: "1", appearance: .init(start: ["placement": "below"], end: [:]),
            startOccurrenceID: "before", endOccurrenceID: "upper", startXPosition: -0.18, endXPosition: 0.5,
            continuesFromPrevious: false, continuesToNext: false)] : [],
        tuplets: all ? [.init(id: "tuplet", staffNumber: 1, voice: 1, numberToken: "1",
            display: .init(tuplet: .init(sourceID: nil, typeToken: "start", numberToken: "1", bracketToken: "yes",
                placementToken: "above", actual: .init(numberToken: "3")), rhythm: nil),
            bracketToken: "yes", placementToken: "above", startOccurrenceID: "before", endOccurrenceID: "upper",
            startXPosition: -0.18, endXPosition: 0.5, continuesFromPrevious: false, continuesToNext: false,
            nestingLevel: 0)] : [],
        barlines: all ? [.init(id: "barline", tick: 0, xPosition: 0, staffNumber: nil,
            appearance: .init(layers: [.init(ink: .init(style: .regular), argb: nil, offset: 0)],
                forward: false, backward: false))] : [],
        beams: all ? [.init(id: "beam", chordIDs: ["before", "upper"],
            segments: [.init(level: 1, startChordID: "before", endChordID: "upper", hookDirection: nil)])] : [],
        ledgerLines: all ? [.init(id: "ledger", tick: 0, xPosition: 0, staffNumber: 1, staffStep: 12,
            minXOffsetStaffSpaces: -1, maxXOffsetStaffSpaces: 1)] : [],
        marks: all ? [.init(id: "pedal", tick: 0, xPosition: 0, staffNumber: 2, voice: 2, kind: .pedalChange,
            text: nil, placement: .below, collisionLevel: 0, minimumStaffStep: nil, maximumStaffStep: nil)] : [],
        wedges: [],
        attributeChanges: all ? [.init(id: "change", tick: 0, xPosition: 0, staffNumber: 1,
            clefPlacements: [GrandStaffClefInk.Placement(.init(signToken: "C", line: 3, octaveChange: nil, numberToken: nil), x: -1)].compactMap { $0 }, keySignature: .init(fifths: -7),
            keyLayout: GrandStaffKeyLayout.make(signature: .init(fifths: -7), previous: .init(fifths: 7),
                cancellation: .init(fifths: 7), clef: .init(signToken: "C", line: 3, staffNumber: 1),
                origin: GrandStaffMeterInk.inlineStart(clef: "C"), barlineExtent: nil),
            barlineXPosition: nil, meter: .init(beats: 12, beatType: 8),
            meterInk: GrandStaffMeterInk.make(.init(beats: 12, beatType: 8))?.placed([:],
                automaticX: GrandStaffMeterInk.inlineStart(clef: "C") + GrandStaffKeyLayout.make(
                    signature: .init(fifths: -7), previous: .init(fifths: 7), cancellation: .init(fifths: 7),
                    clef: .init(signToken: "C", line: 3, staffNumber: 1), origin: GrandStaffMeterInk.inlineStart(clef: "C"), barlineExtent: nil).advance,
                scale: GrandStaffMeterInk.inlineScale))] : [],
        context: context)
    let viewport = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: width, height: 238), lineSpacing: CGFloat(lineSpacing), items: items,
        context: context, staffStepBounds: .init(minTrebleStep: -12, maxTrebleStep: 32, minBassStep: -26, maxBassStep: 24))
    return GrandStaffNotationPresentation(notationLayout: notation, viewportLayout: viewport,
        focusedHand: nil, chordsByID: Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) }),
        itemsByChordID: Dictionary(grouping: items, by: { $0.chordID ?? "" }),
        beamedChordIDs: all ? ["before", "upper"] : [], defaultScrollAnchorY: 0)
}

private func headerNote(
    _ id: String, x: Double, staff: Int, step: Int, highlighted: Bool
) -> GrandStaffNotationItem {
    GrandStaffNotationItem(occurrenceID: id, staffNumber: staff, voice: staff, hand: staff == 1 ? .right : .left,
        tick: 0, xPosition: x, staffStep: step, displayedAccidental: nil, isHighlighted: highlighted,
        fingerings: [], noteType: .eighth, noteheadInk: .glyph(.noteheadBlack), chordID: id,
        noteheadXOffset: 0, accidentalLayout: nil, augmentationDots: [],
        beamID: nil, durationTicks: 240, isGrace: false, noteSize: .full, articulations: [], dotCount: 0)
}

@MainActor
private func headerPixels(
    _ presentation: GrandStaffNotationPresentation, largeType: Bool, opaque: Bool
) throws -> [UInt8] {
    let viewport = CGSize(width: presentation.viewportLayout.size.width, height: ceil(presentation.viewportLayout.requiredHeight))
    let content = Canvas { context, _ in
        GrandStaffNotationRenderer().draw(presentation: presentation, in: context, displayScale: 2)
    }
    .frame(width: viewport.width, height: viewport.height)
    .background(opaque ? Color.white : Color.clear).foregroundStyle(.black)
    .environment(\.colorScheme, .light).environment(\.displayScale, 2)
    .environment(\.dynamicTypeSize, largeType ? .accessibility3 : .large)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: viewport.width, height: viewport.height)
    var result: [UInt8]?
    renderer.render(rasterizationScale: 1) { size, render in
        let width = Int(ceil(size.width)), height = Int(ceil(size.height))
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo) else { return }
        bitmap.clear(CGRect(x: 0, y: 0, width: width, height: height))
        render(bitmap)
        if let bytes = bitmap.data {
            result = Array(UnsafeRawBufferPointer(start: bytes, count: width * height * 4))
        }
    }
    return try #require(result)
}

@MainActor
@Test
func staticWrittenScoreRendersWithoutPlaybackPlanOrHostResources() throws {
    try PianoNotationFont.register()
    let notes = [1, 2].map { staff in
        let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", staff: staff, voice: 1, sourceOrdinal: staff - 1)
        return ScoreNotationProjection.SourceNote(
            id: id, chordID: id, writtenOnTick: 0, writtenDurationTicks: ScoreTimebase.ticksPerQuarter,
            writtenPitch: .init(step: "C", octave: staff == 1 ? 4 : 3), writtenRhythm: .init(noteType: .quarter), staff: staff
        )
    }
    let context = GrandStaffNotationContext(keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(beats: 4, beatType: 4), 2: .init(beats: 4, beatType: 4)])
    let model = GrandStaffNotationPresentationViewModel()
    let score = ScoreNotationProjection(sourceNotes: notes)
    let presentation = model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
        projection: score, overlay: .empty, measureSpans: [], context: context, focusedHand: nil, scrollTick: 0)
    let empty = model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
        projection: ScoreNotationProjection(sourceNotes: []), overlay: .empty, measureSpans: [], context: context, focusedHand: nil, scrollTick: 0)
    #expect(presentation.notationLayout.items.count == 2)
    #expect(Set(presentation.notationLayout.items.map(\.staffNumber)) == [1, 2])
    #expect(presentation.notationLayout.items.allSatisfy { !$0.isHighlighted })
    #expect(score.performedOccurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
    let rendered = try headerPixels(presentation, largeType: false, opaque: true)
    let blank = try headerPixels(empty, largeType: false, opaque: true)
    #expect(rendered != blank)
    #expect(rendered == (try headerPixels(presentation, largeType: false, opaque: true)))
}

@MainActor
@Test
func wedgeStylesRenderDistinctInkWithoutChangingTheWrittenNotes() throws {
    let quarter = ScoreTimebase.ticksPerQuarter
    let notes = (0..<8).map { index in
        let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
                                   staff: 1, voice: 1, sourceOrdinal: index)
        return ScoreNotationProjection.SourceNote(
            id: id, chordID: id, writtenOnTick: index * quarter, writtenDurationTicks: quarter,
            writtenPitch: .init(step: "C", octave: 4), writtenRhythm: .init(noteType: .quarter), staff: 1
        )
    }
    let model = GrandStaffNotationPresentationViewModel()
    let scope = ScoreEventScope(partID: "P1", staff: 1, voice: 1)
    func presentation(style: String?, niente: Bool = false, color: String? = nil,
                      dashLength: String = "5", spaceLength: String = "5") -> GrandStaffNotationPresentation {
        let endpoints: [ScoreNotationProjection.WedgeEndpoint] = if let style {
            [
                .init(source: .init(tick: quarter, kind: .crescendoStart, numberToken: "1", scope: scope,
                    appearance: .init(placementToken: "above", nienteToken: niente ? "yes" : nil,
                                      lineTypeToken: style, dashLengthToken: dashLength, spaceLengthToken: spaceLength, colorToken: color))),
                .init(source: .init(tick: 6 * quarter, kind: .stop, numberToken: "1", scope: scope,
                    appearance: .init(spreadToken: "20")))
            ]
        } else { [] }
        return model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
            projection: ScoreNotationProjection(sourceNotes: notes, wedgeEndpoints: endpoints), overlay: .empty,
            measureSpans: [], context: nil, focusedHand: nil, scrollTick: Double(3 * quarter))
    }

    let control = presentation(style: nil)
    let blank = try headerPixels(control, largeType: false, opaque: true)
    var rendered: [[UInt8]] = [blank]
    for (style, niente, color) in [
        ("solid", false, nil as String?), ("dashed", false, nil), ("dotted", false, nil),
        ("wavy", false, nil), ("solid", true, nil), ("solid", false, "#FF0000")
    ] {
        let candidate = presentation(style: style, niente: niente, color: color)
        #expect(candidate.notationLayout.items == control.notationLayout.items)
        #expect(candidate.notationLayout.wedges.count == 1)
        #expect(candidate.viewportLayout.requiredHeight == control.viewportLayout.requiredHeight)
        let ink = try headerPixels(candidate, largeType: false, opaque: true)
        #expect(ink.count == blank.count)
        #expect(!rendered.contains(ink))
        rendered.append(ink)
        let otherLengths = presentation(style: style, niente: niente, color: color,
                                        dashLength: "12", spaceLength: "16")
        let otherInk = try headerPixels(otherLengths, largeType: false, opaque: true)
        // MusicXML dashed-formatting applies only to the dashed line type.
        #expect((ink != otherInk) == (style == "dashed"))
    }

    let solid = rendered[1]
    let defaultDashed = try headerPixels(
        presentation(style: "dashed", dashLength: "6.5", spaceLength: "4.5"),
        largeType: false, opaque: true
    )
    for invalid in ["", "broken", "DASHED", "solid dashed"] {
        #expect(try headerPixels(presentation(style: invalid), largeType: false, opaque: true) == solid)
    }
    for invalid in ["", "#GGGGGG", "#+12345", "#1234567", "#123", "#abcdef"] {
        #expect(try headerPixels(presentation(style: "solid", color: invalid), largeType: false, opaque: true) == solid)
    }
    for invalid in ["", "-1", "0", "NaN", "1e308", "0x1p2", String(repeating: "9", count: 310)] {
        #expect(try headerPixels(
            presentation(style: "dashed", dashLength: invalid, spaceLength: invalid),
            largeType: false, opaque: true
        ) == defaultDashed)
    }
    #expect(try headerPixels(
        presentation(style: "  dashed  ", dashLength: " 6.5 ", spaceLength: " 4.5 "),
        largeType: false, opaque: true
    ) == defaultDashed)
    #expect(try headerPixels(presentation(style: "solid", color: "#00FF0000"), largeType: false, opaque: true) == blank)
    #expect(try headerPixels(presentation(style: "solid", color: " #FFFF0000 "), largeType: false, opaque: true) == rendered[6])
    #expect(try headerPixels(presentation(style: "solid", color: "#40FF0000"), largeType: false, opaque: true) != rendered[6])
}
