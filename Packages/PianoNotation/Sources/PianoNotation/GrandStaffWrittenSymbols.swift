import MusicCore

extension ScoreNoteType {
    func noteheadInk(sourceToken: String?, filled: Bool?, smuflName: String? = nil) -> GrandStaffNoteheadInk? {
        guard let written = ScoreWrittenNotehead(sourceToken: sourceToken, smuflName: smuflName) else { return nil }
        if case let .named(glyph) = written {
            return GrandStaffGlyphToken(rawValue: glyph.rawValue).map(GrandStaffNoteheadInk.glyph)
        }
        if case let .namedCluster(cluster) = written {
            return .namedCluster(cluster)
        }
        guard case let .shape(shape) = written else { return nil }
        let defaultFilled: Bool = switch self {
        case .maxima, .long, .breve, .whole, .half: false
        default: true
        }
        func variant(
            _ black: GrandStaffGlyphToken, _ half: GrandStaffGlyphToken,
            _ whole: GrandStaffGlyphToken, _ breve: GrandStaffGlyphToken
        ) -> GrandStaffNoteheadInk {
            if filled == true { return .glyph(black) }
            return switch self {
            case .maxima, .long, .breve: .glyph(breve)
            case .whole: .glyph(whole)
            case .half: .glyph(half)
            default: .glyph(filled == false ? half : black)
            }
        }
        return switch shape {
        case .normal:
            switch (self, filled) {
            case (.half, true): .glyph(.noteheadHalfFilled)
            case (.whole, true): .glyph(.noteheadWholeFilled)
            default:
                .glyph(filled == false && grandStaffNoteheadGlyphToken == .noteheadBlack
                    ? .noteheadHalf : grandStaffNoteheadGlyphToken)
            }
        case .none: .glyph(.noteheadNull)
        case .rectangle: .rectangle(filled: filled ?? defaultFilled)
        case .cluster: .cluster(filled: filled ?? defaultFilled)
        case .diamond: variant(.noteheadDiamondBlack, .noteheadDiamondHalf, .noteheadDiamondWhole, .noteheadDiamondDoubleWhole)
        case .square: variant(.noteheadSquareBlack, .noteheadSquareWhite, .noteheadSquareWhite, .noteheadSquareWhite)
        case .x: variant(.noteheadXBlack, .noteheadXHalf, .noteheadXWhole, .noteheadXDoubleWhole)
        case .cross: variant(.noteheadPlusBlack, .noteheadPlusHalf, .noteheadPlusWhole, .noteheadPlusDoubleWhole)
        case .circleX: variant(.noteheadCircleX, .noteheadCircleXHalf, .noteheadCircleXWhole, .noteheadCircleXDoubleWhole)
        case .triangle: variant(.noteheadTriangleUpBlack, .noteheadTriangleUpHalf, .noteheadTriangleUpWhole, .noteheadTriangleUpDoubleWhole)
        case .invertedTriangle: variant(.noteheadTriangleDownBlack, .noteheadTriangleDownHalf, .noteheadTriangleDownWhole, .noteheadTriangleDownDoubleWhole)
        case .leftTriangle: variant(.noteheadTriangleLeftBlack, .noteheadTriangleLeftWhite, .noteheadTriangleLeftWhite, .noteheadTriangleLeftWhite)
        case .circled: variant(.noteheadCircledBlack, .noteheadCircledHalf, .noteheadCircledWhole, .noteheadCircledDoubleWhole)
        case .slashed: variant(.noteheadSlashedBlack1, .noteheadSlashedHalf1, .noteheadSlashedWhole1, .noteheadSlashedDoubleWhole1)
        case .backSlashed: variant(.noteheadSlashedBlack2, .noteheadSlashedHalf2, .noteheadSlashedWhole2, .noteheadSlashedDoubleWhole2)
        case .arrowUp: variant(.noteheadLargeArrowUpBlack, .noteheadLargeArrowUpHalf, .noteheadLargeArrowUpWhole, .noteheadLargeArrowUpDoubleWhole)
        case .arrowDown: variant(.noteheadLargeArrowDownBlack, .noteheadLargeArrowDownHalf, .noteheadLargeArrowDownWhole, .noteheadLargeArrowDownDoubleWhole)
        case .slash: variant(.noteheadSlashVerticalEnds, .noteheadSlashWhiteHalf, .noteheadSlashWhiteWhole, .noteheadSlashWhiteDoubleWhole)
        case .circleDot: .glyph(.noteheadRoundWhiteWithDot)
        case .shapeDo: variant(.noteShapeTriangleUpBlack, .noteShapeTriangleUpWhite, .noteShapeTriangleUpWhite, .noteShapeTriangleUpDoubleWhole)
        case .shapeRe: variant(.noteShapeMoonBlack, .noteShapeMoonWhite, .noteShapeMoonWhite, .noteShapeMoonDoubleWhole)
        case .shapeMi: variant(.noteShapeDiamondBlack, .noteShapeDiamondWhite, .noteShapeDiamondWhite, .noteShapeDiamondDoubleWhole)
        case .shapeFa: variant(.noteShapeTriangleRightBlack, .noteShapeTriangleRightWhite, .noteShapeTriangleRightWhite, .noteShapeTriangleRightDoubleWhole)
        case .shapeFaUp: variant(.noteShapeTriangleLeftBlack, .noteShapeTriangleLeftWhite, .noteShapeTriangleLeftWhite, .noteShapeTriangleLeftDoubleWhole)
        case .shapeSo: variant(.noteShapeRoundBlack, .noteShapeRoundWhite, .noteShapeRoundWhite, .noteShapeRoundDoubleWhole)
        case .shapeLa: variant(.noteShapeSquareBlack, .noteShapeSquareWhite, .noteShapeSquareWhite, .noteShapeSquareDoubleWhole)
        case .shapeTi: variant(.noteShapeTriangleRoundBlack, .noteShapeTriangleRoundWhite, .noteShapeTriangleRoundWhite, .noteShapeTriangleRoundDoubleWhole)
        }
    }
}

extension ScoreWrittenAccidental {
    var glyph: String? {
        switch self {
        case let .standard(kind): kind.glyphToken?.glyph
        case let .named(glyph): UnicodeScalar(glyph.codePoint).map(String.init)
        }
    }
}

extension ScoreAccidentalKind {
    var glyphToken: GrandStaffGlyphToken? {
        switch self {
        case .sharp: .accidentalSharp
        case .flat: .accidentalFlat
        case .natural: .accidentalNatural
        case .doubleSharp: .accidentalDoubleSharp
        case .sharpSharp: .accidentalSharpSharp
        case .doubleFlat: .accidentalDoubleFlat
        case .tripleSharp: .accidentalTripleSharp
        case .tripleFlat: .accidentalTripleFlat
        case .naturalSharp: .accidentalNaturalSharp
        case .naturalFlat: .accidentalNaturalFlat
        case .quarterSharp: .accidentalQuarterToneSharpStein
        case .quarterFlat: .accidentalQuarterToneFlatStein
        case .threeQuarterSharp: .accidentalThreeQuarterTonesSharpStein
        case .threeQuarterFlat: .accidentalThreeQuarterTonesFlatZimmermann
        case .sharpUp: .accidentalThreeQuarterTonesSharpArrowUp
        case .sharpDown: .accidentalQuarterToneSharpArrowDown
        case .flatUp: .accidentalQuarterToneFlatArrowUp
        case .flatDown: .accidentalThreeQuarterTonesFlatArrowDown
        case .naturalUp: .accidentalQuarterToneSharpNaturalArrowUp
        case .naturalDown: .accidentalQuarterToneFlatNaturalArrowDown
        case .doubleSharpUp: .accidentalFiveQuarterTonesSharpArrowUp
        case .doubleSharpDown: .accidentalThreeQuarterTonesSharpArrowDown
        case .doubleFlatUp: .accidentalThreeQuarterTonesFlatArrowUp
        case .doubleFlatDown: .accidentalFiveQuarterTonesFlatArrowDown
        case .arrowUp: .accidentalArrowUp
        case .arrowDown: .accidentalArrowDown
        case .slashQuarterSharp: .accidentalKucukMucennebSharp
        case .slashSharp: .accidentalBuyukMucennebSharp
        case .slashFlat: .accidentalBakiyeFlat
        case .doubleSlashFlat: .accidentalBuyukMucennebFlat
        case .sharp1: .accidental1CommaSharp
        case .sharp2: .accidental2CommaSharp
        case .sharp3: .accidental3CommaSharp
        case .sharp5: .accidental5CommaSharp
        case .flat1: .accidental1CommaFlat
        case .flat2: .accidental2CommaFlat
        case .flat3: .accidental3CommaFlat
        case .flat4: .accidental4CommaFlat
        case .sori: .accidentalSori
        case .koron: .accidentalKoron
        case .unsupported: nil
        }
    }
}

extension ScoreFermataAppearance {
    func glyphToken(placement: GrandStaffNotationPlacement) -> GrandStaffGlyphToken? {
        guard let shape, orientation != nil else { return nil }
        let above = placement == .above
        return switch shape {
        case .normal: above ? .fermataAbove : .fermataBelow
        case .angled: above ? .fermataShortAbove : .fermataShortBelow
        case .square: above ? .fermataLongAbove : .fermataLongBelow
        case .doubleAngled: above ? .fermataVeryShortAbove : .fermataVeryShortBelow
        case .doubleSquare: above ? .fermataVeryLongAbove : .fermataVeryLongBelow
        case .doubleDot: above ? .fermataLongHenzeAbove : .fermataLongHenzeBelow
        case .halfCurve: above ? .fermataShortHenzeAbove : .fermataShortHenzeBelow
        case .curlew: .curlewSign
        }
    }
}

extension ScoreOrnamentGlyph {
    var glyphToken: GrandStaffGlyphToken {
        switch self {
        case .trill: .ornamentTrill
        // MusicXML names the vertical-line sign mordent; the unslashed sign is inverted-mordent.
        case .mordent: .ornamentMordent
        case .invertedMordent: .ornamentShortTrill
        case .turn: .ornamentTurn
        case .invertedTurn: .ornamentTurnInverted
        case .slashedTurn: .ornamentTurnSlash
        case .verticalTurn: .ornamentTurnUp
        case .invertedVerticalTurn: .ornamentTurnUpS
        case .tremblement: .ornamentTremblement
        case .haydn: .ornamentHaydn
        case .shake3: .ornamentShake3
        case .shakeMuffat1: .ornamentShakeMuffat1
        case .schleifer: .ornamentSchleifer
        case .pinceCouperin: .ornamentPinceCouperin
        case .tremblementCouperin: .ornamentTremblementCouperin
        case .precompSlide: .ornamentPrecompSlide
        case .precompDescendingSlide: .ornamentPrecompDescendingSlide
        case .precompAppoggTrill: .ornamentPrecompAppoggTrill
        case .precompAppoggTrillSuffix: .ornamentPrecompAppoggTrillSuffix
        case .precompTurnTrillDAnglebert: .ornamentPrecompTurnTrillDAnglebert
        case .precompSlideTrillDAnglebert: .ornamentPrecompSlideTrillDAnglebert
        case .precompSlideTrillMarpurg: .ornamentPrecompSlideTrillMarpurg
        case .precompTurnTrillBach: .ornamentPrecompTurnTrillBach
        case .precompSlideTrillBach: .ornamentPrecompSlideTrillBach
        case .precompSlideTrillMuffat: .ornamentPrecompSlideTrillMuffat
        case .precompSlideTrillSuffixMuffat: .ornamentPrecompSlideTrillSuffixMuffat
        case .precompTrillSuffixDandrieu: .ornamentPrecompTrillSuffixDandrieu
        case .precompPortDeVoixMordent: .ornamentPrecompPortDeVoixMordent
        case .precompTrillWithMordent: .ornamentPrecompTrillWithMordent
        case .precompCadence: .ornamentPrecompCadence
        case .precompCadenceWithTurn: .ornamentPrecompCadenceWithTurn
        case .precompDoubleCadenceLowerPrefix: .ornamentPrecompDoubleCadenceLowerPrefix
        case .precompCadenceUpperPrefix: .ornamentPrecompCadenceUpperPrefix
        case .precompCadenceUpperPrefixTurn: .ornamentPrecompCadenceUpperPrefixTurn
        case .precompDoubleCadenceUpperPrefix: .ornamentPrecompDoubleCadenceUpperPrefix
        case .precompDoubleCadenceUpperPrefixTurn: .ornamentPrecompDoubleCadenceUpperPrefixTurn
        case .precompMordentRelease: .ornamentPrecompMordentRelease
        case .precompMordentUpperPrefix: .ornamentPrecompMordentUpperPrefix
        case .precompInvertedMordentUpperPrefix: .ornamentPrecompInvertedMordentUpperPrefix
        case .precompTrillLowerSuffix: .ornamentPrecompTrillLowerSuffix
        }
    }
}
