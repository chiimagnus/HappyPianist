import CoreGraphics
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
