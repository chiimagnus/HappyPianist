import Foundation

public enum ScorePerformanceNotationKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case slur
    case trillMark = "trill-mark"
    case mordent
    case invertedMordent = "inverted-mordent"
    case turn
    case invertedTurn = "inverted-turn"
    case tremolo
    case glissando
    case accidentalMark = "accidental-mark"
    case breathMark = "breath-mark"
    case caesura
    case other
}

/// The written symbol is independent of the ornament realization in playback.
public enum ScoreWrittenOrnament: String, CaseIterable, Equatable, Sendable {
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

public struct ScoreNotationSourceID: Codable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let sourceNoteID: ScoreSourceNoteID
    public let sourceOrdinal: Int

    public init(sourceNoteID: ScoreSourceNoteID, sourceOrdinal: Int) {
        self.sourceNoteID = sourceNoteID
        self.sourceOrdinal = sourceOrdinal
    }

    public var description: String {
        "\(sourceNoteID.description):notation:\(max(0, sourceOrdinal))"
    }
}

public struct ScorePerformanceNotation: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let kind: ScorePerformanceNotationKind
    public let rawElementToken: String
    public let typeToken: String?
    public let numberToken: String?
    public let placementToken: String?
    public let textToken: String?
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool
    public let accidentalMarkAttachment: ScoreAccidentalMarkAttachment?

    public var writtenOrnament: ScoreWrittenOrnament? {
        switch rawElementToken {
        case "trill-mark": return .trill
        case "mordent", "inverted-mordent":
            // Compound approaches/departures need their own engraving, not a short substitute.
            guard attributes["approach"] == nil, attributes["departure"] == nil else { return nil }
            switch attributes["long"] {
            case nil, "no": return rawElementToken == "mordent" ? .mordent : .invertedMordent
            case "yes": return rawElementToken == "mordent" ? .precompTrillWithMordent : .tremblement
            default: return nil
            }
        case "turn":
            switch attributes["slash"] {
            case nil, "no": return .turn
            case "yes": return .slashedTurn
            default: return nil
            }
        case "inverted-turn":
            guard attributes["slash"] == nil || attributes["slash"] == "no" else { return nil }
            return .invertedTurn
        case "vertical-turn": return .verticalTurn
        case "inverted-vertical-turn": return .invertedVerticalTurn
        // MusicXML shake uses the longer unslashed zig-zag, not the historical
        // digit-shaped SMuFL shake3. The raw declaration retains its own identity.
        case "shake": return .tremblement
        case "haydn": return .haydn
        case "schleifer": return .schleifer
        case "other-ornament": return attributes["smufl"].flatMap(ScoreWrittenOrnament.init(smuflName:))
        default: return nil
        }
    }

    public var diagnosticKindToken: String {
        kind == .other ? rawElementToken : kind.rawValue
    }

    public init(
        sourceID: ScoreNotationSourceID?,
        kind: ScorePerformanceNotationKind,
        rawElementToken: String,
        typeToken: String?,
        numberToken: String?,
        placementToken: String?,
        textToken: String?,
        attributes: [String: String],
        isPrintObjectVisible: Bool = true,
        accidentalMarkAttachment: ScoreAccidentalMarkAttachment? = nil
    ) {
        self.sourceID = sourceID
        self.kind = kind
        self.rawElementToken = rawElementToken
        self.typeToken = typeToken
        self.numberToken = numberToken
        self.placementToken = placementToken
        self.textToken = textToken
        self.attributes = attributes
        self.isPrintObjectVisible = isPrintObjectVisible
        self.accidentalMarkAttachment = accidentalMarkAttachment
    }
}
