import CoreGraphics
import MusicCore
import Testing
@testable import PianoNotation

@Test func combinedEngravingPreferencesRemainScoreLocal() {
    let ordinary = GrandStaffEngravingMetrics()
    let styled = GrandStaffEngravingMetrics(defaults: .init(
        lineWidths: ["staff": 0.21, "stem": 0.19, "beam": 0.65, "wedge": 0.26],
        noteSizes: ["cue": 0.8, "grace": 0.6, "grace-cue": 0.4, "large": 1.4],
        distances: ["beam": 0.3],
        glyphs: ["quarter-rest": "restQuarterZ", "f-clef": "fClefFrench"],
        wordFont: ["font-family": "Georgia", "font-style": "italic", "font-size": "12"]))
    #expect(styled.staffLineThickness == 0.21)
    #expect(styled.stemThickness == 0.19)
    #expect(abs(styled.beamSpacing - 0.95) < 0.000001)
    #expect(styled.hairpinThickness == 0.26)
    #expect(styled.glyphScale(size: .cue) == 0.8)
    #expect(styled.glyphScale(size: .grace) == 0.6)
    #expect(styled.glyphScale(size: .graceCue) == 0.4)
    #expect(styled.glyphScale(size: .large) == 1.4)
    #expect(styled.glyphScale(size: .full) == 1)
    #expect(styled.glyph(for: .restQuarter) == .restQuarterZ)
    #expect(styled.glyph(for: .fClef) == .fClefFrench)
    #expect(styled.wordAttributes(["font-style": "normal"]) == [
        "font-family": "Georgia", "font-style": "normal", "font-size": "12"])
    #expect(ordinary.staffLineThickness == 0.13)
    #expect(ordinary.glyphScale(size: .grace) == 0.7)
    #expect(ordinary.glyph(for: .restQuarter) == .restQuarter)
    #expect(ordinary.wordAttributes([:]).isEmpty)
}

@Test func invalidEngravingPreferencesDoNotReplaceMusicalIdentity() {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(
        lineWidths: ["staff": -.infinity], noteSizes: ["grace": .nan],
        distances: ["beam": -1], glyphs: ["quarter-rest": "fClef", "f-clef": "unknown"]))
    #expect(metrics.staffLineThickness == 0.13)
    #expect(metrics.glyphScale(size: .grace) == 0.7)
    #expect(metrics.beamSpacing == 0.75)
    #expect(metrics.glyph(for: .restQuarter) == .restQuarter)
    #expect(metrics.glyph(for: .fClef) == .fClef)
}

@Test func writtenCurveThicknessHasIndependentMiddleAndTip() {
    let start = CGPoint(x: 0, y: 0)
    let end = CGPoint(x: 10, y: 0)
    let geometry = GrandStaffCurveGeometry(start: start, end: end,
        startControl: nil, endControl: nil, isAbove: true, height: 0, spacing: 1)
    let points = [start, CGPoint(x: 5, y: 0), end]
    let ink = geometry.outline(points: points, tip: 0.2, middle: 0.6,
        leadingContinuation: false, trailingContinuation: false)
    #expect(ink.contains(CGPoint(x: 5, y: 0.25)))
    #expect(!ink.contains(CGPoint(x: 0.1, y: 0.25)))
    #expect(abs(ink.boundingBoxOfPath.height - 0.6) < 0.000001)
}

@Test func writtenOctaveAlternatesUseRealInkAndRejectIncompatibleGlyphs() throws {
    let cases: [(Int, ScoreWrittenPointMark.OctaveDirection, [GrandStaffGlyphToken])] = [
        (8, .down, [.ottavaAlta, .ottava]),
        (8, .up, [.ottavaBassaVb, .ottavaBassa, .ottavaBassaBa, .octaveBassa, .ottava]),
        (15, .down, [.quindicesimaAlta, .quindicesima, .sedicesimaAlta, .sedicesima]),
        (15, .up, [.quindicesimaBassaMb, .quindicesimaBassa, .quindicesima, .sedicesimaBassaMb, .sedicesimaBassa, .sedicesima]),
        (22, .down, [.ventiduesimaAlta, .ventiduesima, .ventiquattresimaAlta, .ventiquattresima]),
        (22, .up, [.ventiduesimaBassaMb, .ventiduesimaBassa, .ventiduesima, .ventiquattresimaBassaMb, .ventiquattresimaBassa, .ventiquattresima])
    ]
    func source(_ run: ScoreWrittenPointMark.Run) -> ScoreWrittenPointMark {
        .init(owner: .direction(.init(sourceID: .init(partID: "P1", sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1", sourceOrdinal: 0), occurrenceIndex: 0)),
            sourceElementOrdinal: 0, horizontalOriginTick: 0, attributes: [:], runs: [run])
    }
    for (size, direction, alternatives) in cases {
        for continuation in [false, true] {
            let family = "octave-shift-\(continuation ? "continue" : direction.rawValue)-\(size)"
            let mark = source(.octaveShift(size: size, direction: direction, continuation: continuation))
            let ordinary = GrandStaffEngravingMetrics()
            let invalid = GrandStaffEngravingMetrics(defaults: .init(glyphs: [family: "fClef"]))
            #expect(invalid.octaveGlyph(size: size, direction: direction, continuation: continuation) ==
                ordinary.octaveGlyph(size: size, direction: direction, continuation: continuation))
            for token in alternatives {
                let styled = GrandStaffEngravingMetrics(defaults: .init(glyphs: [family: token.rawValue]))
                #expect(styled.octaveGlyph(size: size, direction: direction, continuation: continuation) == token)
                let ink = try #require(GrandStaffPointInk.make(source: mark, kind: .symbol, metrics: styled))
                let literal = try #require(GrandStaffPointInk.make(source: source(.symbol(token.rawValue)), kind: .symbol))
                #expect(ink.path == literal.path)
                #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
            }
        }
    }
}


@Test func writtenTextFontFallbackAndPhysicalScaleShareOneMeasurement() {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(wordFont: [
        "font-family": "MissingFontForNotationTest, Menlo", "font-size": "18",
        "font-style": "italic", "font-weight": "bold"
    ]), millimeters: 7, tenths: 40)
    let doubled = GrandStaffEngravingMetrics(defaults: metrics.defaults, millimeters: 14, tenths: 40)
    let text = "Allegro 123"
    let inherited = GrandStaffWrittenTextInk.measure(text, attributes: [:], metrics: metrics)
    let local = GrandStaffWrittenTextInk.measure(text, attributes: ["font-family": "Menlo"], metrics: metrics)
    #expect(inherited.path == local.path)
    #expect(inherited.advance == local.advance)
    let upright = GrandStaffWrittenTextInk.measure(text, attributes: [
        "font-style": "normal", "font-weight": "normal"
    ], metrics: metrics)
    #expect(upright.path != inherited.path)
    let half = GrandStaffWrittenTextInk.measure(text, attributes: [:], metrics: doubled)
    #expect(abs(inherited.advance / half.advance - 2) < 1e-6)
    #expect(abs(inherited.path.boundingBoxOfPath.height / half.path.boundingBoxOfPath.height - 2) < 1e-6)
    for (size, ratio) in [("xx-small", 0.6), ("x-small", 0.75), ("small", 0.85), ("medium", 1.0),
                          ("large", 1.2), ("x-large", 1.44), ("xx-large", 1.73)] {
        #expect(metrics.wordFontRatio(size, referenceEmStaffSpaces: 0.92) == ratio)
    }
    for size in ["", "-3", "0", "nan", "inf", "invalid"] {
        #expect(metrics.wordFontRatio(size, referenceEmStaffSpaces: 0.92) == 1)
    }
    let glyph = GrandStaffGlyphToken.dynamicForte.glyph
    let plainMusic = GrandStaffWrittenTextInk.measure(glyph, attributes: [:], musicFont: true)
    let styledMusic = GrandStaffWrittenTextInk.measure(glyph, attributes: [:], musicFont: true, metrics: metrics)
    #expect(plainMusic.path == styledMusic.path)
    #expect(plainMusic.advance == styledMusic.advance)
}
