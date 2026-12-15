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
        let path = GrandStaffWrittenTextInk.measure(token.glyph, attributes: .init(),
            musicFont: true, referenceEmStaffSpaces: 4).path
        let box = path.boundingBoxOfPath
        var transform = CGAffineTransform(translationX: -box.minX, y: -box.midY)
        return try #require(path.copy(using: &transform))
    }
    let common = try ink(.init(beats: 4, beatType: 4, symbol: .common))
    let cut = try ink(.init(beats: 2, beatType: 2, symbol: .cut))
    let single = try ink(.init(beats: 3, beatType: 4, symbol: .singleNumber))
    #expect(common.path == (try canonical(.timeSignatureCommon)))
    #expect(cut.path == (try canonical(.timeSignatureCutCommon)))
    #expect(single.path == (try canonical(.timeSignature3)))
    #expect(common.path != cut.path)
    let ordinary = try ink(.init(beats: 5, beatType: 8))
    let additive = try ink(.init(components: [.init(beatGroups: [3, 2], beatType: 8)],
        symbol: nil, isSenzaMisura: false, approximation: nil))
    let composite = try ink(.init(components: [.init(beatGroups: [3], beatType: 8),
        .init(beatGroups: [2], beatType: 4)], symbol: nil, isSenzaMisura: false, approximation: nil))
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
        let writtenNote = try ink(.init(beats: 3, beatType: denominator, symbol: .note))
        let fraction = try ink(.init(beats: 3, beatType: denominator))
        #expect(writtenNote.path != fraction.path)
        #expect(writtenNote.path.boundingBoxOfPath.minY < -1)
        let dotted = try ink(.init(beats: 6, beatType: denominator * 2, symbol: .dottedNote))
        #expect(dotted.path != (try ink(.init(beats: 6, beatType: denominator * 2))).path)
        #expect(dotted.path != (try ink(.init(beats: 2, beatType: denominator, symbol: .note))).path)
    }
}

@Test
func meterAppearanceUsesMeasuredSeparatorsAndAlternatesWithoutChangingPrimaryRhythm() throws {
    try PianoNotationFont.register()
    let components = [ScoreMeter.Component(beatGroups: [3], beatType: 4)]
    func meter(separator: ScoreMeter.Separator? = nil, printObject: Bool = true,
               alternate: ScoreMeter.Interchangeable? = nil) -> ScoreMeter {
        .init(components: components, symbol: nil, isSenzaMisura: false,
            approximation: nil, separator: separator, isPrintObjectVisible: printObject, interchangeable: alternate)
    }
    let ordinary = try #require(GrandStaffMeterInk.make(meter()))
    let none = try #require(GrandStaffMeterInk.make(meter(separator: ScoreMeter.Separator.none)))
    #expect(ordinary.path == none.path)
    #expect(GrandStaffMeterInk.make(meter(printObject: false)) == nil)
    #expect(meter(printObject: false).totalBeats == 3)
    let blank = ScoreMeter(components: [], symbol: .common, isSenzaMisura: true,
        approximation: nil, senzaMisuraText: "")
    #expect(GrandStaffMeterInk.make(blank) == nil)
    let x = ScoreMeter(components: [], symbol: .common, isSenzaMisura: true,
        approximation: nil, senzaMisuraText: "X")
    let literal = GrandStaffWrittenTextInk.measure("X", attributes: .init(), referenceEmStaffSpaces: 2).path
    let bounds = literal.boundingBoxOfPath
    var centered = CGAffineTransform(translationX: -bounds.minX, y: -bounds.midY)
    #expect(GrandStaffMeterInk.make(x)?.path == literal.copy(using: &centered))
    let separators = try [ScoreMeter.Separator.horizontal, .diagonal, .vertical, .adjacent].map {
        try #require(GrandStaffMeterInk.make(meter(separator: $0)))
    }
    for (index, ink) in separators.enumerated() {
        #expect(ink.path != ordinary.path)
        #expect(abs(ink.path.boundingBoxOfPath.width - ink.width) < 1e-8)
        #expect(separators.prefix(index).allSatisfy { $0.path != ink.path })
    }
    var previous: [CGPath] = []
    for relation: ScoreMeter.Relation in [.parentheses, .bracket, .equals, .slash, .space, .hyphen] {
        let alternate = ScoreMeter.Interchangeable(components: [.init(beatGroups: [6], beatType: 8)],
            symbol: .dottedNote, separator: .vertical, relation: relation)
        let written = meter(separator: .horizontal, alternate: alternate)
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
    func meter(_ attributes: ScoreWrittenStyle = .init(), text: String? = nil) -> ScoreMeter {
        .init(components: text == nil ? [.init(beatGroups: [3], beatType: 4)] : [],
            symbol: nil, isSenzaMisura: text != nil, approximation: nil, senzaMisuraText: text,
            interchangeable: text == nil ? .init(components: [.init(beatGroups: [6], beatType: 8)],
                symbol: .dottedNote, separator: .vertical, relation: .parentheses) : nil,
            style: attributes)
    }
    let original = try #require(GrandStaffMeterInk.make(meter()))
    let sizes: [(ScoreFontSize?, Double)] = [(.relative(.xxSmall), 0.6), (.relative(.xSmall), 0.75), (.relative(.small), 0.85),
        (.relative(.medium), 1), (.relative(.large), 1.2), (.relative(.xLarge), 1.44), (.relative(.xxLarge), 1.73),
        (.points(9), 1), (.points(18), 2), (.points(4.5), 0.5), (.points(0), 1), (.points(-3), 1), (.points(.nan), 1), (nil, 1)]
    for (token, ratio) in sizes {
        let styled = try #require(GrandStaffMeterInk.make(meter(.init(fontSize: token))))
        #expect(abs(styled.width - original.width * ratio) < 1e-8)
        #expect(abs(styled.path.boundingBoxOfPath.height - original.path.boundingBoxOfPath.height * ratio) < 1e-8)
    }
    for color: UInt32? in [0xFFFF0000, 0x800000FF, 0x00FF0000, nil] {
        #expect(GrandStaffMeterInk.make(meter(.init(color: color)))?.path == original.path)
    }
    let text = try #require(GrandStaffMeterInk.make(meter(text: "libero")))
    for attributes: ScoreWrittenStyle in [.init(fontFamilies: ["Menlo"]), .init(fontStyle: .italic), .init(fontWeight: .bold)] {
        let written = try #require(GrandStaffMeterInk.make(meter(attributes, text: "libero")))
        #expect(written.path != text.path)
    }
    let scaledText = try #require(GrandStaffMeterInk.make(meter(.init(fontSize: .points(18)), text: "libero")))
    #expect(abs(scaledText.width - text.width * 2) < 1e-8)
}

@Test
func meterWrittenAnchorsUseGlobalTenthsIndependentlyOfGlyphAndInlineScale() throws {
    try PianoNotationFont.register()
    func meter(_ attributes: ScoreWrittenStyle = .init(), text: String? = nil) -> ScoreMeter {
        .init(components: text == nil ? [.init(beatGroups: [3], beatType: 4)] : [],
            symbol: nil, isSenzaMisura: text != nil, approximation: nil,
            senzaMisuraText: text, style: attributes)
    }
    func near(_ actual: Double, _ expected: Double) {
        #expect(abs(actual - expected) < 1e-8)
    }
    for inline in [1.0, GrandStaffMeterInk.inlineScale] {
        for size: ScoreFontSize in [.relative(.xSmall), .points(9), .points(18)] {
            let ink = try #require(GrandStaffMeterInk.make(meter(.init(fontSize: size))))
            let normal = try #require(ink.placed(.init(), automaticX: 3.7, scale: inline))
            let moved = try #require(ink.placed(.init(position: .init(relativeX: 15, relativeY: -10)),
                automaticX: 3.7, scale: inline))
            near(moved.bounds.minX - normal.bounds.minX, 1.5)
            near(moved.bounds.minY - normal.bounds.minY, -1)
            near(moved.bounds.width, normal.bounds.width)
            near(moved.bounds.height, normal.bounds.height)
            let absolute = try #require(ink.placed(.init(position: .init(defaultX: 20, defaultY: -5, relativeX: 5, relativeY: 10), horizontalAlignment: .left, verticalAlignment: .top),
                automaticX: 3.7, scale: inline))
            near(absolute.bounds.minX, 2.5)
            near(absolute.bounds.maxY, 2.5)
            let centered = try #require(ink.placed(.init(position: .init(defaultX: 25, defaultY: 5), horizontalAlignment: .center, verticalAlignment: .middle), automaticX: -2, scale: inline))
            near((centered.bounds.minX + centered.bounds.maxX) / 2, 2.5)
            near((centered.bounds.minY + centered.bounds.maxY) / 2, 2.5)
            let trailing = try #require(ink.placed(.init(position: .init(defaultX: 25, defaultY: 5), horizontalAlignment: .right, verticalAlignment: .bottom), automaticX: 0, scale: inline))
            near(trailing.bounds.maxX, 2.5)
            near(trailing.bounds.minY, 2.5)
            let distant = try #require(ink.placed(.init(position: .init(relativeY: 1_000_000),
                declaredFields: [.defaultX, .relativeX, .defaultY, .horizontalAlignment, .verticalAlignment]),
                automaticX: 3.7, scale: inline))
            near(distant.bounds.minY - normal.bounds.minY, 100_000)
            near(distant.bounds.width, normal.bounds.width)
            near(distant.bounds.height, normal.bounds.height)
            for invalid in [Double.nan, .infinity, -.infinity] {
                #expect(ink.placed(.init(position: .init(relativeY: invalid)),
                    automaticX: 3.7, scale: inline) == normal)
            }
            for finite in [1e20, -1e20, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
                #expect(ink.placed(.init(position: .init(relativeY: finite)),
                    automaticX: 3.7, scale: inline) == nil)
                let cancelled = ink.placed(.init(position: .init(defaultX: finite, defaultY: finite,
                    relativeX: -finite, relativeY: -finite)), automaticX: 3.7, scale: inline)
                #expect(cancelled == ink.placed(.init(position: .init(defaultX: 0, defaultY: 0)),
                    automaticX: 3.7, scale: inline))
            }
        }
        let literal = try #require(GrandStaffMeterInk.make(meter(text: "libero")))
        let baseline = try #require(literal.placed(.init(position: .init(defaultY: 0), verticalAlignment: .baseline),
            automaticX: 0, scale: inline))
        let source = GrandStaffWrittenTextInk.measure("libero", attributes: .init(), referenceEmStaffSpaces: 2)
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
