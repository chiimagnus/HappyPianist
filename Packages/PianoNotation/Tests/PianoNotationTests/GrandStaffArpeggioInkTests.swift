import MusicCore
import SwiftUI
@testable import PianoNotation
import Testing

@Test(arguments: [GrandStaffGlyphToken.arpeggiato, .arpeggiatoUp, .arpeggiatoDown])
func arpeggioAnchorsPreserveTheMeasuredInkAtAnySpan(token: GrandStaffGlyphToken) throws {
    try PianoNotationFont.register()
    let run = try #require(GrandStaffArpeggioInk.Run(token, metrics: .init()))
    #expect(run.period == 1.02)
    #expect(abs(run.tile.boundingRect.height - 0.476) < 1e-6)
    #expect(abs(run.tile.boundingRect.width - 1.3) < 1e-6)
    if token == .arpeggiato {
        #expect(run.arrow == nil && run.waveStart == 0)
    } else {
        let arrow = try #require(run.arrow).boundingRect
        #expect(abs(arrow.minX) < 1e-6)
        #expect(abs(arrow.width - 2.252) < 1e-6)
        #expect(abs(arrow.height - 0.94) < 1e-6)
        #expect(run.waveStart + run.tile.boundingRect.minX < arrow.maxX)
        #expect(run.down == (token == .arpeggiatoDown))
    }
    for size in [0.0, 1e-9, 0.5, 1, 1.5] {
        for editorial in [0.7, 1, 1.2] {
            var sign = GrandStaffArpeggioInk(upper: .init(staffNumber: 1, yStaffSpaces: 4),
                lower: .init(staffNumber: 2, yStaffSpaces: 4), run: run,
                automaticRight: -2, absoluteX: -3.5, relativeX: 0.25, argb: nil, inkScale: size)
            sign.editorial.scale = editorial
            for span in [-1.0, 0, 1e-9, 2.2, 2.252, 6.78, 1e12] {
                let geometry = sign.geometry(staffBottom: { $0 == 1 ? 4 : 4 + span })
                if size == 0 {
                    #expect(geometry == nil)
                    continue
                }
                let ink = try #require(geometry)
                #expect(ink.scale == size * editorial)
                #expect(ink.body.minX == -3.25)
                #expect(abs(ink.body.midY - span / 2) < 1e-7)
                #expect(abs(ink.bounds.width - run.width * ink.scale) < 1e-7)
                #expect(ink.body.height >= span - 1e-7)
                if let cap = run.arrow {
                    #expect(ink.body.height >= cap.boundingRect.width * ink.scale)
                }
            }
            #expect(sign.geometry(staffBottom: { _ in .infinity }) == nil)
        }
    }
}

@MainActor
@Test(arguments: [ScoreArpeggiateDirection.up, .down])
func arpeggioRemoteEndpointPreservesVisiblePhase(direction: ScoreArpeggiateDirection) throws {
    try PianoNotationFont.register()
    let width = 480, height = 400
    func raster(fontSize: Double, remote: Bool, dark: Bool) throws -> [Int] {
        let notes = [1, 2].map { staff in
            let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
                                       staff: staff, voice: 1, sourceOrdinal: staff - 1)
            // Extend by 100 million complete waves at the default music size.
            let lower = remote ? -1_020_001_020.0 : -1020
            let style = ScoreWrittenStyle(position: .init(defaultY: staff == 1 ? 0 : lower), color: 0x80FF0000)
            return ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: 0,
                writtenDurationTicks: ScoreTimebase.ticksPerQuarter, writtenPitch: .init(step: "C", octave: 5 - staff),
                writtenRhythm: .init(noteType: .quarter), staff: staff,
                arpeggiates: [.init(groupID: "1", direction: direction, style: style)])
        }
        let projection = ScoreNotationProjection(sourceNotes: notes,
            printLayout: .init(engraving: .init(musicFont: .init(fontSize: .points(fontSize)))))
        let size = CGSize(width: width, height: height)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: size, lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: [],
            context: nil, focusedHand: nil, scrollTick: 0)
        let sign = try #require(presentation.notationLayout.marks.compactMap(\.arpeggioInk).first)
        #expect(sign.inkScale == fontSize / 9)
        #expect((sign.lower.yStaffSpaces < -100_000_000) == remote)
        let canvas = Canvas { context, size in
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            GrandStaffNotationRenderer().draw(presentation: presentation, in: context, displayScale: 1)
        }.frame(width: size.width, height: size.height)
            .foregroundStyle(dark ? Color.white : .black).background(dark ? Color.black : .white)
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: canvas)
        let bitmap = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        renderer.render(rasterizationScale: 1) { _, render in render(bitmap) }
        let pixels = try #require(bitmap.data).assumingMemoryBound(to: UInt8.self)
        return stride(from: 0, to: width * height * 4, by: 4).map { Int(pixels[$0]) - Int(pixels[$0 + 1]) }
    }

    for dark in [false, true] {
        for size in [9.0, 4.5, 0.18, 0.09, 0.000005] {
            let nearby = try raster(fontSize: size, remote: false, dark: dark)
            let remote = try raster(fontSize: size, remote: true, dark: dark)
            let delta = zip(nearby, remote).map { abs($0 - $1) }.max() ?? 0
            let peak = nearby.max() ?? 0
            print("ARPEGGIO_VIEWPORT|\(direction)|\(size)|dark=\(dark)|peak=\(peak)|maxDelta=\(delta)")
            #expect(delta == 0)
            if size >= 0.18 { #expect(peak > 0) }
            if size < 0.00001 { #expect(peak == 0) }
        }
    }
}
