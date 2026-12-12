import Foundation

public enum GrandStaffGlyphToken: String, CaseIterable, Equatable, Hashable, Sendable {
    case brace
    case systemDivider
    case gClef
    case fClef
    case cClef
    case gClef15mb
    case gClef8vb
    case gClef8va
    case gClef15ma
    case fClef15mb
    case fClef8vb
    case fClef8va
    case fClef15ma
    case cClef8vb
    case mensuralWhiteMaxima
    case mensuralWhiteLonga
    case noteheadDoubleWhole
    case noteheadWhole
    case noteheadHalf
    case noteheadBlack
    case flagEighthUp
    case flagEighthDown
    case flagSixteenthUp
    case flagSixteenthDown
    case flagThirtySecondUp
    case flagThirtySecondDown
    case flagSixtyFourthUp
    case flagSixtyFourthDown
    case flagOneHundredTwentyEighthUp
    case flagOneHundredTwentyEighthDown
    case flagTwoHundredFiftySixthUp
    case flagTwoHundredFiftySixthDown
    case flagFiveHundredTwelfthUp
    case flagFiveHundredTwelfthDown
    case flagOneThousandTwentyFourthUp
    case flagOneThousandTwentyFourthDown
    case restMaxima
    case restLonga
    case restDoubleWhole
    case restWhole
    case restHalf
    case restQuarter
    case restEighth
    case restSixteenth
    case restThirtySecond
    case restSixtyFourth
    case restOneHundredTwentyEighth
    case restTwoHundredFiftySixth
    case restFiveHundredTwelfth
    case restOneThousandTwentyFourth
    case accidentalFlat
    case accidentalNatural
    case accidentalSharp
    case accidentalDoubleSharp
    case accidentalDoubleFlat
    case augmentationDot
    case repeatDot
    case repeat1Bar
    case repeat2Bars
    case repeat4Bars
    case repeatBarUpperDot
    case repeatBarSlash
    case repeatBarLowerDot
    case articulationAccentAbove
    case articulationStaccatoAbove
    case articulationTenutoAbove
    case articulationStaccatissimoAbove
    case articulationMarcatoAbove
    case articulationAccentBelow
    case articulationStaccatoBelow
    case articulationTenutoBelow
    case articulationStaccatissimoBelow
    case articulationStaccatissimoStrokeAbove
    case articulationStaccatissimoStrokeBelow
    case articulationMarcatoBelow
    case articulationTenutoStaccatoAbove
    case articulationTenutoStaccatoBelow
    case articulationStressAbove
    case articulationStressBelow
    case articulationUnstressAbove
    case articulationUnstressBelow
    case articulationSoftAccentAbove
    case articulationSoftAccentBelow
    case breathMarkComma
    case breathMarkTick
    case breathMarkUpbow
    case caesura
    case caesuraThick
    case caesuraShort
    case caesuraCurved
    case breathMarkSalzedo
    case caesuraSingleStroke
    case fermataAbove
    case fermataBelow
    case arpeggiato
    case arpeggiatoUp
    case arpeggiatoDown
    case keyboardPedalPed
    case keyboardPedalUp
    case timeSignature0
    case timeSignature1
    case timeSignature2
    case timeSignature3
    case timeSignature4
    case timeSignature5
    case timeSignature6
    case timeSignature7
    case timeSignature8
    case timeSignature9
    case timeSignatureCommon
    case timeSignatureCutCommon
    case timeSignaturePlus
    case timeSignaturePlusSmall

    case noteheadDoubleWholeSquare
    case noteheadXOrnate
    case noteheadXOrnateEllipse
    case noteheadDoubleWholeWithX
    case noteheadWholeWithX
    case noteheadHalfWithX
    case noteheadVoidWithX
    case noteheadTriangleUpWhite
    case noteheadTriangleRightWhite
    case noteheadTriangleRightBlack
    case noteheadTriangleDownWhite
    case noteheadTriangleUpRightWhite
    case noteheadTriangleUpRightBlack
    case noteheadMoonWhite
    case noteheadMoonBlack
    case noteheadTriangleRoundDownWhite
    case noteheadTriangleRoundDownBlack
    case noteheadParenthesis
    case noteheadDiamondHalfWide
    case noteheadDiamondBlackWide
    case noteheadDiamondWhite
    case noteheadDiamondWhiteWide
    case noteheadDiamondDoubleWholeOld
    case noteheadDiamondWholeOld
    case noteheadDiamondHalfOld
    case noteheadDiamondBlackOld
    case noteheadDiamondHalfFilled
    case noteheadCircledBlackLarge
    case noteheadCircledHalfLarge
    case noteheadCircledWholeLarge
    case noteheadCircledDoubleWholeLarge
    case noteheadCircledXLarge
    case noteheadCircleSlash
    case noteheadHeavyX
    case noteheadHeavyXHat
    case noteheadDiamondOpen
    case noteheadSlashVerticalEnds
    case noteheadSlashHorizontalEnds
    case noteheadSlashWhiteWhole
    case noteheadSlashWhiteHalf
    case noteheadSlashDiamondWhite
    case noteheadSlashVerticalEndsSmall
    case noteheadSlashX
    case noteheadSlashVerticalEndsMuted
    case noteheadSlashHorizontalEndsMuted
    case noteheadSlashWhiteMuted
    case noteheadSlashWhiteDoubleWhole
    case noteheadRoundBlackLarge
    case noteheadRoundWhiteLarge
    case noteheadRoundWhiteWithDotLarge
    case noteheadRoundBlack
    case noteheadRoundWhite
    case noteheadRoundWhiteWithDot
    case noteheadRoundBlackSlashedLarge
    case noteheadRoundWhiteSlashedLarge
    case noteheadRoundBlackSlashed
    case noteheadRoundWhiteSlashed
    case noteheadSquareBlackLarge
    case noteheadSquareBlackWhite
    case noteheadRoundBlackDoubleSlashed
    case noteheadRoundWhiteDoubleSlashed
    case noteheadClusterSquareWhite
    case noteheadClusterSquareBlack
    case noteheadClusterRoundWhite
    case noteheadClusterRoundBlack
    case noteheadClusterDoubleWhole2nd
    case noteheadClusterWhole2nd
    case noteheadClusterHalf2nd
    case noteheadClusterQuarter2nd
    case noteheadClusterDoubleWhole3rd
    case noteheadClusterWhole3rd
    case noteheadClusterHalf3rd
    case noteheadClusterQuarter3rd
    case noteheadClusterDoubleWholeTop
    case noteheadClusterDoubleWholeMiddle
    case noteheadClusterDoubleWholeBottom
    case noteheadClusterWholeTop
    case noteheadClusterWholeMiddle
    case noteheadClusterWholeBottom
    case noteheadClusterHalfTop
    case noteheadClusterHalfMiddle
    case noteheadClusterHalfBottom
    case noteheadClusterQuarterTop
    case noteheadClusterQuarterMiddle
    case noteheadClusterQuarterBottom
    case noteheadDiamondClusterWhite2nd
    case noteheadDiamondClusterBlack2nd
    case noteheadDiamondClusterWhite3rd
    case noteheadDiamondClusterBlack3rd
    case noteheadDiamondClusterWhiteTop
    case noteheadDiamondClusterWhiteMiddle
    case noteheadDiamondClusterWhiteBottom
    case noteheadDiamondClusterBlackTop
    case noteheadDiamondClusterBlackMiddle
    case noteheadDiamondClusterBlackBottom
    case noteheadRectangularClusterBlackTop
    case noteheadRectangularClusterBlackMiddle
    case noteheadRectangularClusterBlackBottom
    case noteheadRectangularClusterWhiteTop
    case noteheadRectangularClusterWhiteMiddle
    case noteheadRectangularClusterWhiteBottom
    case noteShapeRoundWhite
    case noteShapeRoundBlack
    case noteShapeSquareWhite
    case noteShapeSquareBlack
    case noteShapeTriangleRightWhite
    case noteShapeTriangleRightBlack
    case noteShapeTriangleLeftWhite
    case noteShapeTriangleLeftBlack
    case noteShapeDiamondWhite
    case noteShapeDiamondBlack
    case noteShapeTriangleUpWhite
    case noteShapeTriangleUpBlack
    case noteShapeMoonWhite
    case noteShapeMoonBlack
    case noteShapeTriangleRoundWhite
    case noteShapeTriangleRoundBlack
    case noteShapeKeystoneWhite
    case noteShapeKeystoneBlack
    case noteShapeQuarterMoonWhite
    case noteShapeQuarterMoonBlack
    case noteShapeIsoscelesTriangleWhite
    case noteShapeIsoscelesTriangleBlack
    case noteShapeMoonLeftWhite
    case noteShapeMoonLeftBlack
    case noteShapeArrowheadLeftWhite
    case noteShapeArrowheadLeftBlack
    case noteShapeTriangleRoundLeftWhite
    case noteShapeTriangleRoundLeftBlack
    case noteShapeRoundDoubleWhole
    case noteShapeSquareDoubleWhole
    case noteShapeTriangleRightDoubleWhole
    case noteShapeTriangleLeftDoubleWhole
    case noteShapeDiamondDoubleWhole
    case noteShapeTriangleUpDoubleWhole
    case noteShapeMoonDoubleWhole
    case noteShapeTriangleRoundDoubleWhole
    case noteShapeKeystoneDoubleWhole
    case noteShapeQuarterMoonDoubleWhole
    case noteShapeIsoscelesTriangleDoubleWhole
    case noteShapeMoonLeftDoubleWhole
    case noteShapeArrowheadLeftDoubleWhole
    case noteShapeTriangleRoundLeftDoubleWhole
    case noteheadNull
    case noteheadXDoubleWhole
    case noteheadXWhole
    case noteheadXHalf
    case noteheadXBlack
    case noteheadPlusDoubleWhole
    case noteheadPlusWhole
    case noteheadPlusHalf
    case noteheadPlusBlack
    case noteheadCircleXDoubleWhole
    case noteheadCircleXWhole
    case noteheadCircleXHalf
    case noteheadCircleX
    case noteheadSquareWhite
    case noteheadSquareBlack
    case noteheadTriangleUpDoubleWhole
    case noteheadTriangleUpWhole
    case noteheadTriangleUpHalf
    case noteheadTriangleUpBlack
    case noteheadTriangleLeftWhite
    case noteheadTriangleLeftBlack
    case noteheadTriangleDownDoubleWhole
    case noteheadTriangleDownWhole
    case noteheadTriangleDownHalf
    case noteheadTriangleDownBlack
    case noteheadSlashedBlack1
    case noteheadSlashedBlack2
    case noteheadSlashedHalf1
    case noteheadSlashedHalf2
    case noteheadSlashedWhole1
    case noteheadSlashedWhole2
    case noteheadSlashedDoubleWhole1
    case noteheadSlashedDoubleWhole2
    case noteheadDiamondDoubleWhole
    case noteheadDiamondWhole
    case noteheadDiamondHalf
    case noteheadDiamondBlack
    case noteheadCircledBlack
    case noteheadCircledHalf
    case noteheadCircledWhole
    case noteheadCircledDoubleWhole
    case noteheadLargeArrowUpDoubleWhole
    case noteheadLargeArrowUpWhole
    case noteheadLargeArrowUpHalf
    case noteheadLargeArrowUpBlack
    case noteheadLargeArrowDownDoubleWhole
    case noteheadLargeArrowDownWhole
    case noteheadLargeArrowDownHalf
    case noteheadLargeArrowDownBlack
    case noteheadParenthesisLeft
    case noteheadParenthesisRight
    case noteheadWholeFilled
    case noteheadHalfFilled
    case accidentalTripleSharp
    case accidentalTripleFlat
    case accidentalNaturalFlat
    case accidentalNaturalSharp
    case accidentalSharpSharp
    case accidentalParensLeft
    case accidentalParensRight
    case accidentalBracketLeft
    case accidentalBracketRight
    case accidentalQuarterToneFlatArrowUp
    case accidentalThreeQuarterTonesFlatArrowDown
    case accidentalQuarterToneSharpNaturalArrowUp
    case accidentalQuarterToneFlatNaturalArrowDown
    case accidentalThreeQuarterTonesSharpArrowUp
    case accidentalQuarterToneSharpArrowDown
    case accidentalFiveQuarterTonesSharpArrowUp
    case accidentalThreeQuarterTonesSharpArrowDown
    case accidentalThreeQuarterTonesFlatArrowUp
    case accidentalFiveQuarterTonesFlatArrowDown
    case accidentalArrowUp
    case accidentalArrowDown
    case accidentalQuarterToneFlatStein
    case accidentalThreeQuarterTonesFlatZimmermann
    case accidentalQuarterToneSharpStein
    case accidentalThreeQuarterTonesSharpStein
    case accidentalBuyukMucennebFlat
    case accidentalBakiyeFlat
    case accidentalKucukMucennebSharp
    case accidentalBuyukMucennebSharp
    case accidental1CommaSharp
    case accidental2CommaSharp
    case accidental3CommaSharp
    case accidental5CommaSharp
    case accidental1CommaFlat
    case accidental2CommaFlat
    case accidental3CommaFlat
    case accidental4CommaFlat
    case accidentalKoron
    case accidentalSori

    case fermataVeryShortAbove
    case fermataVeryShortBelow
    case fermataShortAbove
    case fermataShortBelow
    case fermataLongAbove
    case fermataLongBelow
    case fermataVeryLongAbove
    case fermataVeryLongBelow
    case fermataLongHenzeAbove
    case fermataLongHenzeBelow
    case fermataShortHenzeAbove
    case fermataShortHenzeBelow
    case curlewSign
    case ornamentTopLeftConvexStroke
    case ornamentBottomLeftConcaveStroke
    case ornamentZigZagLineNoRightEnd
    case ornamentZigZagLineWithRightEnd
    case ornamentMiddleVerticalStroke
    case ornamentTopRightConvexStroke
    case ornamentBottomRightConcaveStroke
    case ornamentTrill
    case ornamentTurn
    case ornamentTurnInverted
    case ornamentTurnSlash
    case ornamentTurnUp
    case ornamentTurnUpS
    case ornamentShortTrill
    case ornamentMordent
    case ornamentTremblement
    case ornamentHaydn
    case ornamentShake3
    case ornamentShakeMuffat1
    case ornamentSchleifer
    case ornamentPinceCouperin
    case ornamentTremblementCouperin
    case ornamentPrecompSlide
    case ornamentPrecompDescendingSlide
    case ornamentPrecompAppoggTrill
    case ornamentPrecompAppoggTrillSuffix
    case ornamentPrecompTurnTrillDAnglebert
    case ornamentPrecompSlideTrillDAnglebert
    case ornamentPrecompSlideTrillMarpurg
    case ornamentPrecompTurnTrillBach
    case ornamentPrecompSlideTrillBach
    case ornamentPrecompSlideTrillMuffat
    case ornamentPrecompSlideTrillSuffixMuffat
    case ornamentPrecompTrillSuffixDandrieu
    case ornamentPrecompPortDeVoixMordent
    case ornamentPrecompTrillWithMordent
    case ornamentPrecompCadence
    case ornamentPrecompCadenceWithTurn
    case ornamentPrecompDoubleCadenceLowerPrefix
    case ornamentPrecompCadenceUpperPrefix
    case ornamentPrecompCadenceUpperPrefixTurn
    case ornamentPrecompDoubleCadenceUpperPrefix
    case ornamentPrecompDoubleCadenceUpperPrefixTurn
    case ornamentPrecompMordentRelease
    case ornamentPrecompMordentUpperPrefix
    case ornamentPrecompInvertedMordentUpperPrefix
    case ornamentPrecompTrillLowerSuffix
    case restDoubleWholeLegerLine
    case restWholeLegerLine
    case restHalfLegerLine
    case graceNoteSlashStemUp
    case graceNoteSlashStemDown
    case metNoteDoubleWhole
    case metNoteWhole
    case metNoteHalfUp
    case metNoteHalfDown
    case metNoteQuarterUp
    case metNoteQuarterDown
    case metNoteEighthUp
    case metNoteEighthDown
    case metNoteSixteenthUp
    case metNoteSixteenthDown
    case metNoteThirtySecondUp
    case metNoteThirtySecondDown
    case metNoteSixtyFourthUp
    case metNoteSixtyFourthDown
    case metNoteOneHundredTwentyEighthUp
    case metNoteOneHundredTwentyEighthDown
    case metNoteTwoHundredFiftySixthUp
    case metNoteTwoHundredFiftySixthDown
    case metNoteFiveHundredTwelfthUp
    case metNoteFiveHundredTwelfthDown
    case metNoteOneThousandTwentyFourthUp
    case metNoteOneThousandTwentyFourthDown
    case metAugmentationDot
    case tremolo1
    case tremolo2
    case tremolo3
    case tremolo4
    case tremolo5
    case tremoloFingered1
    case tremoloFingered2
    case tremoloFingered3
    case tremoloFingered4
    case tremoloFingered5
    case buzzRoll
    case pendereckiTremolo
    case unmeasuredTremolo
    case unmeasuredTremoloSimple
    case tremoloDivisiDots2
    case tremoloDivisiDots3
    case tremoloDivisiDots4
    case tremoloDivisiDots6
    case stockhausenTremolo
    case oneHandedRollStevens
    case doubleLateralRollStevens
    case wiggleTrillFastest
    case wiggleTrillFasterStill
    case wiggleTrillFaster
    case wiggleTrillFast
    case wiggleTrill
    case wiggleTrillSlow
    case wiggleTrillSlower
    case wiggleTrillSlowerStill
    case wiggleTrillSlowest
    case wiggleArpeggiatoUp
    case wiggleArpeggiatoDown
    case wiggleArpeggiatoUpSwash
    case wiggleArpeggiatoDownSwash
    case wiggleArpeggiatoUpArrow
    case wiggleArpeggiatoDownArrow
    case wiggleGlissando
    case wiggleVibrato
    case wiggleVibratoWide
    case guitarVibratoStroke
    case guitarWideVibratoStroke
    case wiggleWavyNarrow
    case wiggleWavy
    case wiggleWavyWide
    case wiggleSquareWaveNarrow
    case wiggleSquareWave
    case wiggleSquareWaveWide
    case wiggleSawtoothNarrow
    case wiggleSawtooth
    case wiggleSawtoothWide
    case wiggleGlissandoGroup1
    case wiggleGlissandoGroup2
    case wiggleGlissandoGroup3
    case wiggleCircularConstant
    case wiggleCircularConstantFlipped
    case wiggleCircularConstantLarge
    case wiggleCircularConstantFlippedLarge
    case wiggleCircularStart
    case wiggleCircularLargest
    case wiggleCircularLargerStill
    case wiggleCircularLarger
    case wiggleCircularLarge
    case wiggleCircular
    case wiggleCircularSmall
    case wiggleCircularEnd
    case wiggleVibratoStart
    case wiggleVibratoSmallestFastest
    case wiggleVibratoSmallestFasterStill
    case wiggleVibratoSmallestFaster
    case wiggleVibratoSmallestFast
    case wiggleVibratoSmallestSlow
    case wiggleVibratoSmallestSlower
    case wiggleVibratoSmallestSlowest
    case wiggleVibratoSmallFastest
    case wiggleVibratoSmallFasterStill
    case wiggleVibratoSmallFaster
    case wiggleVibratoSmallFast
    case wiggleVibratoSmallSlow
    case wiggleVibratoSmallSlower
    case wiggleVibratoSmallSlowest
    case wiggleVibratoMediumFastest
    case wiggleVibratoMediumFasterStill
    case wiggleVibratoMediumFaster
    case wiggleVibratoMediumFast
    case wiggleVibratoMediumSlow
    case wiggleVIbratoMediumSlower
    case wiggleVibratoMediumSlowest
    case wiggleVibratoLargeFastest
    case wiggleVibratoLargeFasterStill
    case wiggleVibratoLargeFaster
    case wiggleVibratoLargeFast
    case wiggleVibratoLargeSlow
    case wiggleVibratoLargeSlower
    case wiggleVibratoLargeSlowest
    case wiggleVibratoLargestFastest
    case wiggleVibratoLargestFasterStill
    case wiggleVibratoLargestFaster
    case wiggleVibratoLargestFast
    case wiggleVibratoLargestSlow
    case wiggleVIbratoLargestSlower
    case wiggleVibratoLargestSlowest
    case wiggleRandom1
    case wiggleRandom2
    case wiggleRandom3
    case wiggleRandom4
    case segno
    case segnoSerpent1
    case segnoSerpent2
    case coda
    case codaSquare
    case keyboardPedalP
    case keyboardPedalS
    case keyboardPedalSost
    case dynamicFF
    case dynamicFFF
    case dynamicFFFF
    case dynamicFFFFF
    case dynamicFFFFFF
    case dynamicForte
    case dynamicFortePiano
    case dynamicForzando
    case dynamicMF
    case dynamicMP
    case dynamicMezzo
    case dynamicNiente
    case ottavaAlta
    case ottavaBassaVb
    case quindicesimaAlta
    case quindicesimaBassaMb
    case ventiduesimaAlta
    case ventiduesimaBassaMb
    case dynamicPF
    case dynamicPP
    case dynamicPPP
    case dynamicPPPP
    case dynamicPPPPP
    case dynamicPPPPPP
    case dynamicPiano
    case dynamicRinforzando
    case dynamicRinforzando1
    case dynamicRinforzando2
    case dynamicSforzando
    case dynamicSforzando1
    case dynamicSforzandoPianissimo
    case dynamicSforzandoPiano
    case dynamicSforzato
    case dynamicSforzatoFF
    case dynamicSforzatoPiano
    case dynamicZ
    case restQuarterOld
    case restQuarterZ
    case fClefFrench
    case fClef19thCentury
    case cClefFrench
    case cClefSquare
    case cClefSmall
    case fClefSmall
    case cClefFrench20C
    case gClef8vbOld
    case gClef8vbCClef
    case ottava
    case ottavaBassa
    case ottavaBassaBa
    case quindicesima
    case quindicesimaBassa
    case ventiduesima
    case ventiduesimaBassa
    case octaveBassa
    case sedicesima
    case sedicesimaAlta
    case sedicesimaBassa
    case sedicesimaBassaMb
    case ventiquattresima
    case ventiquattresimaAlta
    case ventiquattresimaBassa
    case ventiquattresimaBassaMb
    case lyricsElisionNarrow
    case lyricsElision
    case lyricsElisionWide
    case lyricsHyphenBaseline
    case lyricsHyphenBaselineNonBreaking
    case lyricsTextRepeat

    public var smuflCodePoint: UInt32 {
        switch self {
        case .brace: 0xE000
        case .systemDivider: 0xE007
        case .gClef: 0xE050
        case .fClef: 0xE062
        case .cClef: 0xE05C
        case .gClef15mb: 0xE051
        case .gClef8vb: 0xE052
        case .gClef8va: 0xE053
        case .gClef15ma: 0xE054
        case .fClef15mb: 0xE063
        case .fClef8vb: 0xE064
        case .fClef8va: 0xE065
        case .fClef15ma: 0xE066
        case .cClef8vb: 0xE05D
        case .mensuralWhiteMaxima: 0xE95C
        case .mensuralWhiteLonga: 0xE95D
        case .noteheadDoubleWhole: 0xE0A0
        case .noteheadWhole: 0xE0A2
        case .noteheadHalf: 0xE0A3
        case .noteheadBlack: 0xE0A4
        case .flagEighthUp: 0xE240
        case .flagEighthDown: 0xE241
        case .flagSixteenthUp: 0xE242
        case .flagSixteenthDown: 0xE243
        case .flagThirtySecondUp: 0xE244
        case .flagThirtySecondDown: 0xE245
        case .flagSixtyFourthUp: 0xE246
        case .flagSixtyFourthDown: 0xE247
        case .flagOneHundredTwentyEighthUp: 0xE248
        case .flagOneHundredTwentyEighthDown: 0xE249
        case .flagTwoHundredFiftySixthUp: 0xE24A
        case .flagTwoHundredFiftySixthDown: 0xE24B
        case .flagFiveHundredTwelfthUp: 0xE24C
        case .flagFiveHundredTwelfthDown: 0xE24D
        case .flagOneThousandTwentyFourthUp: 0xE24E
        case .flagOneThousandTwentyFourthDown: 0xE24F
        case .restMaxima: 0xE4E0
        case .restLonga: 0xE4E1
        case .restDoubleWhole: 0xE4E2
        case .restWhole: 0xE4E3
        case .restHalf: 0xE4E4
        case .restQuarter: 0xE4E5
        case .restEighth: 0xE4E6
        case .restSixteenth: 0xE4E7
        case .restThirtySecond: 0xE4E8
        case .restSixtyFourth: 0xE4E9
        case .restOneHundredTwentyEighth: 0xE4EA
        case .restTwoHundredFiftySixth: 0xE4EB
        case .restFiveHundredTwelfth: 0xE4EC
        case .restOneThousandTwentyFourth: 0xE4ED
        case .accidentalFlat: 0xE260
        case .accidentalNatural: 0xE261
        case .accidentalSharp: 0xE262
        case .accidentalDoubleSharp: 0xE263
        case .accidentalDoubleFlat: 0xE264
        case .augmentationDot: 0xE1E7
        case .repeatDot: 0xE044
        case .repeat1Bar: 0xE500
        case .repeat2Bars: 0xE501
        case .repeat4Bars: 0xE502
        case .repeatBarUpperDot: 0xE503
        case .repeatBarSlash: 0xE504
        case .repeatBarLowerDot: 0xE505
        case .articulationAccentAbove: 0xE4A0
        case .articulationStaccatoAbove: 0xE4A2
        case .articulationTenutoAbove: 0xE4A4
        case .articulationStaccatissimoAbove: 0xE4A6
        case .articulationMarcatoAbove: 0xE4AC
        case .articulationAccentBelow: 0xE4A1
        case .articulationStaccatoBelow: 0xE4A3
        case .articulationTenutoBelow: 0xE4A5
        case .articulationStaccatissimoBelow: 0xE4A7
        case .articulationStaccatissimoStrokeAbove: 0xE4AA
        case .articulationStaccatissimoStrokeBelow: 0xE4AB
        case .articulationMarcatoBelow: 0xE4AD
        case .articulationTenutoStaccatoAbove: 0xE4B2
        case .articulationTenutoStaccatoBelow: 0xE4B3
        case .articulationStressAbove: 0xE4B6
        case .articulationStressBelow: 0xE4B7
        case .articulationUnstressAbove: 0xE4B8
        case .articulationUnstressBelow: 0xE4B9
        case .articulationSoftAccentAbove: 0xED40
        case .articulationSoftAccentBelow: 0xED41
        case .breathMarkComma: 0xE4CE
        case .breathMarkTick: 0xE4CF
        case .breathMarkUpbow: 0xE4D0
        case .caesura: 0xE4D1
        case .caesuraThick: 0xE4D2
        case .caesuraShort: 0xE4D3
        case .caesuraCurved: 0xE4D4
        case .breathMarkSalzedo: 0xE4D5
        case .caesuraSingleStroke: 0xF42C
        case .fermataAbove: 0xE4C0
        case .fermataBelow: 0xE4C1
        case .fermataVeryShortAbove: 0xE4C2
        case .fermataVeryShortBelow: 0xE4C3
        case .fermataShortAbove: 0xE4C4
        case .fermataShortBelow: 0xE4C5
        case .fermataLongAbove: 0xE4C6
        case .fermataLongBelow: 0xE4C7
        case .fermataVeryLongAbove: 0xE4C8
        case .fermataVeryLongBelow: 0xE4C9
        case .fermataLongHenzeAbove: 0xE4CA
        case .fermataLongHenzeBelow: 0xE4CB
        case .fermataShortHenzeAbove: 0xE4CC
        case .fermataShortHenzeBelow: 0xE4CD
        case .curlewSign: 0xE4D6
        case .ornamentTopLeftConvexStroke: 0xE591
        case .ornamentBottomLeftConcaveStroke: 0xE59A
        case .ornamentZigZagLineNoRightEnd: 0xE59D
        case .ornamentZigZagLineWithRightEnd: 0xE59E
        case .ornamentMiddleVerticalStroke: 0xE59F
        case .ornamentTopRightConvexStroke: 0xE5A0
        case .ornamentBottomRightConcaveStroke: 0xE5A7
        case .ornamentTrill: 0xE566
        case .ornamentTurn: 0xE567
        case .ornamentTurnInverted: 0xE568
        case .ornamentTurnSlash: 0xE569
        case .ornamentTurnUp: 0xE56A
        case .ornamentTurnUpS: 0xE56B
        case .ornamentShortTrill: 0xE56C
        case .ornamentMordent: 0xE56D
        case .ornamentTremblement: 0xE56E
        case .ornamentHaydn: 0xE56F
        case .ornamentShake3: 0xE582
        case .ornamentShakeMuffat1: 0xE584
        case .ornamentSchleifer: 0xE587
        case .ornamentPinceCouperin: 0xE588
        case .ornamentTremblementCouperin: 0xE589
        case .ornamentPrecompSlide: 0xE5B0
        case .ornamentPrecompDescendingSlide: 0xE5B1
        case .ornamentPrecompAppoggTrill: 0xE5B2
        case .ornamentPrecompAppoggTrillSuffix: 0xE5B3
        case .ornamentPrecompTurnTrillDAnglebert: 0xE5B4
        case .ornamentPrecompSlideTrillDAnglebert: 0xE5B5
        case .ornamentPrecompSlideTrillMarpurg: 0xE5B6
        case .ornamentPrecompTurnTrillBach: 0xE5B7
        case .ornamentPrecompSlideTrillBach: 0xE5B8
        case .ornamentPrecompSlideTrillMuffat: 0xE5B9
        case .ornamentPrecompSlideTrillSuffixMuffat: 0xE5BA
        case .ornamentPrecompTrillSuffixDandrieu: 0xE5BB
        case .ornamentPrecompPortDeVoixMordent: 0xE5BC
        case .ornamentPrecompTrillWithMordent: 0xE5BD
        case .ornamentPrecompCadence: 0xE5BE
        case .ornamentPrecompCadenceWithTurn: 0xE5BF
        case .ornamentPrecompDoubleCadenceLowerPrefix: 0xE5C0
        case .ornamentPrecompCadenceUpperPrefix: 0xE5C1
        case .ornamentPrecompCadenceUpperPrefixTurn: 0xE5C2
        case .ornamentPrecompDoubleCadenceUpperPrefix: 0xE5C3
        case .ornamentPrecompDoubleCadenceUpperPrefixTurn: 0xE5C4
        case .ornamentPrecompMordentRelease: 0xE5C5
        case .ornamentPrecompMordentUpperPrefix: 0xE5C6
        case .ornamentPrecompInvertedMordentUpperPrefix: 0xE5C7
        case .ornamentPrecompTrillLowerSuffix: 0xE5C8
        case .restDoubleWholeLegerLine: 0xE4F3
        case .restWholeLegerLine: 0xE4F4
        case .restHalfLegerLine: 0xE4F5
        case .graceNoteSlashStemUp: 0xE564
        case .graceNoteSlashStemDown: 0xE565
        case .arpeggiato: 0xE63C
        case .arpeggiatoUp: 0xE634
        case .arpeggiatoDown: 0xE635
        case .keyboardPedalPed: 0xE650
        case .keyboardPedalUp: 0xE655
        case .timeSignature0: 0xE080
        case .timeSignature1: 0xE081
        case .timeSignature2: 0xE082
        case .timeSignature3: 0xE083
        case .timeSignature4: 0xE084
        case .timeSignature5: 0xE085
        case .timeSignature6: 0xE086
        case .timeSignature7: 0xE087
        case .timeSignature8: 0xE088
        case .timeSignature9: 0xE089
        case .timeSignatureCommon: 0xE08A
        case .timeSignatureCutCommon: 0xE08B
        case .timeSignaturePlus: 0xE08C
        case .timeSignaturePlusSmall: 0xE08D
        case .noteheadDoubleWholeSquare: 0xE0A1
        case .noteheadXOrnate: 0xE0AA
        case .noteheadXOrnateEllipse: 0xE0AB
        case .noteheadDoubleWholeWithX: 0xE0B4
        case .noteheadWholeWithX: 0xE0B5
        case .noteheadHalfWithX: 0xE0B6
        case .noteheadVoidWithX: 0xE0B7
        case .noteheadTriangleUpWhite: 0xE0BD
        case .noteheadTriangleRightWhite: 0xE0C1
        case .noteheadTriangleRightBlack: 0xE0C2
        case .noteheadTriangleDownWhite: 0xE0C6
        case .noteheadTriangleUpRightWhite: 0xE0C8
        case .noteheadTriangleUpRightBlack: 0xE0C9
        case .noteheadMoonWhite: 0xE0CA
        case .noteheadMoonBlack: 0xE0CB
        case .noteheadTriangleRoundDownWhite: 0xE0CC
        case .noteheadTriangleRoundDownBlack: 0xE0CD
        case .noteheadParenthesis: 0xE0CE
        case .noteheadDiamondHalfWide: 0xE0DA
        case .noteheadDiamondBlackWide: 0xE0DC
        case .noteheadDiamondWhite: 0xE0DD
        case .noteheadDiamondWhiteWide: 0xE0DE
        case .noteheadDiamondDoubleWholeOld: 0xE0DF
        case .noteheadDiamondWholeOld: 0xE0E0
        case .noteheadDiamondHalfOld: 0xE0E1
        case .noteheadDiamondBlackOld: 0xE0E2
        case .noteheadDiamondHalfFilled: 0xE0E3
        case .noteheadCircledBlackLarge: 0xE0E8
        case .noteheadCircledHalfLarge: 0xE0E9
        case .noteheadCircledWholeLarge: 0xE0EA
        case .noteheadCircledDoubleWholeLarge: 0xE0EB
        case .noteheadCircledXLarge: 0xE0EC
        case .noteheadCircleSlash: 0xE0F7
        case .noteheadHeavyX: 0xE0F8
        case .noteheadHeavyXHat: 0xE0F9
        case .noteheadDiamondOpen: 0xE0FC
        case .noteheadSlashVerticalEnds: 0xE100
        case .noteheadSlashHorizontalEnds: 0xE101
        case .noteheadSlashWhiteWhole: 0xE102
        case .noteheadSlashWhiteHalf: 0xE103
        case .noteheadSlashDiamondWhite: 0xE104
        case .noteheadSlashVerticalEndsSmall: 0xE105
        case .noteheadSlashX: 0xE106
        case .noteheadSlashVerticalEndsMuted: 0xE107
        case .noteheadSlashHorizontalEndsMuted: 0xE108
        case .noteheadSlashWhiteMuted: 0xE109
        case .noteheadSlashWhiteDoubleWhole: 0xE10A
        case .noteheadRoundBlackLarge: 0xE110
        case .noteheadRoundWhiteLarge: 0xE111
        case .noteheadRoundWhiteWithDotLarge: 0xE112
        case .noteheadRoundBlack: 0xE113
        case .noteheadRoundWhite: 0xE114
        case .noteheadRoundWhiteWithDot: 0xE115
        case .noteheadRoundBlackSlashedLarge: 0xE116
        case .noteheadRoundWhiteSlashedLarge: 0xE117
        case .noteheadRoundBlackSlashed: 0xE118
        case .noteheadRoundWhiteSlashed: 0xE119
        case .noteheadSquareBlackLarge: 0xE11A
        case .noteheadSquareBlackWhite: 0xE11B
        case .noteheadRoundBlackDoubleSlashed: 0xE11C
        case .noteheadRoundWhiteDoubleSlashed: 0xE11D
        case .noteheadClusterSquareWhite: 0xE120
        case .noteheadClusterSquareBlack: 0xE121
        case .noteheadClusterRoundWhite: 0xE122
        case .noteheadClusterRoundBlack: 0xE123
        case .noteheadClusterDoubleWhole2nd: 0xE124
        case .noteheadClusterWhole2nd: 0xE125
        case .noteheadClusterHalf2nd: 0xE126
        case .noteheadClusterQuarter2nd: 0xE127
        case .noteheadClusterDoubleWhole3rd: 0xE128
        case .noteheadClusterWhole3rd: 0xE129
        case .noteheadClusterHalf3rd: 0xE12A
        case .noteheadClusterQuarter3rd: 0xE12B
        case .noteheadClusterDoubleWholeTop: 0xE12C
        case .noteheadClusterDoubleWholeMiddle: 0xE12D
        case .noteheadClusterDoubleWholeBottom: 0xE12E
        case .noteheadClusterWholeTop: 0xE12F
        case .noteheadClusterWholeMiddle: 0xE130
        case .noteheadClusterWholeBottom: 0xE131
        case .noteheadClusterHalfTop: 0xE132
        case .noteheadClusterHalfMiddle: 0xE133
        case .noteheadClusterHalfBottom: 0xE134
        case .noteheadClusterQuarterTop: 0xE135
        case .noteheadClusterQuarterMiddle: 0xE136
        case .noteheadClusterQuarterBottom: 0xE137
        case .noteheadDiamondClusterWhite2nd: 0xE138
        case .noteheadDiamondClusterBlack2nd: 0xE139
        case .noteheadDiamondClusterWhite3rd: 0xE13A
        case .noteheadDiamondClusterBlack3rd: 0xE13B
        case .noteheadDiamondClusterWhiteTop: 0xE13C
        case .noteheadDiamondClusterWhiteMiddle: 0xE13D
        case .noteheadDiamondClusterWhiteBottom: 0xE13E
        case .noteheadDiamondClusterBlackTop: 0xE13F
        case .noteheadDiamondClusterBlackMiddle: 0xE140
        case .noteheadDiamondClusterBlackBottom: 0xE141
        case .noteheadRectangularClusterBlackTop: 0xE142
        case .noteheadRectangularClusterBlackMiddle: 0xE143
        case .noteheadRectangularClusterBlackBottom: 0xE144
        case .noteheadRectangularClusterWhiteTop: 0xE145
        case .noteheadRectangularClusterWhiteMiddle: 0xE146
        case .noteheadRectangularClusterWhiteBottom: 0xE147
        case .noteShapeRoundWhite: 0xE1B0
        case .noteShapeRoundBlack: 0xE1B1
        case .noteShapeSquareWhite: 0xE1B2
        case .noteShapeSquareBlack: 0xE1B3
        case .noteShapeTriangleRightWhite: 0xE1B4
        case .noteShapeTriangleRightBlack: 0xE1B5
        case .noteShapeTriangleLeftWhite: 0xE1B6
        case .noteShapeTriangleLeftBlack: 0xE1B7
        case .noteShapeDiamondWhite: 0xE1B8
        case .noteShapeDiamondBlack: 0xE1B9
        case .noteShapeTriangleUpWhite: 0xE1BA
        case .noteShapeTriangleUpBlack: 0xE1BB
        case .noteShapeMoonWhite: 0xE1BC
        case .noteShapeMoonBlack: 0xE1BD
        case .noteShapeTriangleRoundWhite: 0xE1BE
        case .noteShapeTriangleRoundBlack: 0xE1BF
        case .noteShapeKeystoneWhite: 0xE1C0
        case .noteShapeKeystoneBlack: 0xE1C1
        case .noteShapeQuarterMoonWhite: 0xE1C2
        case .noteShapeQuarterMoonBlack: 0xE1C3
        case .noteShapeIsoscelesTriangleWhite: 0xE1C4
        case .noteShapeIsoscelesTriangleBlack: 0xE1C5
        case .noteShapeMoonLeftWhite: 0xE1C6
        case .noteShapeMoonLeftBlack: 0xE1C7
        case .noteShapeArrowheadLeftWhite: 0xE1C8
        case .noteShapeArrowheadLeftBlack: 0xE1C9
        case .noteShapeTriangleRoundLeftWhite: 0xE1CA
        case .noteShapeTriangleRoundLeftBlack: 0xE1CB
        case .noteShapeRoundDoubleWhole: 0xECD0
        case .noteShapeSquareDoubleWhole: 0xECD1
        case .noteShapeTriangleRightDoubleWhole: 0xECD2
        case .noteShapeTriangleLeftDoubleWhole: 0xECD3
        case .noteShapeDiamondDoubleWhole: 0xECD4
        case .noteShapeTriangleUpDoubleWhole: 0xECD5
        case .noteShapeMoonDoubleWhole: 0xECD6
        case .noteShapeTriangleRoundDoubleWhole: 0xECD7
        case .noteShapeKeystoneDoubleWhole: 0xECD8
        case .noteShapeQuarterMoonDoubleWhole: 0xECD9
        case .noteShapeIsoscelesTriangleDoubleWhole: 0xECDA
        case .noteShapeMoonLeftDoubleWhole: 0xECDB
        case .noteShapeArrowheadLeftDoubleWhole: 0xECDC
        case .noteShapeTriangleRoundLeftDoubleWhole: 0xECDD
        case .noteheadNull: 0xE0A5
        case .noteheadXDoubleWhole: 0xE0A6
        case .noteheadXWhole: 0xE0A7
        case .noteheadXHalf: 0xE0A8
        case .noteheadXBlack: 0xE0A9
        case .noteheadPlusDoubleWhole: 0xE0AC
        case .noteheadPlusWhole: 0xE0AD
        case .noteheadPlusHalf: 0xE0AE
        case .noteheadPlusBlack: 0xE0AF
        case .noteheadCircleXDoubleWhole: 0xE0B0
        case .noteheadCircleXWhole: 0xE0B1
        case .noteheadCircleXHalf: 0xE0B2
        case .noteheadCircleX: 0xE0B3
        case .noteheadSquareWhite: 0xE0B8
        case .noteheadSquareBlack: 0xE0B9
        case .noteheadTriangleUpDoubleWhole: 0xE0BA
        case .noteheadTriangleUpWhole: 0xE0BB
        case .noteheadTriangleUpHalf: 0xE0BC
        case .noteheadTriangleUpBlack: 0xE0BE
        case .noteheadTriangleLeftWhite: 0xE0BF
        case .noteheadTriangleLeftBlack: 0xE0C0
        case .noteheadTriangleDownDoubleWhole: 0xE0C3
        case .noteheadTriangleDownWhole: 0xE0C4
        case .noteheadTriangleDownHalf: 0xE0C5
        case .noteheadTriangleDownBlack: 0xE0C7
        case .noteheadSlashedBlack1: 0xE0CF
        case .noteheadSlashedBlack2: 0xE0D0
        case .noteheadSlashedHalf1: 0xE0D1
        case .noteheadSlashedHalf2: 0xE0D2
        case .noteheadSlashedWhole1: 0xE0D3
        case .noteheadSlashedWhole2: 0xE0D4
        case .noteheadSlashedDoubleWhole1: 0xE0D5
        case .noteheadSlashedDoubleWhole2: 0xE0D6
        case .noteheadDiamondDoubleWhole: 0xE0D7
        case .noteheadDiamondWhole: 0xE0D8
        case .noteheadDiamondHalf: 0xE0D9
        case .noteheadDiamondBlack: 0xE0DB
        case .noteheadCircledBlack: 0xE0E4
        case .noteheadCircledHalf: 0xE0E5
        case .noteheadCircledWhole: 0xE0E6
        case .noteheadCircledDoubleWhole: 0xE0E7
        case .noteheadLargeArrowUpDoubleWhole: 0xE0ED
        case .noteheadLargeArrowUpWhole: 0xE0EE
        case .noteheadLargeArrowUpHalf: 0xE0EF
        case .noteheadLargeArrowUpBlack: 0xE0F0
        case .noteheadLargeArrowDownDoubleWhole: 0xE0F1
        case .noteheadLargeArrowDownWhole: 0xE0F2
        case .noteheadLargeArrowDownHalf: 0xE0F3
        case .noteheadLargeArrowDownBlack: 0xE0F4
        case .noteheadParenthesisLeft: 0xE0F5
        case .noteheadParenthesisRight: 0xE0F6
        case .noteheadWholeFilled: 0xE0FA
        case .noteheadHalfFilled: 0xE0FB
        case .accidentalTripleSharp: 0xE265
        case .accidentalTripleFlat: 0xE266
        case .accidentalNaturalFlat: 0xE267
        case .accidentalNaturalSharp: 0xE268
        case .accidentalSharpSharp: 0xE269
        case .accidentalParensLeft: 0xE26A
        case .accidentalParensRight: 0xE26B
        case .accidentalBracketLeft: 0xE26C
        case .accidentalBracketRight: 0xE26D
        case .accidentalQuarterToneFlatArrowUp: 0xE270
        case .accidentalThreeQuarterTonesFlatArrowDown: 0xE271
        case .accidentalQuarterToneSharpNaturalArrowUp: 0xE272
        case .accidentalQuarterToneFlatNaturalArrowDown: 0xE273
        case .accidentalThreeQuarterTonesSharpArrowUp: 0xE274
        case .accidentalQuarterToneSharpArrowDown: 0xE275
        case .accidentalFiveQuarterTonesSharpArrowUp: 0xE276
        case .accidentalThreeQuarterTonesSharpArrowDown: 0xE277
        case .accidentalThreeQuarterTonesFlatArrowUp: 0xE278
        case .accidentalFiveQuarterTonesFlatArrowDown: 0xE279
        case .accidentalArrowUp: 0xE27A
        case .accidentalArrowDown: 0xE27B
        case .accidentalQuarterToneFlatStein: 0xE280
        case .accidentalThreeQuarterTonesFlatZimmermann: 0xE281
        case .accidentalQuarterToneSharpStein: 0xE282
        case .accidentalThreeQuarterTonesSharpStein: 0xE283
        case .accidentalBuyukMucennebFlat: 0xE440
        case .accidentalBakiyeFlat: 0xE442
        case .accidentalKucukMucennebSharp: 0xE446
        case .accidentalBuyukMucennebSharp: 0xE447
        case .accidental1CommaSharp: 0xE450
        case .accidental2CommaSharp: 0xE451
        case .accidental3CommaSharp: 0xE452
        case .accidental5CommaSharp: 0xE453
        case .accidental1CommaFlat: 0xE454
        case .accidental2CommaFlat: 0xE455
        case .accidental3CommaFlat: 0xE456
        case .accidental4CommaFlat: 0xE457
        case .accidentalKoron: 0xE460
        case .accidentalSori: 0xE461
        case .metNoteDoubleWhole: 0xECA0
        case .metNoteWhole: 0xECA2
        case .metNoteHalfUp: 0xECA3
        case .metNoteHalfDown: 0xECA4
        case .metNoteQuarterUp: 0xECA5
        case .metNoteQuarterDown: 0xECA6
        case .metNoteEighthUp: 0xECA7
        case .metNoteEighthDown: 0xECA8
        case .metNoteSixteenthUp: 0xECA9
        case .metNoteSixteenthDown: 0xECAA
        case .metNoteThirtySecondUp: 0xECAB
        case .metNoteThirtySecondDown: 0xECAC
        case .metNoteSixtyFourthUp: 0xECAD
        case .metNoteSixtyFourthDown: 0xECAE
        case .metNoteOneHundredTwentyEighthUp: 0xECAF
        case .metNoteOneHundredTwentyEighthDown: 0xECB0
        case .metNoteTwoHundredFiftySixthUp: 0xECB1
        case .metNoteTwoHundredFiftySixthDown: 0xECB2
        case .metNoteFiveHundredTwelfthUp: 0xECB3
        case .metNoteFiveHundredTwelfthDown: 0xECB4
        case .metNoteOneThousandTwentyFourthUp: 0xECB5
        case .metNoteOneThousandTwentyFourthDown: 0xECB6
        case .metAugmentationDot: 0xECB7
        case .tremolo1: 0xE220
        case .tremolo2: 0xE221
        case .tremolo3: 0xE222
        case .tremolo4: 0xE223
        case .tremolo5: 0xE224
        case .tremoloFingered1: 0xE225
        case .tremoloFingered2: 0xE226
        case .tremoloFingered3: 0xE227
        case .tremoloFingered4: 0xE228
        case .tremoloFingered5: 0xE229
        case .buzzRoll: 0xE22A
        case .pendereckiTremolo: 0xE22B
        case .unmeasuredTremolo: 0xE22C
        case .unmeasuredTremoloSimple: 0xE22D
        case .tremoloDivisiDots2: 0xE22E
        case .tremoloDivisiDots3: 0xE22F
        case .tremoloDivisiDots4: 0xE230
        case .tremoloDivisiDots6: 0xE231
        case .stockhausenTremolo: 0xE232
        case .oneHandedRollStevens: 0xE233
        case .doubleLateralRollStevens: 0xE234
        case .wiggleTrillFastest: 0xEAA0
        case .wiggleTrillFasterStill: 0xEAA1
        case .wiggleTrillFaster: 0xEAA2
        case .wiggleTrillFast: 0xEAA3
        case .wiggleTrill: 0xEAA4
        case .wiggleTrillSlow: 0xEAA5
        case .wiggleTrillSlower: 0xEAA6
        case .wiggleTrillSlowerStill: 0xEAA7
        case .wiggleTrillSlowest: 0xEAA8
        case .wiggleArpeggiatoUp: 0xEAA9
        case .wiggleArpeggiatoDown: 0xEAAA
        case .wiggleArpeggiatoUpSwash: 0xEAAB
        case .wiggleArpeggiatoDownSwash: 0xEAAC
        case .wiggleArpeggiatoUpArrow: 0xEAAD
        case .wiggleArpeggiatoDownArrow: 0xEAAE
        case .wiggleGlissando: 0xEAAF
        case .wiggleVibrato: 0xEAB0
        case .wiggleVibratoWide: 0xEAB1
        case .guitarVibratoStroke: 0xEAB2
        case .guitarWideVibratoStroke: 0xEAB3
        case .wiggleWavyNarrow: 0xEAB4
        case .wiggleWavy: 0xEAB5
        case .wiggleWavyWide: 0xEAB6
        case .wiggleSquareWaveNarrow: 0xEAB7
        case .wiggleSquareWave: 0xEAB8
        case .wiggleSquareWaveWide: 0xEAB9
        case .wiggleSawtoothNarrow: 0xEABA
        case .wiggleSawtooth: 0xEABB
        case .wiggleSawtoothWide: 0xEABC
        case .wiggleGlissandoGroup1: 0xEABD
        case .wiggleGlissandoGroup2: 0xEABE
        case .wiggleGlissandoGroup3: 0xEABF
        case .wiggleCircularConstant: 0xEAC0
        case .wiggleCircularConstantFlipped: 0xEAC1
        case .wiggleCircularConstantLarge: 0xEAC2
        case .wiggleCircularConstantFlippedLarge: 0xEAC3
        case .wiggleCircularStart: 0xEAC4
        case .wiggleCircularLargest: 0xEAC5
        case .wiggleCircularLargerStill: 0xEAC6
        case .wiggleCircularLarger: 0xEAC7
        case .wiggleCircularLarge: 0xEAC8
        case .wiggleCircular: 0xEAC9
        case .wiggleCircularSmall: 0xEACA
        case .wiggleCircularEnd: 0xEACB
        case .wiggleVibratoStart: 0xEACC
        case .wiggleVibratoSmallestFastest: 0xEACD
        case .wiggleVibratoSmallestFasterStill: 0xEACE
        case .wiggleVibratoSmallestFaster: 0xEACF
        case .wiggleVibratoSmallestFast: 0xEAD0
        case .wiggleVibratoSmallestSlow: 0xEAD1
        case .wiggleVibratoSmallestSlower: 0xEAD2
        case .wiggleVibratoSmallestSlowest: 0xEAD3
        case .wiggleVibratoSmallFastest: 0xEAD4
        case .wiggleVibratoSmallFasterStill: 0xEAD5
        case .wiggleVibratoSmallFaster: 0xEAD6
        case .wiggleVibratoSmallFast: 0xEAD7
        case .wiggleVibratoSmallSlow: 0xEAD8
        case .wiggleVibratoSmallSlower: 0xEAD9
        case .wiggleVibratoSmallSlowest: 0xEADA
        case .wiggleVibratoMediumFastest: 0xEADB
        case .wiggleVibratoMediumFasterStill: 0xEADC
        case .wiggleVibratoMediumFaster: 0xEADD
        case .wiggleVibratoMediumFast: 0xEADE
        case .wiggleVibratoMediumSlow: 0xEADF
        case .wiggleVIbratoMediumSlower: 0xEAE0
        case .wiggleVibratoMediumSlowest: 0xEAE1
        case .wiggleVibratoLargeFastest: 0xEAE2
        case .wiggleVibratoLargeFasterStill: 0xEAE3
        case .wiggleVibratoLargeFaster: 0xEAE4
        case .wiggleVibratoLargeFast: 0xEAE5
        case .wiggleVibratoLargeSlow: 0xEAE6
        case .wiggleVibratoLargeSlower: 0xEAE7
        case .wiggleVibratoLargeSlowest: 0xEAE8
        case .wiggleVibratoLargestFastest: 0xEAE9
        case .wiggleVibratoLargestFasterStill: 0xEAEA
        case .wiggleVibratoLargestFaster: 0xEAEB
        case .wiggleVibratoLargestFast: 0xEAEC
        case .wiggleVibratoLargestSlow: 0xEAED
        case .wiggleVIbratoLargestSlower: 0xEAEE
        case .wiggleVibratoLargestSlowest: 0xEAEF
        case .wiggleRandom1: 0xEAF0
        case .wiggleRandom2: 0xEAF1
        case .wiggleRandom3: 0xEAF2
        case .wiggleRandom4: 0xEAF3
        case .segno: 0xE047
        case .segnoSerpent1: 0xE04A
        case .segnoSerpent2: 0xE04B
        case .coda: 0xE048
        case .codaSquare: 0xE049
        case .keyboardPedalP: 0xE651
        case .keyboardPedalS: 0xE65A
        case .keyboardPedalSost: 0xE659
        case .dynamicFF: 0xE52F
        case .dynamicFFF: 0xE530
        case .dynamicFFFF: 0xE531
        case .dynamicFFFFF: 0xE532
        case .dynamicFFFFFF: 0xE533
        case .dynamicForte: 0xE522
        case .dynamicFortePiano: 0xE534
        case .dynamicForzando: 0xE535
        case .dynamicMF: 0xE52D
        case .dynamicMP: 0xE52C
        case .dynamicMezzo: 0xE521
        case .dynamicNiente: 0xE526
        case .ottavaAlta: 0xE511
        case .ottavaBassaVb: 0xE51C
        case .quindicesimaAlta: 0xE515
        case .quindicesimaBassaMb: 0xE51D
        case .ventiduesimaAlta: 0xE518
        case .ventiduesimaBassaMb: 0xE51E
        case .dynamicPF: 0xE52E
        case .dynamicPP: 0xE52B
        case .dynamicPPP: 0xE52A
        case .dynamicPPPP: 0xE529
        case .dynamicPPPPP: 0xE528
        case .dynamicPPPPPP: 0xE527
        case .dynamicPiano: 0xE520
        case .dynamicRinforzando: 0xE523
        case .dynamicRinforzando1: 0xE53C
        case .dynamicRinforzando2: 0xE53D
        case .dynamicSforzando: 0xE524
        case .dynamicSforzando1: 0xE536
        case .dynamicSforzandoPianissimo: 0xE538
        case .dynamicSforzandoPiano: 0xE537
        case .dynamicSforzato: 0xE539
        case .dynamicSforzatoFF: 0xE53B
        case .dynamicSforzatoPiano: 0xE53A
        case .dynamicZ: 0xE525
        case .restQuarterOld: 0xE4F2
        case .restQuarterZ: 0xE4F6
        case .fClefFrench: 0xF406
        case .fClef19thCentury: 0xF407
        case .cClefFrench: 0xF408
        case .cClefSquare: 0xE060
        case .cClefSmall: 0xF473
        case .fClefSmall: 0xF474
        case .cClefFrench20C: 0xF4BF
        case .gClef8vbOld: 0xE055
        case .gClef8vbCClef: 0xE056
        case .ottava: 0xE510
        case .ottavaBassa: 0xE512
        case .ottavaBassaBa: 0xE513
        case .quindicesima: 0xE514
        case .quindicesimaBassa: 0xE516
        case .ventiduesima: 0xE517
        case .ventiduesimaBassa: 0xE519
        case .octaveBassa: 0xE51F
        case .sedicesima: 0xF4C2
        case .sedicesimaAlta: 0xF4C3
        case .sedicesimaBassa: 0xF4C4
        case .sedicesimaBassaMb: 0xF4C8
        case .ventiquattresima: 0xF4C5
        case .ventiquattresimaAlta: 0xF4C6
        case .ventiquattresimaBassa: 0xF4C7
        case .ventiquattresimaBassaMb: 0xF4C9
        case .lyricsElisionNarrow: 0xE550
        case .lyricsElision: 0xE551
        case .lyricsElisionWide: 0xE552
        case .lyricsHyphenBaseline: 0xE553
        case .lyricsHyphenBaselineNonBreaking: 0xE554
        case .lyricsTextRepeat: 0xE555
        }
    }

    public var glyph: String {
        UnicodeScalar(smuflCodePoint).map(String.init) ?? ""
    }

    public static func timeSignatureDigit(_ digit: Int) -> Self? {
        switch digit {
        case 0: .timeSignature0
        case 1: .timeSignature1
        case 2: .timeSignature2
        case 3: .timeSignature3
        case 4: .timeSignature4
        case 5: .timeSignature5
        case 6: .timeSignature6
        case 7: .timeSignature7
        case 8: .timeSignature8
        case 9: .timeSignature9
        default: nil
        }
    }
}
