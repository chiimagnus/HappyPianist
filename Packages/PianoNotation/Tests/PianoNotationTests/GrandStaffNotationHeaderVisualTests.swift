import CoreGraphics
import Darwin
import Foundation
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
        .init(trebleClef: .init(signToken: "C", line: 3, octaveChange: nil, numberToken: nil),
            bassClef: .init(signToken: "G", line: 2, octaveChange: nil, numberToken: nil),
            keySignatures: [1: .init(fifths: 0), 2: .init(fifths: 0)], meters: [1: .init(components: [.init(beatGroups: [3, 2], beatType: 8)], symbol: nil, isSenzaMisura: false, approximation: nil), 2: .init(components: [.init(beatGroups: [3, 2], beatType: 8)], symbol: nil, isSenzaMisura: false, approximation: nil)]),
        .init(keySignatures: [1: .init(fifths: -2), 2: .init(fifths: -2)], meters: [1: .init(components: [], symbol: nil, isSenzaMisura: true, approximation: nil), 2: .init(components: [], symbol: nil, isSenzaMisura: true, approximation: nil)])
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
            let headerEnd = headerDifferenceExtent(a, b, width: width,
                minimum: min(width, Int(ceil(fixed.viewportLayout.contentMinX))))
            let layout = fixed.viewportLayout
            let offsetY = (layout.canvasYOffset * 2).rounded() / 2
            let upperY = offsetY + layout.yPosition(staffStep: 32, staffNumber: 1)
            let lowerY = offsetY + layout.yPosition(staffStep: -26, staffNumber: 2)
            #expect(upperY < lowerY)
            let movingHeaderDifferences = pixelDifferenceRows(a, c, width: width, columns: 0..<headerEnd).reduce(0, +)
            let activeHeaderDifferences = pixelDifferenceRows(a, d, width: width, columns: 0..<headerEnd).reduce(0, +)
            let bodyRows = pixelDifferenceRows(a, d, width: width, columns: headerEnd..<width)
            let activeBodyDifferences = bodyRows.reduce(0, +)
            var upperBodyDifferences = 0, lowerBodyDifferences = 0
            for (row, differences) in bodyRows.enumerated() {
                let y = CGFloat(row)
                if abs(y - upperY) <= layout.lineSpacing * 2 { upperBodyDifferences += differences }
                if abs(y - lowerY) <= layout.lineSpacing * 2 { lowerBodyDifferences += differences }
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

// Entire equal row segments are skipped with an exact native byte comparison.
// Only a segment with a real difference needs individual RGBA comparisons.
private func headerDifferenceExtent(_ a: [UInt8], _ b: [UInt8], width: Int, minimum: Int) -> Int {
    var end = minimum
    let rowBytes = width * 4
    a.withUnsafeBytes { lhs in
        b.withUnsafeBytes { rhs in
            for row in stride(from: 0, to: lhs.count, by: rowBytes) {
                if end == width { break }
                let offset = row + end * 4
                if memcmp(lhs.baseAddress!.advanced(by: offset), rhs.baseAddress!.advanced(by: offset),
                          (width - end) * 4) == 0 { continue }
                for x in stride(from: width - 1, through: end, by: -1) {
                    let i = row + x * 4
                    if lhs.loadUnaligned(fromByteOffset: i, as: UInt32.self) !=
                        rhs.loadUnaligned(fromByteOffset: i, as: UInt32.self) {
                        end = x + 1
                        break
                    }
                }
            }
        }
    }
    return end
}

private func pixelDifferenceRows(_ a: [UInt8], _ b: [UInt8], width: Int, columns: Range<Int>) -> [Int] {
    let rowBytes = width * 4
    var counts = [Int](repeating: 0, count: a.count / rowBytes)
    guard !columns.isEmpty else { return counts }
    a.withUnsafeBytes { lhs in
        b.withUnsafeBytes { rhs in
            for y in counts.indices {
                let start = y * rowBytes + columns.lowerBound * 4
                let length = columns.count * 4
                if memcmp(lhs.baseAddress!.advanced(by: start), rhs.baseAddress!.advanced(by: start), length) == 0 { continue }
                var count = 0
                for i in stride(from: start, to: start + length, by: 4) {
                    if lhs.loadUnaligned(fromByteOffset: i, as: UInt32.self) !=
                        rhs.loadUnaligned(fromByteOffset: i, as: UInt32.self) { count += 1 }
                }
                counts[y] = count
            }
        }
    }
    return counts
}

@Test
func headerPixelRowScannerMatchesScalarRGBAOracle() {
    let width = 19, height = 13
    let a = (0..<(width * height * 4)).map { UInt8(truncatingIfNeeded: $0 * 37) }
    var b = a
    for pixel in [0, 18, 19, 60, 61, 116, 245, 246] {
        b[pixel * 4 + pixel % 4] ^= 0xff
    }
    for minimum in [0, 1, 9, width] {
        var expected = minimum
        for p in stride(from: 0, to: a.count, by: 4) where a[p..<p+4] != b[p..<p+4] {
            expected = max(expected, (p / 4) % width + 1)
        }
        #expect(headerDifferenceExtent(a, b, width: width, minimum: minimum) == expected)
        #expect(headerDifferenceExtent(a, a, width: width, minimum: minimum) == minimum)
    }
    for range in [0..<0, 0..<width, 1..<9, 9..<width, 18..<19] {
        let expected = (0..<height).map { y in
            range.filter { x in
                let p = (y * width + x) * 4
                return a[p..<p+4] != b[p..<p+4]
            }.count
        }
        #expect(pixelDifferenceRows(a, b, width: width, columns: range) == expected)
        #expect(pixelDifferenceRows(a, a, width: width, columns: range) == Array(repeating: 0, count: height))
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
            noteType: .quarter, anchorGlyphToken: .restQuarter, durationTicks: 480, augmentationDots: GrandStaffAugmentationDot.layout(
                count: 1, attributes: [], staffStep: 4, automaticStep: 5,
                referenceLeft: GrandStaffEngravingMetrics().bounds(for: .restQuarter)!.minX,
                referenceRight: GrandStaffEngravingMetrics().bounds(for: .restQuarter)!.maxX,
                noteSizeScale: 1, metrics: GrandStaffEngravingMetrics()),
            isMeasureRest: false, isHighlighted: true, staffStep: 4, noteSize: .full)] : [],
        ties: all ? [.init(id: "tie", staffNumber: 1, voice: 1, numberToken: nil, appearance: .init(start: .init(line: .init(style: .init(placement: .above))), end: .init()),
            startOccurrenceID: "before", endOccurrenceID: "upper", startXPosition: -0.18, endXPosition: 0.5,
            continuesFromPrevious: false, continuesToNext: false)] : [],
        slurs: all ? [.init(id: "slur", staffNumber: 1, voice: 1, numberToken: "1", appearance: .init(start: .init(line: .init(style: .init(placement: .below))), end: .init()),
            startOccurrenceID: "before", endOccurrenceID: "upper", startXPosition: -0.18, endXPosition: 0.5,
            continuesFromPrevious: false, continuesToNext: false)] : [],
        tuplets: all ? [.init(id: "tuplet", staffNumber: 1, voice: 1, numberToken: "1",
            display: .init(tuplet: .init(sourceID: nil, groupID: "1", role: .start, numberToken: "1",
                bracket: true, placement: .above, actual: .init(number: 3)), rhythm: nil),
            bracket: true, placement: .above, startOccurrenceID: "before", endOccurrenceID: "upper",
            startXPosition: -0.18, endXPosition: 0.5, continuesFromPrevious: false, continuesToNext: false,
            nestingLevel: 0)] : [],
        barlines: all ? [.init(id: "barline", tick: 0, xPosition: 0,
            staffAnchors: [.init(staff: 1, tick: 0), .init(staff: 2, tick: 0)],
            appearance: .init(layers: [.init(ink: .init(style: .regular), argb: nil, offset: 0)],
                forward: false, backward: false), connection: .yes)] : [],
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
            meterInk: GrandStaffMeterInk.make(.init(beats: 12, beatType: 8))?.placed(.init(),
                automaticX: GrandStaffMeterInk.inlineStart(clef: "C") + GrandStaffKeyLayout.make(
                    signature: .init(fifths: -7), previous: .init(fifths: 7), cancellation: .init(fifths: 7),
                    clef: .init(signToken: "C", line: 3, staffNumber: 1), origin: GrandStaffMeterInk.inlineStart(clef: "C"), barlineExtent: nil).advance,
                scale: GrandStaffMeterInk.inlineScale))] : [],
        context: context)
    let viewport = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: width, height: 238), lineSpacing: CGFloat(lineSpacing), items: items,
        context: context, staffStepBounds: .init(ranges: [1: -12...32, 2: -26...24]))
    return GrandStaffNotationPresentation(notationLayout: notation, viewportLayout: viewport,
        focusedHand: nil, chordsByID: Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) }),
        itemsByChordID: Dictionary(grouping: items, by: { $0.chordID ?? "" }),
        beamedChordIDs: all ? ["before", "upper"] : [], defaultScrollAnchorY: 0)
}

private func headerNote(
    _ id: String, x: Double, staff: Int, step: Int, highlighted: Bool
) -> GrandStaffNotationItem {
    GrandStaffNotationItem(occurrenceID: id, staffNumber: staff, voice: staff, hand: staff == 1 ? .right : .left,
        tick: 0, xPosition: x, staffStep: step, displayedAccidental: nil,
        highlightedHands: highlighted ? [staff == 1 ? .right : .left] : [],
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
    func presentation(style: ScoreWrittenLineType?, hasWedge: Bool = true, niente: Bool = false, color: UInt32? = nil,
                      dashLength: Double? = 5, spaceLength: Double? = 5) -> GrandStaffNotationPresentation {
        let endpoints: [ScoreNotationProjection.WedgeEndpoint] = if hasWedge {
            [
                .init(source: .init(tick: quarter, kind: .crescendoStart, scope: scope,
                    appearance: .init(line: .init(style: .init(color: color, placement: .above),
                        lineType: style, dashLength: dashLength, spaceLength: spaceLength), niente: niente ? true : nil)), staff: 1),
                .init(source: .init(tick: 6 * quarter, kind: .stop, scope: scope,
                    appearance: .init(spread: 20)), staff: 1)
            ]
        } else { [] }
        return model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
            projection: ScoreNotationProjection(sourceNotes: notes, wedgeEndpoints: endpoints,
                wedgePairing: .init(spans: hasWedge ? [.init(startIndex: 0, stopIndex: 1)] : [])), overlay: .empty,
            measureSpans: [], context: nil, focusedHand: nil, scrollTick: Double(3 * quarter))
    }

    let control = presentation(style: nil, hasWedge: false)
    let blank = try headerPixels(control, largeType: false, opaque: true)
    var rendered: [[UInt8]] = [blank]
    let appearances: [(ScoreWrittenLineType, Bool, UInt32?)] = [
        (.solid, false, nil), (.dashed, false, nil), (.dotted, false, nil),
        (.wavy, false, nil), (.solid, true, nil), (.solid, false, 0xFFFF0000)
    ]
    for (style, niente, color) in appearances {
        let candidate = presentation(style: style, niente: niente, color: color)
        #expect(candidate.notationLayout.items == control.notationLayout.items)
        #expect(candidate.notationLayout.wedges.count == 1)
        #expect(candidate.viewportLayout.requiredHeight == control.viewportLayout.requiredHeight)
        let ink = try headerPixels(candidate, largeType: false, opaque: true)
        #expect(ink.count == blank.count)
        #expect(!rendered.contains(ink))
        rendered.append(ink)
        let otherLengths = presentation(style: style, niente: niente, color: color,
                                        dashLength: 12, spaceLength: 16)
        let otherInk = try headerPixels(otherLengths, largeType: false, opaque: true)
        // MusicXML dashed-formatting applies only to the dashed line type.
        #expect((ink != otherInk) == (style == .dashed))
    }

    let solid = rendered[1]
    let defaultDashed = try headerPixels(
        presentation(style: .dashed, dashLength: 6.5, spaceLength: 4.5),
        largeType: false, opaque: true
    )
    #expect(try headerPixels(presentation(style: nil), largeType: false, opaque: true) == solid)
    #expect(try headerPixels(presentation(style: .solid, color: nil), largeType: false, opaque: true) == solid)
    func recordDash(_ label: String, raw: String, candidate: GrandStaffNotationPresentation,
                    pixels: [UInt8]) throws {
        guard let root = ProcessInfo.processInfo.environment["NOTATION_TEST_TEMP_DIRECTORY"] else { return }
        let evidenceDirectory = URL(fileURLWithPath: root)
            .appendingPathComponent("wedge-dash", isDirectory: true)
        try FileManager.default.createDirectory(at: evidenceDirectory, withIntermediateDirectories: true)
        let width = Int(ceil(candidate.viewportLayout.size.width))
        let height = Int(ceil(candidate.viewportLayout.requiredHeight))
        #expect(pixels.count == width * height * 4)
        var record: [String: Any] = [
            "case": label, "rawInput": raw, "width": width, "height": height,
            "bytesPerRow": width * 4, "bytes": pixels.count, "bitsPerComponent": 8,
            "byteOrder": "32Big", "alpha": "premultipliedLast", "colorSpace": "DeviceRGB",
            "rasterizationScale": 1, "environmentDisplayScale": 2, "opaque": true,
            "lineSpacing": Double(candidate.viewportLayout.lineSpacing),
            "equalDefault": pixels == defaultDashed, "equalSolid": pixels == solid,
            "equalBlank": pixels == blank, "wedgeCount": candidate.notationLayout.wedges.count,
            "rgbaFile": label + ".rgba"
        ]
        if let wedge = candidate.notationLayout.wedges.first {
            record["appearanceDashStaffSpaces"] = wedge.appearance.dashLength
            record["appearanceGapStaffSpaces"] = wedge.appearance.spaceLength
            record["preparedPhaseStaffSpaces"] = wedge.phase
        }
        let json = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        print("WEDGE_DASH_EVIDENCE|" + String(decoding: json, as: UTF8.self))
        try Data(pixels).write(to: evidenceDirectory.appendingPathComponent(label + ".rgba"), options: .atomic)
        try json.write(to: evidenceDirectory.appendingPathComponent(label + ".json"), options: .atomic)
    }
    try recordDash("blank", raw: "no wedge", candidate: control, pixels: blank)
    try recordDash("solid", raw: "solid", candidate: presentation(style: .solid), pixels: solid)
    try recordDash("default", raw: "dash=6.5, gap=4.5",
        candidate: presentation(style: .dashed, dashLength: 6.5, spaceLength: 4.5), pixels: defaultDashed)
    let lengths: [Double?] = [nil, -1, 0, .nan, 1e308, .infinity]
    for (index, length) in lengths.enumerated() {
        let candidate = presentation(style: .dashed, dashLength: length, spaceLength: length)
        #expect(candidate.notationLayout.items == control.notationLayout.items)
        let pixels = try headerPixels(candidate, largeType: false, opaque: true)
        try recordDash("input-\(index)", raw: length.map { String(describing: $0) } ?? "nil",
            candidate: candidate, pixels: pixels)
        if length == 1e308 {
            // A finite dash longer than this entire visible segment must retain ink.
            #expect(pixels == solid)
            #expect(pixels != blank)
        } else {
            #expect(pixels == defaultDashed)
        }
    }
    #expect(try headerPixels(presentation(style: .solid, color: 0x00FF0000), largeType: false, opaque: true) == blank)
    #expect(try headerPixels(presentation(style: .solid, color: 0xFFFF0000), largeType: false, opaque: true) == rendered[6])
    #expect(try headerPixels(presentation(style: .solid, color: 0x40FF0000), largeType: false, opaque: true) != rendered[6])
}


@MainActor
@Test(arguments: [ScoreWrittenArticulation.scoop, .plop, .doit, .falloff], [1, 2])
func staticPitchGesturesRenderFromMusicCoreFactsAlone(kind: ScoreWrittenArticulation, staff: Int) throws {
    try PianoNotationFont.register()
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: staff, voice: 1, sourceOrdinal: 0)
    func render(_ visible: Bool) -> (ScoreNotationProjection, GrandStaffNotationPresentation) {
        let appearance = ScoreArticulationAppearance(writtenArticulation: kind, style: .init(color: 0xFFFF0000),
            isPrintObjectVisible: visible, pitchGesture: .init(shape: .curved, length: .long, lineType: .solid))
        let note = ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: 0,
            writtenDurationTicks: ScoreTimebase.ticksPerQuarter,
            writtenPitch: .init(step: "C", octave: staff == 1 ? 5 : 3), writtenRhythm: .init(noteType: .quarter),
            appearance: .init(articulationAppearances: [appearance]), staff: staff, stem: .none)
        let score = ScoreNotationProjection(sourceNotes: [note])
        return (score, GrandStaffNotationPresentationViewModel().makePresentation(
            size: CGSize(width: 800, height: 320), lineSpacing: 16, projection: score,
            overlay: .empty, measureSpans: [], context: nil, focusedHand: nil, scrollTick: 0))
    }
    let (score, shown) = render(true)
    let (_, hidden) = render(false)
    #expect(score.performedOccurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
    let mark = try #require(shown.notationLayout.marks.first)
    let ink = try #require(mark.pitchGestureInk)
    #expect(shown.notationLayout.marks.count == 1 && hidden.notationLayout.marks.isEmpty)
    let before = kind == .scoop || kind == .plop
    let above = kind == .plop || kind == .doit
    #expect(before ? ink.bounds.minX < -1 && ink.bounds.maxX < 0.1 : ink.bounds.maxX > 1 && ink.bounds.minX > -0.1)
    #expect(above ? ink.bounds.maxY > 1 && ink.bounds.minY > -0.1 : ink.bounds.minY < -1 && ink.bounds.maxY < 0.1)
    let pixels = try headerPixels(shown, largeType: false, opaque: true)
    let control = try headerPixels(hidden, largeType: false, opaque: true)
    func redCount(_ bytes: [UInt8]) -> Int {
        stride(from: 0, to: bytes.count, by: 4).filter {
            Int(bytes[$0]) > Int(bytes[$0 + 1]) + 20 && Int(bytes[$0]) > Int(bytes[$0 + 2]) + 20
        }.count
    }
    #expect(redCount(pixels) > 0 && redCount(control) == 0)
}

/// Measure connected red dash strokes in the actual shared Canvas. Their length
/// along the line stays at 5 global tenths (8 pixels here), while ink size changes.
@MainActor
@Test(arguments: [1, 2])
func pitchGestureExplicitDashesKeepTheirGlobalLengthAcrossStaffScaling(staff: Int) throws {
    try PianoNotationFont.register()
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: staff, voice: 1, sourceOrdinal: 0)
    let duration = ScoreTimebase.ticksPerQuarter
    for scaling in [50.0, 100.0, 150.0] {
        for (dash, space) in [(5.0, 3.0), (1000, 3), (5, 1000)] {
            let appearance = ScoreArticulationAppearance(writtenArticulation: .doit, style: .init(color: 0xFFFF0000),
                pitchGesture: .init(shape: .straight, length: .long, lineType: .dashed, dashLength: dash, spaceLength: space))
            let note = ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: 0,
                writtenDurationTicks: duration, writtenPitch: .init(step: "C", octave: staff == 1 ? 5 : 3),
                writtenRhythm: .init(noteType: .quarter), appearance: .init(articulationAppearances: [appearance]), staff: staff, stem: .none)
            let staffLayout = ScoreStaffLayout(staffSpans: [.init(staffNumber: staff, startTick: 0, endTick: duration,
                definition: .init(staffSizePercent: 75, notationSizePercent: scaling))])
            let score = ScoreNotationProjection(sourceNotes: [note], staffLayout: staffLayout)
            let shown = GrandStaffNotationPresentationViewModel().makePresentation(size: CGSize(width: 800, height: 320),
                lineSpacing: 16, projection: score, overlay: .empty, measureSpans: [], context: nil, focusedHand: nil, scrollTick: 0)
            let pixels = try headerPixels(shown, largeType: false, opaque: true)
            let width = 800
            let height = pixels.count / 4 / width
            var pending: Set<Int> = []
            for p in 0..<(pixels.count / 4) {
                let offset = p * 4
                if Int(pixels[offset]) > Int(pixels[offset + 1]) + 20 && Int(pixels[offset]) > Int(pixels[offset + 2]) + 20 {
                    pending.insert(p)
                }
            }
            var strokes: [ClosedRange<Double>] = []
            while let seed = pending.first {
                pending.remove(seed)
                var queue = [seed]
                var along: [Double] = []
                while let p = queue.popLast() {
                    let x = p % width, y = p / width
                    along.append((Double(x) - 0.65 * Double(y)) / sqrt(1 + 0.65 * 0.65))
                    for dy in -1...1 {
                        for dx in -1...1 where dx != 0 || dy != 0 {
                            let nx = x + dx, ny = y + dy
                            guard nx >= 0 && nx < width && ny >= 0 && ny < height else { continue }
                            let neighbor = ny * width + nx
                            if pending.remove(neighbor) != nil { queue.append(neighbor) }
                        }
                    }
                }
                if let first = along.min(), let last = along.max() { strokes.append(first...last) }
            }
            strokes.sort { $0.lowerBound < $1.lowerBound }
            if dash == 1000 || space == 1000 { #expect(strokes.count == 1) }
            else { #expect(strokes.count >= 2) }
            for stroke in strokes.prefix(2) {
                if dash == 1000 {
                    #expect(stroke.upperBound - stroke.lowerBound > 16)
                    continue
                }
                // The two rasterized endpoints can add/subtract up to sqrt(2)
                // pixels in projection. This rejects 4/12-pixel scaled dashes.
                #expect(abs((stroke.upperBound - stroke.lowerBound) - 8) <= 1.5,
                    "staff \(staff), scaling \(scaling): \(stroke)")
                print("PITCH_GESTURE_DASH|\(staff)|\(scaling)|\(dash)|\(space)|\(stroke.upperBound - stroke.lowerBound)")
            }
        }
    }
}
