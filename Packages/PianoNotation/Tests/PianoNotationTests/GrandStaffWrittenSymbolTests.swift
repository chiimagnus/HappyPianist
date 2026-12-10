import MusicCore
@testable import PianoNotation
import Testing

@Test func allExplicitAccidentalSymbolsHaveDistinctMeasuredGlyphs() {
    // Ordered illustrated MusicXML 4.0 accidental-value table, excluding other.
    let tokens = [
        "sharp", "natural", "flat", "double-sharp", "sharp-sharp", "flat-flat",
        "natural-sharp", "natural-flat", "quarter-flat", "quarter-sharp",
        "three-quarters-flat", "three-quarters-sharp", "sharp-down", "sharp-up",
        "natural-down", "natural-up", "flat-down", "flat-up",
        "double-sharp-down", "double-sharp-up", "flat-flat-down", "flat-flat-up",
        "arrow-down", "arrow-up", "triple-sharp", "triple-flat",
        "slash-quarter-sharp", "slash-sharp", "slash-flat", "double-slash-flat",
        "sharp-1", "sharp-2", "sharp-3", "sharp-5", "flat-1", "flat-2", "flat-3", "flat-4",
        "sori", "koron",
    ]
    let codePoints: [UInt32] = [
        0xE262, 0xE261, 0xE260, 0xE263, 0xE269, 0xE264,
        0xE268, 0xE267, 0xE280, 0xE282, 0xE281, 0xE283, 0xE275, 0xE274,
        0xE273, 0xE272, 0xE271, 0xE270, 0xE277, 0xE276, 0xE279, 0xE278,
        0xE27B, 0xE27A, 0xE265, 0xE266, 0xE446, 0xE447, 0xE442, 0xE440,
        0xE450, 0xE451, 0xE452, 0xE453, 0xE454, 0xE455, 0xE456, 0xE457, 0xE461, 0xE460,
    ]
    let glyphs = tokens.compactMap { ScoreAccidentalKind(sourceToken: $0, alter: 0).glyphToken }
    #expect(glyphs.map(\.smuflCodePoint) == codePoints)
    #expect(Set(glyphs).count == tokens.count)
    #expect(glyphs.allSatisfy { (GrandStaffEngravingMetrics().bounds(for: $0)?.width ?? 0) > 0 })
    #expect(ScoreAccidentalKind(sourceToken: "other", alter: 1).glyphToken == nil)
    #expect(ScoreAccidentalKind(sourceToken: "SHARP", alter: 1).glyphToken == nil)
    #expect(ScoreAccidentalKind(sourceToken: nil, alter: 0.3).glyphToken == nil)
}

@Test(arguments: ScoreNoteType.allCases, ScoreNoteheadShape.allCases)
func explicitNoteheadShapesPreserveEveryWrittenRhythm(type: ScoreNoteType, shape: ScoreNoteheadShape) throws {
    let fillVariants: [Bool?] = [nil, true, false]
    for filled in fillVariants {
        let ink = try #require(type.noteheadInk(sourceToken: shape.rawValue, filled: filled))
        #expect(ink.baseBounds(metrics: GrandStaffEngravingMetrics(), staffStep: 0, noteSize: .full) != nil)
        if shape == .none {
            #expect(ink == .glyph(.noteheadNull))
        } else if shape != .normal {
            #expect(ink != .glyph(type.grandStaffNoteheadGlyphToken))
        }
    }
    #expect(type.noteheadInk(sourceToken: "unrecognized", filled: nil) == nil)
}

@Test func explicitFillAndWrittenNoteheadDurationVariantsRemainDistinct() {
    #expect(ScoreNoteType.quarter.noteheadInk(sourceToken: "diamond", filled: nil) == .glyph(.noteheadDiamondBlack))
    #expect(ScoreNoteType.half.noteheadInk(sourceToken: "diamond", filled: nil) == .glyph(.noteheadDiamondHalf))
    #expect(ScoreNoteType.whole.noteheadInk(sourceToken: "diamond", filled: nil) == .glyph(.noteheadDiamondWhole))
    #expect(ScoreNoteType.breve.noteheadInk(sourceToken: "diamond", filled: nil) == .glyph(.noteheadDiamondDoubleWhole))
    #expect(ScoreNoteType.quarter.noteheadInk(sourceToken: "diamond", filled: false) == .glyph(.noteheadDiamondHalf))
    #expect(ScoreNoteType.half.noteheadInk(sourceToken: "diamond", filled: true) == .glyph(.noteheadDiamondBlack))
    #expect(ScoreNoteType.whole.noteheadInk(sourceToken: "normal", filled: true) == .glyph(.noteheadWholeFilled))
}

@Test func primitiveHeadBoundsAndFillFollowWrittenRhythm() throws {
    let metrics = GrandStaffEngravingMetrics()
    for type in ScoreNoteType.allCases {
        let hollow = [ScoreNoteType.maxima, .long, .breve, .whole, .half].contains(type)
        for (shape, expected) in [("rectangle", GrandStaffNoteheadInk.rectangle(filled: !hollow)),
                                  ("cluster", GrandStaffNoteheadInk.cluster(filled: !hollow))] {
            let ink = try #require(type.noteheadInk(sourceToken: shape, filled: nil))
            #expect(ink == expected)
            #expect(type.noteheadInk(sourceToken: shape, filled: true) != type.noteheadInk(sourceToken: shape, filled: false))
            let base = try #require(ink.baseBounds(metrics: metrics, staffStep: 0, noteSize: .full))
            let enclosed = try #require(ink.bounds(metrics: metrics, staffStep: 0, noteSize: .full,
                enclosures: [.noteheadParentheses]))
            #expect(base.width == metrics.noteheadColumnWidth)
            #expect(base.height > 0)
            #expect(enclosed.width > base.width)
        }
    }
    for size in ScoreNoteSize.allCases {
        let span = GrandStaffNoteheadInk.ClusterSpan(ownerID: "owner", minimumStaffStep: -4, maximumStaffStep: 8)
        let ink = GrandStaffNoteheadInk.cluster(filled: false, span: span)
        let bounds = try #require(ink.baseBounds(metrics: metrics, staffStep: -4, noteSize: size))
        #expect(abs(bounds.height * metrics.glyphScale(size: size) - (6 + 1.5 * metrics.glyphScale(size: size))) < 0.000001)
    }
}

@Test func enclosedSymbolsUseSameBoundsForPlacementAndInk() throws {
    let metrics = GrandStaffEngravingMetrics()
    let fixtures: [(GrandStaffGlyphToken, [GrandStaffGlyphEnclosure])] = [
        (.noteheadDiamondBlack, [.noteheadParentheses]),
        (.accidentalSharp, [.accidentalParentheses]),
        (.accidentalTripleFlat, [.accidentalBrackets]),
        (.accidentalQuarterToneSharpStein, [.accidentalParentheses, .accidentalBrackets]),
    ]
    for (token, enclosures) in fixtures {
        let glyph = try #require(metrics.enclosedGlyph(token, enclosures: enclosures))
        let base = try #require(metrics.bounds(for: token))
        #expect(glyph.components.count == 1 + 2 * enclosures.count)
        #expect(glyph.bounds.width > base.width)
        #expect(glyph.bounds.minX < base.minX && glyph.bounds.maxX > base.maxX)
        #expect(glyph.bounds == metrics.bounds(for: token, enclosures: enclosures))
        for component in glyph.components {
            let bounds = try #require(metrics.bounds(for: component.token))
            #expect(component.x + bounds.minX * component.scale >= glyph.bounds.minX - 0.00001)
            #expect(component.x + bounds.maxX * component.scale <= glyph.bounds.maxX + 0.00001)
            #expect(component.y + bounds.minY * component.scale >= glyph.bounds.minY - 0.00001)
            #expect(component.y + bounds.maxY * component.scale <= glyph.bounds.maxY + 0.00001)
        }
    }
}

@Test func namedClustersUseCanonicalGlyphsAndMeasuredCompositeSpans() throws {
    let metrics = GrandStaffEngravingMetrics()
    let names = ScoreNamedClusterGlyph.allCases
    #expect(names.count == 40)
    for (index, name) in names.enumerated() {
        let token = try #require(name.glyphToken)
        #expect(token.smuflCodePoint == UInt32(0xE120 + index))
        let measured = try #require(metrics.bounds(for: token))
        #expect(measured.width > 0 && measured.height > 0)
        for type in ScoreNoteType.allCases {
            for filled: Bool? in [nil, false, true] {
                #expect(type.noteheadInk(sourceToken: "other", filled: filled, smuflName: name.rawValue) == .namedCluster(name))
            }
        }
        let ink = GrandStaffNoteheadInk.namedCluster(name)
        let bounds = try #require(ink.baseBounds(metrics: metrics, staffStep: 0, noteSize: .full))
        if case .primitive = name.kind {
            #expect(bounds.width == measured.width && bounds.height == 1)
        } else {
            #expect(bounds == measured)
        }
    }
    for name in names {
        guard case .component(_, .bottom) = name.kind else { continue }
        for noteSize in ScoreNoteSize.allCases {
            for steps in [3, 4, 7, 14] {
                let scale = metrics.glyphScale(size: noteSize)
                let span = GrandStaffNoteheadInk.ClusterSpan(ownerID: "owner", minimumStaffStep: -2, maximumStaffStep: -2 + steps)
                let assembly = try #require(name.assembly(span: span, staffStep: -2, noteSize: noteSize, metrics: metrics))
                #expect(assembly.components.first?.token == name.glyphToken)
                #expect(assembly.components.first?.y == 0)
                let last = try #require(assembly.components.last)
                #expect(abs(last.y * scale - Double(steps) / 2) < 0.000001)
                #expect(assembly.components.count >= 3)
                for (a, b) in zip(assembly.components, assembly.components.dropFirst()) {
                    #expect(b.y - a.y <= 0.500001)
                    let aBounds = try #require(metrics.bounds(for: a.token))
                    let bBounds = try #require(metrics.bounds(for: b.token))
                    #expect(a.y + aBounds.maxY >= b.y + bBounds.minY)
                }
                let member = try #require(name.assembly(span: span, staffStep: -2 + steps, noteSize: noteSize, metrics: metrics))
                #expect(abs(member.bounds.minY * scale + Double(steps) / 2 - assembly.bounds.minY * scale) < 0.000001)
                #expect(abs(member.bounds.maxY * scale + Double(steps) / 2 - assembly.bounds.maxY * scale) < 0.000001)
            }
        }
    }
}

@Test func canonicalNamedHeadsUseExactMeasuredGlyphsAcrossRhythmAndFill() throws {
    let metrics = GrandStaffEngravingMetrics()
    var codepoints: Set<UInt32> = []
    for name in ScoreNamedNoteheadGlyph.allCases {
        let glyph = try #require(GrandStaffGlyphToken(rawValue: name.rawValue))
        #expect(codepoints.insert(glyph.smuflCodePoint).inserted)
        let bounds = try #require(metrics.bounds(for: glyph))
        #expect(bounds.minX.isFinite && bounds.maxX.isFinite && bounds.minY.isFinite && bounds.maxY.isFinite)
        if glyph != .noteheadNull {
            #expect(bounds.width > 0 && bounds.height > 0)
        }
        for type in ScoreNoteType.allCases {
            for filled: Bool? in [nil, false, true] {
                #expect(type.noteheadInk(sourceToken: "other", filled: filled, smuflName: name.rawValue) == .glyph(glyph))
            }
        }
    }
    #expect(codepoints.count == 158)
    #expect(ScoreNoteType.quarter.noteheadInk(sourceToken: "diamond", filled: true, smuflName: "noteheadDiamondWhiteWide") == .glyph(.noteheadDiamondWhiteWide))
    #expect(ScoreNoteType.quarter.noteheadInk(sourceToken: "normal", filled: nil, smuflName: "gClef") == nil)
}
