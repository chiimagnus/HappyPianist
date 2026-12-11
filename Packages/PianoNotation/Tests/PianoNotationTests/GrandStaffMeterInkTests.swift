import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

@Test
func meterEngravingUsesCanonicalGlyphsAndSeparateFractionColumns() throws {
    try PianoNotationFont.register()
    func ink(_ meter: ScoreMeter) throws -> GrandStaffMeterInk {
        try #require(GrandStaffMeterInk.make(meter))
    }
    func canonical(_ token: GrandStaffGlyphToken) throws -> CGPath {
        let path = GrandStaffWrittenTextInk.measure(token.glyph, attributes: [:],
            musicFont: true, referenceEmStaffSpaces: 4).path
        let box = path.boundingBoxOfPath
        var transform = CGAffineTransform(translationX: -box.minX, y: -box.midY)
        return try #require(path.copy(using: &transform))
    }
    let common = try ink(.init(beats: 4, beatType: 4, symbolToken: "common"))
    let cut = try ink(.init(beats: 2, beatType: 2, symbolToken: "cut"))
    let single = try ink(.init(beats: 3, beatType: 4, symbolToken: "single-number"))
    #expect(common.path == (try canonical(.timeSignatureCommon)))
    #expect(cut.path == (try canonical(.timeSignatureCutCommon)))
    #expect(single.path == (try canonical(.timeSignature3)))
    #expect(common.path != cut.path)
    let ordinary = try ink(.init(beats: 5, beatType: 8))
    let additive = try ink(.init(components: [.init(beatGroups: [3, 2], beatType: 8)],
        symbolToken: nil, isSenzaMisura: false, approximation: nil))
    let composite = try ink(.init(components: [.init(beatGroups: [3], beatType: 8),
        .init(beatGroups: [2], beatType: 4)], symbolToken: nil, isSenzaMisura: false, approximation: nil))
    for value in [ordinary, additive, composite] {
        #expect(value.width > 0)
        #expect(value.path.boundingBoxOfPath.minY < -1)
        #expect(value.path.boundingBoxOfPath.maxY > 1)
        #expect(abs(value.path.boundingBoxOfPath.width - value.width) < 1e-8)
    }
    #expect(additive.width > ordinary.width)
    #expect(composite.width > ordinary.width)
    #expect(composite.path != additive.path)
    #expect(composite.path != ordinary.path)
    for denominator in [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024] {
        let writtenNote = try ink(.init(beats: 3, beatType: denominator, symbolToken: "note"))
        let fraction = try ink(.init(beats: 3, beatType: denominator))
        #expect(writtenNote.path != fraction.path)
        #expect(writtenNote.path.boundingBoxOfPath.minY < -1)
        let dotted = try ink(.init(beats: 6, beatType: denominator * 2, symbolToken: "dotted-note"))
        #expect(dotted.path != (try ink(.init(beats: 6, beatType: denominator * 2))).path)
        #expect(dotted.path != (try ink(.init(beats: 2, beatType: denominator, symbolToken: "note"))).path)
    }
}
