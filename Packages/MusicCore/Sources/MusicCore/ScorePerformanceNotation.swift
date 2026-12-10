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
            // Compound and extended signs require their own glyphs, not a short mordent.
            guard attributes["long"] == nil || attributes["long"] == "no",
                  attributes["approach"] == nil, attributes["departure"] == nil else { return nil }
            return rawElementToken == "mordent" ? .mordent : .invertedMordent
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
