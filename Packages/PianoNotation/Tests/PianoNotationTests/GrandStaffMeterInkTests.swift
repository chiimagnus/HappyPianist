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

@Test
func meterAppearanceUsesMeasuredSeparatorsAndAlternatesWithoutChangingPrimaryRhythm() throws {
    try PianoNotationFont.register()
    let components = [ScoreMeter.Component(beatGroups: [3], beatType: 4)]
    func meter(separator: String? = nil, printObject: String? = nil,
               alternate: ScoreMeter.Interchangeable? = nil) -> ScoreMeter {
        .init(components: components, symbolToken: nil, isSenzaMisura: false,
            approximation: nil, separatorToken: separator, printObjectToken: printObject, interchangeable: alternate)
    }
    let ordinary = try #require(GrandStaffMeterInk.make(meter()))
    let none = try #require(GrandStaffMeterInk.make(meter(separator: "none")))
    #expect(ordinary.path == none.path)
    #expect(GrandStaffMeterInk.make(meter(printObject: "no")) == nil)
    #expect(meter(printObject: "no").totalBeats == 3)
    let blank = ScoreMeter(components: [], symbolToken: "common", isSenzaMisura: true,
        approximation: nil, senzaMisuraText: "")
    #expect(GrandStaffMeterInk.make(blank) == nil)
    let x = ScoreMeter(components: [], symbolToken: "common", isSenzaMisura: true,
        approximation: nil, senzaMisuraText: "X")
    let literal = GrandStaffWrittenTextInk.measure("X", attributes: [:], referenceEmStaffSpaces: 2).path
    let bounds = literal.boundingBoxOfPath
    var centered = CGAffineTransform(translationX: -bounds.minX, y: -bounds.midY)
    #expect(GrandStaffMeterInk.make(x)?.path == literal.copy(using: &centered))
    let separators = try ["horizontal", "diagonal", "vertical", "adjacent"].map {
        try #require(GrandStaffMeterInk.make(meter(separator: $0)))
    }
    for (index, ink) in separators.enumerated() {
        #expect(ink.path != ordinary.path)
        #expect(abs(ink.path.boundingBoxOfPath.width - ink.width) < 1e-8)
        #expect(separators.prefix(index).allSatisfy { $0.path != ink.path })
    }
    var previous: [CGPath] = []
    for relation in ["parentheses", "bracket", "equals", "slash", "space", "hyphen"] {
        let alternate = ScoreMeter.Interchangeable(components: [.init(beatGroups: [6], beatType: 8)],
            symbolToken: "dotted-note", separatorToken: "vertical", relationToken: relation)
        let written = meter(separator: "horizontal", alternate: alternate)
        let ink = try #require(GrandStaffMeterInk.make(written))
        #expect(written.totalBeats == 3 && written.primaryBeatType == 4)
        #expect(ink.width > ordinary.width)
        #expect(!previous.contains(ink.path))
        previous.append(ink.path)
    }
}
