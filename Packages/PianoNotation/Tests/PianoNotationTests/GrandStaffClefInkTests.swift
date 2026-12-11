import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

@Test(arguments: ["G", "F", "C"], Array(-9...9))
func clefInkSharesTheWrittenPitchAnchorAndConventionalKeyPitchClasses(sign: String, shift: Int) throws {
    try PianoNotationFont.register()
    let line = GrandStaffClefPlacement.defaultLine(signToken: sign)
    let baseToken = try #require(GrandStaffClefPlacement.glyphToken(signToken: sign, octaveChange: 0))
    let token = try #require(GrandStaffClefPlacement.glyphToken(signToken: sign, octaveChange: shift))
    let baseInk = GrandStaffClefInk.make(glyph: baseToken.glyph, signToken: sign, octaveChange: 0)
    let ink = GrandStaffClefInk.make(glyph: token.glyph, signToken: sign, octaveChange: shift)
    #expect(!ink.path.isEmpty)
    #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
    #expect(ink.advance >= ink.bounds.maxX)
    if shift > 0 {
        #expect(ink.bounds.maxY > baseInk.bounds.maxY)
    } else if shift < 0 {
        #expect(ink.bounds.minY < baseInk.bounds.minY)
    } else {
        #expect(ink == baseInk)
    }
    for staff in 1...2 {
        for writtenLine in 1...5 {
            let base = GrandStaffClefPlacement(signToken: sign, line: writtenLine, staffNumber: staff)
            let changed = GrandStaffClefPlacement(signToken: sign, line: writtenLine, staffNumber: staff, octaveChange: shift)
            for octave in 0...9 {
                #expect(changed.staffStep(step: "C", octave: octave) == base.staffStep(step: "C", octave: octave) - 7 * shift)
            }
            for sharp in [true, false] {
                #expect(changed.traditionalKeySteps(sharps: sharp) == base.traditionalKeySteps(sharps: sharp))
            }
        }
    }
    let steps = ink.staffSteps(anchor: (line - 1) * 2, scale: 0.78)
    #expect(steps.count == 2 && steps[0] < steps[1])
}

@Test(arguments: ["G", "F", "C"], ScoreNoteSize.allCases)
func additionalClefInkUsesSymbolSizeAndIgnoresDeclaredLine(sign: String, size: ScoreNoteSize) throws {
    try PianoNotationFont.register()
    let expectedScale = GrandStaffEngravingMetrics().glyphScale(size: size)
    let clef = ScoreClef(signToken: sign, line: 1, octaveChange: 0, numberToken: nil,
        attributes: ["additional": "yes", "size": size.rawValue])
    let run = try #require(GrandStaffClefInk.Placement(clef, x: -1))
    #expect(run.staffStep == (GrandStaffClefPlacement.defaultLine(signToken: sign) - 1) * 2)
    #expect(run.scale == expectedScale)
    #expect(run.nextX >= run.maxX + 0.2 - 1e-8)
    #expect(run.minX < run.maxX && !run.ink.path.isEmpty)
    for line in 1...5 {
        let variant = ScoreClef(signToken: sign, line: line, octaveChange: 0, numberToken: nil,
            attributes: clef.attributes)
        let placed = try #require(GrandStaffClefInk.Placement(variant, x: -1))
        #expect(placed.staffStep == run.staffStep && placed.ink == run.ink && placed.scale == run.scale)
    }
    let hidden = ScoreClef(signToken: sign, line: 1, octaveChange: nil, numberToken: nil,
        attributes: ["additional": "yes", "size": size.rawValue, "print-object": "no"])
    #expect(GrandStaffClefInk.Placement(hidden, x: -1) == nil)
}

@Test(arguments: ["G", "F", "C"], [1, 2])
func headerAndInlineClefInkShareWrittenSizeColorAndMeasuredBounds(sign: String, staff: Int) throws {
    try PianoNotationFont.register()
    let line = GrandStaffClefPlacement.defaultLine(signToken: sign)
    let base = ScoreClef(signToken: sign, line: line, octaveChange: 1, numberToken: nil)
    let baseline = try #require(GrandStaffClefInk.Placement(base, x: -1))
    let sizes: [(String, Double)] = [("xx-small", 0.6), ("x-small", 0.75), ("small", 0.85),
        ("medium", 1), ("large", 1.2), ("x-large", 1.44), ("xx-large", 1.73), ("18", 2)]
    let colors: [(String, UInt32)] = [("#FF0000", 0xffff0000), ("#800000FF", 0x800000ff), ("#00FF0000", 0x00ff0000)]
    for (size, ratio) in sizes {
        for (color, argb) in colors {
            let written = ScoreClef(signToken: sign, line: line, octaveChange: 1, numberToken: nil,
                attributes: ["font-size": size, "color": color])
            let inline = try #require(GrandStaffClefInk.Placement(written, x: -1))
            let header = try #require(GrandStaffClefInk.Placement(written, x: 0.6, headerStaff: staff))
            #expect(inline.ink == baseline.ink && header.ink == baseline.ink)
            #expect(inline.glyph == header.glyph && inline.staffStep == header.staffStep)
            #expect(inline.source == written && header.source == written)
            #expect(inline.argb == argb && header.argb == argb)
            #expect(abs(inline.scale - 0.78 * ratio) < 1e-9)
            #expect(abs(header.scale - ratio) < 1e-9)
            #expect(abs((inline.maxX - inline.minX) - baseline.ink.bounds.width * 0.78 * ratio) < 1e-9)
            #expect(abs((header.maxX - header.minX) - baseline.ink.bounds.width * ratio) < 1e-9)
            let context = GrandStaffNotationContext(trebleClef: staff == 1 ? written : nil,
                bassClef: staff == 2 ? written : nil)
            let viewport = GrandStaffNotationViewportLayoutService().makeLayout(size: CGSize(width: 800, height: 320),
                items: [], context: context)
            let run = try #require(viewport.headerClefInk[staff])
            #expect(run == header)
            let baselineY = viewport.yPosition(staffStep: run.staffStep, staffNumber: staff) + viewport.canvasYOffset
            #expect(baselineY - run.ink.bounds.maxY * run.scale * viewport.lineSpacing >= -1e-8)
            #expect(baselineY - run.ink.bounds.minY * run.scale * viewport.lineSpacing <= viewport.requiredHeight + 1e-8)
        }
    }
}
