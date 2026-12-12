/// Exact named SMuFL point glyphs, independent of the ornament realization in playback.
public enum ScoreOrnamentGlyph: String, CaseIterable, Equatable, Sendable {
    case trill, mordent, invertedMordent, turn, invertedTurn, slashedTurn
    case verticalTurn, invertedVerticalTurn
    case tremblement
    case haydn
    case shake3
    case shakeMuffat1
    case schleifer
    case pinceCouperin
    case tremblementCouperin
    case precompSlide
    case precompDescendingSlide
    case precompAppoggTrill
    case precompAppoggTrillSuffix
    case precompTurnTrillDAnglebert
    case precompSlideTrillDAnglebert
    case precompSlideTrillMarpurg
    case precompTurnTrillBach
    case precompSlideTrillBach
    case precompSlideTrillMuffat
    case precompSlideTrillSuffixMuffat
    case precompTrillSuffixDandrieu
    case precompPortDeVoixMordent
    case precompTrillWithMordent
    case precompCadence
    case precompCadenceWithTurn
    case precompDoubleCadenceLowerPrefix
    case precompCadenceUpperPrefix
    case precompCadenceUpperPrefixTurn
    case precompDoubleCadenceUpperPrefix
    case precompDoubleCadenceUpperPrefixTurn
    case precompMordentRelease
    case precompMordentUpperPrefix
    case precompInvertedMordentUpperPrefix
    case precompTrillLowerSuffix

    public init?(smuflName: String) {
        switch smuflName {
        case "ornamentTrill": self = .trill
        case "ornamentTurn": self = .turn
        case "ornamentTurnInverted": self = .invertedTurn
        case "ornamentTurnSlash": self = .slashedTurn
        case "ornamentTurnUp": self = .verticalTurn
        case "ornamentTurnUpS": self = .invertedVerticalTurn
        case "ornamentShortTrill": self = .invertedMordent
        case "ornamentMordent": self = .mordent
        case "ornamentTremblement": self = .tremblement
        case "ornamentHaydn": self = .haydn
        case "ornamentShake3": self = .shake3
        case "ornamentShakeMuffat1": self = .shakeMuffat1
        case "ornamentSchleifer": self = .schleifer
        case "ornamentPinceCouperin": self = .pinceCouperin
        case "ornamentTremblementCouperin": self = .tremblementCouperin
        case "ornamentPrecompSlide": self = .precompSlide
        case "ornamentPrecompDescendingSlide": self = .precompDescendingSlide
        case "ornamentPrecompAppoggTrill": self = .precompAppoggTrill
        case "ornamentPrecompAppoggTrillSuffix": self = .precompAppoggTrillSuffix
        case "ornamentPrecompTurnTrillDAnglebert": self = .precompTurnTrillDAnglebert
        case "ornamentPrecompSlideTrillDAnglebert": self = .precompSlideTrillDAnglebert
        case "ornamentPrecompSlideTrillMarpurg": self = .precompSlideTrillMarpurg
        case "ornamentPrecompTurnTrillBach": self = .precompTurnTrillBach
        case "ornamentPrecompSlideTrillBach": self = .precompSlideTrillBach
        case "ornamentPrecompSlideTrillMuffat": self = .precompSlideTrillMuffat
        case "ornamentPrecompSlideTrillSuffixMuffat": self = .precompSlideTrillSuffixMuffat
        case "ornamentPrecompTrillSuffixDandrieu": self = .precompTrillSuffixDandrieu
        case "ornamentPrecompPortDeVoixMordent": self = .precompPortDeVoixMordent
        case "ornamentPrecompTrillWithMordent": self = .precompTrillWithMordent
        case "ornamentPrecompCadence": self = .precompCadence
        case "ornamentPrecompCadenceWithTurn": self = .precompCadenceWithTurn
        case "ornamentPrecompDoubleCadenceLowerPrefix": self = .precompDoubleCadenceLowerPrefix
        case "ornamentPrecompCadenceUpperPrefix": self = .precompCadenceUpperPrefix
        case "ornamentPrecompCadenceUpperPrefixTurn": self = .precompCadenceUpperPrefixTurn
        case "ornamentPrecompDoubleCadenceUpperPrefix": self = .precompDoubleCadenceUpperPrefix
        case "ornamentPrecompDoubleCadenceUpperPrefixTurn": self = .precompDoubleCadenceUpperPrefixTurn
        case "ornamentPrecompMordentRelease": self = .precompMordentRelease
        case "ornamentPrecompMordentUpperPrefix": self = .precompMordentUpperPrefix
        case "ornamentPrecompInvertedMordentUpperPrefix": self = .precompInvertedMordentUpperPrefix
        case "ornamentPrecompTrillLowerSuffix": self = .precompTrillLowerSuffix
        default: return nil
        }
    }
}

/// Written shape and placement timing are independent of the sounding ornament.
public struct ScoreWrittenOrnament: Equatable, Sendable {
    public enum Direction: String, CaseIterable, Equatable, Sendable {
        case above, below
    }

    public enum Shape: Equatable, Sendable {
        case glyph(ScoreOrnamentGlyph)
        case compoundMordent(isInverted: Bool, isLong: Bool, approach: Direction?, departure: Direction?)
        case invertedSlashedTurn
    }

    public enum Timing: Equatable, Sendable {
        case noteOnset
        case delayed
    }

    public let shape: Shape
    public let timing: Timing

    public init(shape: Shape, timing: Timing = .noteOnset) {
        self.shape = shape
        self.timing = timing
    }
}
