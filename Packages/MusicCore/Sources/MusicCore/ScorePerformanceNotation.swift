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
    public let editorial: ScoreEditorial?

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
        accidentalMarkAttachment: ScoreAccidentalMarkAttachment? = nil,
        editorial: ScoreEditorial? = nil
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
        self.editorial = editorial
    }
}
