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

@Test
func meterFontSizeScalesEntireMeasuredSignatureAndPreservesCanonicalMusicGlyphs() throws {
    try PianoNotationFont.register()
    func meter(_ attributes: [String: String] = [:], text: String? = nil) -> ScoreMeter {
        .init(components: text == nil ? [.init(beatGroups: [3], beatType: 4)] : [],
            symbolToken: nil, isSenzaMisura: text != nil, approximation: nil, senzaMisuraText: text,
            interchangeable: text == nil ? .init(components: [.init(beatGroups: [6], beatType: 8)],
                symbolToken: "dotted-note", separatorToken: "vertical", relationToken: "parentheses") : nil,
            attributes: attributes)
    }
    let original = try #require(GrandStaffMeterInk.make(meter()))
    for (token, ratio) in [("xx-small", 0.6), ("x-small", 0.75), ("small", 0.85),
                           ("medium", 1.0), ("large", 1.2), ("x-large", 1.44), ("xx-large", 1.73),
                           ("9", 1.0), ("18", 2.0), ("4.5", 0.5), ("0", 1.0),
                           ("-3", 1.0), ("NaN", 1.0), ("unknown", 1.0)] {
        let styled = try #require(GrandStaffMeterInk.make(meter(["font-size": token])))
        #expect(abs(styled.width - original.width * ratio) < 1e-8)
        #expect(abs(styled.path.boundingBoxOfPath.height - original.path.boundingBoxOfPath.height * ratio) < 1e-8)
    }
    for color in ["#FF0000", "#800000FF", "#00FF0000", "invalid"] {
        #expect(GrandStaffMeterInk.make(meter(["color": color]))?.path == original.path)
    }
    let text = try #require(GrandStaffMeterInk.make(meter(text: "libero")))
    for attributes in [["font-family": "Menlo"], ["font-style": "italic"], ["font-weight": "bold"]] {
        let written = try #require(GrandStaffMeterInk.make(meter(attributes, text: "libero")))
        #expect(written.path != text.path)
    }
    let scaledText = try #require(GrandStaffMeterInk.make(meter(["font-size": "18"], text: "libero")))
    #expect(abs(scaledText.width - text.width * 2) < 1e-8)
}

@Test
func meterWrittenAnchorsUseGlobalTenthsIndependentlyOfGlyphAndInlineScale() throws {
    try PianoNotationFont.register()
    func meter(_ attributes: [String: String] = [:], text: String? = nil) -> ScoreMeter {
        .init(components: text == nil ? [.init(beatGroups: [3], beatType: 4)] : [],
            symbolToken: nil, isSenzaMisura: text != nil, approximation: nil,
            senzaMisuraText: text, attributes: attributes)
    }
    func near(_ actual: Double, _ expected: Double) {
        #expect(abs(actual - expected) < 1e-8)
    }
    for inline in [1.0, GrandStaffMeterInk.inlineScale] {
        for size in ["x-small", "9", "18"] {
            let ink = try #require(GrandStaffMeterInk.make(meter(["font-size": size])))
            let normal = try #require(ink.placed([:], automaticX: 3.7, scale: inline))
            let moved = try #require(ink.placed(["relative-x": "15", "relative-y": "-10"],
                automaticX: 3.7, scale: inline))
            near(moved.bounds.minX - normal.bounds.minX, 1.5)
            near(moved.bounds.minY - normal.bounds.minY, -1)
            near(moved.bounds.width, normal.bounds.width)
            near(moved.bounds.height, normal.bounds.height)
            let absolute = try #require(ink.placed(["default-x": "20", "relative-x": "5",
                "default-y": "-5", "relative-y": "10", "halign": "left", "valign": "top"],
                automaticX: 3.7, scale: inline))
            near(absolute.bounds.minX, 2.5)
            near(absolute.bounds.maxY, 2.5)
            let centered = try #require(ink.placed(["default-x": "25", "default-y": "5",
                "halign": "center", "valign": "middle"], automaticX: -2, scale: inline))
            near((centered.bounds.minX + centered.bounds.maxX) / 2, 2.5)
            near((centered.bounds.minY + centered.bounds.maxY) / 2, 2.5)
            let trailing = try #require(ink.placed(["default-x": "25", "default-y": "5",
                "halign": "right", "valign": "bottom"], automaticX: 0, scale: inline))
            near(trailing.bounds.maxX, 2.5)
            near(trailing.bounds.minY, 2.5)
            let invalid = try #require(ink.placed(["default-x": "nan", "relative-x": "invalid",
                "default-y": "inf", "relative-y": "1000000", "halign": "unknown", "valign": "unknown"],
                automaticX: 3.7, scale: inline))
            #expect(invalid == normal)
        }
        let literal = try #require(GrandStaffMeterInk.make(meter(text: "libero")))
        let baseline = try #require(literal.placed(["valign": "baseline", "default-y": "0"],
            automaticX: 0, scale: inline))
        let source = GrandStaffWrittenTextInk.measure("libero", attributes: [:], referenceEmStaffSpaces: 2)
        near(baseline.bounds.minY, 2 + source.path.boundingBoxOfPath.minY * inline)
        near(baseline.bounds.maxY, 2 + source.path.boundingBoxOfPath.maxY * inline)
    }
    near(GrandStaffMeterInk.inlineStart(clef: nil), -1)
    let key = GrandStaffKeyLayout.make(signature: .init(fifths: -2), previous: .init(fifths: 3),
        cancellation: .init(fifths: 3), clef: .init(signToken: "G", line: 2, staffNumber: 1),
        origin: GrandStaffMeterInk.inlineStart(clef: "G"), barlineExtent: nil)
    near(GrandStaffMeterInk.inlineStart(clef: "G", keyAdvance: key.advance),
        -1 + 1.7 + 3 * 0.78 + 0.3 + 2 * 0.78 + 0.4)
}
