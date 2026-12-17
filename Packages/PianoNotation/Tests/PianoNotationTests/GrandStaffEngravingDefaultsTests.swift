import CoreGraphics
import MusicCore
import Testing
@testable import PianoNotation

@Test func combinedEngravingPreferencesRemainScoreLocal() {
    let ordinary = GrandStaffEngravingMetrics()
    let styled = GrandStaffEngravingMetrics(defaults: .init(
        lineWidths: [.staff: 0.21, .stem: 0.19, .beam: 0.65, .wedge: 0.26],
        noteSizes: [.cue: 0.8, .grace: 0.6, .graceCue: 0.4, .large: 1.4],
        distances: [.beam: 0.3],
        glyphs: [.quarterRest: "restQuarterZ", .fClef: "fClefFrench"],
        wordFont: .init(fontFamilies: ["Georgia"], fontSize: .points(12), fontStyle: .italic)))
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
    #expect(styled.wordAttributes(.init(fontStyle: .normal)) ==
        .init(fontFamilies: ["Georgia"], fontSize: .points(12), fontStyle: .normal))
    #expect(ordinary.staffLineThickness == 0.13)
    #expect(ordinary.glyphScale(size: .grace) == 0.7)
    #expect(ordinary.glyph(for: .restQuarter) == .restQuarter)
    #expect(ordinary.wordAttributes(.init()) == .init())
}

@Test func invalidEngravingPreferencesDoNotReplaceMusicalIdentity() {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(
        lineWidths: [.staff: -.infinity], noteSizes: [.grace: .nan],
        distances: [.beam: -1], glyphs: [.quarterRest: "fClef", .fClef: "unknown"]))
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
            sourceElementOrdinal: 0, horizontalOriginTick: 0, style: .init(), runs: [run])
    }
    for (size, direction, alternatives) in cases {
        for continuation in [false, true] {
            let family: ScoreEngravingDefaults.GlyphRole = continuation
                ? .octaveContinuation(size: size) : .octave(size: size, direction: direction)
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


@Test func writtenTextExplicitTraitsCanClearNamedFaceTraitsIndependently() {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(wordFont: .init(
        fontFamilies: ["MissingFontForNotationTest", "Helvetica-BoldOblique"])))
    let cases: [(ScoreFontStyle?, ScoreFontWeight?, String)] = [
        (nil, nil, "Helvetica-BoldOblique"), (.normal, nil, "Helvetica-Bold"),
        (nil, .normal, "Helvetica-Oblique"), (.normal, .normal, "Helvetica"),
        (.italic, .normal, "Helvetica-Oblique"), (.normal, .bold, "Helvetica-Bold"),
        (.italic, .bold, "Helvetica-BoldOblique")
    ]
    for (style, weight, face) in cases {
        let actual = GrandStaffWrittenTextInk.measure("Allegro 123", attributes: .init(
            fontStyle: style, fontWeight: weight), metrics: metrics)
        let expected = GrandStaffWrittenTextInk.measure("Allegro 123", attributes: .init(fontFamilies: [face]))
        #expect(actual == expected, "Expected \(face)")
    }
}

@Test func writtenTextUsesOrderedFamiliesForMissingGlyphs() {
    func ink(_ text: String, _ families: [String]) -> GrandStaffWrittenTextInk {
        GrandStaffWrittenTextInk.measure(text, attributes: .init(fontFamilies: families))
    }
    let first = "ZapfDingbatsITC"
    let ordered = [first, "MissingFontForNotationTest", "Menlo", "Times New Roman"]
    #expect(ink("123", ordered) == ink("123", ["Menlo"]))
    #expect(ink("123", ordered) != ink("123", ["Times New Roman"]))
    #expect(ink("✂", ordered) == ink("✂", [first]))
    #expect(ink("✂123", ordered) != ink("✂123", [first, "Times New Roman", "Menlo"]))
    #expect(ink("✂123", ordered) != ink("✂123", ["Menlo"]))
}

@Test func writtenTextAcceptsFullFaceNamesWithoutAcceptingMissingFonts() {
    func ink(_ families: [String]) -> GrandStaffWrittenTextInk {
        GrandStaffWrittenTextInk.measure("Allegro 123", attributes: .init(fontFamilies: families))
    }
    #expect(ink(["Helvetica Bold Oblique", "Menlo"]) == ink(["Helvetica-BoldOblique"]))
    #expect(ink(["mEnLo BoLd iTaLiC", "Helvetica"]) == ink(["Menlo-BoldItalic"]))
    #expect(ink(["ヒラギノ角ゴシック W3", "Menlo"]) == ink(["HiraginoSans-W3"]))
    #expect(ink(["ZapfDingbatsITC", "Times New Roman Bold", "Menlo"])
        == ink(["ZapfDingbatsITC", "TimesNewRomanPS-BoldMT", "Menlo"]))
    #expect(ink(["MissingFontForNotationTest", "Menlo"]) == ink(["Menlo"]))
}

@Test func writtenTextUsesAllGenericTextClassesInCascadeOrder() {
    func ink(_ text: String, _ families: [String]?, language: String = "en") -> GrandStaffWrittenTextInk {
        GrandStaffWrittenTextInk.measure(text, attributes: .init(fontFamilies: families, language: language))
    }
    let cases: [(String, String)] = [
        ("serif", "Times New Roman"), ("sans-serif", "Helvetica"), ("monospace", "Menlo"),
        ("cursive", "Snell Roundhand"), ("fantasy", "Chalkduster")
    ]
    for (generic, face) in cases {
        let alternate = generic == "monospace" ? "Helvetica" : "Menlo"
        let missing = "MissingFontForNotationTest"
        #expect(ink("Allegro 123", [missing, generic, alternate]) == ink("Allegro 123", [face, alternate]), "\(generic)")
        #expect(ink("Allegro 123", [generic, alternate]) != ink("Allegro 123", [alternate]), "\(generic)")
        let primary = "ZapfDingbatsITC"
        #expect(ink("123", [primary, generic, alternate]) == ink("123", [primary, face, alternate]), "\(generic)")
        #expect(ink("123", [primary, generic, alternate]) != ink("123", [primary, alternate, generic]), "\(generic)")
    }
    for language in ["en", "ja", "ar"] {
        let system = ink("123", nil, language: language)
        #expect(ink("123", ["TEXT", "Menlo"], language: language) == system)
        #expect(ink("123", ["ZapfDingbatsITC", "text", "Menlo"], language: language) == system)
        #expect(ink("123", ["music", "engraved", "handwritten", "Menlo"], language: language)
            == ink("123", ["Menlo"], language: language))
    }
}

@Test func writtenTextFontFallbackAndPhysicalScaleShareOneMeasurement() {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(wordFont: .init(fontFamilies: ["MissingFontForNotationTest", "Menlo"], fontSize: .points(18),
        fontStyle: .italic, fontWeight: .bold)), millimeters: 7, tenths: 40)
    let doubled = GrandStaffEngravingMetrics(defaults: metrics.defaults, millimeters: 14, tenths: 40)
    let text = "Allegro 123"
    let inherited = GrandStaffWrittenTextInk.measure(text, attributes: .init(), metrics: metrics)
    let local = GrandStaffWrittenTextInk.measure(text, attributes: .init(fontFamilies: ["Menlo"]), metrics: metrics)
    #expect(inherited.path == local.path)
    #expect(inherited.advance == local.advance)
    let upright = GrandStaffWrittenTextInk.measure(text, attributes: .init(fontStyle: .normal, fontWeight: .normal), metrics: metrics)
    #expect(upright.path != inherited.path)
    let half = GrandStaffWrittenTextInk.measure(text, attributes: .init(), metrics: doubled)
    #expect(abs(inherited.advance / half.advance - 2) < 1e-6)
    #expect(abs(inherited.path.boundingBoxOfPath.height / half.path.boundingBoxOfPath.height - 2) < 1e-6)
    let relativeSizes: [(ScoreFontSize.Relative, Double)] = [
        (.xxSmall, 0.6), (.xSmall, 0.75), (.small, 0.85), (.medium, 1.0),
        (.large, 1.2), (.xLarge, 1.44), (.xxLarge, 1.73)
    ]
    for (size, ratio) in relativeSizes {
        #expect(metrics.wordFontRatio(.relative(size), referenceEmStaffSpaces: 0.92) == ratio)
    }
    for size: ScoreFontSize? in [nil, .points(-3), .points(.nan), .points(.infinity)] {
        #expect(metrics.wordFontRatio(size, referenceEmStaffSpaces: 0.92) == 1)
    }
    #expect(metrics.wordFontRatio(.points(0), referenceEmStaffSpaces: 0.92) == 0)
    let glyph = GrandStaffGlyphToken.dynamicForte.glyph
    let plainMusic = GrandStaffWrittenTextInk.measure(glyph, attributes: .init(), musicFont: true)
    let styledMusic = GrandStaffWrittenTextInk.measure(glyph, attributes: .init(), musicFont: true, metrics: metrics)
    #expect(plainMusic.path == styledMusic.path)
    #expect(plainMusic.advance == styledMusic.advance)
}

@Test func explicitUnsupportedTextStyleClearsInheritedAppearance() {
    let metrics = GrandStaffEngravingMetrics(defaults: .init(wordFont: .init(
        color: 0xFF102030, fontSize: .points(18), fontStyle: .italic, fontWeight: .bold)))
    let reset = ScoreWrittenStyle(declaredFields: [.color, .fontSize, .fontStyle, .fontWeight])
    let merged = metrics.wordAttributes(reset)
    #expect(merged.color == nil && merged.fontSize == nil)
    #expect(merged.fontStyle == nil && merged.fontWeight == nil)
    let text = "Allegro 123"
    let resetInk = GrandStaffWrittenTextInk.measure(text, attributes: reset, metrics: metrics)
    let plainInk = GrandStaffWrittenTextInk.measure(text, attributes: .init())
    let inheritedInk = GrandStaffWrittenTextInk.measure(text, attributes: .init(), metrics: metrics)
    #expect(resetInk.path == plainInk.path && resetInk.advance == plainInk.advance)
    #expect(resetInk.path != inheritedInk.path)
}
