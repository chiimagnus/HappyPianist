import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

@Test
func glyphCatalogKeepsSupportedSMuFLCodePointsCentralized() {
    let snapshot = GrandStaffGlyphToken.allCases.map {
        "\($0.rawValue)=\(String($0.smuflCodePoint, radix: 16).uppercased())"
    }

    #expect(snapshot == [
        "brace=E000", "gClef=E050", "fClef=E062", "cClef=E05C",
        "mensuralWhiteMaxima=E95C", "mensuralWhiteLonga=E95D", "noteheadDoubleWhole=E0A0",
        "noteheadWhole=E0A2", "noteheadHalf=E0A3", "noteheadBlack=E0A4",
        "flagEighthUp=E240", "flagEighthDown=E241",
        "flagSixteenthUp=E242", "flagSixteenthDown=E243",
        "flagThirtySecondUp=E244", "flagThirtySecondDown=E245",
        "flagSixtyFourthUp=E246", "flagSixtyFourthDown=E247",
        "flagOneHundredTwentyEighthUp=E248", "flagOneHundredTwentyEighthDown=E249",
        "flagTwoHundredFiftySixthUp=E24A", "flagTwoHundredFiftySixthDown=E24B",
        "flagFiveHundredTwelfthUp=E24C", "flagFiveHundredTwelfthDown=E24D",
        "flagOneThousandTwentyFourthUp=E24E", "flagOneThousandTwentyFourthDown=E24F",
        "restMaxima=E4E0", "restLonga=E4E1", "restDoubleWhole=E4E2", "restWhole=E4E3", "restHalf=E4E4", "restQuarter=E4E5",
        "restEighth=E4E6", "restSixteenth=E4E7", "restThirtySecond=E4E8",
        "restSixtyFourth=E4E9", "restOneHundredTwentyEighth=E4EA", "restTwoHundredFiftySixth=E4EB",
        "restFiveHundredTwelfth=E4EC", "restOneThousandTwentyFourth=E4ED",
        "accidentalFlat=E260", "accidentalNatural=E261", "accidentalSharp=E262",
        "accidentalDoubleSharp=E263", "accidentalDoubleFlat=E264", "augmentationDot=E1E7",
        "articulationAccentAbove=E4A0", "articulationStaccatoAbove=E4A2",
        "articulationTenutoAbove=E4A4", "articulationStaccatissimoAbove=E4A6",
        "articulationMarcatoAbove=E4AC",
        "articulationAccentBelow=E4A1",
        "articulationStaccatoBelow=E4A3",
        "articulationTenutoBelow=E4A5",
        "articulationStaccatissimoBelow=E4A7",
        "articulationStaccatissimoStrokeAbove=E4AA",
        "articulationStaccatissimoStrokeBelow=E4AB",
        "articulationMarcatoBelow=E4AD",
        "articulationTenutoStaccatoAbove=E4B2",
        "articulationTenutoStaccatoBelow=E4B3",
        "articulationStressAbove=E4B6",
        "articulationStressBelow=E4B7",
        "articulationUnstressAbove=E4B8",
        "articulationUnstressBelow=E4B9",
        "articulationSoftAccentAbove=ED40",
        "articulationSoftAccentBelow=ED41",
        "breathMarkComma=E4CE",
        "breathMarkTick=E4CF",
        "breathMarkUpbow=E4D0",
        "caesura=E4D1",
        "caesuraThick=E4D2",
        "caesuraShort=E4D3",
        "caesuraCurved=E4D4",
        "breathMarkSalzedo=E4D5",
        "caesuraSingleStroke=F42C",
        "fermataAbove=E4C0", "fermataBelow=E4C1",
        "arpeggiato=E63C", "arpeggiatoUp=E634", "arpeggiatoDown=E635",
        "keyboardPedalPed=E650", "keyboardPedalUp=E655",
        "timeSignature0=E080", "timeSignature1=E081", "timeSignature2=E082",
        "timeSignature3=E083", "timeSignature4=E084", "timeSignature5=E085",
        "timeSignature6=E086", "timeSignature7=E087", "timeSignature8=E088",
        "timeSignature9=E089",
        "noteheadNull=E0A5",
        "noteheadXDoubleWhole=E0A6",
        "noteheadXWhole=E0A7",
        "noteheadXHalf=E0A8",
        "noteheadXBlack=E0A9",
        "noteheadPlusDoubleWhole=E0AC",
        "noteheadPlusWhole=E0AD",
        "noteheadPlusHalf=E0AE",
        "noteheadPlusBlack=E0AF",
        "noteheadCircleXDoubleWhole=E0B0",
        "noteheadCircleXWhole=E0B1",
        "noteheadCircleXHalf=E0B2",
        "noteheadCircleX=E0B3",
        "noteheadSquareWhite=E0B8",
        "noteheadSquareBlack=E0B9",
        "noteheadTriangleUpDoubleWhole=E0BA",
        "noteheadTriangleUpWhole=E0BB",
        "noteheadTriangleUpHalf=E0BC",
        "noteheadTriangleUpBlack=E0BE",
        "noteheadTriangleLeftWhite=E0BF",
        "noteheadTriangleLeftBlack=E0C0",
        "noteheadTriangleDownDoubleWhole=E0C3",
        "noteheadTriangleDownWhole=E0C4",
        "noteheadTriangleDownHalf=E0C5",
        "noteheadTriangleDownBlack=E0C7",
        "noteheadSlashedBlack1=E0CF",
        "noteheadSlashedBlack2=E0D0",
        "noteheadSlashedHalf1=E0D1",
        "noteheadSlashedHalf2=E0D2",
        "noteheadSlashedWhole1=E0D3",
        "noteheadSlashedWhole2=E0D4",
        "noteheadSlashedDoubleWhole1=E0D5",
        "noteheadSlashedDoubleWhole2=E0D6",
        "noteheadDiamondDoubleWhole=E0D7",
        "noteheadDiamondWhole=E0D8",
        "noteheadDiamondHalf=E0D9",
        "noteheadDiamondBlack=E0DB",
        "noteheadCircledBlack=E0E4",
        "noteheadCircledHalf=E0E5",
        "noteheadCircledWhole=E0E6",
        "noteheadCircledDoubleWhole=E0E7",
        "noteheadLargeArrowUpDoubleWhole=E0ED",
        "noteheadLargeArrowUpWhole=E0EE",
        "noteheadLargeArrowUpHalf=E0EF",
        "noteheadLargeArrowUpBlack=E0F0",
        "noteheadLargeArrowDownDoubleWhole=E0F1",
        "noteheadLargeArrowDownWhole=E0F2",
        "noteheadLargeArrowDownHalf=E0F3",
        "noteheadLargeArrowDownBlack=E0F4",
        "noteheadParenthesisLeft=E0F5",
        "noteheadParenthesisRight=E0F6",
        "noteheadWholeFilled=E0FA",
        "noteheadHalfFilled=E0FB",
        "accidentalTripleSharp=E265",
        "accidentalTripleFlat=E266",
        "accidentalNaturalFlat=E267",
        "accidentalNaturalSharp=E268",
        "accidentalSharpSharp=E269",
        "accidentalParensLeft=E26A",
        "accidentalParensRight=E26B",
        "accidentalBracketLeft=E26C",
        "accidentalBracketRight=E26D",
        "accidentalQuarterToneFlatArrowUp=E270",
        "accidentalThreeQuarterTonesFlatArrowDown=E271",
        "accidentalQuarterToneSharpNaturalArrowUp=E272",
        "accidentalQuarterToneFlatNaturalArrowDown=E273",
        "accidentalThreeQuarterTonesSharpArrowUp=E274",
        "accidentalQuarterToneSharpArrowDown=E275",
        "accidentalFiveQuarterTonesSharpArrowUp=E276",
        "accidentalThreeQuarterTonesSharpArrowDown=E277",
        "accidentalThreeQuarterTonesFlatArrowUp=E278",
        "accidentalFiveQuarterTonesFlatArrowDown=E279",
        "accidentalArrowUp=E27A",
        "accidentalArrowDown=E27B",
        "accidentalQuarterToneFlatStein=E280",
        "accidentalThreeQuarterTonesFlatZimmermann=E281",
        "accidentalQuarterToneSharpStein=E282",
        "accidentalThreeQuarterTonesSharpStein=E283",
        "accidentalBuyukMucennebFlat=E440",
        "accidentalBakiyeFlat=E442",
        "accidentalKucukMucennebSharp=E446",
        "accidentalBuyukMucennebSharp=E447",
        "accidental1CommaSharp=E450",
        "accidental2CommaSharp=E451",
        "accidental3CommaSharp=E452",
        "accidental5CommaSharp=E453",
        "accidental1CommaFlat=E454",
        "accidental2CommaFlat=E455",
        "accidental3CommaFlat=E456",
        "accidental4CommaFlat=E457",
        "accidentalKoron=E460",
        "accidentalSori=E461",
        "fermataVeryShortAbove=E4C2",
        "fermataVeryShortBelow=E4C3",
        "fermataShortAbove=E4C4",
        "fermataShortBelow=E4C5",
        "fermataLongAbove=E4C6",
        "fermataLongBelow=E4C7",
        "fermataVeryLongAbove=E4C8",
        "fermataVeryLongBelow=E4C9",
        "fermataLongHenzeAbove=E4CA",
        "fermataLongHenzeBelow=E4CB",
        "fermataShortHenzeAbove=E4CC",
        "fermataShortHenzeBelow=E4CD",
        "curlewSign=E4D6",
        "ornamentTopLeftConvexStroke=E591",
        "ornamentBottomLeftConcaveStroke=E59A",
        "ornamentZigZagLineNoRightEnd=E59D",
        "ornamentZigZagLineWithRightEnd=E59E",
        "ornamentMiddleVerticalStroke=E59F",
        "ornamentTopRightConvexStroke=E5A0",
        "ornamentBottomRightConcaveStroke=E5A7",
        "ornamentTrill=E566",
        "ornamentTurn=E567",
        "ornamentTurnInverted=E568",
        "ornamentTurnSlash=E569",
        "ornamentTurnUp=E56A",
        "ornamentTurnUpS=E56B",
        "ornamentShortTrill=E56C",
        "ornamentMordent=E56D",
        "ornamentTremblement=E56E",
        "ornamentHaydn=E56F",
        "ornamentShake3=E582",
        "ornamentShakeMuffat1=E584",
        "ornamentSchleifer=E587",
        "ornamentPinceCouperin=E588",
        "ornamentTremblementCouperin=E589",
        "ornamentPrecompSlide=E5B0",
        "ornamentPrecompDescendingSlide=E5B1",
        "ornamentPrecompAppoggTrill=E5B2",
        "ornamentPrecompAppoggTrillSuffix=E5B3",
        "ornamentPrecompTurnTrillDAnglebert=E5B4",
        "ornamentPrecompSlideTrillDAnglebert=E5B5",
        "ornamentPrecompSlideTrillMarpurg=E5B6",
        "ornamentPrecompTurnTrillBach=E5B7",
        "ornamentPrecompSlideTrillBach=E5B8",
        "ornamentPrecompSlideTrillMuffat=E5B9",
        "ornamentPrecompSlideTrillSuffixMuffat=E5BA",
        "ornamentPrecompTrillSuffixDandrieu=E5BB",
        "ornamentPrecompPortDeVoixMordent=E5BC",
        "ornamentPrecompTrillWithMordent=E5BD",
        "ornamentPrecompCadence=E5BE",
        "ornamentPrecompCadenceWithTurn=E5BF",
        "ornamentPrecompDoubleCadenceLowerPrefix=E5C0",
        "ornamentPrecompCadenceUpperPrefix=E5C1",
        "ornamentPrecompCadenceUpperPrefixTurn=E5C2",
        "ornamentPrecompDoubleCadenceUpperPrefix=E5C3",
        "ornamentPrecompDoubleCadenceUpperPrefixTurn=E5C4",
        "ornamentPrecompMordentRelease=E5C5",
        "ornamentPrecompMordentUpperPrefix=E5C6",
        "ornamentPrecompInvertedMordentUpperPrefix=E5C7",
        "ornamentPrecompTrillLowerSuffix=E5C8",
        "restDoubleWholeLegerLine=E4F3",
        "restWholeLegerLine=E4F4",
        "restHalfLegerLine=E4F5",
        "graceNoteSlashStemUp=E564",
        "graceNoteSlashStemDown=E565",
        "metNoteDoubleWhole=ECA0",
        "metNoteWhole=ECA2",
        "metNoteHalfUp=ECA3",
        "metNoteQuarterUp=ECA5",
        "metNoteEighthUp=ECA7",
        "metNoteSixteenthUp=ECA9",
        "metNoteThirtySecondUp=ECAB",
        "metNoteSixtyFourthUp=ECAD",
        "metNoteOneHundredTwentyEighthUp=ECAF",
        "metNoteTwoHundredFiftySixthUp=ECB1",
        "metNoteFiveHundredTwelfthUp=ECB3",
        "metNoteOneThousandTwentyFourthUp=ECB5",
        "metAugmentationDot=ECB7",
        "tremolo1=E220",
        "tremolo2=E221",
        "tremolo3=E222",
        "tremolo4=E223",
        "tremolo5=E224",
        "tremoloFingered1=E225",
        "tremoloFingered2=E226",
        "tremoloFingered3=E227",
        "tremoloFingered4=E228",
        "tremoloFingered5=E229",
        "buzzRoll=E22A",
        "pendereckiTremolo=E22B",
        "unmeasuredTremolo=E22C",
        "unmeasuredTremoloSimple=E22D",
        "tremoloDivisiDots2=E22E",
        "tremoloDivisiDots3=E22F",
        "tremoloDivisiDots4=E230",
        "tremoloDivisiDots6=E231",
        "stockhausenTremolo=E232",
        "oneHandedRollStevens=E233",
        "doubleLateralRollStevens=E234",
        "wiggleTrillFastest=EAA0",
        "wiggleTrillFasterStill=EAA1",
        "wiggleTrillFaster=EAA2",
        "wiggleTrillFast=EAA3",
        "wiggleTrill=EAA4",
        "wiggleTrillSlow=EAA5",
        "wiggleTrillSlower=EAA6",
        "wiggleTrillSlowerStill=EAA7",
        "wiggleTrillSlowest=EAA8",
        "wiggleArpeggiatoUp=EAA9",
        "wiggleArpeggiatoDown=EAAA",
        "wiggleArpeggiatoUpSwash=EAAB",
        "wiggleArpeggiatoDownSwash=EAAC",
        "wiggleArpeggiatoUpArrow=EAAD",
        "wiggleArpeggiatoDownArrow=EAAE",
        "wiggleGlissando=EAAF",
        "wiggleVibrato=EAB0",
        "wiggleVibratoWide=EAB1",
        "guitarVibratoStroke=EAB2",
        "guitarWideVibratoStroke=EAB3",
        "wiggleWavyNarrow=EAB4",
        "wiggleWavy=EAB5",
        "wiggleWavyWide=EAB6",
        "wiggleSquareWaveNarrow=EAB7",
        "wiggleSquareWave=EAB8",
        "wiggleSquareWaveWide=EAB9",
        "wiggleSawtoothNarrow=EABA",
        "wiggleSawtooth=EABB",
        "wiggleSawtoothWide=EABC",
        "wiggleGlissandoGroup1=EABD",
        "wiggleGlissandoGroup2=EABE",
        "wiggleGlissandoGroup3=EABF",
        "wiggleCircularConstant=EAC0",
        "wiggleCircularConstantFlipped=EAC1",
        "wiggleCircularConstantLarge=EAC2",
        "wiggleCircularConstantFlippedLarge=EAC3",
        "wiggleCircularStart=EAC4",
        "wiggleCircularLargest=EAC5",
        "wiggleCircularLargerStill=EAC6",
        "wiggleCircularLarger=EAC7",
        "wiggleCircularLarge=EAC8",
        "wiggleCircular=EAC9",
        "wiggleCircularSmall=EACA",
        "wiggleCircularEnd=EACB",
        "wiggleVibratoStart=EACC",
        "wiggleVibratoSmallestFastest=EACD",
        "wiggleVibratoSmallestFasterStill=EACE",
        "wiggleVibratoSmallestFaster=EACF",
        "wiggleVibratoSmallestFast=EAD0",
        "wiggleVibratoSmallestSlow=EAD1",
        "wiggleVibratoSmallestSlower=EAD2",
        "wiggleVibratoSmallestSlowest=EAD3",
        "wiggleVibratoSmallFastest=EAD4",
        "wiggleVibratoSmallFasterStill=EAD5",
        "wiggleVibratoSmallFaster=EAD6",
        "wiggleVibratoSmallFast=EAD7",
        "wiggleVibratoSmallSlow=EAD8",
        "wiggleVibratoSmallSlower=EAD9",
        "wiggleVibratoSmallSlowest=EADA",
        "wiggleVibratoMediumFastest=EADB",
        "wiggleVibratoMediumFasterStill=EADC",
        "wiggleVibratoMediumFaster=EADD",
        "wiggleVibratoMediumFast=EADE",
        "wiggleVibratoMediumSlow=EADF",
        "wiggleVIbratoMediumSlower=EAE0",
        "wiggleVibratoMediumSlowest=EAE1",
        "wiggleVibratoLargeFastest=EAE2",
        "wiggleVibratoLargeFasterStill=EAE3",
        "wiggleVibratoLargeFaster=EAE4",
        "wiggleVibratoLargeFast=EAE5",
        "wiggleVibratoLargeSlow=EAE6",
        "wiggleVibratoLargeSlower=EAE7",
        "wiggleVibratoLargeSlowest=EAE8",
        "wiggleVibratoLargestFastest=EAE9",
        "wiggleVibratoLargestFasterStill=EAEA",
        "wiggleVibratoLargestFaster=EAEB",
        "wiggleVibratoLargestFast=EAEC",
        "wiggleVibratoLargestSlow=EAED",
        "wiggleVIbratoLargestSlower=EAEE",
        "wiggleVibratoLargestSlowest=EAEF",
        "wiggleRandom1=EAF0",
        "wiggleRandom2=EAF1",
        "wiggleRandom3=EAF2",
        "wiggleRandom4=EAF3",
    ])
    #expect(GrandStaffGlyphToken.allCases.allSatisfy { $0.glyph.unicodeScalars.first?.value == $0.smuflCodePoint })
}

@Test
func timeSignatureDigitsResolveThroughCatalog() {
    #expect((0 ... 9).compactMap(GrandStaffGlyphToken.timeSignatureDigit).map(\.smuflCodePoint) ==
        Array(0xE080 ... 0xE089))
    #expect(GrandStaffGlyphToken.timeSignatureDigit(-1) == nil)
    #expect(GrandStaffGlyphToken.timeSignatureDigit(10) == nil)
}

@Test
func notationModelResolvesHeadsFlagsRestsAndAccidentalsThroughCatalog() {
    let values = ScoreNoteType.allCases
    #expect(values.map(\.grandStaffNoteheadGlyphToken) == [
        .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadBlack,
        .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadBlack, .noteheadHalf,
        .noteheadWhole, .noteheadDoubleWhole, .mensuralWhiteLonga, .mensuralWhiteMaxima,
    ])
    #expect(values.map(\.grandStaffRestGlyphToken) == [
        .restOneThousandTwentyFourth, .restFiveHundredTwelfth, .restTwoHundredFiftySixth,
        .restOneHundredTwentyEighth, .restSixtyFourth, .restThirtySecond, .restSixteenth,
        .restEighth, .restQuarter, .restHalf, .restWhole, .restDoubleWhole, .restLonga, .restMaxima,
    ])
    let flaggedValues: [ScoreNoteType] = [
        .eighth, .sixteenth, .thirtySecond, .sixtyFourth, .oneHundredTwentyEighth,
        .twoHundredFiftySixth, .fiveHundredTwelfth, .oneThousandTwentyFourth,
    ]
    #expect(flaggedValues.compactMap { $0.grandStaffFlagGlyphToken(stemDirection: .up) } == [
        .flagEighthUp, .flagSixteenthUp, .flagThirtySecondUp, .flagSixtyFourthUp,
        .flagOneHundredTwentyEighthUp, .flagTwoHundredFiftySixthUp,
        .flagFiveHundredTwelfthUp, .flagOneThousandTwentyFourthUp,
    ])
    #expect(flaggedValues.compactMap { $0.grandStaffFlagGlyphToken(stemDirection: .down) } == [
        .flagEighthDown, .flagSixteenthDown, .flagThirtySecondDown, .flagSixtyFourthDown,
        .flagOneHundredTwentyEighthDown, .flagTwoHundredFiftySixthDown,
        .flagFiveHundredTwelfthDown, .flagOneThousandTwentyFourthDown,
    ])

    let accidentals: [ScoreAccidentalKind] = [
        .sharp, .flat, .natural, .doubleSharp, .doubleFlat, .unsupported,
    ]
    #expect(accidentals.map {
        GrandStaffAccidental(kind: $0, sourceToken: nil, alter: 0).glyphToken
    } == [
        .accidentalSharp, .accidentalFlat, .accidentalNatural,
        .accidentalDoubleSharp, .accidentalDoubleFlat, nil,
    ])
}

@Test
func engravingMetricsStayInStaffSpaceUnits() {
    let metrics = GrandStaffEngravingMetrics()
    let black = metrics.bounds(for: .noteheadBlack)
    let whole = metrics.bounds(for: .noteheadWhole)

    #expect(metrics.staffLineThickness == 0.13)
    #expect(metrics.stemThickness == 0.12)
    #expect(metrics.beamThickness == 0.50)
    #expect(metrics.ledgerLineExtension == 0.40)
    #expect(metrics.defaultStemLength == 3.50)
    #expect(metrics.maximumBeamCount == 8)
    #expect(metrics.noteheadColumnWidth == 1.18)
    #expect(metrics.smuflEmSize == 4)
    #expect(metrics.glyphScale(size: .full) == 1)
    #expect(metrics.glyphScale(size: .cue) == 0.70)
    #expect(metrics.glyphScale(size: .graceCue) == 0.50)
    #expect(metrics.glyphScale(size: .large) == 1.25)
    #expect(black?.width == 1.18)
    #expect(black?.height == 1.0)
    #expect((whole?.width ?? 0) > (black?.width ?? 0))
    #expect(metrics.bounds(for: .accidentalSharp) == .init(
        minX: -0.498,
        minY: -1.392,
        maxX: 0.498,
        maxY: 1.4
    ))
    #expect(metrics.bounds(for: .augmentationDot) == .init(
        minX: -0.2,
        minY: -0.2,
        maxX: 0.2,
        maxY: 0.2
    ))
    #expect(metrics.bounds(for: .mensuralWhiteMaxima) == .init(
        minX: -1.25,
        minY: -3.548,
        maxX: 1.25,
        maxY: 0.684
    ))
    #expect(metrics.bounds(for: .mensuralWhiteLonga) == .init(
        minX: -0.65,
        minY: -3.548,
        maxX: 0.65,
        maxY: 0.684
    ))
    #expect(metrics.bounds(for: .noteheadDoubleWhole) == .init(
        minX: -1.198,
        minY: -0.62,
        maxX: 1.198,
        maxY: 0.62
    ))
    #expect(metrics.bounds(for: .gClef) == nil)
}

@Test
func rhythmicGlyphsExposeStemEligibilityAndViewportBounds() {
    #expect(ScoreNoteType.maxima.grandStaffHasStem == false)
    #expect(ScoreNoteType.long.grandStaffHasStem == false)
    #expect(ScoreNoteType.breve.grandStaffHasStem == false)
    #expect(ScoreNoteType.whole.grandStaffHasStem == false)
    #expect(ScoreNoteType.half.grandStaffHasStem)
    #expect(ScoreNoteType.oneThousandTwentyFourth.grandStaffHasStem)

    let metrics = GrandStaffEngravingMetrics()
    let layout = GrandStaffNotationViewportLayoutService().makeLayout(
        size: CGSize(width: 800, height: 220),
        lineSpacing: 14,
        items: [],
        context: nil
    )
    #expect(abs(layout.noteWidth - 14 * metrics.noteheadViewportBounds.width) < 0.0001)
    #expect(abs(layout.noteHeight - 14 * metrics.noteheadViewportBounds.height) < 0.0001)
    #expect(abs(layout.smuflFontSize - 14 * metrics.smuflEmSize) < 0.0001)
    #expect(abs(layout.noteheadColumnWidth - 14 * metrics.noteheadColumnWidth) < 0.0001)
    #expect(layout.requiredHeight > layout.bassBottomLineY + layout.canvasYOffset)
}
